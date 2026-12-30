"""Battery 01 of the public test corpus: each executable vector run under
the semantics, its outcome written to bench/battery01/results.md, then each
library vector by bench/battery_lib.py, to bench/battery01/lib-results.md.

    python3 bench/battery.py [--root DIR] [--fuel N] [--check]

Without --root the corpus is fetched by scripts/fetch_battery.sh at its
pinned commit. With --root the library vectors are not run. --fuel is the
executable vectors'. A vector runs as crun's main with argv[0] ./driver, then its
argv and stdin; a vector not marked has_ub in defined mode, one marked
has_ub in detection mode, for the UB report. One not marked that exits
also runs in detection mode, and a trap there puts it in the UB report as
not marked. A vector that fails, traps or
runs out of fuel also runs under plain gcc and clang builds, and is
explained by its bench/battery01/causes.json entry: compilers when the
semantics exited and both builds give its rc, stdout and stderr, otherwise
a divergence that docs/semantics.md's battery subsection names. Exits 1
when a vector of either part is unexplained.

--check regenerates the results in memory, without writing, and exits 1,
printing a unified diff, when either part's differ from the committed
file, or when a vector is unexplained. The battery
job of scripts/ci_local.sh and .github/workflows/ci.yml runs it after
scripts/fetch_battery.sh, so a change that moves any vector's outcome, or
leaves one unexplained, fails CI.
"""

from __future__ import annotations

import argparse
import difflib
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable
from typing import NoReturn

from gen_baselines import _BASE_FLAGS, _compile_one, _run_program

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_CRUN = os.path.join(_ROOT, ".lake", "build", "bin", "crun")
_OUT = os.path.join(_ROOT, "bench", "battery01", "results.md")
_CAUSES = os.path.join(_ROOT, "bench", "battery01", "causes.json")
_DOCS = os.path.join(_ROOT, "docs", "semantics.md")
_HEAD = "### Battery 01's executable vectors"
_FUEL = 10_000_000

# 43 test cases and 13 has_ub vectors: the decision record's counts at the
# pinned commit
_EXPECT = (43, 13)

# a vector's keys
_KEYS = {"argv", "stdin", "env", "rc", "stdout", "stderr", "has_ub", "note"}

_OUTCOMES = [
    "pass",
    "fail",
    "rejected",
    "unsupported (env)",
    "trapped",
    "out of fuel",
    "resource (memory)",
    "has_ub",
    "no vectors",
]

# outcomes needing an explanation
_EXPLAIN = {"fail", "trapped", "out of fuel", "resource (memory)"}

# a location prefix, file:line: or file:line:col:, or a file alone
_LOC = re.compile(r"^(?:[^\s:]+(?::\d+){1,2}|[^\s:]+\.[ch]): ")

_built = False


def _stop(msg: str) -> NoReturn:
    raise SystemExit(f"battery: {msg}")


def pattern_re(p: str, name: str) -> str:
    """The regex p as the corpus's regex engine reads it, for re.search;
    stops on any construct outside the few the corpus uses."""

    def bad(why: str) -> NoReturn:
        _stop(f"{name}: pattern {p!r}: {why}")

    # an escape: control, \d, \D, or any other ascii neither letter nor
    # digit, a literal; the engine's \< and \> are word boundaries, its
    # \s and \w sets not python's
    def esc(i: int) -> str:
        e = p[i + 1 : i + 2]
        if e and (e in "ntrdD" or e.isascii() and not e.isalnum() and e not in "<>"):
            return "\\" + e
        bad(f"escape \\{e}")

    out: list[str] = []
    i = 0
    while i < len(p):
        c = p[i]
        if c == "\\":
            out.append(esc(i))
            i += 2
        elif c == "$":
            # the engine's $ is the end of the text only, python's is also
            # before a final newline
            out.append(r"\Z")
            i += 1
        elif c in "^.*":
            out.append(c)
            i += 1
        elif c == "[":
            # the engine's classes nest and have set operations, python's
            # read those as literals, so neither is taken
            out.append("[")
            i += 1
            if p[i : i + 1] == "^":
                out.append("^")
                i += 1
            if p[i : i + 1] == "]":
                out.append(r"\]")
                i += 1
            while True:
                if i >= len(p):
                    bad("unterminated class")
                c = p[i]
                if c == "]":
                    out.append("]")
                    i += 1
                    break
                if c == "[" or p[i : i + 2] in ("&&", "--", "~~"):
                    bad(f"{p[i : i + 2]!r} in a class")
                if c == "\\":
                    out.append(esc(i))
                    i += 2
                elif c == "-":
                    out.append("-")
                    i += 1
                else:
                    out.append(re.escape(c))
                    i += 1
        elif c in "+?|(){}]":
            bad(f"{c!r}")
        else:
            out.append(re.escape(c))
            i += 1
    r = "".join(out)
    try:
        re.compile(r)
    except re.error as e:
        bad(str(e))
    return r


def _pattern(v: object, name: str) -> tuple[bool, str] | None:
    """A stdout or stderr pattern as (is_regex, text), the regex
    translated; None when absent. is_regex defaults to false."""
    if v is None:
        return None
    if not isinstance(v, dict) or set(v) - {"is_regex"} != {"pattern"}:
        _stop(f"{name}: pattern {v!r} is not {{pattern, is_regex}}")
    if v.get("is_regex"):
        return True, pattern_re(v["pattern"], name)
    return False, v["pattern"]


def load_vector(path: str, name: str, *, keys: set[str] = _KEYS) -> dict:
    """A vector file's fields, defaults filled in; stops on a key outside
    keys, the eight by default."""
    with open(path, encoding="utf-8") as f:
        v = json.load(f)
    for k in sorted(v):
        if k not in keys:
            _stop(f"{name}: unknown key {k}")
    return {
        "argv": v.get("argv", []),
        "stdin": v.get("stdin", ""),
        "env": v.get("env"),
        "rc": v.get("rc", 0),
        "stdout": _pattern(v.get("stdout"), name),
        "stderr": _pattern(v.get("stderr"), name),
        # any has_ub key, false too
        "ub": "has_ub" in v,
        # has_ub's text
        "why": v["has_ub"] if isinstance(v.get("has_ub"), str) else "",
        "note": v.get("note") or "",
    }


def find_cases(root: str) -> list[tuple[str, str, list[str]]]:
    """The executable test cases as (name, src dir, vector files), in name
    order; a library one, with its runner in another language, is not
    one."""
    base = os.path.join(root, "Public-Tests", "B01_synthetic")
    out = []
    for n in sorted(os.listdir(base)):
        d = os.path.join(base, n)
        src = os.path.join(d, "test_case", "src")
        tv = os.path.join(d, "test_vectors")
        if (
            glob.glob(os.path.join(src, "*.c"))
            and os.path.isdir(tv)
            and not os.path.exists(os.path.join(d, "runner", "src", "main.rs"))
        ):
            vs = sorted(glob.glob(os.path.join(tv, "*.json")))
            out.append((n, src, vs))
    return out


def _build() -> None:
    global _built
    if _built:
        return
    r = subprocess.run(["lake", "build", "crun"], cwd=_ROOT, capture_output=True)
    if r.returncode != 0:
        _stop(f"lake build crun failed:\n{r.stdout.decode(errors='replace')}")
    _built = True


def _rel(s: str, src: str) -> str:
    return s.replace(src + os.sep, "")


def _run(src: str, v: dict, fuel: int, name: str) -> dict:
    """One crun run of a vector: its outcome file with the program's stdout
    and stderr, or {"rejected": reason, "at": prefix}, the location the
    message opens with, empty when it has none."""
    _build()
    with tempfile.NamedTemporaryFile() as f, tempfile.NamedTemporaryFile() as o:
        f.write(v["stdin"].encode())
        f.flush()
        cmd = [_CRUN, src, "main", "--stdin", f.name, "--fuel", str(fuel)]
        cmd += ["--outcome", o.name, "-I", src] + ["--detect"] * v["ub"]
        r = subprocess.run(cmd + ["--"] + v["argv"], cwd=_ROOT, capture_output=True)
        try:
            rep = json.loads(o.read())
        except ValueError:
            _stop(f"{name}: crun exit {r.returncode}, no outcome: {r.stderr!r}")
    if rep["outcome"] == "rejected":
        err = rep["message"].strip().splitlines()
        msg = _rel(err[-1] if err else "", src)
        why = _LOC.sub("", msg)
        # a crash or crun's own error is no rejection
        if not re.match(r"(Reject|TypeError|ValidationError)", why):
            _stop(f"{name}: not a rejection: {why}")
        return {"rejected": why, "at": msg.removesuffix(why)}
    if rep["outcome"] == "stuck":
        _stop(f"{name}: stuck")
    rep["stdout"], rep["stderr"] = r.stdout, r.stderr
    if rep.get("loc"):
        rep["loc"] = _rel(rep["loc"], src)
    return rep


def _matches(pat: tuple[bool, str] | None, got: bytes) -> bool:
    if pat is None:
        return True
    if pat[0]:
        return re.search(pat[1], got.decode("utf-8", "replace")) is not None
    return got == pat[1].encode()


def _row(case: str, vec: str, v: dict | None) -> dict:
    return {
        "case": case,
        "vec": vec,
        "ub": bool(v and v["ub"]),
        # not marked, trapped in detection mode
        "unmarked": False,
        "why": v["why"] if v else "",
        "note": v["note"] if v else "",
        "outcome": "no vectors",
        "detail": "",
        "steps": "",
        "ubres": "",
        "j2": "",
        "loc": "",
        # a rejection's location, not printed
        "at": "",
        "expl": "",
        # the semantics' exit: rc, stdout, stderr
        "got": None,
    }


def _trap(rep: dict) -> tuple[str, str, str]:
    return rep["trap"], ", ".join(str(j) for j in rep["j2"]), rep["loc"] or ""


def run_vector(
    row: dict,
    src: str,
    v: dict,
    fuel: int,
    rej: dict | None,
    diffs: Callable[[dict], list[str]],
) -> dict | None:
    """Fills a vector's row from its run, diffs giving what keeps an exit
    from passing; rej is the test case's rejection, if known, and is
    returned."""
    name = f"{row['case']}/{row['vec']}"
    rep = rej or _run(src, v, fuel, name)
    if "rejected" in rep:
        row["outcome"] = "rejected"
        row["detail"] = rep["rejected"]
        row["ubres"] = f"rejected: {rep['rejected']}"
        row["at"] = rep["at"]
        return rep
    row["steps"] = str(rep["steps"])
    kind = rep["outcome"]
    if kind == "undefined":
        trap, j2, loc = _trap(rep)
        row["detail"] = f"{trap}, J.2 {j2}, at {loc}"
        row["ubres"], row["j2"], row["loc"] = trap, j2, loc
        row["outcome"] = "trapped"
    elif kind == "resource":
        lim = "out of fuel" if rep["limit"] == "fuel" else "resource (memory)"
        row["outcome"] = row["ubres"] = lim
        row["detail"] = f"at {rep['loc']}" if rep["loc"] else ""
    elif kind in ("exit", "abort"):
        row["ubres"] = "no trap"
        if kind == "abort":
            # defined (7.22.4.1), and no state to match
            row["outcome"], row["detail"] = "fail", f"abort at {rep['loc']}"
        else:
            row["got"] = (rep["rc"], rep["stdout"], rep["stderr"])
            diff = diffs(rep)
            row["outcome"] = "fail" if diff else "pass"
            row["detail"] = ", ".join(diff)
        if not v["ub"]:
            # detection mode too, for the UB report
            d = _run(src, {**v, "ub": True}, fuel, name)
            if d.get("outcome") == "undefined":
                row["ubres"], row["j2"], row["loc"] = _trap(d)
                row["unmarked"] = True
    else:
        _stop(f"{name}: outcome {kind}")
    if v["ub"]:
        row["outcome"], row["detail"] = "has_ub", row["ubres"]
    elif row["outcome"] in _EXPLAIN:
        row["expl"] = "unexplained"
    return None


def run_battery(root: str, fuel: int, expect: tuple[int, int]) -> list[dict]:
    """Every vector's row; stops unless the test case and has_ub vector
    counts are expect."""
    root = os.path.abspath(root)
    cases = [
        (
            n,
            src,
            [
                (os.path.basename(p), load_vector(p, f"{n}/{os.path.basename(p)}"))
                for p in vs
            ],
        )
        for n, src, vs in find_cases(root)
    ]
    got = (len(cases), sum(v["ub"] for _, _, vs in cases for _, v in vs))
    if got != expect:
        _stop(
            f"{got[0]} test cases and {got[1]} has_ub vectors, not {expect[0]} and {expect[1]}"
        )
    rows = []
    for n, src, vs in cases:
        if not vs:
            rows.append(_row(n, "", None))
        rej = None
        for vec, v in vs:
            row = _row(n, vec, v)
            rows.append(row)
            if v["env"]:
                row["outcome"] = "unsupported (env)"
                row["ubres"] = "unsupported (env)"
                continue

            def diffs(rep: dict, v: dict = v) -> list[str]:
                out = []
                # status & 255 against rc, rc unmasked
                rc = rep["status"] & 255
                if rc != v["rc"]:
                    out.append(f"rc {rc} not {v['rc']}")
                if not _matches(v["stdout"], rep["stdout"]):
                    out.append("stdout")
                if not _matches(v["stderr"], rep["stderr"]):
                    out.append("stderr")
                return out

            rej = run_vector(row, src, v, fuel, rej, diffs)
    return rows


def _subsection(docs: str, head: str = _HEAD) -> str:
    """docs/semantics.md's subsection head, the battery's by default, up to
    the next heading or rule; empty when absent."""
    i = docs.find(head + "\n")
    if i < 0:
        return ""
    rest = docs[i + len(head) :]
    m = re.search(r"^(?:#{1,3} |---$)", rest, re.M)
    return rest[: m.start()] if m else rest


def _native(src: str, td: str) -> tuple[dict[str, str] | None, str]:
    """src's units in name order built with gcc and clang, each as driver
    in its own directory; None and the reason when a build fails."""
    srcs = sorted(glob.glob(os.path.join(src, "*.c")))
    # no -Werror: the repo's own rule, and a warning changes no code
    flags = [f for f in _BASE_FLAGS if f != "-Werror"] + ["-I", src]
    exes = {}
    for cc in ("gcc", "clang"):
        os.makedirs(os.path.join(td, cc))
        exes[cc] = os.path.join(td, cc, "driver")
        try:
            _compile_one(cc, flags, srcs, exes[cc])
        except RuntimeError:
            return None, f"{cc} build fails"
    return exes, ""


def _kind(
    got: tuple[int, bytes, bytes] | None, exes: dict[str, str], v: dict
) -> tuple[str | None, str]:
    """compilers when the semantics exited and both builds give its rc,
    stdout and stderr, else divergence; None and the reason when a run
    times out."""
    same = got is not None
    for cc, exe in exes.items():
        rc, out, err, to = _run_program(exe, v["argv"], v["stdin"])
        if to:
            return None, f"{cc} run times out"
        same = same and (rc, out, err) == got
    return ("compilers" if same else "divergence"), ""


def _entry(k: str, e: object, path: str) -> dict:
    """A causes.json entry, {kind, cause} and a divergence's id; stops on
    any other shape."""
    keys = {"kind", "cause"}
    if isinstance(e, dict) and e.get("kind") == "divergence":
        keys |= {"id"}
    if (
        not isinstance(e, dict)
        or set(e) != keys
        or e["kind"] not in ("compilers", "divergence")
        or not isinstance(e["cause"], str)
        or not e["cause"]
        or "id" in e
        and not (isinstance(e["id"], str) and re.fullmatch(r"D[1-9][0-9]*", e["id"]))
    ):
        _stop(f"{path}: {k}: entry {e!r} is not {{kind, cause}} or a divergence's id")
    return e


def unneeded(rows: list[dict], keys: set[str]) -> list[list[str]]:
    """The entries keys, of vectors that need none, as explain's
    unexplained, their rows marked so."""
    by = {f"{r['case']}/{r['vec']}": r for r in rows if r["vec"]}
    unx = []
    for k in keys:
        r = by.get(k)
        case, _, vec = k.partition("/")
        if r:
            r["expl"] = "unexplained"
        out = r["outcome"] if r else "no such vector"
        unx.append([case, vec, out, f"entry, outcome {out}" if r else "entry"])
    return unx


def explain(rows: list[dict], root: str, causes: str, docs: str) -> list[list[str]]:
    """Each failing, trapping or out-of-fuel vector's explanation column
    from the causes file, its kind computed from the gcc and clang builds,
    a divergence's id leading a paragraph, **Dn.**, in the docs text's
    battery subsection; the unexplained as [test case, vector, outcome,
    reason], an entry for a vector that needs none among them."""
    with open(causes, encoding="utf-8") as f:
        cs = {k: _entry(k, e, causes) for k, e in json.load(f).items()}
    sub = _subsection(docs)
    cases = {n: (src, vs) for n, src, vs in find_cases(os.path.abspath(root))}
    unx = []
    done = set()
    with tempfile.TemporaryDirectory() as td:
        exes: dict[str, tuple[dict[str, str] | None, str]] = {}
        for r in rows:
            if r["outcome"] not in _EXPLAIN:
                continue
            k = f"{r['case']}/{r['vec']}"
            done.add(k)
            src, vs = cases[r["case"]]
            if r["case"] not in exes:
                exes[r["case"]] = _native(src, os.path.join(td, r["case"]))
            built, why = exes[r["case"]]
            kind = None
            if built:
                path = os.path.join(os.path.dirname(vs[0]), r["vec"])
                kind, why = _kind(r["got"], built, load_vector(path, k))
            e = cs.get(k)
            if e is None:
                why = "no entry"
            elif kind and e["kind"] != kind:
                why = f"entry {e['kind']}, computed {kind}"
            elif kind == "divergence" and not re.search(
                rf"^\*\*{e['id']}\.\*\*", sub, re.M
            ):
                why = f"no {e['id']} paragraph in docs/semantics.md"
            elif kind:
                r["expl"] = (
                    f"compilers: {e['cause']}"
                    if kind == "compilers"
                    else f"divergence {e['id']}: {e['cause']}"
                )
                continue
            r["expl"] = "unexplained"
            unx.append([r["case"], r["vec"], r["outcome"], why])
    return sorted(unx + unneeded(rows, set(cs) - done))


def _cell(s: str) -> str:
    return s.replace("\\", "\\\\").replace("|", "\\|").replace("\n", " ")


def _frac(p: int, n: int) -> str:
    return f"{p}/{n} ({100 * p / n:.1f}%)" if n else f"{p}/{n} (n/a)"


def _table(head: list[str], rows: list[list[str]]) -> list[str]:
    out = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    return out + ["| " + " | ".join(_cell(c) for c in r) + " |" for r in rows]


def sections(rows: list[dict], unx: list[list[str]], outcomes: list[str]) -> list[str]:
    """The results' lines from the count of each of outcomes on."""
    vecs = [r for r in rows if r["vec"]]
    defd = [r for r in vecs if not r["ub"]]
    out_cases = {
        r["case"] for r in vecs if r["outcome"] in ("rejected", "unsupported (env)")
    }
    acc = [r for r in defd if r["case"] not in out_cases]
    npass = sum(r["outcome"] == "pass" for r in defd)
    nacc = sum(r["outcome"] == "pass" for r in acc)
    # accepted test cases with a non-UB vector, and those all passing
    tcs = {r["case"] for r in acc}
    tpass = tcs - {r["case"] for r in acc if r["outcome"] != "pass"}
    lines = [f"- {o}: {sum(r['outcome'] == o for r in rows)}" for o in outcomes]
    out = "neither rejected nor unsupported"
    if "unsupported (env)" not in outcomes:
        out = "not rejected"
    lines += [
        "",
        f"pass fraction, non-UB vectors: {_frac(npass, len(defd))}",
        "",
        f"pass fraction, non-UB vectors of test cases {out}: {_frac(nacc, len(acc))}",
        "",
        f"test cases passing every non-UB vector: {_frac(len(tpass), len(tcs))}",
        "",
        "## Rejections",
        "",
    ]
    rej: dict[str, tuple[set[str], int]] = {}
    for r in rows:
        if r["outcome"] == "rejected":
            cs, k = rej.get(r["detail"], (set(), 0))
            rej[r["detail"]] = (cs | {r["case"]}, k + 1)
    lines += _table(
        ["reason", "test cases", "vectors"],
        [[k, str(len(cs)), str(n)] for k, (cs, n) in sorted(rej.items())],
    )
    key = sorted(rows, key=lambda r: (r["case"], r["vec"]))
    lines += ["", "## Vectors", ""]
    lines += _table(
        ["test case", "vector", "outcome", "detail", "steps", "explanation"],
        [
            [r["case"], r["vec"], r["outcome"], r["detail"], r["steps"], r["expl"]]
            for r in key
        ],
    )
    lines += ["", "## UB report", ""]
    lines += _table(
        ["test case", "vector", "has_ub", "note", "trap", "J.2", "location"],
        [
            [
                r["case"],
                r["vec"],
                "(not marked)" if r["unmarked"] else r["why"],
                r["note"],
                r["ubres"],
                r["j2"],
                r["loc"],
            ]
            for r in key
            if r["ub"] or r["unmarked"]
        ],
    )
    if unx:
        lines += ["", "## Unexplained", ""]
        lines += _table(["test case", "vector", "outcome", "reason"], unx)
    lines += ["", f"unexplained: {len(unx)}", ""]
    return lines


def render(
    rows: list[dict], commit: str, fuel: int, unx: list[list[str]] | None = None
) -> str:
    """The results as Markdown; unx as explain gives it, or each row marked
    unexplained with no entry."""
    if unx is None:
        unx = [
            [r["case"], r["vec"], r["outcome"], "no entry"]
            for r in rows
            if r["expl"] == "unexplained"
        ]
    vecs = [r for r in rows if r["vec"]]
    lines = [
        "# Battery 01 of the public test corpus: executable vectors",
        "",
        f"commit: {commit}",
        "",
        f"fuel: {fuel}",
        "",
        "## Summary",
        "",
        f"- test cases: {len({r['case'] for r in rows})}",
        f"- vectors: {len(vecs)}",
        f"- UB vectors: {sum(r['ub'] for r in vecs)}",
        f"- unmarked UB: {sum(r['unmarked'] for r in vecs)}",
    ]
    return "\n".join(lines + sections(rows, unx, _OUTCOMES))


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's executable vectors")
    ap.add_argument("--root")
    ap.add_argument("--fuel", type=int, default=_FUEL)
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    if a.root:
        root, commit = os.path.abspath(a.root), "none (--root)"
    else:
        r = subprocess.run(
            ["bash", "scripts/fetch_battery.sh"],
            cwd=_ROOT,
            stdout=subprocess.PIPE,
            text=True,
        )
        if r.returncode != 0:
            sys.exit(1)
        root = r.stdout.strip()
        commit = subprocess.run(
            ["git", "-C", root, "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
    rows = run_battery(root, a.fuel, _EXPECT)
    with open(_DOCS, encoding="utf-8") as f:
        docs = f.read()
    unx = explain(rows, root, _CAUSES, docs)
    text = render(rows, commit, a.fuel, unx)
    bad = False
    if a.check:
        old = ""
        if os.path.exists(_OUT):
            with open(_OUT, encoding="utf-8") as f:
                old = f.read()
        if old != text:
            rel = os.path.relpath(_OUT, _ROOT)
            d = difflib.unified_diff(
                old.splitlines(True), text.splitlines(True), rel, rel + " (regenerated)"
            )
            sys.stdout.writelines(d)
            bad = True
    else:
        os.makedirs(os.path.dirname(_OUT), exist_ok=True)
        with open(_OUT, "w", encoding="utf-8") as f:
            f.write(text)
    if unx and not bad:
        print(f"battery: {len(unx)} unexplained", file=sys.stderr)
        bad = True
    if not a.root:
        # it imports this module
        import battery_lib

        fuel = battery_lib._FUEL
        bad = not battery_lib.run_libs(root, commit, [], a.check, fuel) or bad
    if bad:
        sys.exit(1)


if __name__ == "__main__":
    main()

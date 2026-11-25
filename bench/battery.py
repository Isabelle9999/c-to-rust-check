"""Battery 01 of the public test corpus: each executable vector run under
the semantics, its outcome written to bench/battery01/results.md.

    python3 bench/battery.py [--root DIR] [--fuel N]

Without --root the corpus is fetched by scripts/fetch_battery.sh at its
pinned commit. A vector runs as crun's main with argv[0] ./driver, then its
argv and stdin; a vector not marked has_ub in defined mode, one marked
has_ub in detection mode, for the UB report. Exits 1 when a vector is
unexplained.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import string
import subprocess
import sys
import tempfile
from typing import NoReturn

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_CRUN = os.path.join(_ROOT, ".lake", "build", "bin", "crun")
_OUT = os.path.join(_ROOT, "bench", "battery01", "results.md")
_FUEL = 10_000_000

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
    """The regex p as the Rust regex crate reads it, for re.search; stops on
    any construct outside the few the corpus uses."""

    def bad(why: str) -> NoReturn:
        _stop(f"{name}: pattern {p!r}: {why}")

    # an escape: control, perl class, or ascii punctuation; the crate's
    # \< and \> are word boundaries
    def esc(i: int) -> str:
        e = p[i + 1 : i + 2]
        if e and (e in "ntrdDsSwW" or e in string.punctuation and e not in "<>"):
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
            # the crate's $ is the end of the text only, python's is also
            # before a final newline
            out.append(r"\Z")
            i += 1
        elif c in "^.*":
            out.append(c)
            i += 1
        elif c == "[":
            # the crate's classes nest and have set operations, python's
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
    translated; None when absent."""
    if v is None:
        return None
    if not isinstance(v, dict) or set(v) != {"pattern", "is_regex"}:
        _stop(f"{name}: pattern {v!r} is not {{pattern, is_regex}}")
    if v["is_regex"]:
        return True, pattern_re(v["pattern"], name)
    return False, v["pattern"]


def load_vector(path: str, name: str) -> dict:
    """A vector file's fields, defaults filled in; stops on a key outside
    the eight."""
    with open(path, encoding="utf-8") as f:
        v = json.load(f)
    for k in sorted(v):
        if k not in _KEYS:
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
        "note": v.get("note") or "",
    }


def find_cases(root: str) -> list[tuple[str, str, list[str]]]:
    """The executable test cases as (name, src dir, vector files), in name
    order; a library one, with its rust runner, is not one."""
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
    """One crun run of a vector: its report, or {"rejected": reason}."""
    _build()
    with tempfile.NamedTemporaryFile() as f:
        f.write(v["stdin"].encode())
        f.flush()
        cmd = [_CRUN, src, "main", "--stdin", f.name, "--fuel", str(fuel), "--report"]
        if not v["ub"]:
            cmd.append("--defined")
        r = subprocess.run(cmd + ["--"] + v["argv"], cwd=_ROOT, capture_output=True)
    if not r.stdout and 1 <= r.returncode <= 4:
        err = r.stderr.decode(errors="replace").strip().splitlines()
        return {"rejected": _LOC.sub("", _rel(err[-1] if err else "", src))}
    try:
        rep = json.loads(r.stdout)
    except ValueError:
        _stop(f"{name}: crun exit {r.returncode}, no report: {r.stderr!r}")
    if rep["outcome"] == "stuck":
        _stop(f"{name}: stuck")
    if rep.get("loc"):
        rep["loc"] = _rel(rep["loc"], src)
    return rep


def _bytes(s: str) -> bytes:
    # a byte a code point
    return bytes(ord(c) for c in s)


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
        "note": v["note"] if v else "",
        "outcome": "no vectors",
        "detail": "",
        "steps": "",
        "ubres": "",
        "j2": "",
        "loc": "",
        "expl": "",
    }


def _trap(rep: dict) -> tuple[str, str, str]:
    return rep["trap"], ", ".join(str(j) for j in rep["j2"]), rep["loc"] or ""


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
            rep = {"rejected": rej} if rej else _run(src, v, fuel, f"{n}/{vec}")
            if "rejected" in rep:
                rej = rep["rejected"]
                row["outcome"] = "rejected"
                row["detail"] = rej
                row["ubres"] = f"rejected: {rej}"
                continue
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
            elif kind == "exit":
                row["ubres"] = "no trap"
                diff = []
                if rep["rc"] != v["rc"] & 255:
                    diff.append(f"rc {rep['rc']} not {v['rc'] & 255}")
                if not _matches(v["stdout"], _bytes(rep["stdout"])):
                    diff.append("stdout")
                if not _matches(v["stderr"], _bytes(rep["stderr"])):
                    diff.append("stderr")
                row["outcome"] = "fail" if diff else "pass"
                row["detail"] = ", ".join(diff)
            else:
                _stop(f"{n}/{vec}: outcome {kind}")
            if v["ub"]:
                row["outcome"], row["detail"] = "has_ub", row["ubres"]
            elif row["outcome"] in _EXPLAIN:
                row["expl"] = "unexplained"
    return rows


def _cell(s: str) -> str:
    return s.replace("\\", "\\\\").replace("|", "\\|").replace("\n", " ")


def _frac(p: int, n: int) -> str:
    return f"{p}/{n} ({100 * p / n:.1f}%)" if n else f"{p}/{n} (n/a)"


def _table(head: list[str], rows: list[list[str]]) -> list[str]:
    out = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    return out + ["| " + " | ".join(_cell(c) for c in r) + " |" for r in rows]


def render(rows: list[dict], commit: str, fuel: int) -> str:
    """The results as Markdown."""
    vecs = [r for r in rows if r["vec"]]
    defd = [r for r in vecs if not r["ub"]]
    out_cases = {
        r["case"] for r in vecs if r["outcome"] in ("rejected", "unsupported (env)")
    }
    acc = [r for r in defd if r["case"] not in out_cases]
    npass = sum(r["outcome"] == "pass" for r in defd)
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
    ]
    lines += [f"- {o}: {sum(r['outcome'] == o for r in rows)}" for o in _OUTCOMES]
    lines += [
        "",
        f"pass fraction, non-UB vectors: {_frac(npass, len(defd))}",
        "",
        f"pass fraction, non-UB vectors of test cases neither rejected nor unsupported: {_frac(npass, len(acc))}",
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
        ["test case", "vector", "note", "trap", "J.2", "location"],
        [
            [r["case"], r["vec"], r["note"], r["ubres"], r["j2"], r["loc"]]
            for r in key
            if r["ub"]
        ],
    )
    lines += ["", f"unexplained: {sum(r['expl'] == 'unexplained' for r in rows)}", ""]
    return "\n".join(lines)


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's executable vectors")
    ap.add_argument("--root")
    ap.add_argument("--fuel", type=int, default=_FUEL)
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
    # 43 test cases and 13 has_ub vectors: the decision record's counts at
    # the pinned commit
    rows = run_battery(root, a.fuel, (43, 13))
    os.makedirs(os.path.dirname(_OUT), exist_ok=True)
    with open(_OUT, "w", encoding="utf-8") as f:
        f.write(render(rows, commit, a.fuel))
    if any(r["expl"] == "unexplained" for r in rows):
        sys.exit(1)


if __name__ == "__main__":
    main()

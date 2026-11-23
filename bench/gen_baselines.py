#!/usr/bin/env python3
"""Generate committed native baseline transcripts for all corpus programs.

Run from the repository root:
    python3 bench/gen_baselines.py

Each program is compiled with five builds:
  gcc         plain gcc
  clang       plain clang
  gcc_san     gcc -fsanitize=undefined,address,pointer-compare,pointer-subtract
              -fno-sanitize-recover=all -g
  clang_san   clang, the same flags
  clang_msan  clang -fsanitize=memory -fno-sanitize-recover=all -g

Each input is classified as:
  DEFINED      both plain builds exit 0 with identical stdout; all three
               sanitizer builds exit 0 with that same stdout; and a second
               run of the plain-gcc binary produces the same output (non-
               determinism check).
  UB           any sanitizer build exits nonzero with a SUMMARY line; the
               check name is extracted from that line.
  RESOURCE     any build is killed by a signal without a SUMMARY line, or
               exceeds the per-input timeout (10 s).
  DISAGREE     plain gcc and plain clang produce different stdout while every
               sanitizer build is clean; generation fails immediately.
  NONDETERMINISTIC  the input would otherwise be DEFINED but a second run
               of the plain-gcc binary produces different output; generation
               fails immediately.
  LEAK         a sanitizer build's leak checker reports a block still
               allocated at exit; a leak is not UB, and a corpus program
               frees what it allocates, so generation fails immediately.

bench/baseline/<name>.txt holds only DEFINED cases (same format as before).
bench/baseline/<name>.ub.txt holds UB cases (input TAB check-name).
bench/baseline/<name>.resource.txt holds RESOURCE cases (input TAB reason).
bench/baseline/oracle-env.json records compiler versions and exact flags.

Methodology: a committed differential-test corpus, plus seeded randomized
differential testing of program inputs.
"""

from __future__ import annotations

import hashlib
import itertools
import json
import os
import random
import re
import subprocess
import sys
import tempfile

_HERE = os.path.dirname(os.path.abspath(__file__))
_ROOT = os.path.dirname(_HERE)
sys.path.insert(0, _HERE)

from spec import N_RANDOM, PROGRAMS, SEED  # noqa: E402

_BASE_FLAGS = ["-std=c11", "-Wall", "-Wextra", "-Werror", "-O0"]

# address sanitizer checks pointer pairs: <, <=, >, >= and - across objects
_SAN = "-fsanitize=undefined,address,pointer-compare,pointer-subtract"

# (build-name, compiler, extra-flags)
_BUILDS: list[tuple[str, list[str], list[str]]] = [
    ("gcc", ["gcc"], []),
    ("clang", ["clang"], []),
    (
        "gcc_san",
        ["gcc"],
        [_SAN, "-fno-sanitize-recover=all", "-g"],
    ),
    (
        "clang_san",
        ["clang"],
        [_SAN, "-fno-sanitize-recover=all", "-g"],
    ),
    ("clang_msan", ["clang"], ["-fsanitize=memory", "-fno-sanitize-recover=all", "-g"]),
]

# detect_invalid_pointer_pairs=2: pointer pairs checked, null ones included
_SAN_ENV = {
    "UBSAN_OPTIONS": "report_error_type=1:print_summary=1",
    "ASAN_OPTIONS": "detect_invalid_pointer_pairs=2",
}

_SUMMARY_RE = re.compile(r"SUMMARY:\s+\S+:\s+(\S+)")

# the leak checker's summary, whose first word is a byte count
_LEAK_RE = re.compile(r"SUMMARY:\s+\S+:\s+\d+ byte\(s\) leaked")

_TIMEOUT = 10  # seconds per input


def _interesting(lo: int, hi: int) -> list[int]:
    s = {lo, hi}
    for v in (-1, 0, 1):
        if lo <= v <= hi:
            s.add(v)
    return sorted(s)


def _bp(p: dict) -> list:
    if p["kind"] == "scalar":
        return _interesting(p["lo"], p["hi"])
    e0 = 0 if p["lo_elem"] <= 0 <= p["hi_elem"] else p["lo_elem"]
    return [(0, []), (1, [e0])]


def _boundary(params: list) -> list[list]:
    return [list(t) for t in itertools.product(*[_bp(p) for p in params])]


def _encode(params: list, row: list) -> str:
    tokens: list[str] = []
    for p, v in zip(params, row):
        if p["kind"] == "scalar":
            tokens.append(str(v))
        else:
            n, elems = v
            tokens.append(str(n))
            tokens.extend(str(e) for e in elems)
    return " ".join(tokens)


def _random_rows(params: list, rng: random.Random) -> list[list]:
    rows: list[list] = []
    for i in range(N_RANDOM):
        row: list = []
        parr: tuple | None = None
        for p in params:
            if p["kind"] == "array":
                n = rng.randint(p["lo_len"], p["hi_len"])
                els = [rng.randint(p["lo_elem"], p["hi_elem"]) for _ in range(n)]
                if p.get("sorted"):
                    els = sorted(els)
                v: object = (n, els)
                parr = (n, els)
            else:
                if p.get("hit_key") and parr is not None and parr[0] > 0 and i % 2 == 0:
                    v = parr[1][rng.randint(0, parr[0] - 1)]
                else:
                    v = rng.randint(p["lo"], p["hi"])
            row.append(v)
        rows.append(row)
    return rows


def _compile_one(
    compiler: str, flags: list[str], src: str | list[str], exe: str
) -> None:
    """Compile src, one source or several, to exe; raises RuntimeError on
    failure."""
    srcs = [src] if isinstance(src, str) else src
    r = subprocess.run(
        [compiler] + flags + ["-o", exe] + srcs,
        capture_output=True,
    )
    if r.returncode != 0:
        raise RuntimeError(
            f"compile failed ({compiler} {' '.join(flags)}):\n"
            f"{r.stderr.decode(errors='replace').strip()}"
        )


def _compile_all(name: str, td: str) -> dict[str, str]:
    """Compile all five builds; return dict of build-name to exe path."""
    prog = os.path.join(_ROOT, "bench", "corpus", name, "prog.c")
    h = os.path.join(td, "harness.c")
    gen = os.path.join(_ROOT, "oracle", "gen_harness.py")
    with open(h, "w") as fh:
        subprocess.run(["python3", gen, prog, td], stdout=fh, check=True)
    # the harness includes prog.c; the other units, in name order
    d = os.path.dirname(prog)
    other = sorted(f for f in os.listdir(d) if f.endswith(".c") and f != "prog.c")
    srcs = [h] + [os.path.join(d, f) for f in other]
    exes: dict[str, str] = {}
    for bname, compiler, extra_flags in _BUILDS:
        exe = os.path.join(td, f"prog_{bname}")
        try:
            _compile_one(compiler[0], _BASE_FLAGS + extra_flags, srcs, exe)
        except RuntimeError as e:
            print(f"  {name}: build {bname}: {e}", file=sys.stderr)
            sys.exit(1)
        exes[bname] = exe
    return exes


def _run_binary(
    exe: str,
    stdin_str: str,
    extra_env: dict[str, str] | None = None,
    timeout: int = _TIMEOUT,
) -> tuple[int, str, str, bool]:
    """Run exe with stdin_str; return (returncode, stdout, stderr, timed_out)."""
    env = os.environ.copy()
    if extra_env:
        env.update(extra_env)
    try:
        r = subprocess.run(
            [exe],
            input=stdin_str + "\n",
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
        return r.returncode, r.stdout.strip(), r.stderr, False
    except subprocess.TimeoutExpired:
        return -1, "", "", True


def _classify_results(
    results: dict[str, tuple[int, str, str, bool]],
    gcc_run2: tuple[int, str, str, bool] | None,
) -> tuple[str, object]:
    """Classify a single input from pre-computed run results.

    results maps build name to (returncode, stdout, stderr, timed_out).
    gcc_run2 is the result of a second plain-gcc run; pass None when the
    caller knows the path cannot reach the DEFINED/NONDETERMINISTIC branch.
    Returns (kind, data) where kind is 'DEFINED', 'UB', 'RESOURCE',
    'DISAGREE', or 'NONDETERMINISTIC'.
    For DEFINED: data is the output string.
    For UB: data is the check-name string.
    For RESOURCE: data is a reason string.
    For DISAGREE: data is (gcc_out, clang_out).
    For NONDETERMINISTIC: data is None.
    For LEAK: data is the sanitizer build that reported the leak.
    """
    # UB: sanitizer build exits nonzero with SUMMARY line.
    # stack-overflow is resource exhaustion, not a language-level UB: classify RESOURCE.
    # a leak is not UB either: LEAK, which stops generation, once every
    # build's report is read, so a leak never hides another build's UB
    leak = None
    for san in ("gcc_san", "clang_san", "clang_msan"):
        san_rc, _, san_err, san_to = results[san]
        if san_rc != 0 and not san_to:
            if _LEAK_RE.search(san_err):
                leak = leak or san
                continue
            m = _SUMMARY_RE.search(san_err)
            if m:
                check = m.group(1)
                if check == "stack-overflow":
                    return ("RESOURCE", f"stack-overflow in {san}")
                return ("UB", check)
    if leak:
        return ("LEAK", leak)

    # RESOURCE: any build timed out or killed by signal (no SUMMARY)
    for bname, (rc, _, _, timed_out) in results.items():
        if timed_out:
            return ("RESOURCE", f"timeout in {bname}")
        if rc < 0:
            return ("RESOURCE", f"signal {-rc} in {bname}")

    gcc_rc, gcc_out, _, _ = results["gcc"]
    clang_rc, clang_out, _, _ = results["clang"]

    if gcc_rc == 0 and clang_rc == 0 and gcc_out == clang_out:
        san_ok = all(
            results[s][0] == 0 and results[s][1] == gcc_out
            for s in ("gcc_san", "clang_san", "clang_msan")
        )
        if san_ok:
            if gcc_run2 is None:
                return ("NONDETERMINISTIC", None)
            _, out2, _, to2 = gcc_run2
            if to2 or out2 != gcc_out:
                return ("NONDETERMINISTIC", None)
            return ("DEFINED", gcc_out)

    # DISAGREE: plain differ, all sanitizers clean
    all_san_clean = all(
        results[s][0] == 0 for s in ("gcc_san", "clang_san", "clang_msan")
    )
    if all_san_clean and gcc_rc == 0 and clang_rc == 0:
        return ("DISAGREE", (gcc_out, clang_out))

    # sanitizer exited nonzero without SUMMARY (stack overflow via sanitizer, etc.)
    for san in ("gcc_san", "clang_san", "clang_msan"):
        san_rc, _, san_err, _ = results[san]
        if san_rc != 0 and not _SUMMARY_RE.search(san_err):
            return ("RESOURCE", f"sanitizer exit {san_rc} without SUMMARY in {san}")

    return ("RESOURCE", "unclassified nonzero exits")


def _classify_input(exes: dict[str, str], stdin_str: str) -> tuple[str, object]:
    """Classify a single input across all five builds."""
    results: dict[str, tuple[int, str, str, bool]] = {}
    for bname, _, extra_flags in _BUILDS:
        env = _SAN_ENV if extra_flags else None
        results[bname] = _run_binary(exes[bname], stdin_str, env)

    # run gcc a second time only when plain builds agree and sanitizers are clean
    gcc_rc, gcc_out, _, _ = results["gcc"]
    clang_rc, clang_out, _, _ = results["clang"]
    gcc_run2: tuple[int, str, str, bool] | None = None
    if gcc_rc == 0 and clang_rc == 0 and gcc_out == clang_out:
        san_ok = all(
            results[s][0] == 0 and results[s][1] == gcc_out
            for s in ("gcc_san", "clang_san", "clang_msan")
        )
        if san_ok:
            gcc_run2 = _run_binary(exes["gcc"], stdin_str)

    return _classify_results(results, gcc_run2)


def _compiler_version(cmd: str) -> str:
    r = subprocess.run([cmd, "--version"], capture_output=True, text=True)
    return r.stdout.split("\n")[0].strip()


def _write_env_json(outdir: str) -> None:
    data = {
        "gcc_version": _compiler_version("gcc"),
        "clang_version": _compiler_version("clang"),
        "builds": {
            bname: {
                "compiler": cc[0],
                "flags": _BASE_FLAGS + xf,
            }
            for bname, cc, xf in _BUILDS
        },
        "sanitizer_env": _SAN_ENV,
        "timeout_seconds": _TIMEOUT,
    }
    path = os.path.join(outdir, "oracle-env.json")
    with open(path, "w") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")


def generate(name: str, params: list) -> None:
    outdir = os.path.join(_ROOT, "bench", "baseline")
    os.makedirs(outdir, exist_ok=True)

    rng = random.Random(SEED)
    brows = _boundary(params)
    rrows = _random_rows(params, rng)
    all_rows = brows + rrows

    with tempfile.TemporaryDirectory() as td:
        exes = _compile_all(name, td)

        defined_lines: list[str] = []
        ub_lines: list[str] = []
        resource_lines: list[str] = []

        for row in all_rows:
            s = _encode(params, row)
            kind, data = _classify_input(exes, s)

            if kind == "DEFINED":
                defined_lines.append(f"{s}\t{data}")
            elif kind == "UB":
                ub_lines.append(f"{s}\t{data}")
            elif kind == "RESOURCE":
                resource_lines.append(f"{s}\t{data}")
            elif kind == "DISAGREE":
                gcc_out, clang_out = data  # type: ignore[misc]
                print(
                    f"DISAGREE: {name}  input={s!r}\n"
                    f"  gcc:   {gcc_out!r}\n"
                    f"  clang: {clang_out!r}",
                    file=sys.stderr,
                )
                sys.exit(1)
            elif kind == "NONDETERMINISTIC":
                print(
                    f"NONDETERMINISTIC: {name}  input={s!r}\n"
                    f"  two gcc plain runs produced different output",
                    file=sys.stderr,
                )
                sys.exit(1)
            elif kind == "LEAK":
                print(
                    f"LEAK: {name}  input={s!r}\n"
                    f"  {data} reports a leak; a corpus program frees what it allocates",
                    file=sys.stderr,
                )
                sys.exit(1)
            else:
                print(
                    f"ERROR: {name} input={s!r}: unexpected kind {kind!r}",
                    file=sys.stderr,
                )
                sys.exit(1)

    # write DEFINED transcript (same format as before)
    txt = os.path.join(outdir, f"{name}.txt")
    sha = os.path.join(outdir, f"{name}.sha256")
    content = (
        "\n".join([f"# seed={SEED} count={len(defined_lines)}"] + defined_lines) + "\n"
    )
    with open(txt, "w") as fh:
        fh.write(content)
    digest = hashlib.sha256(content.encode()).hexdigest()
    with open(sha, "w") as fh:
        fh.write(f"{digest}  {name}.txt\n")

    # write UB transcript if non-empty; remove stale file otherwise
    ub_path = os.path.join(outdir, f"{name}.ub.txt")
    if ub_lines:
        with open(ub_path, "w") as fh:
            fh.write("\n".join(ub_lines) + "\n")
    elif os.path.exists(ub_path):
        os.remove(ub_path)

    # write RESOURCE transcript if non-empty; remove stale file otherwise
    resource_path = os.path.join(outdir, f"{name}.resource.txt")
    if resource_lines:
        with open(resource_path, "w") as fh:
            fh.write("\n".join(resource_lines) + "\n")
    elif os.path.exists(resource_path):
        os.remove(resource_path)

    print(
        f"{name}: {len(defined_lines)} defined, {len(ub_lines)} ub, "
        f"{len(resource_lines)} resource"
        f"  (boundary={len(brows)}, random={len(rrows)})"
    )


def main() -> None:
    for name, params in PROGRAMS:
        generate(name, params)
    outdir = os.path.join(_ROOT, "bench", "baseline")
    _write_env_json(outdir)
    print("oracle-env.json written")


if __name__ == "__main__":
    main()

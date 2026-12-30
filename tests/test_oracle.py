"""pytest tests for the five-build oracle classification.

Programs live in tests/oracle/ and are compiled with the same five builds
used by bench/gen_baselines.py.  Each test verifies one classification
outcome.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

import pytest

_HERE = os.path.dirname(os.path.abspath(__file__))
_ROOT = os.path.dirname(_HERE)
sys.path.insert(0, os.path.join(_ROOT, "bench"))

from gen_baselines import (  # noqa: E402
    _BASE_FLAGS,
    _BUILDS,
    _SAN_ENV,
    _check_glibc,
    _classify_input,
    _classify_program,
    _classify_results,
    _classify_vector,
    _compile_one,
    _compile_program,
    _run_binary,
    _run_program,
    main,
)

_ORACLE = os.path.join(_HERE, "oracle")


def _build_all(src: str, td: str) -> dict[str, str]:
    exes: dict[str, str] = {}
    for bname, compiler, extra_flags in _BUILDS:
        exe = os.path.join(td, f"prog_{bname}")
        _compile_one(compiler[0], _BASE_FLAGS + extra_flags, src, exe)
        exes[bname] = exe
    return exes


# ---------------------------------------------------------------------------
# overflow: signed-integer-overflow is UB for INT_MAX, DEFINED for 0
# ---------------------------------------------------------------------------


def test_overflow_ub() -> None:
    src = os.path.join(_ORACLE, "overflow.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        kind, data = _classify_input(exes, "2147483647")
    assert kind == "UB", f"expected UB, got {kind!r} ({data!r})"
    assert (
        isinstance(data, str) and "overflow" in data.lower()
    ), f"expected overflow check name, got {data!r}"


def test_overflow_defined() -> None:
    src = os.path.join(_ORACLE, "overflow.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        kind, data = _classify_input(exes, "0")
    assert kind == "DEFINED", f"expected DEFINED, got {kind!r} ({data!r})"
    assert data == "1", f"expected output '1', got {data!r}"


# ---------------------------------------------------------------------------
# oob: out-of-bounds read is UB (ASan check name)
# ---------------------------------------------------------------------------


def test_oob_ub() -> None:
    src = os.path.join(_ORACLE, "oob.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        kind, data = _classify_input(exes, "5")
    assert kind == "UB", f"expected UB, got {kind!r} ({data!r})"
    # ASan reports a buffer-overflow variant
    assert isinstance(data, str) and (
        "buffer-overflow" in data.lower() or "out-of-bounds" in data.lower()
    ), f"expected ASan check name, got {data!r}"


# ---------------------------------------------------------------------------
# recurse: unbounded recursion is RESOURCE (stack overflow / signal)
# ---------------------------------------------------------------------------


def test_recurse_resource() -> None:
    src = os.path.join(_ORACLE, "recurse.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        kind, data = _classify_input(exes, "")
    assert kind == "RESOURCE", f"expected RESOURCE, got {kind!r} ({data!r})"


# ---------------------------------------------------------------------------
# uninit: reading uninitialized heap memory is UB under MSan
# ---------------------------------------------------------------------------


def test_uninit_ub() -> None:
    src = os.path.join(_ORACLE, "uninit.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        kind, data = _classify_input(exes, "")
    assert kind == "UB", f"expected UB, got {kind!r} ({data!r})"
    assert (
        isinstance(data, str) and "uninit" in data.lower()
    ), f"expected uninitialized-memory check name, got {data!r}"


# ---------------------------------------------------------------------------
# dangling: dereferencing null, or an object whose block ended or whose
# function returned, is UB (UBSan and ASan check names)
# ---------------------------------------------------------------------------


def test_dangling_ub() -> None:
    src = os.path.join(_ORACLE, "dangling.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)
        got = [_classify_input(exes, k) for k in ("1", "2", "3")]
    for (kind, data), check in zip(
        got, ("null", "use-after-scope", "use-after-return"), strict=True
    ):
        assert kind == "UB", f"expected UB, got {kind!r} ({data!r})"
        assert (
            isinstance(data, str) and check in data.lower()
        ), f"expected a {check} check name, got {data!r}"


# ---------------------------------------------------------------------------
# indet: clang's memory sanitizer reports an indeterminate value where it
# decides a condition, computes an address, divides, or crosses a call
# (cases 1-16), and not where it is only copied or computed with (17-24);
# GoldenTests' fixture j runs the same f through the semantics
# ---------------------------------------------------------------------------


def test_indet_checkpoints() -> None:
    src = os.path.join(_ORACLE, "indet.c")
    _, compiler, flags = next(b for b in _BUILDS if b[0] == "clang_msan")
    with tempfile.TemporaryDirectory() as td:
        exe = os.path.join(td, "prog_msan")
        _compile_one(compiler[0], _BASE_FLAGS + flags, src, exe)
        errs = [_run_binary(exe, str(k))[2] for k in range(1, 25)]
    for k, err in enumerate(errs, start=1):
        reported = "use-of-uninitialized-value" in err
        assert reported == (k <= 16), f"case {k}: reported={reported}"


# ---------------------------------------------------------------------------
# arrays: some sanitizer build reports each undefined case of
# tests/oracle/arrays.c it checks (1-10, 18, 21-23, 25, 40) and none reports
# the others; GoldenTests' fixture k runs the same f through the semantics
# ---------------------------------------------------------------------------


def test_array_traps() -> None:
    src = os.path.join(_ORACLE, "arrays.c")
    marks = ("runtime error", "AddressSanitizer", "use-of-uninitialized-value")
    with tempfile.TemporaryDirectory() as td:
        exes = []
        for bname, compiler, flags in _BUILDS:
            if bname in ("gcc_san", "clang_san", "clang_msan"):
                exe = os.path.join(td, f"prog_{bname}")
                _compile_one(compiler[0], _BASE_FLAGS + flags, src, exe)
                exes.append(exe)
        for k in range(1, 42):
            errs = [_run_binary(exe, str(k), _SAN_ENV)[2] for exe in exes]
            reported = any(m in err for err in errs for m in marks)
            expect = k <= 10 or k in (18, 21, 22, 23, 25, 40)
            assert reported == expect, f"case {k}: reported={reported}"


# ---------------------------------------------------------------------------
# pointer_val: output differs between runs under ASLR -> fails generation
#
# Approach: two separate runs of the gcc-plain binary.  The program is never
# classified DEFINED because either:
#   - gcc and clang receive different stack addresses from ASLR (DISAGREE), or
#   - they happen to agree on one run but a second gcc run differs
#     (NONDETERMINISTIC).
# Both outcomes cause generation to fail; the test verifies DEFINED is not
# returned.  If ASLR is disabled the addresses are stable and both builds
# agree on every run, so the test is skipped.
# ---------------------------------------------------------------------------


def test_pointer_nondeterministic() -> None:
    va_space = "/proc/sys/kernel/randomize_va_space"
    if os.path.exists(va_space):
        with open(va_space) as f:
            level = f.read().strip()
        if level == "0":
            pytest.skip("ASLR disabled (randomize_va_space=0); skip non-det test")

    src = os.path.join(_ORACLE, "pointer_val.c")
    with tempfile.TemporaryDirectory() as td:
        exes = _build_all(src, td)

        # confirm the binary itself is non-deterministic (two runs differ)
        r1 = subprocess.run([exes["gcc"]], input="\n", capture_output=True, text=True)
        r2 = subprocess.run([exes["gcc"]], input="\n", capture_output=True, text=True)
        if r1.stdout == r2.stdout:
            pytest.skip(
                "two gcc runs produced identical output; "
                "ASLR may be suppressed in this environment"
            )

        kind, data = _classify_input(exes, "")

    # generation must fail: the program must not be classified DEFINED.
    # under ASLR, gcc and clang each run as separate processes so they usually
    # get different addresses -> DISAGREE; if by chance they agree on one run,
    # the second-gcc-run non-determinism check fires -> NONDETERMINISTIC.
    assert kind in ("NONDETERMINISTIC", "DISAGREE"), (
        f"expected generation failure (NONDETERMINISTIC or DISAGREE), "
        f"got {kind!r} ({data!r})"
    )


# ---------------------------------------------------------------------------
# unit tests: _classify_results on synthetic run data, no compilation
# ---------------------------------------------------------------------------

# (returncode, stdout, stderr, timed_out)
_OK = (0, "42", "", False)
_OK_EMPTY = (0, "", "", False)


def _mk(
    *,
    gcc: tuple[int, str, str, bool] = _OK,
    clang: tuple[int, str, str, bool] = _OK,
    gcc_san: tuple[int, str, str, bool] = _OK,
    clang_san: tuple[int, str, str, bool] = _OK,
    clang_msan: tuple[int, str, str, bool] = _OK,
) -> dict[str, tuple[int, str, str, bool]]:
    return {
        "gcc": gcc,
        "clang": clang,
        "gcc_san": gcc_san,
        "clang_san": clang_san,
        "clang_msan": clang_msan,
    }


def test_unit_ub_summary() -> None:
    # sanitizer SUMMARY line -> UB with check name
    err = "SUMMARY: UndefinedBehaviorSanitizer: signed-integer-overflow foo.c:1"
    results = _mk(gcc_san=(1, "", err, False))
    kind, data = _classify_results(results, None)
    assert kind == "UB"
    assert data == "signed-integer-overflow"


def test_unit_resource_stack_overflow() -> None:
    # ASan stack-overflow SUMMARY -> RESOURCE (not UB)
    err = "SUMMARY: AddressSanitizer: stack-overflow foo.c:1"
    results = _mk(clang_san=(1, "", err, False))
    kind, data = _classify_results(results, None)
    assert kind == "RESOURCE"
    assert isinstance(data, str) and "stack-overflow" in data


def test_unit_leak_summary() -> None:
    # leak checker SUMMARY -> LEAK (not UB, and its byte count no check name)
    err = (
        "==1==ERROR: LeakSanitizer: detected memory leaks\n"
        "SUMMARY: AddressSanitizer: 4 byte(s) leaked in 1 allocation(s).\n"
    )
    results = _mk(gcc_san=(1, "42", err, False))
    kind, data = _classify_results(results, None)
    assert kind == "LEAK"
    assert data == "gcc_san"


def test_unit_ub_after_leak() -> None:
    # a leak in an earlier build does not hide a later build's UB report:
    # every build's report is read before the leak counts
    leak = (
        "==1==ERROR: LeakSanitizer: detected memory leaks\n"
        "SUMMARY: AddressSanitizer: 4 byte(s) leaked in 1 allocation(s).\n"
    )
    ub = "SUMMARY: MemorySanitizer: use-of-uninitialized-value foo.c:3:7 in f\n"
    results = _mk(gcc_san=(1, "42", leak, False), clang_msan=(1, "", ub, False))
    kind, data = _classify_results(results, None)
    assert kind == "UB"
    assert data == "use-of-uninitialized-value"


def test_unit_resource_signal() -> None:
    # signal without SUMMARY -> RESOURCE
    results = _mk(gcc=(-11, "", "", False))
    kind, data = _classify_results(results, None)
    assert kind == "RESOURCE"
    assert isinstance(data, str) and "signal" in data


def test_unit_resource_timeout() -> None:
    # timeout -> RESOURCE
    results = _mk(clang=(-1, "", "", True))
    kind, data = _classify_results(results, None)
    assert kind == "RESOURCE"
    assert isinstance(data, str) and "timeout" in data


def test_unit_nondeterministic() -> None:
    # gcc run1 matches clang, gcc run2 differs -> NONDETERMINISTIC
    results = _mk()  # all agree on "42"
    gcc_run2 = (0, "99", "", False)
    kind, data = _classify_results(results, gcc_run2)
    assert kind == "NONDETERMINISTIC"
    assert data is None


def test_unit_disagree() -> None:
    # gcc differs from clang, all sanitizers clean -> DISAGREE
    results = _mk(
        gcc=(0, "42", "", False),
        clang=(0, "99", "", False),
        gcc_san=_OK_EMPTY,
        clang_san=_OK_EMPTY,
        clang_msan=_OK_EMPTY,
    )
    kind, data = _classify_results(results, None)
    assert kind == "DISAGREE"
    assert data == ("42", "99")


def test_unit_defined() -> None:
    # everything agrees and clean, second gcc run matches -> DEFINED
    results = _mk()  # all agree on "42"
    gcc_run2 = (0, "42", "", False)
    kind, data = _classify_results(results, gcc_run2)
    assert kind == "DEFINED"
    assert data == "42"


def test_program_classes() -> None:
    # a program's runs, a nonzero exit code a result
    ok = (1, b"", b"usage: driver N\n", False)
    base: dict[str, tuple[int, bytes, bytes, bool]] = {b: ok for b, _, _ in _BUILDS}
    assert _classify_program(base, ok) == (
        "DEFINED",
        "rc=1;out=;err=usage: driver N\\x0a",
    )
    kind, data = _classify_program({**base, "gcc": (1, b"x", ok[2], False)}, None)
    assert kind == "DISAGREE"
    assert data == (
        "rc=1;out=x;err=usage: driver N\\x0a",
        "rc=1;out=;err=usage: driver N\\x0a",
    )
    ub = b"SUMMARY: UndefinedBehaviorSanitizer: signed-integer-overflow a.c:3:5 in main\n"
    assert _classify_program({**base, "clang_san": (1, b"", ub, False)}, None) == (
        "UB",
        "signed-integer-overflow",
    )
    leak = (
        b"==1==ERROR: LeakSanitizer: detected memory leaks\n"
        b"SUMMARY: AddressSanitizer: 4 byte(s) leaked in 1 allocation(s).\n"
    )
    assert _classify_program({**base, "gcc_san": (1, b"", leak, False)}, None) == (
        "LEAK",
        "gcc_san",
    )
    kind, data = _classify_program({**base, "clang": (-1, b"", b"", True)}, None)
    assert kind == "RESOURCE"
    assert isinstance(data, str) and "timeout" in data


# argv_echo as a program, and the vector it is run on
_ECHO_VEC = '{"argv": ["a b", "c"], "stdin": "x;y"}'
_ECHO_LINE = "rc=3;out=./driver\\x0aa b\\x0ac\\x0ax\\x3by;err="


def test_program_run(tmp_path: Path) -> None:
    shutil.copy(os.path.join(_ORACLE, "argv_echo.c"), tmp_path / "main.c")
    exes = _compile_program(str(tmp_path), str(tmp_path / "builds"))
    assert _classify_vector(exes, ["a b", "c"], "x;y") == ("DEFINED", _ECHO_LINE)


def test_run_native_program(tmp_path: Path) -> None:
    shutil.copy(os.path.join(_ORACLE, "argv_echo.c"), tmp_path / "main.c")
    (tmp_path / "v.json").write_text(_ECHO_VEC)
    r = subprocess.run(
        [
            "bash",
            os.path.join(_ROOT, "oracle", "run_native.sh"),
            "gcc",
            "",
            str(tmp_path),
            str(tmp_path / "v.json"),
        ],
        capture_output=True,
        text=True,
    )
    assert r.returncode == 0, r.stderr
    assert r.stdout == _ECHO_LINE + "\n"


_BF_SRC = (
    "/* bf | DEFINED | struct s f(int k) */\n"
    "struct s { unsigned a : 3; int : 5; int c : 4; };\n"
    "struct s f(int k) { struct s r = {k, k}; return r; }\n"
)


def test_struct_view_bitfields() -> None:
    # the printf names the named bit-fields only
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "prog.c")
        with open(src, "w") as fh:
            fh.write(_BF_SRC)
        r = subprocess.run(
            [sys.executable, os.path.join(_ROOT, "oracle", "gen_harness.py"), src, td],
            capture_output=True,
            text=True,
        )
    assert r.returncode == 0, r.stderr
    line = next(ln for ln in r.stdout.splitlines() if "printf" in ln)
    assert line.strip() == (
        'printf("{a = %llu, c = %lld}\\n", '
        "(unsigned long long)_result.a, (long long)_result.c);"
    )


_ENUM_SRC = (
    "/* en | DEFINED | struct s f(int k) */\n"
    "enum col { red, green, blue };\n"
    "struct s { enum col c; enum col d : 2; int x; };\n"
    "struct s f(int k) { struct s r = {green, blue, k}; return r; }\n"
)


def test_struct_view_enum() -> None:
    # an enum member, a plain one and a bit-field, prints as a number
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "prog.c")
        with open(src, "w") as fh:
            fh.write(_ENUM_SRC)
        r = subprocess.run(
            [sys.executable, os.path.join(_ROOT, "oracle", "gen_harness.py"), src, td],
            capture_output=True,
            text=True,
        )
    assert r.returncode == 0, r.stderr
    line = next(ln for ln in r.stdout.splitlines() if "printf" in ln)
    assert line.strip() == (
        'printf("{c = %lld, d = %lld, x = %lld}\\n", '
        "(long long)_result.c, (long long)_result.d, (long long)_result.x);"
    )


_FLEX_SRC = (
    "/* fl | DEFINED | struct s f(int k) */\n"
    "struct s { unsigned n; int c; int a[]; };\n"
    "struct s f(int k) { struct s r = {k, k}; return r; }\n"
)


def test_struct_view_flex() -> None:
    # the printf leaves the flexible array member out
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "prog.c")
        with open(src, "w") as fh:
            fh.write(_FLEX_SRC)
        r = subprocess.run(
            [sys.executable, os.path.join(_ROOT, "oracle", "gen_harness.py"), src, td],
            capture_output=True,
            text=True,
        )
    assert r.returncode == 0, r.stderr
    line = next(ln for ln in r.stdout.splitlines() if "printf" in ln)
    assert line.strip() == (
        'printf("{n = %llu, c = %lld}\\n", '
        "(unsigned long long)_result.n, (long long)_result.c);"
    )


_UNITS_H = "#ifndef H_H\n#define H_H\nint scale(int v);\n#endif\n"

_UNITS_PROG = (
    "/* surface | f | int f(int k) */\n"
    '#include "h.h"\n'
    "static int step(int v) { return v + 1; }\n"
    "int f(int k) { return step(scale(k)); }\n"
)

_UNITS_B = (
    '#include "h.h"\n'
    "static int step(int v) { return v * 10; }\n"
    "int scale(int v) { return step(v); }\n"
)


def test_harness_several_units(tmp_path: Path) -> None:
    # the harness links prog.c with b.c, each calling its own static step
    (tmp_path / "h.h").write_text(_UNITS_H)
    (tmp_path / "prog.c").write_text(_UNITS_PROG)
    (tmp_path / "b.c").write_text(_UNITS_B)
    (tmp_path / "input.txt").write_text("4\n")
    r = subprocess.run(
        [
            "bash",
            os.path.join(_ROOT, "oracle", "run_native.sh"),
            "gcc",
            "",
            str(tmp_path),
            str(tmp_path / "input.txt"),
        ],
        capture_output=True,
        text=True,
    )
    assert r.returncode == 0, r.stderr
    assert r.stdout == "41\n"


_PP_PROG = (
    "/* pp | pp | int pp(int a) */\n"
    "#ifdef EOF\n"
    "int pp(int a) { return a + 1; }\n"
    "#else\n"
    "int pp(int a) { return a; }\n"
    "#endif\n"
)


def test_harness_include_order(tmp_path: Path) -> None:
    # prog.c is preprocessed before stdio.h, as the front end reads it
    (tmp_path / "prog.c").write_text(_PP_PROG)
    (tmp_path / "input.txt").write_text("3\n")
    r = subprocess.run(
        [
            "bash",
            os.path.join(_ROOT, "oracle", "run_native.sh"),
            "gcc",
            "",
            str(tmp_path),
            str(tmp_path / "input.txt"),
        ],
        capture_output=True,
        text=True,
    )
    assert r.returncode == 0, r.stderr
    assert r.stdout == "3\n"


def test_std_headers_agree(tmp_path: Path) -> None:
    # the repo's headers agree with glibc's: gcc and clang built against
    # glibc's, the semantics run against the repo's, one stdout and exit code
    src = os.path.join(_ORACLE, "std_headers.c")
    got: dict[str, tuple[int, bytes]] = {}
    for cc in ("gcc", "clang"):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, src, exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert rc == 0 and not err, f"{cc}: rc={rc} {err!r}"
        got[cc] = (rc, out)
    # main's outcome apart from its own stdout and stderr
    outcome = tmp_path / "outcome.json"
    r = subprocess.run(
        [
            "lake",
            "exe",
            "crun",
            "tests/oracle/std_headers.c",
            "main",
            "--outcome",
            str(outcome),
        ],
        cwd=_ROOT,
        capture_output=True,
    )
    assert '"outcome":"exit"' in outcome.read_text() and not r.stderr, r.stderr
    got["semantics"] = (r.returncode, r.stdout)
    assert got["gcc"][1], "no output"
    for k, v in got.items():
        assert v == got["gcc"], f"{k} differs from gcc: {v!r} vs {got['gcc']!r}"


def test_ctype_agrees(tmp_path: Path) -> None:
    # ctype.h's fourteen functions on EOF and every unsigned char value:
    # gcc and clang built against glibc's, the semantics run on the
    # library's C, one stdout and exit code
    src = os.path.join(_ORACLE, "ctype_all.c")
    got: dict[str, tuple[int, bytes]] = {}
    for cc in ("gcc", "clang"):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, src, exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert rc == 0 and not err, f"{cc}: rc={rc} {err!r}"
        got[cc] = (rc, out)
    outcome = tmp_path / "outcome.json"
    r = subprocess.run(
        [
            "lake",
            "exe",
            "crun",
            "tests/oracle/ctype_all.c",
            "main",
            "--outcome",
            str(outcome),
            "--fuel",
            "10000000",
        ],
        cwd=_ROOT,
        capture_output=True,
    )
    assert '"outcome":"exit"' in outcome.read_text() and not r.stderr, r.stderr
    got["semantics"] = (r.returncode, r.stdout)
    assert got["gcc"][1], "no output"
    for k, v in got.items():
        assert v == got["gcc"], f"{k} differs from gcc: {v!r} vs {got['gcc']!r}"


def _fma_missing(cpuinfo: str) -> str | None:
    # each processor's flags
    flags = [
        ln.split(":", 1)[1].split()
        for ln in cpuinfo.splitlines()
        if ln.startswith("flags")
    ]
    if flags and all("fma" in f for f in flags):
        return None
    return (
        "this test needs a processor with fused multiply-add, the fma flag "
        "in /proc/cpuinfo, which this host lacks: glibc then runs its pow, "
        "expf and fma for a processor without one, other bits and nans "
        "than the ones pinned here (VERSIONS.md)"
    )


def _need_fma() -> None:
    try:
        text = Path("/proc/cpuinfo").read_text()
    except OSError:
        text = ""
    err = _fma_missing(text)
    assert err is None, err


def test_fma_check() -> None:
    # every processor has the flag, else the message
    ok = "processor\t: 0\nflags\t\t: sse2 fma avx2\n"
    assert _fma_missing(ok + ok.replace("0", "1")) is None
    for text in [
        "",
        "processor\t: 0\nvmx flags\t: fma\n",
        "flags\t\t: sse2 fma4 avx2\n",
        ok + "processor\t: 1\nflags\t\t: sse2 avx2\n",
    ]:
        err = _fma_missing(text)
        assert err and "fma flag in /proc/cpuinfo" in err, text


# the inputs on which the semantics' pow is not the native library's, the
# bits of x and y; docs/semantics.md section 5.23 has a paragraph on each
_POW_DIFFS: set[str] = set()


def test_pow_agrees(tmp_path: Path) -> None:
    # math.h's pow on 101024 inputs, 40 shards side by side: gcc and clang
    # built against glibc's, the semantics run on the library's C, the
    # result's bits and errno one, but for the named inputs
    from concurrent.futures import ThreadPoolExecutor

    _need_fma()
    src = os.path.join(_ORACLE, "pow_diff.c")
    exes = {cc: str(tmp_path / f"driver_{cc}") for cc in ("gcc", "clang")}
    for cc, exe in exes.items():
        _compile_one(cc, _BASE_FLAGS, src, exe)

    def shard(i: int) -> dict[str, list[str]]:
        got: dict[str, list[str]] = {}
        for cc, exe in exes.items():
            r = subprocess.run([exe, str(i)], capture_output=True, text=True)
            assert r.returncode == 0 and not r.stderr, f"{cc}: {i}: {r}"
            got[cc] = r.stdout.splitlines()
        out = tmp_path / f"o{i}.json"
        args = ["tests/oracle/pow_diff.c", "main", "--outcome", str(out)]
        r = _crun(args + ["--fuel", "10000000", str(i)])
        assert r.returncode == 0 and not r.stderr, f"{i}: {r.stderr}"
        rep = json.loads(out.read_text())
        assert rep["outcome"] == "exit" and "order" not in rep, f"{i}: {rep}"
        got["semantics"] = r.stdout.splitlines()
        return got

    with ThreadPoolExecutor(os.cpu_count()) as pool:
        shards = list(pool.map(shard, range(40)))
    inputs: set[str] = set()
    diffs: dict[str, str] = {}
    for got in shards:
        assert len({len(ls) for ls in got.values()}) == 1
        for rows in zip(*got.values()):
            keys = {" ".join(ln.split()[:2]) for ln in rows}
            assert len(keys) == 1, f"the inputs differ: {rows}"
            inputs |= keys
            if len(set(rows)) != 1:
                diffs[keys.pop()] = str(dict(zip(got, rows)))
    assert len(inputs) >= 100000, f"{len(inputs)} distinct inputs"
    assert set(diffs) == _POW_DIFFS, "\n".join(
        [f"{len(diffs)} inputs differ, {len(_POW_DIFFS)} listed:"]
        + sorted(diffs.values())
    )


# the inputs on which the semantics' expf is not the native library's, x's
# bits; docs/semantics.md section 5.23 has a paragraph on each
_EXPF_DIFFS: set[str] = set()


def test_expf_agrees(tmp_path: Path) -> None:
    # math.h's expf in 40 shards, as test_pow_agrees: gcc and clang built
    # against glibc's, the semantics run on the library's C, the result's bits
    # and errno one, but for the named inputs
    from concurrent.futures import ThreadPoolExecutor

    _need_fma()
    src = os.path.join(_ORACLE, "expf_diff.c")
    exes = {cc: str(tmp_path / f"driver_{cc}") for cc in ("gcc", "clang")}
    for cc, exe in exes.items():
        _compile_one(cc, _BASE_FLAGS, src, exe)

    def shard(i: int) -> dict[str, list[str]]:
        got: dict[str, list[str]] = {}
        for cc, exe in exes.items():
            r = subprocess.run([exe, str(i)], capture_output=True, text=True)
            assert r.returncode == 0 and not r.stderr, f"{cc}: {i}: {r}"
            got[cc] = r.stdout.splitlines()
        out = tmp_path / f"o{i}.json"
        args = ["tests/oracle/expf_diff.c", "main", "--outcome", str(out)]
        r = _crun(args + ["--fuel", "10000000", str(i)])
        assert r.returncode == 0 and not r.stderr, f"{i}: {r.stderr}"
        rep = json.loads(out.read_text())
        assert rep["outcome"] == "exit" and "order" not in rep, f"{i}: {rep}"
        got["semantics"] = r.stdout.splitlines()
        return got

    with ThreadPoolExecutor(os.cpu_count()) as pool:
        shards = list(pool.map(shard, range(40)))
    inputs: set[str] = set()
    diffs: dict[str, str] = {}
    for got in shards:
        assert len({len(ls) for ls in got.values()}) == 1
        for rows in zip(*got.values()):
            keys = {ln.split()[0] for ln in rows}
            assert len(keys) == 1, f"the inputs differ: {rows}"
            inputs |= keys
            if len(set(rows)) != 1:
                diffs[keys.pop()] = str(dict(zip(got, rows)))
    assert len(inputs) >= 100000, f"{len(inputs)} distinct inputs"
    assert {"4202422f", "c27c65d9"} <= inputs
    assert set(diffs) == _EXPF_DIFFS, "\n".join(
        [f"{len(diffs)} inputs differ, {len(_EXPF_DIFFS)} listed:"]
        + sorted(diffs.values())
    )


def test_expf_every_input(tmp_path: Path) -> None:
    # the unit built natively, its products fused only as written, against
    # glibc's expf on every bit pattern, bits and errno: 64 shards side by side
    from concurrent.futures import ThreadPoolExecutor

    _need_fma()
    exe = str(tmp_path / "driver")
    flags = _BASE_FLAGS[:-1] + ["-O2", "-ffp-contract=off", "-mfma"]
    src = os.path.join(_ORACLE, "expf_all.c")
    _compile_one("gcc", flags + ["-fno-builtin-expf"], src, exe)

    def shard(i: int) -> list[str]:
        r = subprocess.run([exe, str(i)], capture_output=True, text=True)
        assert r.returncode == 0 and not r.stderr, f"{i}: {r}"
        return r.stdout.splitlines()

    with ThreadPoolExecutor(os.cpu_count()) as pool:
        shards = list(pool.map(shard, range(64)))
    n, bad = (sum(int(ls[-1].split()[i]) for ls in shards) for i in (0, 1))
    first = [ln for ls in shards for ln in ls[:-1]][:20]
    assert (n, bad) == (2**32, 0), "\n".join([f"{bad} of {n} inputs differ:"] + first)


# each row's pow twice, written with its constants and through a function's
# parameters: the result's bits and errno
_POW_CONST = (
    "#include <errno.h>\n"
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    "#include <string.h>\n"
    "static double lib(double x, double y) { return pow(x, y); }\n"
    "static void show(double r, int n) {\n"
    "  unsigned long long u;\n"
    "  memcpy(&u, &r, sizeof u);\n"
    '  printf("%016llx %d\\n", u, n);\n'
    "}\n"
    "#define ROW(x, y) \\\n"
    "  errno = 0; r = pow(x, y); show(r, errno); \\\n"
    "  errno = 0; r = lib(x, y); show(r, errno)\n"
    "int main(void) {\n"
    "  double r, zero = 0.0, sub = 0x1p-1074, x = 961.5, snan, nnan = -NAN;\n"
    "  unsigned long long u = 0x7ff0000000000001;\n"
    "  memcpy(&snan, &u, sizeof u);\n"
    "  ROW(19.6, -8.0);\n"
    "  ROW(0.0, -1.0);\n"
    "  ROW(2.0, 2000.0);\n"
    "  ROW(2.0, -2000.0);\n"
    "  ROW(x, -1.0);\n"
    "  ROW(zero, -1.0);\n"
    "  ROW(sub, -1.0);\n"
    "  ROW(snan, 0.0);\n"
    "  ROW(snan, 1.0);\n"
    "  ROW(1.0, snan);\n"
    "  ROW(-NAN, 1.0);\n"
    "  ROW(-NAN, -1.0);\n"
    "  ROW(-NAN, 3.0);\n"
    "  ROW(-NAN, 2.0);\n"
    "  ROW(nnan, 1.0);\n"
    "  ROW(nnan, -1.0);\n"
    "  ROW(0.0, -2.0);\n"
    "  ROW(-8.0, 0.5);\n"
    "  ROW(sub, 2.0);\n"
    "  return 0;\n"
    "}\n"
)

# the library's line of each row, and gcc's for the constants
_POW_CONST_ROWS = [
    ("3dc93dea2e2c5c76 0", "3dc93dea2e2c5c77 0"),
    ("7ff0000000000000 34", "7ff0000000000000 0"),
    ("7ff0000000000000 34", "7ff0000000000000 0"),
    ("0000000000000000 34", "0000000000000000 0"),
    ("3f510a402a99a06a 0", "3f510a402a99a06b 0"),
    ("7ff0000000000000 34", "7ff0000000000000 0"),
    ("7ff0000000000000 34", "7ff0000000000000 0"),
    ("7ff8000000000001 0", "3ff0000000000000 0"),
    ("7ff8000000000001 0", "7ff0000000000001 0"),
    ("7ff8000000000001 0", "3ff0000000000000 0"),
    ("7ff8000000000000 0", "fff8000000000000 0"),
    ("7ff8000000000000 0", "fff8000000000000 0"),
    ("7ff8000000000000 0", "fff8000000000000 0"),
    ("fff8000000000000 0", "7ff8000000000000 0"),
    ("7ff8000000000000 0", "fff8000000000000 0"),
    ("7ff8000000000000 0", "fff8000000000000 0"),
    # not folded
    ("7ff0000000000000 34", "7ff0000000000000 34"),
    ("fff8000000000000 33", "fff8000000000000 33"),
    ("0000000000000000 34", "0000000000000000 34"),
]


def test_pow_constant_operands(tmp_path: Path) -> None:
    # gcc computes some calls of pow with a constant operand at translation
    # time, at -O0 too (docs/semantics.md, the deviation table); clang and the
    # semantics in both modes give the library's value and errno
    _need_fma()
    src = tmp_path / "main.c"
    src.write_text(_POW_CONST)
    lib = "".join(f"{a}\n{a}\n" for a, _ in _POW_CONST_ROWS)
    folded = "".join(f"{b}\n{a}\n" for a, b in _POW_CONST_ROWS)
    for cc, want in (("gcc", folded), ("clang", lib)):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out.decode(), err) == (0, want, b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, lib, ""), (mode, r)


# each row's expf twice, as _POW_CONST's: the result's bits and errno
_EXPF_CONST = (
    "#include <errno.h>\n"
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    "#include <string.h>\n"
    "static float lib(float x) { return expf(x); }\n"
    "static void show(float r, int n) {\n"
    "  unsigned u;\n"
    "  memcpy(&u, &r, sizeof u);\n"
    '  printf("%08x %d\\n", u, n);\n'
    "}\n"
    "#define ROW(x) \\\n"
    "  errno = 0; r = expf(x); show(r, errno); \\\n"
    "  errno = 0; r = lib(x); show(r, errno)\n"
    "int main(void) {\n"
    "  float r, x = 6.2f, snan;\n"
    "  unsigned u = 0x7f800001;\n"
    "  memcpy(&snan, &u, sizeof u);\n"
    "  ROW(6.2f);\n"
    "  ROW(70.3f);\n"
    "  ROW(x);\n"
    "  ROW(0.0f);\n"
    "  ROW(1.0f);\n"
    "  ROW(-87.0f);\n"
    "  ROW(100.0f);\n"
    "  ROW(-100.0f);\n"
    "  ROW(-103.5f);\n"
    "  ROW(-200.0f);\n"
    "  ROW(INFINITY);\n"
    "  ROW(-INFINITY);\n"
    "  ROW(NAN);\n"
    "  ROW(-NAN);\n"
    "  ROW(snan);\n"
    "  return 0;\n"
    "}\n"
)

# the library's line of each row, and gcc's for the constants
_EXPF_CONST_ROWS = [
    ("43f65fde 0", "43f65fdd 0"),
    ("722b6dc6 0", "722b6dc7 0"),
    # alike
    ("43f65fde 0", "43f65fde 0"),
    ("3f800000 0", "3f800000 0"),
    ("402df854 0", "402df854 0"),
    ("00b33687 0", "00b33687 0"),
    # not folded
    ("7f800000 34", "7f800000 34"),
    ("0000001b 0", "0000001b 0"),
    ("00000001 34", "00000001 34"),
    ("00000000 34", "00000000 34"),
    ("7f800000 0", "7f800000 0"),
    ("00000000 0", "00000000 0"),
    ("7fc00000 0", "7fc00000 0"),
    ("ffc00000 0", "ffc00000 0"),
    ("7fc00001 0", "7fc00001 0"),
]


def test_expf_constant_operands(tmp_path: Path) -> None:
    # gcc computes expf of a constant at translation time where the result is
    # a normal value, at -O0 too, correctly rounded (docs/semantics.md, the
    # deviation table); clang and the semantics in both modes give the
    # library's value and errno
    _need_fma()
    src = tmp_path / "main.c"
    src.write_text(_EXPF_CONST)
    lib = "".join(f"{a}\n{a}\n" for a, _ in _EXPF_CONST_ROWS)
    folded = "".join(f"{b}\n{a}\n" for a, b in _EXPF_CONST_ROWS)
    for cc, want in (("gcc", folded), ("clang", lib)):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out.decode(), err) == (0, want, b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, lib, ""), (mode, r)


# each row's fma twice, as _POW_CONST's: the result's bits
_FMA_CONST = (
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    "#include <string.h>\n"
    "static double lib(double x, double y, double z) { return fma(x, y, z); }\n"
    "static void show(double r) {\n"
    "  unsigned long long u;\n"
    "  memcpy(&u, &r, sizeof u);\n"
    '  printf("%016llx\\n", u);\n'
    "}\n"
    "#define ROW(x, y, z) show(fma(x, y, z)); show(lib(x, y, z))\n"
    "int main(void) {\n"
    "  ROW(INFINITY, 0.0, 1.0);\n"
    "  ROW(INFINITY, 1.0, -INFINITY);\n"
    "  ROW(NAN, -NAN, 1.0);\n"
    "  ROW(INFINITY, 0.0, -NAN);\n"
    "  ROW(-NAN, 1.0, 1.0);\n"
    "  ROW(0.1, 0.2, 0.3);\n"
    "  return 0;\n"
    "}\n"
)

# the library's line of each row, and clang's for the constants
_FMA_CONST_ROWS = [
    ("fff8000000000000", "7ff8000000000000"),
    ("fff8000000000000", "7ff8000000000000"),
    ("fff8000000000000", "7ff8000000000000"),
    ("fff8000000000000", "7ff8000000000000"),
    # alike
    ("fff8000000000000", "fff8000000000000"),
    ("3fd47ae147ae147b", "3fd47ae147ae147b"),
]


def test_fma_constant_operands(tmp_path: Path) -> None:
    # clang computes fma of constants at translation time, at -O0 too, with
    # another NaN in some cases (docs/semantics.md, the deviation table); gcc
    # and the semantics in both modes give the library's
    _need_fma()
    src = tmp_path / "main.c"
    src.write_text(_FMA_CONST)
    lib = "".join(f"{a}\n{a}\n" for a, _ in _FMA_CONST_ROWS)
    folded = "".join(f"{b}\n{a}\n" for a, b in _FMA_CONST_ROWS)
    for cc, want in (("gcc", lib), ("clang", folded)):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out.decode(), err) == (0, want, b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, lib, ""), (mode, r)


# each row's fmaf twice, as _FMA_CONST's: the result's bits
_FMAF_CONST = (
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    "#include <string.h>\n"
    "static float lib(float x, float y, float z) { return fmaf(x, y, z); }\n"
    "static void show(float r) {\n"
    "  unsigned u;\n"
    "  memcpy(&u, &r, sizeof u);\n"
    '  printf("%08x\\n", u);\n'
    "}\n"
    "#define ROW(x, y, z) show(fmaf(x, y, z)); show(lib(x, y, z))\n"
    "int main(void) {\n"
    "  ROW(INFINITY, 0.0f, 1.0f);\n"
    "  ROW(INFINITY, 1.0f, -INFINITY);\n"
    "  ROW(NAN, -NAN, 1.0f);\n"
    "  ROW(INFINITY, 0.0f, -NAN);\n"
    "  ROW(-NAN, 1.0f, 1.0f);\n"
    "  ROW(0.1f, 0.2f, 0.3f);\n"
    "  ROW(0x1.001p0f, 0x1.001p0f, 0x1p-80f);\n"
    "  return 0;\n"
    "}\n"
)

# the library's line of each row, and clang's for the constants
_FMAF_CONST_ROWS = [
    ("ffc00000", "7fc00000"),
    ("ffc00000", "7fc00000"),
    ("ffc00000", "7fc00000"),
    ("ffc00000", "7fc00000"),
    # alike
    ("ffc00000", "ffc00000"),
    ("3ea3d70b", "3ea3d70b"),
    ("3f801001", "3f801001"),
]


def test_fmaf_constant_operands(tmp_path: Path) -> None:
    # clang computes fmaf of constants at translation time, as it does fma,
    # with another NaN in the same cases (docs/semantics.md, the deviation
    # table); gcc and the semantics in both modes give the library's
    _need_fma()
    src = tmp_path / "main.c"
    src.write_text(_FMAF_CONST)
    lib = "".join(f"{a}\n{a}\n" for a, _ in _FMAF_CONST_ROWS)
    folded = "".join(f"{b}\n{a}\n" for a, b in _FMAF_CONST_ROWS)
    for cc, want in (("gcc", lib), ("clang", folded)):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out.decode(), err) == (0, want, b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, lib, ""), (mode, r)


# a header's macro an argument of the program's: the strings after it
_HEADER_ARGS = (
    "#include <errno.h>\n"
    "#include <limits.h>\n"
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    "#define ROW(n, v, u) {n, v, u}\n"
    '#define P(x) printf("%a\\n", x)\n'
    '#define Q(x) printf("%d\\n", x)\n'
    "static const struct { const char *n; double v; const char *u; } rows[] = {\n"
    '    ROW("low", 1.0, "m"),\n'
    '    ROW("top", INFINITY, "kg"),\n'
    '    ROW("none", NAN, "s"),\n'
    '    ROW("int", INT_MAX, "g"),\n'
    "};\n"
    "int main(void) {\n"
    "  for (int i = 0; i < 4; i++)\n"
    '    printf("%s %a %s\\n", rows[i].n, rows[i].v, rows[i].u);\n'
    "  P(NAN);\n"
    "  Q(isnan(1.0)); Q(EDOM); P(HUGE_VAL);\n"
    "  return 0;\n"
    "}\n"
)


def test_header_macro_args_agree(tmp_path: Path) -> None:
    # gcc, clang and the semantics in both modes print the same strings
    src = tmp_path / "main.c"
    src.write_text(_HEADER_ARGS)
    want = (
        "low 0x1p+0 m\ntop inf kg\nnone nan s\nint 0x1.fffffffcp+30 g\n"
        "nan\n0\n33\ninf\n"
    )
    for cc in ("gcc", "clang"):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out.decode(), err) == (0, want, b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, want, ""), (mode, r)


_DEFINED_MAIN = (
    "#include <stdio.h>\n"
    "#include <stdlib.h>\n"
    "int inc(int x) { return x + 1; }\n"
    "int main(int argc, char **argv) {\n"
    "  int x = atoi(argv[argc - 1]);\n"
    "  puts(argv[argc - 1]);\n"
    '  printf("%d\\n", inc(x));\n'
    "  return inc(x) < 0 ? 9 : 0;\n"
    "}\n"
)


def _crun(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["lake", "exe", "crun"] + args, cwd=_ROOT, capture_output=True, text=True
    )


def test_crun_defined_report(tmp_path: Path) -> None:
    # --defined: --report in defined mode; main in defined mode unless
    # --detect, its outcome apart; -- ends the options; a directory with
    # neither main.c nor prog.c is its .c files
    (tmp_path / "main.c").write_text(_DEFINED_MAIN)
    m = str(tmp_path / "main.c")
    for args, code, want in [
        (["--report", "--defined"], 0, {"outcome": "defined", "result": "-2147483648"}),
        (["--report"], 5, {"outcome": "undefined", "trap": "signedOverflow"}),
    ]:
        r = _crun([m, "inc"] + args + ["2147483647"])
        assert r.returncode == code, (args, r.stdout, r.stderr)
        rep = json.loads(r.stdout)
        for k, v in want.items():
            assert rep[k] == v, (args, k, rep)
    o = tmp_path / "o.json"
    cases = [
        (["2147483647"], 9, "2147483647\n-2147483648\n", {"outcome": "exit", "rc": 9}),
        (
            ["--detect", "2147483647"],
            5,
            "2147483647\n",
            {"outcome": "undefined", "trap": "signedOverflow"},
        ),
        (["--", "--fuel"], 0, "--fuel\n1\n", {"outcome": "exit", "rc": 0}),
    ]
    for args, code, out, want in cases:
        r = _crun([m, "main", "--outcome", str(o)] + args)
        assert (r.returncode, r.stdout, r.stderr) == (code, out, ""), (args, r)
        rep = json.loads(o.read_text())
        for k, v in want.items():
            assert rep[k] == v, (args, k, rep)
    r = _crun([m, "main", "--defined", "--detect", "1"])
    assert r.returncode == 1 and r.stdout == ""
    assert r.stderr.strip() == "crun: --defined and --detect together"
    d = tmp_path / "units"
    d.mkdir()
    (d / "b.c").write_text(
        "#include <stdio.h>\nint g(void);\n"
        'int main(void) { printf("%d\\n", g()); return 3; }\n'
    )
    (d / "a.c").write_text("int g(void) { return 41; }\n")
    r = _crun([str(d), "main", "--outcome", str(o)])
    assert (r.returncode, r.stdout) == (3, "41\n"), r.stderr


_ABORTS = (
    "#include <stdio.h>\n"
    "#include <stdlib.h>\n"
    "static int two(int a, int b) { return a - b; }\n"
    "int f(int k) {\n"
    "  int *p = malloc(4);\n"
    "  if (k && p)\n"
    "    abort();\n"
    "  free(p);\n"
    "  return k;\n"
    "}\n"
    "int main(int argc, char **argv) {\n"
    "  (void)argv;\n"
    '  puts("out");\n'
    '  fputs("err\\n", stderr);\n'
    "  if (argc > 2) two(putchar('a'), putchar('b'));\n"
    "  return f(argc - 1);\n"
    "}\n"
)


def test_crun_abort(tmp_path: Path) -> None:
    # a run that abort ends: its own outcome in both reports, with no trap or
    # J.2 entry, exit code 5, and the program's streams its bytes alone
    src, o = tmp_path / "main.c", tmp_path / "o.json"
    src.write_text(_ABORTS)
    at = "main.c:7:5"
    for mode in ("--defined", "--detect"):
        for args, out in [(["x"], "out\n"), (["x", "y"], "out\nab")]:
            r = _crun([str(src), "main", "--outcome", str(o), mode, *args])
            assert (r.returncode, r.stdout, r.stderr) == (5, out, "err\n"), (mode, r)
            rep = json.loads(o.read_text())
            assert rep.pop("steps") > 0
            want: dict[str, Any] = {"outcome": "abort", "loc": at}
            if len(args) == 2:
                calls = ["putchar", "putchar"]
                want["order"] = [{"loc": "main.c:15:17", "calls": calls}]
            assert rep == want, (mode, args)
        # the condition not taken
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, "out\n", "err\n"), (mode, r)
        assert json.loads(o.read_text())["outcome"] == "exit"
    for opts in ([], ["--detect"]):
        r = _crun([str(src), "f", *opts, "1"])
        assert (r.returncode, r.stderr) == (5, ""), r
        assert r.stdout == f"{at}: TRAP Trap.aborted\n"
    for opts in ([], ["--defined"]):
        r = _crun([str(src), "f", "--report", *opts, "1"])
        assert (r.returncode, r.stderr) == (5, ""), r
        rep = json.loads(r.stdout)
        assert rep.pop("steps") > 0 and rep == {"outcome": "abort", "loc": at}
        r = _crun([str(src), "f", "--report", *opts, "0"])
        assert (r.returncode, json.loads(r.stdout)["outcome"]) == (0, "defined"), r


_SRC_NAMES = [
    # another unit's internal h, called without its prototype
    (
        {
            "prog.c": "static int h = 2;\nint g(void) { return h; }\n",
            "b.c": "static int h();\nint f(int k) { return h(1L) + k; }\n"
            "static int h(int x) { return x; }\n",
        },
        ["f", "3"],
        5,
        'TRAP Trap.argType "h"',
    ),
    # a block extern against another unit's definition
    (
        {
            "prog.c": "int f(int k) { extern long v; return (int)v + k; }\n"
            "int main(void) { return f(0); }\n",
            "b.c": "int v = 3;\n",
        },
        ["f", "1"],
        3,
        'ValidationError ValidationError.ConflictingTypes "v"',
    ),
]


def test_crun_source_names(tmp_path: Path) -> None:
    # traps and messages name the source's names, not the renamed ones; main's
    # in its outcome file
    o = tmp_path / "o.json"
    for i, (units, args, code, want) in enumerate(_SRC_NAMES):
        d = tmp_path / f"t{i}"
        d.mkdir()
        for f, src in units.items():
            (d / f).write_text(src)
        r = _crun([str(d)] + args)
        out = r.stdout if code == 5 else r.stderr
        assert r.returncode == code, (units, r)
        assert out.strip().endswith(want), (units, r)
        if code == 3:
            r = _crun([str(d), "main", "--outcome", str(o)])
            assert r.returncode == code, (units, r)
            assert json.loads(o.read_text())["message"].endswith(want), units


_OWN_LIB = (
    "#include <stdio.h>\n"
    "static double round(double x) { return x + 1; }\n"
    "static double pow(double x, double y);\n"
    "static double twice(double x, double (*g)(double)) {\n"
    "  double pow(double, double);\n"
    "  return g(pow(x, 2));\n"
    "}\n"
    "static double pow(double x, double y) { return x * y; }\n"
    "int main(void) {\n"
    '  printf("%a %a %a\\n", round(1.5), pow(4, 3), twice(1.25, round));\n'
    "  return 0;\n"
    "}\n"
)


def test_own_lib_names_agree(tmp_path: Path) -> None:
    # a program's own static round and pow, math.h not included (7.1.3p1):
    # gcc, clang and the semantics in both modes call the program's
    src = tmp_path / "main.c"
    src.write_text(_OWN_LIB)
    want = "0x1.4p+1 0x1.8p+3 0x1.cp+1\n"
    for cc in ("gcc", "clang"):
        os.makedirs(tmp_path / cc)
        exe = str(tmp_path / cc / "driver")
        _compile_one(cc, _BASE_FLAGS, str(src), exe)
        rc, out, err, _ = _run_program(exe, [], "")
        assert (rc, out, err) == (0, want.encode(), b""), cc
    o = tmp_path / "o.json"
    for mode in ("--defined", "--detect"):
        r = _crun([str(src), "main", "--outcome", str(o), mode])
        assert (r.returncode, r.stdout, r.stderr) == (0, want, ""), (mode, r)


def test_crun_entry_source_name(tmp_path: Path) -> None:
    # a program's own static function with a library name, run by the source's
    # name or the emitted one; by neither when two units have one
    (tmp_path / "prog.c").write_text(
        "static int abs(int x) { return x < 0 ? -x : x; }\n"
        "int f(int x) { return abs(x); }\n"
    )
    for fn in ("abs", "abs_1", "f"):
        r = _crun([str(tmp_path), fn, "-5"])
        assert (r.returncode, r.stdout, r.stderr) == (0, "5\n", ""), (fn, r)
    (tmp_path / "b.c").write_text(
        "static int abs(int x) { return x; }\nint g(int x) { return abs(x); }\n"
    )
    r = _crun([str(tmp_path), "abs", "-5"])
    want = (4, "", "crun: no function named 'abs'\n")
    assert (r.returncode, r.stdout, r.stderr) == want, r


def test_crun_order_source_names(tmp_path: Path) -> None:
    # an order note names the source's names: on stderr, in --report and in
    # main's outcome file
    (tmp_path / "prog.c").write_text(
        "static int h(void) { return 1; }\nint g(void) { return h(); }\n"
    )
    (tmp_path / "b.c").write_text(
        "static int t;\nstatic int h(void) { t = t * 2 + 1; return t; }\n"
        "static int two(int a, int b) { return a - b; }\n"
        "int f(int k) { return two(h(), h()) + k; }\n"
        "int main(void) { return f(0) + 2; }\n"
    )
    want = [{"calls": ["h", "h"], "loc": "b.c:4:16"}]
    r = _crun([str(tmp_path), "f", "0"])
    assert (r.returncode, r.stdout) == (0, "-2\n"), r
    assert r.stderr == "b.c:4:16: order-dependent: h, h\n", r
    r = _crun([str(tmp_path), "f", "--report", "--defined", "0"])
    assert json.loads(r.stdout)["order"] == want, r
    o = tmp_path / "o.json"
    r = _crun([str(tmp_path), "main", "--outcome", str(o)])
    assert r.returncode == 0, r
    assert json.loads(o.read_text())["order"] == want, r


def test_readme_example() -> None:
    # the readme's example is get.c and its commands' real output
    with open(os.path.join(_ROOT, "README.md")) as f:
        lines = f.read().splitlines()
    src = os.path.join("tests", "readme", "get.c")
    with open(os.path.join(_ROOT, src)) as f:
        want = f.read().splitlines()
    i = lines.index("```c")
    assert lines[i + 1 : lines.index("```", i)] == want
    pre = "    $ lake exe crun get.c "
    runs = [(ln, lines[k + 1]) for k, ln in enumerate(lines) if ln.startswith(pre)]
    assert len(runs) == 2
    for (ln, out), code in zip(runs, [0, 5]):
        r = _crun([src] + ln[len(pre) :].split())
        assert (r.returncode, r.stdout, r.stderr) == (code, out[4:] + "\n", ""), r


_COMMIT = "37960ee08a7c644ee66e29855eca33903f702e67"


def test_fetch_battery_refuses(tmp_path: Path) -> None:
    # a target that is not the checkout is left as it is, with no fetch
    for case in ("stray", "empty_repo"):
        cache = tmp_path / case
        target = cache / "lean-c-semantics" / f"battery01-{_COMMIT}"
        target.mkdir(parents=True)
        if case == "stray":
            (target / "x.txt").write_text("keep\n")
        else:
            subprocess.run(["git", "init", "-q", str(target)], check=True)
        before = sorted(p.name for p in target.iterdir())
        r = subprocess.run(
            ["bash", "scripts/fetch_battery.sh"],
            cwd=_ROOT,
            capture_output=True,
            text=True,
            env={**os.environ, "XDG_CACHE_HOME": str(cache)},
        )
        assert r.returncode == 1, (case, r.stdout, r.stderr)
        assert r.stdout == "" and str(target) in r.stderr, (case, r.stderr)
        assert sorted(p.name for p in target.iterdir()) == before, case
        if case == "stray":
            assert (target / "x.txt").read_text() == "keep\n"


def test_fetch_battery_dirty(tmp_path: Path) -> None:
    # a checkout with an edited, added or ignored file is refused before
    # its head is read, and left as it is
    rel = "Public-Tests/B01_synthetic/a/test_vectors"
    for case in ("edited", "added", "ignored"):
        cache = tmp_path / case
        target = cache / "lean-c-semantics" / f"battery01-{_COMMIT}"
        (target / rel).mkdir(parents=True)
        vec = target / rel / "1.json"
        vec.write_text("{}\n")
        (target / ".gitignore").write_text("*.o\n")
        git = ["git", "-C", str(target), "-c", "user.name=t", "-c", "user.email=t"]
        subprocess.run(["git", "init", "-q", str(target)], check=True)
        subprocess.run(git + ["add", "-A"], check=True)
        subprocess.run(git + ["commit", "-qm", "c"], check=True)
        if case == "edited":
            vec.write_text("{} ")
        elif case == "added":
            (target / rel / "2.json").write_text("{}\n")
        else:
            (target / rel / "x.o").write_text("")
        before = sorted(str(p.relative_to(target)) for p in target.rglob("*"))
        r = subprocess.run(
            ["bash", "scripts/fetch_battery.sh"],
            cwd=_ROOT,
            capture_output=True,
            text=True,
            env={**os.environ, "XDG_CACHE_HOME": str(cache)},
        )
        assert r.returncode == 1, (case, r.stdout, r.stderr)
        assert r.stdout == "", (case, r.stdout)
        assert f"{target} has local changes" in r.stderr, (case, r.stderr)
        after = sorted(str(p.relative_to(target)) for p in target.rglob("*"))
        assert after == before, case
        if case == "edited":
            assert vec.read_text() == "{} "


def test_fetch_battery_by_commit(tmp_path: Path) -> None:
    # an empty cache fetches the pinned commit itself, never a tag, in the
    # four steps, through a git that logs its arguments
    log = tmp_path / "git.log"
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    git = bin_ / "git"
    git.write_text(
        "#!/bin/sh\n"
        f'printf "%s\\n" "$*" >> "{log}"\n'
        f'case "$*" in *"rev-parse HEAD") echo {_COMMIT} ;; esac\n'
    )
    git.chmod(0o755)
    cache = tmp_path / "cache"
    target = cache / "lean-c-semantics" / f"battery01-{_COMMIT}"
    r = subprocess.run(
        ["bash", "scripts/fetch_battery.sh"],
        cwd=_ROOT,
        capture_output=True,
        text=True,
        env={
            **os.environ,
            "XDG_CACHE_HOME": str(cache),
            "PATH": f"{bin_}:{os.environ['PATH']}",
        },
    )
    assert (r.returncode, r.stdout) == (0, f"{target}\n"), r.stderr
    calls = log.read_text().splitlines()
    want = [
        f"init -q {target}",
        "remote add origin https://",
        f"fetch --depth 1 --filter=blob:none origin {_COMMIT}",
        "sparse-checkout set Public-Tests/B01_synthetic",
        "checkout -q FETCH_HEAD",
        "rev-parse HEAD",
    ]
    assert len(calls) == len(want), calls
    for c, w in zip(calls, want):
        assert w in c, (c, w)
    assert not any("clone" in c or "v2" in c for c in calls), calls


def test_fetch_battery_widens(tmp_path: Path) -> None:
    # a clean checkout lacking a directory is widened by one sparse-checkout
    # set, with no fetch or checkout; one with all three is left alone
    dirs = ["Public-Tests/B01_synthetic", "Public-Tests/B01_organic", "tools/cando2"]
    made = " ".join(f'"$2/{d}"' for d in dirs)
    cases = [
        # directories held, the git's set, exit, stderr
        ("old", dirs[:1], f"mkdir -p {made}", 0, ""),
        ("all", dirs, "exit 1", 0, ""),
        ("fails", dirs[:1], "exit 1", 1, dirs[1]),
        ("missing", dirs[:1], f'mkdir -p "$2/{dirs[1]}"', 1, dirs[2]),
    ]
    for case, held, act, code, err in cases:
        base = tmp_path / case
        log = base / "git.log"
        target = base / "lean-c-semantics" / f"battery01-{_COMMIT}"
        for d in [".git", *held]:
            (target / d).mkdir(parents=True)
        bin_ = base / "bin"
        bin_.mkdir()
        git = bin_ / "git"
        git.write_text(
            "#!/bin/sh\n"
            f'printf "%s\\n" "$*" >> "{log}"\n'
            'case "$*" in\n'
            f'  *"rev-parse HEAD") echo {_COMMIT} ;;\n'
            f"  *sparse-checkout*) {act} ;;\n"
            "esac\n"
        )
        git.chmod(0o755)
        r = subprocess.run(
            ["bash", "scripts/fetch_battery.sh"],
            cwd=_ROOT,
            capture_output=True,
            text=True,
            env={
                **os.environ,
                "XDG_CACHE_HOME": str(base),
                "PATH": f"{bin_}:{os.environ['PATH']}",
            },
        )
        want = "" if code else f"{target}\n"
        assert (r.returncode, r.stdout) == (code, want), (case, r.stderr)
        assert err in r.stderr and bool(r.stderr) == bool(err), (case, r.stderr)
        calls = [
            f"-C {target} status --porcelain --untracked-files=all --ignored",
            f"-C {target} rev-parse HEAD",
        ]
        if case != "all":
            calls.append(f"-C {target} sparse-checkout set {' '.join(dirs)}")
        assert log.read_text().splitlines() == calls, case


def test_battery_vectors(tmp_path: Path) -> None:
    # the vector schema: defaults, unknown keys, has_ub, env
    import json

    from battery import load_vector, render, run_battery

    cases = [
        (
            {},
            {
                "argv": [],
                "stdin": "",
                "rc": 0,
                "stdout": None,
                "stderr": None,
                "ub": False,
                "why": "",
            },
        ),
        ({"has_ub": False}, {"ub": True, "why": ""}),
        ({"has_ub": True, "note": "n"}, {"ub": True, "why": "", "note": "n"}),
        ({"has_ub": "Integer overflow"}, {"ub": True, "why": "Integer overflow"}),
        (
            {"stdout": {"pattern": "a$", "is_regex": True}, "rc": 3},
            {"stdout": (True, "a\\Z"), "rc": 3},
        ),
        ({"stderr": {"pattern": "x", "is_regex": False}}, {"stderr": (False, "x")}),
    ]
    for i, (v, want) in enumerate(cases):
        p = tmp_path / f"{i}.json"
        p.write_text(json.dumps(v))
        got = load_vector(str(p), f"t/{i}.json")
        for k, w in want.items():
            assert got[k] == w, (v, k, got)
    p = tmp_path / "bad.json"
    p.write_text(json.dumps({"argv": [], "args": []}))
    with pytest.raises(SystemExit) as e:
        load_vector(str(p), "t/bad.json")
    assert "t/bad.json" in str(e.value) and "args" in str(e.value)
    # a non-empty env is not run, and leaves its test case's passes out of
    # the second fraction
    base = tmp_path / "corpus" / "Public-Tests" / "B01_synthetic" / "env"
    (base / "test_case" / "src").mkdir(parents=True)
    (base / "test_case" / "src" / "main.c").write_text("int main(void) { return 0; }\n")
    (base / "test_vectors").mkdir()
    (base / "test_vectors" / "0.json").write_text(json.dumps({}))
    (base / "test_vectors" / "1.json").write_text(json.dumps({"env": {"A": "1"}}))
    rows = run_battery(str(tmp_path / "corpus"), 1000, (1, 0))
    got = [(r["vec"], r["outcome"]) for r in rows]
    assert got == [("0.json", "pass"), ("1.json", "unsupported (env)")]
    text = render(rows, "c0", 1000)
    assert "pass fraction, non-UB vectors: 1/2 (50.0%)" in text
    assert "neither rejected nor unsupported: 0/0 (n/a)" in text
    assert "test cases passing every non-UB vector: 0/0 (n/a)" in text


def test_battery_patterns() -> None:
    # regexes as the corpus's regex engine reads them, and the constructs
    # refused
    import re

    from battery import pattern_re

    cases = [
        ("^ab.*$", "ab", True),
        ("^ab.*$", "ab\n", False),
        ("a.c", "xabc", True),
        ("^[a-c]*x$", "bcax", True),
        ("[^0-9]", "5", False),
        ("[\\]\\-]", "-", True),
        ("[]a]", "]", True),
        ("[$]", "$", True),
        ("\\d\\D", "1a", True),
        ("\\n\\t\\r", "x\n\t\r", True),
        ("\\.\\*\\$\\^\\[", ".*$^[", True),
        ("[\\d\\n]", "\n", True),
        ("^é x$", "é x", True),
    ]
    for p, s, want in cases:
        assert (re.search(pattern_re(p, "t/1.json"), s) is not None) == want, (p, s)
    refused = ["a+", "a?", "a|b", "(a)", "a{2}", "\\bx", "[[:alpha:]]"]
    # their sets are not python's
    refused += ["\\s", "\\S", "\\w", "\\W", "[\\s]"]
    for p in refused + ["\\<a", "[a&&b]", "[a--b]", "[a~~b]", "[ab"]:
        with pytest.raises(SystemExit) as e:
            pattern_re(p, "t/1.json")
        assert "t/1.json" in str(e.value) and repr(p) in str(e.value), p


def _battery_case(
    base: Path, name: str, src: dict[str, str], vecs: dict[str, object]
) -> None:
    import json

    d = base / name / "test_case" / "src"
    d.mkdir(parents=True)
    for f, s in src.items():
        (d / f).write_text(s)
    (base / name / "test_vectors").mkdir()
    for f, v in vecs.items():
        (base / name / "test_vectors" / f).write_text(json.dumps(v))


_ECHO = (
    "#include <stdio.h>\n"
    "int main(int argc, char **argv) {\n"
    "  char buf[16];\n"
    "  if (fgets(buf, sizeof buf, stdin)) fputs(buf, stdout);\n"
    "  fputs(argv[argc - 1], stdout);\n"
    '  fputs("e\\n", stderr);\n'
    "  return argc;\n"
    "}\n"
)

_OOB = (
    "int a[2];\n"
    "int main(int argc, char **argv) {\n"
    "  int *p = a + argc + 1;\n"
    "  (void)argv;\n"
    "  return *p;\n"
    "}\n"
)

_UB = (
    "int main(int argc, char **argv) {\n"
    "  (void)argv;\n"
    "  int x = 2147483646;\n"
    "  return (x + argc) & 1;\n"
    "}\n"
)


def test_battery_outcomes(tmp_path: Path) -> None:
    # every outcome on a fake corpus in the battery's layout
    from battery import render, run_battery

    base = tmp_path / "Public-Tests" / "B01_synthetic"

    def pat(p: str, r: bool = False) -> dict[str, object]:
        return {"pattern": p, "is_regex": r}

    v1 = {"argv": ["x"], "stdin": "hi\n", "rc": 2}
    v2 = {"argv": ["y", "zz"], "stdin": "q\n", "rc": 3}
    # searched, not anchored at the start
    v1 |= {"stdout": pat("hi\nx"), "stderr": pat("\\n$", True)}
    v2 |= {"stdout": pat("^q\\n[a-z]*$", True)}
    _battery_case(base, "a_pass", {"main.c": _ECHO}, {"1.json": v1, "2.json": v2})
    _battery_case(
        base,
        "b_fail",
        {"main.c": '#include <stdio.h>\nint main(void) { puts("ok"); return 1; }\n'},
        {"1.json": {"rc": 1, "stdout": pat("no\n")}, "2.json": {"stdout": pat("ok\n")}},
    )
    _battery_case(
        base,
        "c_fenv",
        {"main.c": "#include <fenv.h>\nint main(void) { return 0; }\n"},
        {"1.json": {}, "2.json": {"has_ub": True, "note": "fenv"}},
    )
    _battery_case(base, "d_oob", {"main.c": _OOB}, {"1.json": {}})
    loop = "int main(void) {\n  for (;;) {\n  }\n}\n"
    _battery_case(base, "e_loop", {"main.c": loop}, {"1.json": {}})
    ub1 = {"argv": ["a"], "has_ub": "Integer overflow", "note": "overflow"}
    _battery_case(
        base, "f_ub", {"main.c": _UB}, {"1.json": ub1, "2.json": {"has_ub": False}}
    )
    ok = "int main(void) { return 0; }\n"
    _battery_case(base, "g_bak", {"main.c": ok}, {"76.json.bak": {}})
    _battery_case(base, "h_lib", {"lib.c": ok}, {"1.json": {}})
    (base / "h_lib" / "runner" / "src").mkdir(parents=True)
    (base / "h_lib" / "runner" / "src" / "main.rs").write_text("fn main() {}\n")
    # atoi out of int's range, not marked: glibc's value, and convRange
    atoi = (
        "#include <stdlib.h>\n"
        "int main(int argc, char **argv) {\n"
        "  (void)argc;\n"
        "  return atoi(argv[1]) & 0;\n"
        "}\n"
    )
    _battery_case(
        base, "i_atoi", {"main.c": atoi}, {"1.json": {"argv": ["9000000000"]}}
    )

    rows = run_battery(str(tmp_path), 1000, (8, 3))
    rej = "RejectUnsupported(include <fenv.h>)"
    want = [
        ("a_pass", "1.json", "pass", "", ""),
        ("a_pass", "2.json", "pass", "", ""),
        ("b_fail", "1.json", "fail", "stdout", "unexplained"),
        ("b_fail", "2.json", "fail", "rc 1 not 0", "unexplained"),
        ("c_fenv", "1.json", "rejected", rej, ""),
        ("c_fenv", "2.json", "rejected", rej, ""),
        ("d_oob", "1.json", "trapped", "oobDeref, J.2 ", "unexplained"),
        ("e_loop", "1.json", "out of fuel", "at main.c:", "unexplained"),
        ("f_ub", "1.json", "has_ub", "signedOverflow", ""),
        ("f_ub", "2.json", "has_ub", "no trap", ""),
        ("g_bak", "", "no vectors", "", ""),
        ("i_atoi", "1.json", "pass", "", ""),
    ]
    got = [(r["case"], r["vec"], r["outcome"], r["detail"], r["expl"]) for r in rows]
    assert len(got) == len(want), got
    for g, w in zip(got, want):
        assert g[:3] == w[:3] and g[3].startswith(w[3]) and g[4] == w[4], (g, w)
    by = {(r["case"], r["vec"]): r for r in rows}
    oob = by[("d_oob", "1.json")]
    assert oob["loc"] == "main.c:5:3" and "/" not in oob["detail"], oob
    assert by[("e_loop", "1.json")]["steps"] == "1000"
    ub = by[("f_ub", "1.json")]
    assert (ub["ubres"], ub["j2"], ub["loc"]) == ("signedOverflow", "36", "main.c:4:3")
    assert by[("c_fenv", "2.json")]["ubres"] == f"rejected: {rej}"
    assert [r["case"] for r in rows if r["unmarked"]] == ["i_atoi"]
    text = render(rows, "c0", 1000)
    assert text == render(run_battery(str(tmp_path), 1000, (8, 3)), "c0", 1000)
    lines = text.splitlines()
    assert lines[0] == "# Battery 01 of the public test corpus: executable vectors"
    for s in (
        "commit: c0",
        "fuel: 1000",
        "- test cases: 8",
        "- vectors: 11",
        "- UB vectors: 3",
        "- unmarked UB: 1",
        "- pass: 3",
        "- fail: 2",
        "- rejected: 2",
        "- trapped: 1",
        "- out of fuel: 1",
        "- has_ub: 2",
        "- no vectors: 1",
        "pass fraction, non-UB vectors: 3/8 (37.5%)",
        "pass fraction, non-UB vectors of test cases neither rejected nor"
        " unsupported: 3/7 (42.9%)",
        "test cases passing every non-UB vector: 2/5 (40.0%)",
        f"| {rej} | 1 | 2 |",
        "| f_ub | 1.json | Integer overflow | overflow | signedOverflow | 36 | main.c:4:3 |",
        "| f_ub | 2.json |  |  | no trap |  |  |",
        f"| c_fenv | 2.json |  | fenv | rejected: {rej} |  |  |",
        "| i_atoi | 1.json | (not marked) |  | convRange | 119 | main.c:4:3 |",
    ):
        assert s in lines, s
    assert lines[-1] == "unexplained: 4"
    for expect in ((9, 3), (8, 2)):
        with pytest.raises(SystemExit):
            run_battery(str(tmp_path), 1000, expect)


def test_battery_rc(tmp_path: Path) -> None:
    # status & 255 against rc, rc itself never masked
    from battery import run_battery

    base = tmp_path / "Public-Tests" / "B01_synthetic"
    src = (
        "#include <stdlib.h>\n"
        "int main(int argc, char **argv) {\n"
        "  (void)argv;\n"
        "  if (argc == 3) exit(256);\n"
        "  return argc == 1 ? 0 : 255;\n"
        "}\n"
    )
    vecs: dict[str, object] = {
        "1.json": {"rc": 256},
        "2.json": {"argv": ["x"], "rc": -1},
        "3.json": {},
        "4.json": {"argv": ["x"], "rc": 255},
        "5.json": {"argv": ["x", "y"]},
        "6.json": {"argv": ["x", "y"], "rc": 256},
    }
    _battery_case(base, "a_rc", {"main.c": src}, vecs)
    rows = run_battery(str(tmp_path), 1000, (1, 0))
    got = [(r["vec"], r["outcome"], r["detail"]) for r in rows]
    assert got == [
        ("1.json", "fail", "rc 0 not 256"),
        ("2.json", "fail", "rc 255 not -1"),
        ("3.json", "pass", ""),
        ("4.json", "pass", ""),
        ("5.json", "pass", ""),
        ("6.json", "fail", "rc 0 not 256"),
    ], got


def test_battery_not_rejection(tmp_path: Path) -> None:
    # crun's own error before the run, no main, stops the runner, naming
    # the vector, rather than counting as an explained rejection
    from battery import run_battery

    base = tmp_path / "Public-Tests" / "B01_synthetic"
    _battery_case(
        base, "a_nomain", {"main.c": "int f(void) { return 0; }\n"}, {"1.json": {}}
    )
    with pytest.raises(SystemExit) as e:
        run_battery(str(tmp_path), 1000, (1, 0))
    assert "a_nomain/1.json: not a rejection: crun:" in str(e.value), e.value


def test_battery_include_dir(tmp_path: Path) -> None:
    # the front end gets -I the src directory, so a <name> include of a
    # header there is found
    from battery import run_battery

    base = tmp_path / "Public-Tests" / "B01_synthetic"
    src = {
        "main.c": "#include <local.h>\nint main(void) { return K; }\n",
        "local.h": "#define K 3\n",
    }
    _battery_case(base, "a_inc", src, {"1.json": {"rc": 3}})
    rows = run_battery(str(tmp_path), 1000, (1, 0))
    got = [(r["vec"], r["outcome"], r["detail"]) for r in rows]
    assert got == [("1.json", "pass", "")], got


def test_battery_explain(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # each failing vector's kind from the gcc and clang builds, its entry
    # checked against it, and --check
    import json

    import battery
    from battery import explain, render, run_battery

    def pat(p: str) -> dict[str, object]:
        # no is_regex: exact
        return {"pattern": p}

    # an unused variable: a warning only
    warn = '#include <stdio.h>\nint main(void) {\n  int u;\n  puts("ok");\n  return 0;\n}\n'
    no, ok = {"stdout": pat("no\n")}, {"stdout": pat("ok\n")}
    lib = {"main.c": warn}
    base = tmp_path / "corpus" / "Public-Tests" / "B01_synthetic"
    _battery_case(base, "a_libc", lib, {"1.json": no, "2.json": no, "3.json": ok})
    # rc, stdout and stderr each compared
    a = base / "a_libc"
    exes, _ = battery._native(str(a / "test_case" / "src"), str(tmp_path / "nat"))
    assert exes
    v = battery.load_vector(str(a / "test_vectors" / "1.json"), "a_libc/1.json")
    for got, kind in (
        ((0, b"no\n", b""), "divergence"),
        ((0, b"ok\n", b"x"), "divergence"),
        ((1, b"ok\n", b""), "divergence"),
        ((0, b"ok\n", b""), "compilers"),
    ):
        assert battery._kind(got, exes, v) == (kind, ""), got
    _battery_case(base, "b_oob", {"main.c": _OOB}, {f"{i}.json": {} for i in "1234"})
    # glibc's headers define __GLIBC__, the repo's do not
    nb = {
        "main.c": "#include <stdio.h>\n#ifdef __GLIBC__\n#error native\n#endif\n"
        'int main(void) { puts("x"); return 0; }\n',
    }
    _battery_case(base, "c_nobuild", nb, {"1.json": {"stdout": pat("y\n")}})
    fenv = "#include <fenv.h>\nint main(void) { return 0; }\n"
    _battery_case(base, "d_rej", {"main.c": fenv}, {"1.json": {}})

    def c(cause: str) -> dict[str, str]:
        return {"kind": "compilers", "cause": cause}

    def d(i: str) -> dict[str, str]:
        return {"kind": "divergence", "cause": "c" + i, "id": i}

    causes = {
        "a_libc/1.json": c("glibc"),
        "a_libc/3.json": c("x"),
        "a_libc/9.json": c("x"),
        "b_oob/1.json": d("D1"),
        "b_oob/2.json": d("D9"),
        "b_oob/3.json": c("x"),
        "b_oob/4.json": d("D2"),
        "c_nobuild/1.json": c("x"),
        "d_rej/1.json": c("x"),
    }
    cf = tmp_path / "causes.json"
    cf.write_text(json.dumps(causes))
    head = "### Battery 01's executable vectors"
    # D2 in running text only
    docs = f"## 6\n\n{head}\n\n**D1.** is one, like D2.\n\n---\n\n**D9.** is after.\n"
    corpus = str(tmp_path / "corpus")
    rows = run_battery(corpus, 1000, (4, 0))
    unx = explain(rows, corpus, str(cf), docs)
    want = [
        ("a_libc", "1.json", "fail", "compilers: glibc"),
        ("a_libc", "2.json", "fail", "unexplained"),
        ("a_libc", "3.json", "pass", "unexplained"),
        ("b_oob", "1.json", "trapped", "divergence D1: cD1"),
        ("b_oob", "2.json", "trapped", "unexplained"),
        ("b_oob", "3.json", "trapped", "unexplained"),
        ("b_oob", "4.json", "trapped", "unexplained"),
        ("c_nobuild", "1.json", "fail", "unexplained"),
        ("d_rej", "1.json", "rejected", "unexplained"),
    ]
    got = [(r["case"], r["vec"], r["outcome"], r["expl"]) for r in rows]
    assert got == want, got
    assert unx == [
        ["a_libc", "2.json", "fail", "no entry"],
        ["a_libc", "3.json", "pass", "entry, outcome pass"],
        ["a_libc", "9.json", "no such vector", "entry"],
        ["b_oob", "2.json", "trapped", "no D9 paragraph in docs/semantics.md"],
        ["b_oob", "3.json", "trapped", "entry compilers, computed divergence"],
        ["b_oob", "4.json", "trapped", "no D2 paragraph in docs/semantics.md"],
        ["c_nobuild", "1.json", "fail", "gcc build fails"],
        ["d_rej", "1.json", "rejected", "entry, outcome rejected"],
    ], unx
    lines = render(rows, "c0", 1000, unx).splitlines()
    assert lines[-1] == "unexplained: 8"
    assert "## Unexplained" in lines
    assert "| a_libc | 9.json | no such vector | entry |" in lines
    for bad in ({"kind": "compilers"}, {"kind": "divergence", "cause": "x"}, d("D0")):
        cf.write_text(json.dumps({"a_libc/1.json": bad}))
        with pytest.raises(SystemExit) as e:
            explain(rows, corpus, str(cf), docs)
        assert "a_libc/1.json" in str(e.value), bad
    # --check, over a corpus of the explained test case only
    ok_root = tmp_path / "ok"
    oks = ok_root / "Public-Tests" / "B01_synthetic"
    _battery_case(oks, "a_libc", lib, {"1.json": no, "2.json": no})
    out, df = tmp_path / "results.md", tmp_path / "semantics.md"
    df.write_text(docs)
    cf.write_text(json.dumps({"a_libc/1.json": c("a"), "a_libc/2.json": c("b")}))
    for k, v in (("_OUT", out), ("_CAUSES", cf), ("_DOCS", df)):
        monkeypatch.setattr(battery, k, str(v))
    monkeypatch.setattr(battery, "_EXPECT", (1, 0))

    def run(check: bool) -> int:
        args = ["battery.py", "--root", str(ok_root), "--fuel", "1000"]
        monkeypatch.setattr(sys, "argv", args + ["--check"] * check)
        try:
            battery.main()
        except SystemExit as e:
            return int(e.code or 0)
        return 0

    assert run(False) == 0
    text = out.read_text()
    assert text.splitlines()[-1] == "unexplained: 0"
    assert "| a_libc | 2.json | fail | stdout | 5 | compilers: b |" in text, text
    capsys.readouterr()
    # one byte changed, then restored
    cases = [(text.replace("# B", "! B", 1), 1, "+# Battery 01"), (text, 0, "")]
    for t, code, diff in cases:
        out.write_text(t)
        assert run(True) == code, t[:20]
        assert diff in capsys.readouterr().out
        assert out.read_text() == t
    cf.write_text(json.dumps({"a_libc/1.json": c("a")}))
    assert run(False) == 1
    assert out.read_text().splitlines()[-1] == "unexplained: 1"
    capsys.readouterr()
    assert run(True) == 1
    assert capsys.readouterr().out == ""


def test_battery_results() -> None:
    # the committed results, causes and docs agree
    import json
    import re

    from battery import _OUTCOMES, _frac, _subsection

    d = os.path.join(_ROOT, "bench", "battery01")
    with open(os.path.join(d, "results.md")) as f:
        lines = f.read().splitlines()
    with open(os.path.join(d, "causes.json")) as f:
        causes = json.load(f)
    with open(os.path.join(_ROOT, "docs", "semantics.md")) as f:
        sub = _subsection(f.read())
    assert lines[-1] == "unexplained: 0"
    i = lines.index("## Vectors")
    rows = []
    for ln in lines[i + 4 :]:
        if not ln.startswith("|"):
            break
        rows.append([c.strip() for c in re.split(r"(?<!\\)\|", ln)[1:-1]])
    assert len(rows) > 0
    for o in _OUTCOMES:
        assert f"- {o}: {sum(r[2] == o for r in rows)}" in lines, o
    # accepted test cases with a non-UB vector, and those all passing
    out = {r[0] for r in rows if r[2] in ("rejected", "unsupported (env)")}
    acc = [r for r in rows if r[1] and r[2] != "has_ub" and r[0] not in out]
    tcs = {r[0] for r in acc}
    p = len(tcs - {r[0] for r in acc if r[2] != "pass"})
    assert f"test cases passing every non-UB vector: {_frac(p, len(tcs))}" in lines
    with open(os.path.join(_ROOT, "scripts", "fetch_battery.sh")) as f:
        pin = re.search(r"^commit=(\w+)$", f.read(), re.M)
    assert pin and f"commit: {pin.group(1)}" in lines
    by = {f"{r[0]}/{r[1]}": r[5] for r in rows}
    for k, e in causes.items():
        kind = "compilers:" if e["kind"] == "compilers" else f"divergence {e['id']}:"
        assert by.get(k, "").startswith(kind), k
        if e["kind"] == "divergence":
            assert re.search(rf"^\*\*{e['id']}\.\*\*", sub, re.M), k
    with open(os.path.join(_ROOT, "docs", "semantics.md")) as f:
        doc = " ".join(f.read().split())
    fr = [ln.split(": ")[-1] for ln in lines if ln.startswith("pass fraction")]
    assert len(fr) == 2
    for x in fr:
        assert x in doc, x
    with open(os.path.join(_ROOT, "README.md")) as f:
        readme = " ".join(f.read().split())
    p, n = fr[0].split()[0].split("/")
    assert f"{p} of {n} not marked undefined pass and none fail" in readme
    assert "- fail: 0" in lines


_LIB_RS = """// a comment
#![cfg_attr(fuzzing, no_main)]

use cando2::{utils::util, *};

type small = u8; /* a block
comment */

state_member! {
    #[derive(Copy)]
    enum Kind { One, Two }
}

state_member! {
    struct Point {
        x: c_float, // y: c_int
        tag: [small; 2],
    }
}

#[repr(C)]
#[derive(Clone)]
pub struct Node {
    pub value: c_int,
    pub next: *mut Node,
}

harness! {
    state: {
        c: c_char,
        n: c_int,
        u: usize,
        b: bool,
        f: f32,
        d: c_double,
        s: CString,
        o: Option<c_int>,
        k: Kind,
        points: Vec<Point>,
        grid: [[i16; 2]; 2],
        returns: c_int
    },
    library: "lib",
    symbol: "go",
    signature: unsafe extern "C" fn(*mut Node, *const c_void, Kind, f32) -> c_int,

    fn run(&mut self) {
        if self.b { self.returns = unsafe { (*SYMBOL)() } }
    }
}
"""

_LIB_EMPTY = (
    "harness! { state: {}, signature: "
    'unsafe extern "C" fn(), fn run(&mut self) { {} } }'
)

# a state of _LIB_RS, each field's json and line
_LIB_STATE = {
    "c": ("-1", "-1"),
    "n": ("7", "7"),
    "u": ("0", "0"),
    "b": ("true", "1"),
    "f": ("1.0", "3f800000"),
    "d": ("1.0", "3ff0000000000000"),
    "s": ('"a"', "1 61"),
    "o": ("3", "1 3"),
    "k": ('"One"', "0"),
    "points": (
        '[{"x": 0.5, "tag": [1, 2]}, {"x": 0, "tag": [3, 4]}]',
        "2 3f000000 1 2 00000000 3 4",
    ),
    "grid": ("[[1, -2], [3, 4]]", "1 -2 3 4"),
    "returns": ("0", "0"),
}


def _lib_json(**fields: str) -> str:
    st = {f: j for f, (j, _) in _LIB_STATE.items()} | fields
    return "{" + ", ".join(f'"{f}": {j}' for f, j in st.items()) + "}"


def _lib_text(**fields: str) -> str:
    st = {f: ln for f, (_, ln) in _LIB_STATE.items()} | fields
    return "".join(f"{ln}\n" for ln in st.values())


def test_lib_runner_read(tmp_path: Path) -> None:
    # a runner's state, symbol, signature and structs, and the forms refused
    from battery_lib import read_runner

    p = tmp_path / "main.rs"
    p.write_text(_LIB_RS)
    r = read_runner(str(p), "t_lib")
    assert r.fields == [
        ("c", ("c_char",)),
        ("n", ("c_int",)),
        ("u", ("usize",)),
        ("b", ("bool",)),
        ("f", ("f32",)),
        ("d", ("c_double",)),
        ("s", ("CString",)),
        ("o", ("Option", ("c_int",))),
        ("k", ("enum", "Kind")),
        ("points", ("Vec", ("struct", "Point"))),
        ("grid", ("[]", ("[]", ("i16",), 2), 2)),
        ("returns", ("c_int",)),
    ]
    node = ("*", ("struct", "Node"), True)
    assert r.symbol == "go"
    assert r.params == [node, ("*", ("c_void",), False), ("enum", "Kind"), ("f32",)]
    assert r.ret == ("c_int",)
    assert r.structs == {
        "Point": [("x", ("c_float",)), ("tag", ("[]", ("u8",), 2))],
        "Node": [("value", ("c_int",)), ("next", node)],
    }
    assert r.enums == {"Kind": ["One", "Two"]}
    # no symbol named, the test case's; no field, no return
    p.write_text(_LIB_EMPTY)
    r = read_runner(str(p), "a_b_lib")
    assert (r.fields, r.symbol, r.params, r.ret) == ([], "a_b", [], None)
    refused = [
        ("n: c_int,", "n: c_long,", "unknown type c_long"),
        ("n: c_int,", "n: HashMap<u8, u8>,", "unknown type HashMap"),
        ("n: c_int,", "n: *mut c_int,", "* where a name is due"),
        ("n: c_int,", "n: Node,", "unknown type Node"),
        ("n: c_int,", "n = c_int,", "= where : is due"),
        ("n: c_int,", "pub n: c_int,", "n where : is due"),
        ("[small; 2]", "[small; N]", "N where a length is due"),
        ("[small; 2]", "[small; 0]", "0 where a length is due"),
        ("Two }", "Two = 4 }", "= where } is due"),
        ("unsafe extern", "extern", "extern where unsafe is due"),
        ("pub struct Node", "pub union Node", "union where struct is due"),
        ("use cando2", "mod cando2", "unknown item mod"),
        ("= unsafe {", "= {{", "end of file where } is due"),
        ("harness!", "state_member!", "state where struct is due"),
    ]
    for a, b, why in refused:
        assert a in _LIB_RS, a
        p.write_text(_LIB_RS.replace(a, b, 1))
        with pytest.raises(SystemExit) as e:
            read_runner(str(p), "t_lib")
        assert str(e.value) == f"battery: t_lib: runner: {why}", (a, b)
    for text, name, why in (
        ("", "t_lib", "no harness"),
        (_LIB_EMPTY, "t", "no symbol"),
        (_LIB_EMPTY * 2, "t_lib", "unknown item harness"),
    ):
        p.write_text(text)
        with pytest.raises(SystemExit) as e:
            read_runner(str(p), name)
        assert str(e.value) == f"battery: {name}: runner: {why}"


def test_lib_state_text(tmp_path: Path) -> None:
    # each type from a vector's json to text and back, and what is refused,
    # naming the test case, the vector and the field
    from battery_lib import (
        find_libs,
        load_lib_vector,
        read_json,
        read_runner,
        read_text,
        write_json,
        write_text,
    )

    vec = "t_lib/1.json"
    p = tmp_path / "main.rs"
    p.write_text(_LIB_RS)
    r = read_runner(str(p), "t_lib")
    q = tmp_path / "1.json"

    def load(state: str, rest: str = ', "has_ub": ""') -> dict:
        q.write_text(f'{{"lib_state_in": {state}{rest}}}')
        return load_lib_vector(str(q), vec)

    cases = [
        ("c", "-128", "-128"),
        ("c", "127", "127"),
        ("n", "-2147483648", "-2147483648"),
        ("u", "18446744073709551615", "18446744073709551615"),
        ("b", "false", "0"),
        ("f", "-2", "c0000000"),
        ("f", "-0", "80000000"),
        ("f", "-0.0", "80000000"),
        ("f", "1e-45", "00000001"),
        ("f", "-1e-60", "80000000"),
        ("f", "3.4028235e38", "7f7fffff"),
        ("f", "16777217", "4b800000"),
        # past the midpoint by less than a double's precision
        ("f", "1.00000005960464477540", "3f800001"),
        ("d", "-2", "c000000000000000"),
        ("d", "-0", "8000000000000000"),
        ("d", "5e-324", "0000000000000001"),
        ("d", "0.1", "3fb999999999999a"),
        ("s", '""', "0"),
        ("s", '"\\u0001 "', "2 01 20"),
        ("s", "[1, 32, 255]", "3 01 20 ff"),
        ("s", '"é"', "2 c3 a9"),
        ("o", "null", "0"),
        ("o", "-2", "1 -2"),
        ("k", '"Two"', "1"),
        ("points", "[]", "0"),
        ("points", '[{"tag": [255, 0], "x": -1}]', "1 bf800000 255 0"),
        ("grid", "[[-32768, 32767], [0, 1]]", "-32768 32767 0 1"),
    ]
    for f, j, ln in cases + [("c", *_LIB_STATE["c"])]:
        vals = read_json(r, load(_lib_json(**{f: j}))["lib_state_in"], vec)
        text = write_text(r, vals)
        assert text == _lib_text(**{f: ln}), (f, j)
        assert read_text(r, text, vec) == vals, (f, j)
        out = json.dumps(write_json(r, vals, vec))
        assert read_json(r, load(out)["lib_state_in"], vec) == vals, (f, j, out)
    # no field, no line
    p.write_text(_LIB_EMPTY)
    none = read_runner(str(p), "t_lib")
    assert read_json(none, {}, vec) == read_text(none, "", vec) == {}
    assert write_text(none, {}) == "" and write_json(none, {}, vec) == {}

    bad_json = [
        ("c", "128", "c: 128 is not in c_char's range"),
        ("c", "-129", "c: "),
        ("n", "2147483648", "n: "),
        ("n", "1.0", "n: "),
        ("n", "true", "n: "),
        ("n", "-0", "n: "),
        ("u", "-1", "u: "),
        ("b", "1", "b: 1 is not a bool"),
        ("f", '"1"', "f: "),
        ("f", "true", "f: "),
        ("f", "null", "f: None is not in f32's range"),
        ("f", "NaN", "f: "),
        ("f", "1e39", "f: "),
        ("d", "-1e400", "d: "),
        ("s", "5", "s: "),
        ("s", "{}", "s: {} is not a string's bytes"),
        ("s", "[256]", "s: "),
        ("s", "[true]", "s: "),
        ("s", "[1.0]", "s: "),
        ("s", '"\\ud800"', "s: "),
        ("s", '"a\\u0000"', "s: 'a\\x00' is not without a zero byte"),
        ("o", "[]", "o: "),
        ("k", '"Three"', "k: 'Three' is not a variant of Kind"),
        ("points", "{}", "points: {} is not an array"),
        ("points", "[3]", "points[0]: 3 is not an object"),
        ("points", '[{"x": 0}]', "points[0].tag: missing"),
        ("points", '[{"x": 0, "tag": [1]}]', "points[0].tag: [1] is not 2 elements"),
        (
            "points",
            '[{"x": 0, "tag": [1, 2], "y": 0}]',
            "points[0].y: unknown field",
        ),
        ("grid", "[[1, 2], [3, 40000]]", "grid[1][1]: 40000 is not in i16's range"),
        ("zz", "0", "zz: unknown field"),
    ]
    for f, j, why in bad_json:
        st = load(_lib_json(**{f: j}))["lib_state_in"]
        with pytest.raises(SystemExit) as e:
            read_json(r, st, vec)
        assert str(e.value).startswith(f"battery: {vec}: {why}"), (f, j, e.value)
    st = load(_lib_json())["lib_state_in"]
    del st["u"]
    with pytest.raises(SystemExit) as e:
        read_json(r, st, vec)
    assert str(e.value) == f"battery: {vec}: u: missing"

    bad_text = [
        ("c", "128", "c: 128 is not in c_char's range"),
        ("n", "", "n: '' is not a c_int"),
        ("n", "+1", "n: "),
        ("n", "01", "n: "),
        ("n", "-0", "n: "),
        ("n", "1 2", "n: extra token '2'"),
        ("n", "1 ", "n: extra token ''"),
        ("b", "2", "b: "),
        ("f", "3F800000", "f: '3F800000' is not 8 hexadecimal digits"),
        ("f", "3f80000", "f: "),
        ("d", "3f800000", "d: "),
        ("s", "-1", "s: '-1' is not a count"),
        ("s", "2 01", "s: no token where a nonzero byte is due"),
        ("s", "1 00", "s: "),
        ("s", "0 61", "s: extra token '61'"),
        ("o", "2", "o: "),
        ("o", "1", "o: no token where a c_int is due"),
        ("k", "2", "k: 2 is not a variant of Kind"),
        ("k", "-1", "k: "),
        ("points", "-1", "points: "),
        ("points", "1 3f000000 1", "points[0].tag[1]: no token"),
        ("grid", "1 -2  3 4", "grid[1][0]: '' is not a i16"),
    ]
    for f, ln, why in bad_text:
        with pytest.raises(SystemExit) as e:
            read_text(r, _lib_text(**{f: ln}), vec)
        assert str(e.value).startswith(f"battery: {vec}: {why}"), (f, ln, e.value)
    whole = _lib_text()
    for text, why in (
        (whole[:-1], "state: no final newline"),
        (whole + "0\n", "state: 13 lines, not 12"),
        (whole[: -len("0\n")], "returns: missing"),
    ):
        with pytest.raises(SystemExit) as e:
            read_text(r, text, vec)
        assert str(e.value) == f"battery: {vec}: {why}"
    # no json number
    for f, ln, why in (("f", "7fc00000", "nan"), ("d", "fff0000000000000", "-inf")):
        with pytest.raises(SystemExit) as e:
            write_json(r, read_text(r, _lib_text(**{f: ln}), vec), vec)
        assert str(e.value) == f"battery: {vec}: {f}: {why} has no JSON number"

    # the vector's own keys
    v = load("{}", ', "lib_state_out": {}, "argv": [], "stdin": ""')
    assert (v["lib_state_in"], v["lib_state_out"]) == ({}, {})
    assert (v["stdout"], v["stderr"], v["ub"]) == ((False, ""), (False, ""), False)
    v = load("{}", ', "stdout": {"pattern": "a"}, "has_ub": "u"')
    assert (v["lib_state_out"], v["stdout"], v["why"]) == (None, (False, "a"), "u")
    for state, rest, why in (
        ("{}", ', "lib_state_out": {}, "stdin": "1"', "stdin in a library vector"),
        ("{}", ', "lib_state_out": {}, "argv": ["1"]', "argv in a library vector"),
        ("{}", "", "no lib_state_out"),
        ("null", ', "has_ub": ""', "no lib_state_in"),
        ("{}", ', "has_ub": "", "state": 1', "unknown key state"),
    ):
        with pytest.raises(SystemExit) as e:
            load(state, rest)
        assert str(e.value) == f"battery: {vec}: {why}"

    # a runner makes a library one, .json a vector
    for b, n, f in (
        ("B01_synthetic", "b_lib", "1.json"),
        ("B01_synthetic", "b_lib", "76.json.bak"),
        ("B01_synthetic", "b", "1.json"),
        ("B01_organic", "a_lib", "2.json"),
    ):
        d = tmp_path / "Public-Tests" / b / n
        (d / "test_vectors").mkdir(parents=True, exist_ok=True)
        (d / "test_vectors" / f).write_text("{}")
        if n != "b":
            (d / "runner" / "src").mkdir(parents=True, exist_ok=True)
            (d / "runner" / "src" / "main.rs").write_text(_LIB_EMPTY)
    got = [
        (n, os.path.basename(m), [os.path.basename(v) for v in vs])
        for n, m, vs in find_libs(str(tmp_path))
    ]
    assert got == [("b_lib", "main.rs", ["1.json"]), ("a_lib", "main.rs", ["2.json"])]


def test_lib_state_compare(tmp_path: Path) -> None:
    # bits, then cando2's rule, then the first other difference by its path
    from battery_lib import compare, read_runner, read_text

    p = tmp_path / "main.rs"
    p.write_text(_LIB_RS)
    r = read_runner(str(p), "t_lib")

    def cmp(want: dict[str, str], got: dict[str, str]) -> tuple[str, list]:
        a = read_text(r, _lib_text(**want), "t_lib/1.json")
        return compare(r, a, read_text(r, _lib_text(**got), "t_lib/1.json"))

    assert cmp({}, {}) == ("exact", [])
    floats = [
        # 1 and 8, 9 units in the last place above, 1e-6 between
        ("f", "3f800000", "3f800008", True),
        ("f", "3f800000", "3f800009", False),
        # 1e8 and 1, 2 units above, both within a relative 1e-6
        ("f", "4cbebc20", "4cbebc21", True),
        ("f", "4cbebc20", "4cbebc22", False),
        # 1 and 1.0000009, 1.0000011
        ("d", "3ff0000000000000", "3ff00000f1978771", True),
        ("d", "3ff0000000000000", "3ff0000127476ca6", False),
        # 1e6 and the next double, 1000000.5
        ("d", "412e848000000000", "412e848000000001", True),
        ("d", "412e848000000000", "412e848100000000", False),
        # 0 and 1e-7, 2e-6, -0
        ("d", "0000000000000000", "3e7ad7f29abcaf48", True),
        ("d", "0000000000000000", "3ec0c6f7a0b5ed8d", False),
        ("f", "00000000", "80000000", True),
        # infinity and the largest, two nans
        ("f", "7f800000", "7f7fffff", False),
        ("f", "7f800000", "ff800000", False),
        ("f", "7fc00000", "7fc00001", False),
        ("f", "7fc00000", "3f800000", False),
    ]
    for f, a, b, near in floats:
        for x, y in ((a, b), (b, a)):
            kind = "tolerance" if near else "differs"
            assert cmp({f: x}, {f: y}) == (kind, [(f, x, y)]), (f, x, y)
        assert cmp({f: a}, {f: a}) == ("exact", []), (f, a)
    others = [
        ("n", "7", "8", "n", "7", "8"),
        ("b", "1", "0", "b", "1", "0"),
        ("s", "1 61", "2 61 62", "s", "1 61", "2 61 62"),
        ("o", "0", "1 0", "o", "0", "1 0"),
        ("o", "1 3", "1 4", "o", "3", "4"),
        ("k", "0", "1", "k", "0", "1"),
        ("points", "0", "1 3f000000 1 2", "points", "0", "1 3f000000 1 2"),
        (
            "points",
            "2 3f000000 1 2 00000000 3 4",
            "2 3f000000 1 2 00000000 3 5",
            "points[1].tag[1]",
            "4",
            "5",
        ),
        # a float inside another value, no tolerance
        (
            "points",
            "2 3f000000 1 2 3f800000 3 4",
            "2 3f000000 1 2 3f800001 3 5",
            "points[1].x",
            "3f800000",
            "3f800001",
        ),
        ("grid", "1 -2 3 4", "1 -2 5 6", "grid[1][0]", "3", "5"),
    ]
    for f, a, b, at, x, y in others:
        assert cmp({f: a}, {f: b}) == ("differs", [(at, x, y)]), (f, a, b)
    # equal by ==, not by bits
    zero = "2 3f000000 1 2 80000000 3 4"
    near = [("f", "3f800000", "3f800001"), ("points[1].x", "00000000", "80000000")]
    got = {"f": "3f800001", "points": zero}
    assert cmp({}, got) == ("tolerance", near)
    # past a tolerated one
    assert cmp({}, {**got, "returns": "1"}) == ("differs", [("returns", "0", "1")])


def _lib_rs(state: str, sig: str, body: str) -> str:
    return (
        f'harness! {{ state: {{ {state} }}, library: "l", symbol: "go", '
        f'signature: unsafe extern "C" fn{sig}, fn run(&mut self) {{ {body} }} }}'
    )


# each argument form: the state, the signature, the run body, the c function,
# and runs as the state in, what the function prints, the state out
_LIB_FORMS = [
    (
        "c: c_char, h: u8, i: c_ushort, j: i16, n: c_int, u: c_uint, q: u64, "
        "r: c_ulonglong, z: usize, b: bool, f: f32, returns: c_double",
        "(c_char, u8, c_ushort, i16, c_int, c_uint, u64, c_ulonglong, usize, "
        "bool, f32, c_double) -> c_double",
        "self.returns = unsafe { (*SYMBOL)(self.c, self.h, self.i, self.j, self.n, "
        "self.u, self.q, self.r, self.z, self.b, self.f, self.returns,) };",
        "double go(char c, unsigned char h, unsigned short i, short j, int n, "
        "unsigned int u, unsigned long q, unsigned long long r, size_t z, _Bool b, "
        "float f, double d) {\n"
        '    printf("%d %d %d %d %d %u %lu ", c, h, i, j, n, u, q);\n'
        '    printf("%llu %zu %d %g\\n", r, z, b, f);\n'
        "    return d == 1 ? -0.0 : d;\n"
        "}\n",
        [
            (
                "-128\n255\n65535\n-32768\n-2147483648\n4294967295\n"
                "18446744073709551615\n18446744073709551614\n3\n1\n3fc00000\n"
                "3ff0000000000000\n",
                "-128 255 65535 -32768 -2147483648 4294967295 18446744073709551615 "
                "18446744073709551614 3 1 1.5\n",
                "-128\n255\n65535\n-32768\n-2147483648\n4294967295\n"
                "18446744073709551615\n18446744073709551614\n3\n1\n3fc00000\n"
                "8000000000000000\n",
            ),
            # a nan's payload
            (
                "0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n7fc00123\n7ff8000000000123\n",
                "0 0 0 0 0 0 0 0 0 0 nan\n",
                "0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n7fc00123\n7ff8000000000123\n",
            ),
        ],
    ),
    (
        "s: CString, t: CString",
        "(*const c_char, *mut c_char) -> c_int",
        "unsafe { (*SYMBOL)(self.s.as_ptr(), self.t.as_ptr() as *mut c_char) };",
        "int go(const char *s, char *t) {\n"
        '    printf("%s", s);\n'
        "    if (t[0]) t[0] = 0;\n"
        "    return 1;\n"
        "}\n",
        [
            ("2 61 e9\n3 62 63 64\n", "a\udce9", "2 61 e9\n3 00 63 64\n"),
            ("0\n0\n", "", "0\n0\n"),
            # the function's own line, and text with no final newline
            (
                "9 3d 3d 20 73 74 61 74 65 0a\n0\n",
                "== state\n",
                "9 3d 3d 20 73 74 61 74 65 0a\n0\n",
            ),
        ],
    ),
    (
        "s: CString",
        "(c_char)",
        "unsafe { (*SYMBOL)(self.s.as_bytes()[0] as c_char) }",
        'void go(char c) { printf("%d", c); }\n',
        [("2 e9 61\n", "-23", "2 e9 61\n"), ("0\n", None, "")],
    ),
    (
        "a: Vec<c_int>, d: Vec<f64>",
        "(*const c_int, *mut f64)",
        "unsafe { (*SYMBOL)(util::vec_as_ptr(&self.a), "
        "util::vec_as_mut_ptr(&mut self.d)) };",
        "void go(const int *a, double *d) {\n"
        '    printf("%d %d\\n", a ? a[0] : 0, d == NULL);\n'
        "    if (d) d[1] = a[1];\n"
        "}\n",
        [
            (
                "2 -7 2\n2 3ff0000000000000 0000000000000000\n",
                "-7 0\n",
                "2 -7 2\n2 3ff0000000000000 4000000000000000\n",
            ),
            ("0\n0\n", "0 1\n", "0\n0\n"),
        ],
    ),
    (
        "",
        "()",
        "unsafe { (*SYMBOL)() };",
        'void go(void) { puts("hi"); }\n',
        [("", "hi\n", "")],
    ),
]


def _lib_exe(
    d: Path, driver: str, header: str, src: str, build: int, decl: str = ""
) -> str:
    # driver with src, its function declared in header, by one of _BUILDS
    bname, cc, extra = _BUILDS[build]
    (d / bname).mkdir(parents=True)
    decl = decl or src.partition(" {")[0] + ";\n"
    (d / header).write_text(f"#include <stddef.h>\n{decl}")
    (d / "main.c").write_text(driver)
    (d / "go.c").write_text(f'#include <stdio.h>\n#include "{header}"\n{src}')
    exe = str(d / bname / "driver")
    _compile_one(cc[0], _BASE_FLAGS + extra, [str(d / "main.c"), str(d / "go.c")], exe)
    return exe


def test_lib_driver(tmp_path: Path) -> None:
    # each argument form's driver built by gcc and clang, and by gcc's
    # sanitizers, which see a leak and an access past a buffer's end
    from battery_lib import gen_driver, read_runner, split_state

    rs = tmp_path / "main.rs"

    def gen(state: str, sig: str, body: str) -> str | None:
        rs.write_text(_lib_rs(state, sig, body))
        return gen_driver(read_runner(str(rs), "t_lib"), "a/main.rs", ["go.h"])

    for i, (state, sig, body, src, runs) in enumerate(_LIB_FORMS):
        text = gen(state, sig, body)
        assert text and text.startswith("/* mirrors a/main.rs */\n"), state
        for b in range(3):
            exe = _lib_exe(tmp_path / f"{i}_{b}", text, "go.h", src, b)
            for inp, own, out in runs:
                rc, so, err, _ = _run_program(exe, [], inp)
                if own is None:
                    assert (rc, so) == (2, b""), (state, inp)
                    continue
                assert (rc, err) == (0, b""), (state, inp, err)
                want = own.encode("utf-8", "surrogateescape")
                assert split_state(so) == (want, out), (state, inp)
            # an input that ends early
            if state:
                assert _run_program(exe, [], "x")[:2] == (2, b""), state
    assert split_state(b"== state") == (b"== state", None)
    # one past the end of a string's zero byte and of a vec
    over = [
        (1, 'int go(const char *s, char *t) { printf("%d", s[3]); return *t; }\n'),
        (3, 'void go(const int *a, double *d) { printf("%d", a[2] + !d); }\n'),
    ]
    for i, src in over:
        state, sig, body, _, runs = _LIB_FORMS[i]
        text = gen(state, sig, body)
        assert text
        exe = _lib_exe(tmp_path / f"over{i}", text, "go.h", src, 2)
        rc, _, err, _ = _run_program(exe, [], runs[0][0])
        assert rc != 0 and b"heap-buffer-overflow" in err, state

    # no generated driver: another body, a form over another type, a field
    # the generator has no text for
    vec = "n: c_int, s: CString, v: Vec<c_int>, returns: c_int"
    call = "unsafe { (*SYMBOL)(self.n) };"
    assert gen(vec, "(c_int) -> c_int", call)
    assert gen(vec, "(c_int) -> c_int", f"self.returns = {call}")
    for body in (
        "",
        call * 2,
        f"if self.n > 0 {{ {call} }}",
        f"self.n = {call}",
        f"let x = {call}",
        f"self.n += 1; {call}",
        "unsafe { (*SYMBOL)(self.n + 1) };",
        "unsafe { (*SYMBOL)(self.n), (*SYMBOL)(self.n) };",
        "unsafe { (*SYMBOL)(self.n); (*SYMBOL)(self.n) };",
        "unsafe { (*SYMBOL)(&mut self.n) };",
        "unsafe { (*SYMBOL)(self.zz) };",
        "unsafe { (*SYMBOL)(self.s) };",
        "unsafe { (*SYMBOL)(self.v.as_ptr()) };",
        "unsafe { (*SYMBOL)(self.s.as_ptr() as *const c_char) };",
        "unsafe { (*SYMBOL)(self.s.as_bytes()[1] as c_char) };",
        "unsafe { (*SYMBOL)(self.s.as_bytes()[0]) };",
        "unsafe { (*SYMBOL)(util::vec_as_ptr(&self.s)) };",
        "unsafe { (*SYMBOL)(util::vec_as_ptr(&mut self.v)) };",
        "unsafe { (*SYMBOL)(util::vec_as_mut_ptr(&self.v)) };",
    ):
        assert gen(vec, "(c_int) -> c_int", body) is None, body
    assert gen("n: c_int", "(c_int) -> c_int", f"self.returns = {call}") is None
    for t in ("Option<c_int>", "[c_int; 2]", "Vec<CString>"):
        assert gen(f"n: c_int, o: {t}", "(c_int)", call) is None, t

    # the hand-written ones, on functions with the same declarations
    drivers = Path(_ROOT) / "bench" / "battery01" / "drivers"
    node = "struct ListNode { int value; struct ListNode *next; };\n"
    hand = [
        (
            "003_string_slicing_lib.c",
            "slicing.h",
            "int slice(char *, int *, int *);\n",
            "int slice(char *s, int *a, int *b) {\n"
            '    printf("%s %d %d\\n", s, a ? *a : -1, b ? *b : -1);\n'
            "    if (b) *b = 9;\n"
            "    return 5;\n"
            "}\n",
            [
                ("2 61 62\n0\n0\n7\n", "ab -1 -1\n", "2 61 62\n0\n0\n5\n"),
                ("0\n1 -3\n1 4\n7\n", " -3 4\n", "0\n1 -3\n1 9\n5\n"),
                ("1 61\n0\n1 0\n7\n", "a -1 0\n", "1 61\n0\n1 9\n5\n"),
            ],
        ),
        (
            "020_stack_linked_list_lib.c",
            "simplestruct.h",
            f"{node}int smallestValue(struct ListNode *);\n",
            "int smallestValue(struct ListNode *p) {\n"
            "    int n = 0;\n"
            '    for (; p; p = p->next, n++) printf("%d ", p->value);\n'
            "    return n;\n"
            "}\n",
            [
                ("3 5 -6 7\n0\n", "5 -6 7 ", "3 5 -6 7\n3\n"),
                ("0\n4\n", "", "0\n0\n"),
            ],
        ),
    ]
    for name, header, decl, src, runs in hand:
        text = (drivers / name).read_text()
        for b in range(3):
            exe = _lib_exe(tmp_path / f"{name}{b}", text, header, src, b, decl)
            for inp, own, out in runs:
                rc, so, err, _ = _run_program(exe, [], inp)
                assert (rc, err) == (0, b""), (name, inp, err)
                assert split_state(so) == (own.encode(), out), (name, inp)


def test_lib_native(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # the command over a fake corpus: each way a vector fails named, and
    # what stops it
    import battery_lib

    root, drivers = tmp_path / "corpus", tmp_path / "drivers"
    base = root / "Public-Tests" / "B01_synthetic"
    (root / "Public-Tests" / "B01_organic").mkdir(parents=True)
    drivers.mkdir()
    monkeypatch.setattr(battery_lib, "_DRIVERS", str(drivers))

    def run(*names: str) -> tuple[int, list[str], list[str]]:
        argv = ["battery_lib.py", "--root", str(root), *names]
        monkeypatch.setattr(sys, "argv", argv)
        code = 0
        try:
            battery_lib.main()
        except SystemExit as e:
            if isinstance(e.code, str):
                raise
            code = int(e.code or 0)
        o = capsys.readouterr()
        return code, o.out.splitlines(), o.err.splitlines()

    def stops(*names: str) -> str:
        with pytest.raises(SystemExit) as e:
            run(*names)
        return str(e.value)

    def case(name: str, rs: str, src: dict[str, str], vecs: dict[str, object]) -> Path:
        _battery_case(base, name, src, vecs)
        d = base / name
        (d / "runner" / "src").mkdir(parents=True)
        (d / "runner" / "src" / "main.rs").write_text(rs)
        (d / "test_case" / "include").mkdir()
        (d / "test_case" / "include" / "go.h").write_text(
            "float go(int n, char *s, float f);\n"
        )
        return d

    ran = tmp_path / "ran"
    src = (
        "#include <stdio.h>\n"
        "#include <stdlib.h>\n"
        '#include "go.h"\n'
        "float go(int n, char *s, float f) {\n"
        f'  if (n == 9) fclose(fopen("{ran}", "w"));\n'
        "  if (n == 8) abort();\n"
        "  if (n == 7) exit(3);\n"
        "  if (n == 6) s[0] = 0;\n"
        '  printf("n %d", n);\n'
        '  fprintf(stderr, "e %s\\n", s);\n'
        "  return f;\n"
        "}\n"
    )
    rs = _lib_rs(
        "n: c_int, s: CString, returns: f32",
        "(c_int, *mut c_char, f32) -> f32",
        "self.returns = unsafe { (*SYMBOL)(self.n, self.s.as_ptr() as *mut c_char, "
        "self.returns) };",
    )

    def vec(n: int, ret: float = 1, **over: object) -> dict[str, object]:
        st = {"n": n, "s": "a", "returns": 1.0}
        return {
            "lib_state_in": st,
            "lib_state_out": {**st, "returns": ret},
            "stdout": {"pattern": f"n {n}"},
            "stderr": {"pattern": "^e .\\n$", "is_regex": True},
            **over,
        }

    vecs: dict[str, object] = {
        "1.json": vec(1),
        "2.json": vec(2, ret=2),
        "3.json": vec(3, stdout={"pattern": "n 3\n"}),
        "4.json": vec(4, stderr={"pattern": "e b\n"}),
        "5.json": vec(5, rc=1),
        "6.json": vec(6, stderr={"pattern": "e \n"}),
        "7.json": vec(7, rc=3, stdout={"pattern": ""}, stderr={"pattern": ""}),
        "8.json": vec(8, stdout={"pattern": ""}, stderr={"pattern": ""}),
        "9.json": vec(9, has_ub="why"),
        # 1 and the next float
        "near.json": vec(0, ret=1.00000011920928955078125),
    }
    case("a_lib", rs, {"go.c": src}, vecs)
    case("b_lib", rs, {"go.c": src}, {"1.json": vec(1)})
    assert run("a_lib", "b_lib") == (
        1,
        [
            "a_lib: 1 exact, 1 within tolerance, 7 failing, 1 has_ub not run",
            "b_lib: 1 exact, 0 within tolerance, 0 failing, 0 has_ub not run",
        ],
        [
            "a_lib/2.json: failing: returns: 3f800000 not 40000000",
            "a_lib/3.json: failing: stdout",
            "a_lib/4.json: failing: stderr",
            "a_lib/5.json: failing: rc 0 not 1",
            "a_lib/6.json: failing: battery: a_lib/6.json: s: '00' is not a nonzero "
            "byte",
            "a_lib/7.json: failing: no == state line",
            "a_lib/8.json: failing: rc -6 not 0; no == state line",
            "a_lib/near.json: within tolerance: returns: 3f800000 not 3f800001",
        ],
    )
    assert not ran.exists()
    assert run("b_lib")[0] == 0

    # two files of one name, a driver's among them
    d = case("c_lib", rs, {"go.c": src}, {})
    (d / "test_case" / "include" / "go.c").write_text("")
    assert stops("c_lib") == "battery: c_lib: two files named go.c, in src and include"
    case("d_lib", rs, {"main.c": src}, {})
    why = "two files named main.c, in the driver and src"
    assert stops("d_lib") == f"battery: d_lib: {why}"
    # no build, an env, an unknown test case
    case("e_lib", rs, {"go.c": "int x = ;\n"}, {})
    assert stops("e_lib").startswith("battery: e_lib: compile failed (gcc")
    case("f_lib", rs, {"go.c": src}, {"1.json": vec(1, env={"A": "1"})})
    assert stops("f_lib") == "battery: f_lib/1.json: env in a library vector"
    assert stops("b_lib", "z_lib") == "battery: z_lib: no such library test case"
    # a run that is not a direct call, with no driver, then with one
    let = rs.replace("self.returns = unsafe", "let x = 1; self.returns = unsafe")
    case("g_lib", let, {"go.c": src}, {"1.json": vec(1)})
    why = "no driver, and run is not a direct call"
    assert stops("g_lib") == f"battery: g_lib: {why}"
    (drivers / "g_lib.c").write_text(
        '#include <stdio.h>\n#include "go.h"\n'
        'int main(void) { char s[] = "a"; go(1, s, 1);\n'
        '  printf("== state\\n1\\n1 61\\n3f800000\\n"); }\n'
    )
    line = "1 exact, 0 within tolerance, 0 failing, 0 has_ub not run"
    assert run("g_lib") == (0, [f"g_lib: {line}"], [])
    # a driver no test case needs
    for n, why in (
        ("b_lib.c", "a driver for a run that is a direct call"),
        ("z_lib.c", "a driver for no library test case"),
        ("g_lib.h", "a driver for no library test case"),
    ):
        (drivers / n).write_text("")
        assert stops("g_lib") == f"battery: {n}: {why}"
        (drivers / n).unlink()


# each shape the organic runners share: the items before the harness, the
# header, then as _LIB_FORMS
_LIB_PT = "state_member! { struct OutPt { x: f32, tag: [[u8; 2]; 3], n: InPt } }\n"
_LIB_SHAPES = {
    "array": (
        "type half = i16;\n",
        "int go(float *, const unsigned char *, short *, const short *);\n",
        "d: [c_float; 2], h: [u8; 3], z: [[half; 2]; 2], y: [[i16; 1]; 2], "
        "returns: c_int",
        "(*mut c_float, *const u8, *mut i16, *const half) -> c_int",
        "self.returns = unsafe { (*SYMBOL)(self.d.as_mut_ptr(), self.h.as_ptr(), "
        "self.z.as_mut_ptr() as *mut i16, self.y.as_ptr() as *const half) }",
        "int go(float *d, const unsigned char *h, short *z, const short *y) {\n"
        "    d[1] = -d[0];\n"
        "    z[3] = y[1];\n"
        "    return h[2];\n"
        "}\n",
        [
            (
                "3f800000 7fc00123\n1 2 255\n1 -2 3 4\n5 -32768\n0\n",
                "",
                "3f800000 bf800000\n1 2 255\n1 -2 3 -32768\n5 -32768\n255\n",
            )
        ],
    ),
    "addr": (
        "state_member! { struct InPt { a_b: u64, c: c_ulonglong } }\n" + _LIB_PT,
        "#include <stdint.h>\n"
        "struct in_pt { uint64_t ab; unsigned long long C; };\n"
        "typedef struct out_pt { float X; uint8_t tag[2 * (2 + 1)]; struct in_pt n; }\n"
        "    out_pt;\n"
        "void go(out_pt *, const out_pt *, struct out_pt *, uint8_t *, const void *);\n",
        "p: OutPt, q: OutPt, r: [[OutPt; 1]; 2], o: [u8; 2], v: [c_int; 2]",
        "(*mut OutPt, *const OutPt, *mut OutPt, *mut u8, *const c_void)",
        "unsafe { (*SYMBOL)(&raw mut self.p as *mut OutPt, "
        "&raw const self.q as *const OutPt, &mut self.r as *mut OutPt, "
        "&raw mut self.o as *mut u8, &raw const self.v as *const c_void,) };",
        "void go(out_pt *p, const out_pt *q, struct out_pt *r, uint8_t *o,\n"
        "        const void *v) {\n"
        "    p->X = q->X;\n"
        "    p->tag[5] = q->tag[0];\n"
        "    r[1].n.C = q->n.ab;\n"
        "    o[1] = 9;\n"
        '    printf("%d\\n", ((const int *)v)[1]);\n'
        "}\n",
        [
            (
                "00000000 1 2 3 4 5 6 7 8\n40000000 9 0 0 0 0 0 18446744073709551615 1\n"
                "00000000 0 0 0 0 0 0 0 0 00000000 0 0 0 0 0 0 0 0\n1 2\n-3 -4\n",
                "-4\n",
                "40000000 1 2 3 4 5 9 7 8\n40000000 9 0 0 0 0 0 18446744073709551615 1\n"
                "00000000 0 0 0 0 0 0 0 0 "
                "00000000 0 0 0 0 0 0 0 18446744073709551615\n1 9\n-3 -4\n",
            )
        ],
    ),
    "by value": (
        "state_member! { #[derive(Copy)] struct Vec2 { x: c_double, y: c_char } }\n",
        "typedef struct { double X; char Y; } vec_2;\nvec_2 go(vec_2, int, vec_2);\n",
        "a: Vec2, n: c_int, b: Vec2, returns: Vec2",
        "(Vec2, c_int, Vec2) -> Vec2",
        "self.returns = unsafe { (*SYMBOL)(self.a, self.n, self.b) };",
        "vec_2 go(vec_2 a, int n, vec_2 b) {\n"
        "    b.Y = (char)(a.Y - n);\n"
        "    a.Y = 0;\n"
        "    return b;\n"
        "}\n",
        [
            (
                "3ff0000000000000 1\n2\n8000000000000000 7\n0000000000000000 0\n",
                "",
                "3ff0000000000000 1\n2\n8000000000000000 7\n8000000000000000 -1\n",
            )
        ],
    ),
    "built": (
        "state_member! { struct Px { r: u8, g: u8 } }\n"
        "#[repr(C)] struct ImgT { w: c_int, px: *const Px, buf: *mut u8, k: f64 }\n",
        "typedef struct { unsigned char r, g; } px;\n"
        "typedef struct { int w; px *px; unsigned char *buf; double k; } img_t;\n"
        "int go(img_t *, int);\n",
        "w: c_int, p: [Px; 2], b: Vec<u8>, k: f64, returns: c_int",
        "(*mut ImgT, c_int) -> c_int",
        "let mut s = ImgT { w: self.w, px: &raw const self.p as *const Px, "
        "buf: util::vec_as_mut_ptr(&mut self.b), k: self.k, }; "
        "self.returns = unsafe { (*SYMBOL)(&raw mut s as *mut ImgT, self.w) }; "
        "self.w = s.w; self.k = s.k;",
        "int go(img_t *s, int n) {\n"
        "    s->px[1].g = s->px[0].r;\n"
        "    if (s->buf) s->buf[1] = 8;\n"
        "    s->w = n + 1;\n"
        "    s->k = -s->k;\n"
        "    return s->buf == NULL;\n"
        "}\n",
        [
            (
                "3\n1 2 3 4\n2 5 6\n3ff0000000000000\n7\n",
                "",
                "4\n1 2 3 1\n2 5 8\nbff0000000000000\n0\n",
            ),
            # an empty vec, a null member
            (
                "-1\n1 2 3 4\n0\n0000000000000000\n7\n",
                "",
                "0\n1 2 3 1\n0\n8000000000000000\n1\n",
            ),
        ],
    ),
    "zeroed": (
        "",
        "void go(float *, const float *, int);\n",
        "d: Vec<c_float>, s: Vec<f32>, n: c_int",
        "(*mut c_float, *const f32, c_int)",
        "self.d = vec![0.0; self.n as usize]; unsafe { (*SYMBOL)("
        "util::vec_as_mut_ptr(&mut self.d), util::vec_as_ptr(&self.s), self.n) }",
        "void go(float *d, const float *s, int n) {\n"
        '    printf("%d %d", d == NULL, s == NULL);\n'
        "    if (n > 1) d[1] = s[0];\n"
        "}\n",
        [
            # what the vec held is gone
            (
                "1 3f800000\n1 40000000\n3\n",
                "0 0",
                "3 00000000 40000000 00000000\n1 40000000\n3\n",
            ),
            ("2 3f800000 3f800000\n0\n0\n", "1 1", "0\n0\n0\n"),
            # no such length
            ("0\n0\n-1\n", None, ""),
        ],
    ),
    "zeroed, scaled": (
        "",
        "void go(short *, int);\n",
        "d: Vec<i16>, n: c_int",
        "(*mut i16, c_int)",
        "self.d = vec![0; (self.n as usize) * 2 + 1]; "
        "unsafe { (*SYMBOL)(util::vec_as_mut_ptr(&mut self.d), self.n) }",
        "void go(short *d, int n) { d[2 * n] = -5; }\n",
        [("0\n1\n", "", "3 0 0 -5\n1\n"), ("0\n0\n", "", "1 -5\n0\n")],
    ),
}


def _lib_case(d: Path, rs: str, header: str) -> Path:
    # a test case's runner and header, and no c
    main = d / "runner" / "src" / "main.rs"
    main.parent.mkdir(parents=True, exist_ok=True)
    main.write_text(rs)
    inc = d / "test_case" / "include"
    inc.mkdir(parents=True, exist_ok=True)
    (inc / "go.h").write_text(header)
    return main


def _lib_gen(d: Path, rs: str, header: str) -> str | None:
    from battery_lib import gen_driver, read_runner, read_structs

    main = str(_lib_case(d, rs, header))
    r = read_runner(main, "t_lib")
    return gen_driver(r, "a/main.rs", ["go.h"], read_structs(r, main, "t_lib"))


def test_lib_driver_shapes(tmp_path: Path) -> None:
    # each shared shape's driver built by gcc and clang, and by gcc's
    # sanitizers, and what the function writes through each pointer seen
    from battery_lib import split_state

    for i, (shape, v) in enumerate(_LIB_SHAPES.items()):
        items, header, state, sig, body, src, runs = v
        text = _lib_gen(tmp_path / f"c{i}", items + _lib_rs(state, sig, body), header)
        assert text, shape
        for b in range(3):
            exe = _lib_exe(tmp_path / f"{i}_{b}", text, "go.h", src, b, header)
            for inp, own, out in runs:
                # the sanitizer stops on the length itself
                if own is None and b == 2:
                    continue
                rc, so, err, _ = _run_program(exe, [], inp)
                if own is None:
                    assert (rc, so) == (2, b""), (shape, inp)
                    continue
                assert (rc, err) == (0, b""), (shape, inp, err)
                assert split_state(so) == (own.encode(), out), (shape, inp)
            assert _run_program(exe, [], "x")[:2] == (2, b""), shape
    # one past the end of a fixed array
    items, header, state, sig, body, _, runs = _LIB_SHAPES["array"]
    text = _lib_gen(tmp_path / "c", items + _lib_rs(state, sig, body), header)
    assert text
    src = (
        "int go(float *d, const unsigned char *h, short *z, const short *y) {\n"
        "    return z[4] + y[0] + h[0] + (int)d[0];\n"
        "}\n"
    )
    exe = _lib_exe(tmp_path / "over", text, "go.h", src, 2, header)
    rc, _, err, _ = _run_program(exe, [], runs[0][0])
    assert rc != 0 and b"stack-buffer-overflow" in err


def test_lib_driver_refused(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # one token from each shape, no generated driver; a struct that is not the
    # header's, refused by the test case's name
    import battery_lib

    bodies = {
        "array": [
            ("self.d.as_mut_ptr()", "self.d.as_mut_slice()"),
            ("self.d.as_mut_ptr()", "self.d.as_mut_ptr() as *const c_float"),
            ("self.d.as_mut_ptr()", "self.d.as_mut_ptr().add(1)"),
            ("self.d.as_mut_ptr()", "self.d"),
            ("self.h.as_ptr()", "self.h.as_ptr() as *const c_char"),
            ("self.h.as_ptr()", "&self.h"),
            ("self.h.as_ptr()", "self.returns.as_ptr()"),
            ("as *mut i16", "as *mut u16"),
            ("as *mut i16", "as *const i16"),
            # a pointer to a row
            ("self.z.as_mut_ptr() as *mut i16", "self.z.as_mut_ptr()"),
        ],
        "addr": [
            ("&raw mut self.p as *mut OutPt", "&raw mut self.p"),
            ("&raw mut self.p", "&raw const self.p"),
            ("&raw mut self.p", "&self.p"),
            ("&raw mut self.p", "&raw mut self.p.n"),
            ("self.p as *mut OutPt", "self.p as *mut InPt"),
            ("self.q as *const OutPt", "self.q as *mut OutPt"),
            ("self.o as *mut u8", "self.o as *mut c_char"),
            ("self.o as *mut u8", "self.zz as *mut u8"),
        ],
        "by value": [
            ("self.a,", "self.a.x,"),
            ("self.n", "&raw mut self.n as *mut c_int"),
            ("self.returns =", "self.b ="),
        ],
        "built": [
            ("let mut s", "let s"),
            ("let mut s", "let mut t"),
            ("= ImgT {", "= Px {"),
            ("w: self.w, ", ""),
            ("w: self.w,", "w: 0,"),
            ("w: self.w,", "v: self.w,"),
            ("k: self.k,", "k: self.k, k: self.k,"),
            ("&raw mut s as *mut ImgT", "&raw const s as *const ImgT"),
            ("&raw mut s as *mut ImgT", "&raw mut s as *mut Px"),
            ("&raw mut s as *mut ImgT", "self.w"),
            ("self.w = s.w;", "self.w = s.k;"),
            ("self.w = s.w;", "self.w = t.w;"),
            ("self.w = s.w;", "self.w += s.w;"),
            ("self.w = s.w;", "self.w = s.w + 1;"),
            ("self.w = s.w;", "self.b = s.buf;"),
        ],
        "zeroed": [
            ("self.d = vec!", "self.s[0] = vec!"),
            ("0.0;", "1.0;"),
            ("0.0;", "0;"),
            ("self.n as usize", "self.n"),
            ("self.n as usize", "self.n as u32"),
            ("self.n as usize", "self.s as usize"),
            ("self.n as usize", "4"),
            ("self.d = vec!", "self.n = vec!"),
            ("unsafe {", "self.s = vec![0.0; self.n as usize]; unsafe {"),
        ],
        "zeroed, scaled": [
            ("vec![0;", "vec![0.0;"),
            ("(self.n as usize) * 2", "(self.n as usize * 2"),
            ("* 2 + 1", "+ 1 * 2"),
            ("* 2 + 1", "* 2 - 1"),
            ("* 2 + 1", "* 02 + 1"),
            ("* 2 + 1", "* self.n as usize"),
        ],
    }
    assert bodies.keys() == _LIB_SHAPES.keys()
    d = tmp_path / "one"
    for shape, subs in bodies.items():
        items, header, state, sig, body, _, _ = _LIB_SHAPES[shape]
        for a, b in subs:
            assert a in body, (shape, a)
            rs = items + _lib_rs(state, sig, body.replace(a, b, 1))
            assert _lib_gen(d, rs, header) is None, (shape, a, b)
    # a shape only one runner has, or none: an option, an enumeration, a vec
    # of structs; a struct the call does not take
    items, header, _, _, _, _, _ = _LIB_SHAPES["by value"]
    items += "state_member! { #[derive(Copy)] enum E { One } }\n"
    call = "unsafe { (*SYMBOL)(self.a, self.n, self.a) };"
    for f, arg in (
        ("o: c_int", "self.o"),
        ("o: Option<c_int>", "self.o"),
        ("o: Option<c_int>", "self.n"),
        ("o: E", "self.o"),
        ("o: E", "self.n"),
        ("o: Vec<Vec2>", "util::vec_as_ptr(&self.o)"),
        ("o: Vec2", "self.n"),
    ):
        st = f"a: Vec2, n: c_int, {f}"
        rs = items + _lib_rs(st, "(Vec2, c_int, Vec2)", call.replace("self.n", arg))
        assert (_lib_gen(d, rs, header) is None) == (f != "o: c_int"), (f, arg)

    # the header's struct changed
    root = tmp_path / "corpus"
    base = root / "Public-Tests" / "B01_synthetic"
    (root / "Public-Tests" / "B01_organic").mkdir(parents=True)
    main = str(base / "h_lib" / "runner" / "src" / "main.rs")

    def build(shape: str, header: str) -> str:
        items, _, state, sig, body, _, _ = _LIB_SHAPES[shape]
        _lib_case(base / "h_lib", items + _lib_rs(state, sig, body), header)
        with pytest.raises(SystemExit) as e, tempfile.TemporaryDirectory() as td:
            battery_lib.build_lib(str(root), "h_lib", main, td)
        return str(e.value)

    for shape, a, b, s in (
        ("addr", "uint64_t ab; unsigned long long C;", "uint64_t ab;", "InPt"),
        ("addr", "long long C;", "long long C; int z;", "InPt"),
        (
            "addr",
            "uint64_t ab; unsigned long long C;",
            "unsigned long long C; uint64_t ab;",
            "InPt",
        ),
        ("addr", "uint64_t ab;", "int64_t ab;", "InPt"),
        ("addr", "uint64_t ab;", "uint64_t ba;", "InPt"),
        ("addr", "unsigned long long C;", "unsigned long C;", "InPt"),
        ("addr", "unsigned long long C;", "unsigned long long C : 9;", "InPt"),
        ("addr", "struct in_pt", "union in_pt", "InPt"),
        ("addr", "2 * (2 + 1)", "2 * (2 + 2)", "OutPt"),
        ("addr", "2 * (2 + 1)", "12 / 2", "OutPt"),
        ("addr", "tag[2 * (2 + 1)]", "tag[2][3]", "OutPt"),
        ("addr", "struct in_pt n;", "struct in_pt *n;", "OutPt"),
        ("by value", "} vec_2;", "} vec_3;\ntypedef int vec_2;", "Vec2"),
        ("built", "px *px;", "int *px;", "ImgT"),
        ("built", "px *px;", "px px;", "ImgT"),
    ):
        header = _LIB_SHAPES[shape][1]
        assert a in header, a
        why = f"no driver, and struct {s} is not the header's"
        got = build(shape, header.replace(a, b))
        assert got == f"battery: h_lib: {why}", (a, b)
    assert build("addr", "int x = ;\n").startswith("battery: h_lib: go.h: ")

    # a hand-written driver, needed then and not with the header's struct
    drivers = tmp_path / "drivers"
    drivers.mkdir()
    (drivers / "h_lib.c").write_text("")
    monkeypatch.setattr(battery_lib, "_DRIVERS", str(drivers))
    items, header, state, sig, body, _, _ = _LIB_SHAPES["by value"]
    rs = items + _lib_rs(state, sig, body)
    _lib_case(base / "h_lib", rs, header.replace("char Y", "int Y"))
    battery_lib.check_drivers(str(root))
    _lib_case(base / "h_lib", rs, header)
    with pytest.raises(SystemExit) as e:
        battery_lib.check_drivers(str(root))
    assert str(e.value) == "battery: h_lib.c: a driver for a run that is a direct call"


def test_lib_drivers_named() -> None:
    # each committed driver names its own test case's runner, and has no
    # line of the corpus's notices
    d = Path(_ROOT) / "bench" / "battery01" / "drivers"
    files = sorted(os.listdir(d))
    assert files
    for f in files:
        assert f.endswith("_lib.c"), f
        text = (d / f).read_text()
        want = [
            f"/* mirrors Public-Tests/{b}/{f.removesuffix('.c')}/runner/src/main.rs */"
            for b in ("B01_synthetic", "B01_organic")
        ]
        assert text.splitlines()[0] in want, f
        for w in ("\u00a9", "copyright", "license"):
            assert w not in text.lower(), (f, w)


def test_lib_run_all(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # every test case of both sets run, and the results file: its text, a
    # second run, --check, and what is refused
    import battery_lib

    root, drivers, out = tmp_path / "corpus", tmp_path / "drivers", tmp_path / "r.md"
    tests = root / "Public-Tests"
    drivers.mkdir()
    monkeypatch.setattr(battery_lib, "_DRIVERS", str(drivers))
    monkeypatch.setattr(battery_lib, "_OUT", str(out))

    def run(*args: str) -> tuple[int, str, list[str]]:
        argv = ["battery_lib.py", "--root", str(root), *args]
        monkeypatch.setattr(sys, "argv", argv)
        code = 0
        try:
            battery_lib.main()
        except SystemExit as e:
            if isinstance(e.code, str):
                raise
            code = int(e.code or 0)
        o = capsys.readouterr()
        return code, o.out, o.err.splitlines()

    def stops(*args: str) -> str:
        with pytest.raises(SystemExit) as e:
            run(*args)
        capsys.readouterr()
        return str(e.value)

    rs = _lib_rs(
        "n: c_int, x: f32, returns: f32",
        "(c_int, f32) -> f32",
        "self.returns = unsafe { (*SYMBOL)(self.n, self.x) };",
    )

    def vec(ret: float, **over: object) -> dict[str, object]:
        st = {"n": 1, "x": 0.5, "returns": 0}
        return {"lib_state_in": st, "lib_state_out": {**st, "returns": ret}, **over}

    def case(b: str, name: str, text: str, vecs: dict[str, object]) -> None:
        src = '#include "go.h"\nfloat go(int n, float x) { return n + x; }\n'
        _battery_case(tests / b, name, {"go.c": src}, vecs)
        _lib_case(tests / b / name, text, "float go(int n, float x);\n")

    # 1.5 and the next float
    near = vec(1.50000011920928955078125)
    vecs: dict[str, object] = {"1.json": vec(1.5), "2.json": near, "3.json": near}
    case("B01_organic", "a_lib", rs, {**vecs, "4.json": vec(9, has_ub="why")})
    case("B01_synthetic", "b_lib", rs, {"1.json": vec(1.5)})
    own = rs.replace("self.returns = unsafe", "let x = 1; self.returns = unsafe")
    case("B01_organic", "c_lib", own, {"1.json": vec(1.5)})
    case("B01_organic", "d_lib", rs, {})
    # a test case with no driver, and no file written
    monkeypatch.setattr(battery_lib, "_EXPECT", ((1, 3), 1))
    why = "battery: c_lib: no driver, and run is not a direct call"
    assert stops() == why and not out.exists()
    (drivers / "c_lib.c").write_text(
        '#include <stdio.h>\n#include "go.h"\n'
        "int main(void) { if (go(1, 0.5f) != 1.5f) return 1;\n"
        '  printf("== state\\n1\\n3f000000\\n3fc00000\\n"); }\n'
    )
    # another number of test cases in either set, or of has_ub vectors
    for exp in (((2, 3), 1), ((1, 2), 1), ((3, 1), 1), ((1, 3), 2)):
        monkeypatch.setattr(battery_lib, "_EXPECT", exp)
        why = f"test cases by set and has_ub vectors ((1, 3), 1), not {exp}"
        assert stops() == stops("--check") == f"battery: {why}"
    assert not out.exists()
    monkeypatch.setattr(battery_lib, "_EXPECT", ((1, 3), 1))

    err = [
        f"a_lib/{n}.json: within tolerance: returns: 3fc00000 not 3fc00001"
        for n in (2, 3)
    ]
    assert run() == (0, "", err)
    text = out.read_text()
    assert text.splitlines() == [
        "# Battery 01 of the public test corpus: library vectors, natively",
        "",
        "commit: none (--root)",
        "",
        "## Summary",
        "",
        "- test cases: 4",
        "- vectors: 6",
        "- has_ub vectors, not run: 1",
        "- exact: 3/5 (60.0%)",
        "- within tolerance: 2/5 (40.0%)",
        "- failing: 0/5 (0.0%)",
        "",
        "## Test cases",
        "",
        "| test case | set | driver | vectors | has_ub | exact | within tolerance "
        "| failing |",
        "|---|---|---|---|---|---|---|---|",
        "| a_lib | B01_organic | generated | 4 | 1 | 1 | 2 | 0 |",
        "| b_lib | B01_synthetic | generated | 1 | 0 | 1 | 0 | 0 |",
        "| c_lib | B01_organic | hand-written | 1 | 0 | 1 | 0 | 0 |",
        "| d_lib | B01_organic | generated | 0 | 0 | 0 | 0 | 0 |",
        "",
        "## Within tolerance, not exact",
        "",
        "| test case | vector | field | gcc build's bits | vector's bits |",
        "|---|---|---|---|---|",
        "| a_lib | 2.json | returns | 3fc00000 | 3fc00001 |",
        "| a_lib | 3.json | returns | 3fc00000 | 3fc00001 |",
    ]
    assert run()[0] == 0 and out.read_text() == text
    assert run("--check") == (0, "", err)
    # one byte changed, then no file; neither written
    bad = text.replace("exact: 3", "exact: 4")
    out.write_text(bad)
    code, diff, _ = run("--check")
    assert code == 1 and out.read_text() == bad
    assert "-- exact: 4/5 (60.0%)\n+- exact: 3/5 (60.0%)\n" in diff
    out.unlink()
    assert run("--check")[0] == 1 and not out.exists()
    # test cases named write nothing, and are not all of them
    line = "b_lib: 1 exact, 0 within tolerance, 0 failing, 0 has_ub not run\n"
    assert run("b_lib") == (0, line, []) and not out.exists()
    assert run("--check", "b_lib")[0] == 2

    # a vector that fails is in the file, and --check on that file still fails
    f = tests / "B01_synthetic" / "b_lib" / "test_vectors" / "1.json"
    f.write_text(json.dumps(vec(2, rc=1)))
    why = "rc 0 not 1; returns: 3fc00000 not 40000000"
    code, _, got = run()
    assert code == 1 and got[-1] == f"b_lib/1.json: failing: {why}"
    lines = out.read_text().splitlines()
    assert "- failing: 1/5 (20.0%)" in lines
    assert "| b_lib | B01_synthetic | generated | 1 | 0 | 0 | 0 | 1 |" in lines
    assert lines[-5] == "## Failing"
    assert lines[-1] == f"| b_lib | 1.json | {why} |"
    assert run("--check")[:2] == (1, "")


def test_lib_results() -> None:
    # the committed library results agree with themselves, the pinned commit
    # and the committed drivers
    import re

    from battery import _frac

    d = os.path.join(_ROOT, "bench", "battery01")
    with open(os.path.join(d, "lib-results.md")) as f:
        lines = f.read().splitlines()
    with open(os.path.join(_ROOT, "scripts", "fetch_battery.sh")) as f:
        pin = re.search(r"^commit=(\w+)$", f.read(), re.M)
    assert pin and f"commit: {pin.group(1)}" in lines

    def table(head: str) -> list[list[str]]:
        rows = []
        for ln in lines[lines.index(head) + 4 :]:
            if not ln.startswith("|"):
                break
            rows.append([c.strip() for c in ln.split("|")[1:-1]])
        return rows

    rows = table("## Test cases")
    assert [r[0] for r in rows] == sorted({r[0] for r in rows})
    sets = [r[1] for r in rows]
    assert (sets.count("B01_synthetic"), sets.count("B01_organic")) == (42, 38)
    assert len(rows) == 80
    vecs, ub, exact, near, fails = (sum(int(r[i]) for r in rows) for i in range(3, 8))
    for r in rows:
        assert int(r[3]) == sum(int(c) for c in r[4:]), r[0]
    assert fails == 0 and "## Failing" not in lines
    i = lines.index("## Summary")
    assert lines[i + 2 : i + 8] == [
        "- test cases: 80",
        f"- vectors: {vecs}",
        f"- has_ub vectors, not run: {ub}",
        f"- exact: {_frac(exact, vecs - ub)}",
        f"- within tolerance: {_frac(near, vecs - ub)}",
        f"- failing: {_frac(0, vecs - ub)}",
    ]
    # a row at least for each vector within the tolerance
    tol = {(r[0], r[1]) for r in table("## Within tolerance, not exact")}
    assert len(tol) == near
    own = {f"{r[0]}.c" for r in rows if r[2] == "hand-written"}
    assert own == set(os.listdir(os.path.join(d, "drivers")))
    assert {r[2] for r in rows} == {"hand-written", "generated"}


_SUM_RS = _lib_rs(
    "n: c_int, x: f32, returns: f32",
    "(c_int, f32) -> f32",
    "self.returns = unsafe { (*SYMBOL)(self.n, self.x) };",
)


def _sum_case(base: Path, name: str, body: str, vecs: dict[str, object]) -> None:
    # a library test case whose go(n, x) has the body
    src = f'#include "go.h"\n{body}'
    _battery_case(base, name, {"go.c": src}, vecs)
    _lib_case(base / name, _SUM_RS, "float go(int n, float x);\n")


def _sum_vec(n: int, ret: float, **over: object) -> dict[str, object]:
    st = {"n": n, "x": 0.5, "returns": 0}
    return {"lib_state_in": st, "lib_state_out": {**st, "returns": ret}, **over}


_SUM = "float go(int n, float x) {\n  return (float)n + x;\n}\n"
# the sum leaves int's range, its value not used
_SUM_OVER = (
    "float go(int n, float x) {\n"
    "  int y = n + 1;\n"
    "  return x + (float)(y & 0);\n"
    "}\n"
)


def test_lib_outcomes(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # every outcome on a fake corpus, and outputs altered from gcc's
    import battery
    import battery_lib
    from battery_lib import compare, find_libs, read_runner, read_text, sem_diffs

    tests = tmp_path / "Public-Tests"
    base = tests / "B01_synthetic"
    (tests / "B01_organic").mkdir(parents=True)
    top, ub = 2147483647, {"has_ub": "Overflow", "note": "top"}
    # 1.5 and the next float
    near = 1.50000011920928955078125
    both = {"1.json": _sum_vec(1, 1.5), "2.json": _sum_vec(1, near)}
    _sum_case(base, "a_lib", _SUM, {**both, "3.json": _sum_vec(1, 2, rc=1)})
    fenv = f"#include <fenv.h>\n{_SUM}"
    _sum_case(
        base,
        "b_lib",
        fenv,
        {"1.json": _sum_vec(1, 1.5), "2.json": _sum_vec(1, 1, **ub)},
    )
    oob = "static float a[2];\nfloat go(int n, float x) {\n  return a[n] + x;\n}\n"
    _sum_case(base, "c_lib", oob, {"1.json": _sum_vec(2, 0.5)})
    loop = (
        "float go(int n, float x) {\n"
        "  for (int i = 0; i < n; i++) x += 1;\n"
        "  return x;\n"
        "}\n"
    )
    _sum_case(base, "d_lib", loop, {"1.json": _sum_vec(5000, 5000.5)})
    over = {"1.json": _sum_vec(top, 0.5, **ub), "2.json": _sum_vec(1, 0.5, has_ub=True)}
    _sum_case(base, "e_lib", _SUM_OVER, {**over, "3.json": _sum_vec(top, 0.5)})
    _sum_case(base, "f_lib", _SUM, {})
    # an object past the 16 MiB limit
    big = f"char big[17000000];\n{_SUM}"
    _sum_case(base, "g_lib", big, {"1.json": _sum_vec(1, 1.5)})

    runs = []
    crun = battery._run

    def counted(src: str, v: dict, fuel: int, name: str) -> dict:
        runs.append((name, v["ub"]))
        return crun(src, v, fuel, name)

    monkeypatch.setattr(battery, "_run", counted)
    rows = {}
    for n, rs, vs in find_libs(str(tmp_path)):
        for r in battery_lib.run_lib(str(tmp_path), n, rs, vs, 2000)[1]:
            rows[f"{r['case']}/{r['vec']}"] = r
    rej = "RejectUnsupported(include <fenv.h>)"
    lost = "rc 0 not 1, returns: 3fc00000 not 40000000"
    # the outcome, its detail, the explanation, then the ub report's columns
    want = {
        "a_lib/1.json": ("pass", "", "", "no trap", "", ""),
        "a_lib/2.json": ("pass", "", "", "no trap", "", ""),
        "a_lib/3.json": ("fail", lost, "unexplained", "no trap", "", ""),
        "b_lib/1.json": ("rejected", rej, "", f"rejected: {rej}", "", ""),
        "b_lib/2.json": ("rejected", rej, "", f"rejected: {rej}", "", ""),
        "c_lib/1.json": (
            "trapped",
            "indexOOB, J.2 49, at go.c:4:3",
            "unexplained",
            "indexOOB",
            "49",
            "go.c:4:3",
        ),
        "d_lib/1.json": ("out of fuel", None, "unexplained", "out of fuel", "", ""),
        "e_lib/1.json": (
            "has_ub",
            "signedOverflow",
            "",
            "signedOverflow",
            "36",
            "go.c:3:7",
        ),
        "e_lib/2.json": ("has_ub", "no trap", "", "no trap", "", ""),
        "e_lib/3.json": ("pass", "", "", "signedOverflow", "36", "go.c:3:7"),
        "f_lib/": ("no vectors", "", "", "", "", ""),
        "g_lib/1.json": (
            "resource (memory)",
            "",
            "unexplained",
            "resource (memory)",
            "",
            "",
        ),
    }
    assert rows.keys() == want.keys()
    for k, w in want.items():
        r = rows[k]
        got = [r[c] for c in ("outcome", "detail", "expl", "ubres", "j2", "loc")]
        if w[1] is None:
            assert got.pop(1).startswith("at go.c:3:"), k
            w = w[:1] + w[2:]
        assert got == list(w), k
    assert [k for k, r in rows.items() if r["unmarked"]] == ["e_lib/3.json"]
    assert (rows["e_lib/1.json"]["why"], rows["e_lib/1.json"]["note"]) == (
        "Overflow",
        "top",
    )
    assert rows["d_lib/1.json"]["steps"] == "2000"
    # a rejection is the test case's, and a mode each
    assert [x for x in runs if x[0][0] in "be"] == [
        ("b_lib/1.json", False),
        ("e_lib/1.json", True),
        ("e_lib/2.json", True),
        ("e_lib/3.json", False),
        ("e_lib/3.json", True),
    ]

    # the vector's own value, inside the tolerance, where gcc gives another
    r = read_runner(str(base / "a_lib" / "runner" / "src" / "main.rs"), "a_lib")
    v1, v2 = (
        battery_lib.load_lib_vector(
            str(base / "a_lib" / "test_vectors" / f"{i}.json"), "a_lib"
        )
        for i in (1, 2)
    )
    gcc = 0, b"== state\n1\n3f000000\n3fc00000\n", b"", False
    one = gcc[1].replace(b"3fc00000", b"3fc00001")
    texts = [x.decode().partition("\n")[2] for x in (gcc[1], one)]
    vals = [read_text(r, x, "a_lib") for x in texts]
    assert compare(r, *vals)[0] == "tolerance"
    bits = "returns: 3fc00001 not gcc's 3fc00000"
    none = "battery: a_lib: returns: '3fc0' is not 8 hexadecimal digits"
    assert sem_diffs(r, v2, "a_lib", (0, one, b"", False), gcc) == [bits]
    for sem, diff in (
        (gcc, []),
        ((1, gcc[1], b"", False), ["rc 1 not 0", "rc 1 not gcc's 0"]),
        ((0, b"x" + gcc[1], b"", False), ["stdout", "stdout not gcc's"]),
        ((0, gcc[1], b"x", False), ["stderr", "stderr not gcc's"]),
        ((0, b"", b"", False), ["no == state line", "state not gcc's"]),
        (
            (0, gcc[1].replace(b"3fc00000", b"3fc0"), b"", False),
            [none, "state not gcc's"],
        ),
    ):
        assert sem_diffs(r, v1, "a_lib", sem, gcc) == diff, sem
    late = sem_diffs(r, v1, "a_lib", gcc, (*gcc[:3], True))
    assert late == ["gcc's run times out"]


def test_lib_explain(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # battery.py's command over both parts of a fake checkout: each vector's
    # explanation, and --check
    import battery
    import battery_lib

    root = tmp_path / "corpus"
    base = root / "Public-Tests" / "B01_synthetic"
    (root / "Public-Tests" / "B01_organic").mkdir(parents=True)
    ok = "int main(void) { return 0; }\n"
    _battery_case(base, "a_exe", {"main.c": ok}, {"1.json": {}})
    bad: dict[str, object] = {f"{i}.json": _sum_vec(1, 2) for i in "1234"}
    _sum_case(base, "b_lib", _SUM, {**bad, "5.json": _sum_vec(1, 1.5)})
    marked = {f"{i}.json": _sum_vec(1, 0.5, has_ub=True) for i in "12"}
    trap = {"3.json": _sum_vec(2147483647, 0.5, has_ub=True)}
    _sum_case(base, "c_lib", _SUM_OVER, {**marked, **trap})

    def d(i: str) -> dict[str, str]:
        return {"kind": "divergence", "cause": "c" + i, "id": i}

    causes = {
        "b_lib/1.json": d("D1"),
        # 2 has none
        "b_lib/3.json": d("D9"),
        "b_lib/4.json": {"kind": "compilers", "cause": "x"},
        "b_lib/5.json": d("D1"),
        "c_lib/1.json": d("D2"),
        "c_lib/3.json": d("D2"),
        "c_lib/9.json": d("D1"),
    }
    cf, lf, df = tmp_path / "c.json", tmp_path / "lib-c.json", tmp_path / "semantics.md"
    out, lout = tmp_path / "results.md", tmp_path / "lib-results.md"
    cf.write_text("{}")
    lf.write_text(json.dumps(causes))
    # D9 under the other heading only
    df.write_text(
        "### Battery 01's executable vectors\n\n**D9.** is here.\n\n"
        "### Battery 01's library vectors\n\n**D1.** is one.\n\n**D2.** is two.\n"
        "\n---\n"
    )
    (tmp_path / "drivers").mkdir()
    for k, v in (("_OUT", out), ("_CAUSES", cf), ("_DOCS", df)):
        monkeypatch.setattr(battery, k, str(v))
    monkeypatch.setattr(battery, "_EXPECT", (1, 0))
    lib = {"_OUT": lout, "_CAUSES": lf, "_DOCS": df, "_DRIVERS": tmp_path / "drivers"}
    for k, v in lib.items():
        monkeypatch.setattr(battery_lib, k, str(v))
    monkeypatch.setattr(battery_lib, "_EXPECT", ((2, 0), 3))
    # the fetch and the commit, offline
    real = subprocess.run

    def fake(cmd: list[str], **kw: Any) -> subprocess.CompletedProcess[str]:
        if cmd[:2] == ["bash", "scripts/fetch_battery.sh"]:
            return subprocess.CompletedProcess(cmd, 0, f"{root}\n", "")
        if cmd[0] == "git":
            return subprocess.CompletedProcess(cmd, 0, "c0\n", "")
        return real(cmd, **kw)

    monkeypatch.setattr(subprocess, "run", fake)

    def run(*args: str) -> tuple[int, str]:
        monkeypatch.setattr(sys, "argv", ["battery.py", *args])
        code = 0
        try:
            battery.main()
        except SystemExit as e:
            assert not isinstance(e.code, str), e.code
            code = int(e.code or 0)
        return code, capsys.readouterr().out

    # a vector wrong natively fails the command whatever explains it
    assert run()[0] == 1
    lines = lout.read_text().splitlines()
    i = lines.index("## Unexplained")
    assert lines[i + 2 :] == [
        "| test case | vector | outcome | reason |",
        "|---|---|---|---|",
        "| b_lib | 2.json | fail | no entry |",
        "| b_lib | 3.json | fail | no D9 paragraph in docs/semantics.md |",
        "| b_lib | 4.json | fail | entry compilers, not divergence |",
        "| b_lib | 5.json | pass | entry, outcome pass |",
        "| c_lib | 2.json | has_ub | no entry |",
        "| c_lib | 3.json | has_ub | entry, outcome has_ub |",
        "| c_lib | 9.json | no such vector | entry |",
        "",
        "unexplained: 7",
    ]
    rows = [ln for ln in lines if "| divergence D" in ln]
    assert [(ln[:17], ln[-22:]) for ln in rows] == [
        ("| b_lib | 1.json ", "| divergence D1: cD1 |"),
        ("| c_lib | 1.json ", "| divergence D2: cD2 |"),
    ]
    assert out.read_text().splitlines()[-1] == "unexplained: 0"

    # every one explained, and right natively
    for i in "1234":
        f = base / "b_lib" / "test_vectors" / f"{i}.json"
        f.write_text(json.dumps(_sum_vec(1, 1.5)))
    lf.write_text(json.dumps({"c_lib/1.json": d("D1"), "c_lib/2.json": d("D2")}))
    assert run() == (0, "")
    text, exe = lout.read_text(), out.read_text()
    lines = text.splitlines()
    assert lines[0] == "# Battery 01 of the public test corpus: library vectors"
    for s in (
        "commit: c0",
        f"fuel: {battery_lib._FUEL}",
        "- pass: 5",
        "- has_ub: 3",
        "pass fraction, non-UB vectors: 5/5 (100.0%)",
        "pass fraction, non-UB vectors of test cases not rejected: 5/5 (100.0%)",
        "| c_lib | 3.json |  |  | signedOverflow | 36 | go.c:3:7 |",
    ):
        assert s in lines, s
    assert not any("unsupported" in ln for ln in lines)
    assert lines[-1] == "unexplained: 0"
    assert run("--check") == (0, "")
    # one byte changed in either file; neither written
    for f, t in ((lout, text), (out, exe)):
        f.write_text(t.replace("# B", "! B", 1))
        code, diff = run("--check")
        assert code == 1 and "+# Battery 01" in diff, f
        assert f.read_text() == t.replace("# B", "! B", 1)
        f.write_text(t)
    # an unexplained vector in an unchanged file
    lf.write_text(json.dumps({"c_lib/1.json": d("D1")}))
    assert run()[0] == 1
    assert run("--check") == (1, "")
    # --root: the executable vectors only
    lout.unlink()
    assert run("--root", str(root)) == (0, "") and not lout.exists()


def test_lib_driver_trap(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # a trap in the driver is unexplained, marked or not, with an entry or
    # without; one in the test case's c is a label
    import battery_lib
    from battery import _row
    from battery_lib import explain

    def row(i: int, ub: bool, outcome: str, loc: str) -> dict:
        r = _row("a_lib", f"{i}.json", {"why": "", "note": "", "ub": ub})
        r["outcome"] = outcome
        if loc:
            r.update(ubres="nullDeref", j2="43", loc=loc, unmarked=not ub)
        return r

    rows = [
        row(1, True, "has_ub", "main.c:1:1"),
        row(2, False, "pass", "main.c:1:1"),
        row(3, False, "trapped", "main.c:1:1"),
        row(4, True, "has_ub", "lib.c:1:1"),
        row(5, False, "pass", "lib.c:1:1"),
        row(6, True, "has_ub", "domain.c:1:1"),
        row(7, False, "pass", ""),
    ]
    want = [
        ["a_lib", "1.json", "has_ub", "trap in the driver"],
        ["a_lib", "2.json", "pass", "trap in the driver"],
        ["a_lib", "3.json", "trapped", "trap in the driver"],
    ]
    docs = f"{battery_lib._HEAD}\n\n**D1.** is one.\n"
    causes = tmp_path / "causes.json"
    e = {"kind": "divergence", "cause": "c", "id": "D1"}
    for cs in ({}, {f"a_lib/{i}.json": e for i in (1, 2, 3)}):
        causes.write_text(json.dumps(cs))
        assert explain(rows, str(causes), docs) == want
        assert [r["expl"] for r in rows] == ["unexplained"] * 3 + [""] * 4

    # a driver's own null dereference, run under the semantics
    tests = tmp_path / "Public-Tests"
    (tests / "B01_organic").mkdir(parents=True)
    mark = _sum_vec(1, 0.5, has_ub=True)
    base = tests / "B01_synthetic"
    _sum_case(base, "b_lib", _SUM, {"1.json": mark, "2.json": _sum_vec(1, 1.5)})
    gen = battery_lib.gen_driver

    def broken(*args: Any) -> str:
        text = gen(*args)
        head = "int main(void) {\n"
        assert text and text.count(head) == 1, text
        return text.replace(head, head + "  int *q = 0;\n  *q = 1;\n")

    monkeypatch.setattr(battery_lib, "gen_driver", broken)
    [(n, rs, vs)] = battery_lib.find_libs(str(tmp_path))
    rows = battery_lib.run_lib(str(tmp_path), n, rs, vs, 2000)[1]
    assert all(r["j2"] and r["loc"].startswith("main.c:") for r in rows), rows
    causes.write_text("{}")
    assert explain(rows, str(causes), docs) == [
        ["b_lib", "1.json", "has_ub", "trap in the driver"],
        ["b_lib", "2.json", "trapped", "trap in the driver"],
    ]

    # a driver the semantics rejects, the second vector's from the first's
    def vla(*args: Any) -> str:
        text = broken(*args)
        null = "  int *q = 0;\n  *q = 1;\n"
        assert text.count(null) == 1, text
        return text.replace(null, "  int m = 2;\n  int q[m];\n  q[0] = 1;\n")

    monkeypatch.setattr(battery_lib, "gen_driver", vla)
    rows = battery_lib.run_lib(str(tmp_path), n, rs, vs, 2000)[1]
    for r in rows:
        assert (r["outcome"], r["detail"]) == ("rejected", "RejectVLA"), r
        assert r["at"].startswith("main.c:") and not r["loc"], r
    for cs in ({}, {f"b_lib/{i}.json": e for i in (1, 2)}):
        causes.write_text(json.dumps(cs))
        assert explain(rows, str(causes), docs) == [
            ["b_lib", "1.json", "rejected", "rejected in the driver"],
            ["b_lib", "2.json", "rejected", "rejected in the driver"],
        ]
        assert [r["expl"] for r in rows] == ["unexplained"] * 2
    # one in the test case's c is its own
    body = _SUM.replace("{\n", "{\n  int q[n];\n  q[0] = 1;\n", 1)
    _sum_case(base, "c_lib", body, {"1.json": _sum_vec(1, 1.5)})
    monkeypatch.setattr(battery_lib, "gen_driver", gen)
    _, (n, rs, vs) = battery_lib.find_libs(str(tmp_path))
    rows = battery_lib.run_lib(str(tmp_path), n, rs, vs, 2000)[1]
    assert [(r["detail"], r["at"][:5]) for r in rows] == [("RejectVLA", "go.c:")]
    causes.write_text("{}")
    assert explain(rows, str(causes), docs) == []


def test_lib_float_vec(tmp_path: Path) -> None:
    # a vec's storage has no type but its driver's stores', so a function
    # that reads the vec as floats is defined in detection mode too
    from battery_lib import find_libs, run_lib

    rs = _lib_rs(
        "a: Vec<f32>, d: Vec<f64>, returns: f64",
        "(*const f32, *const f64) -> f64",
        "self.returns = unsafe { (*SYMBOL)(util::vec_as_ptr(&self.a), "
        "util::vec_as_ptr(&self.d)) };",
    )
    src = (
        '#include "go.h"\n'
        "double go(const float *a, const double *d) {\n"
        "  return a[0] + a[1] + d[0] + d[1];\n"
        "}\n"
    )
    st = {"a": [1.5, 2], "d": [0.25, 4], "returns": 0}
    vec = {"lib_state_in": st, "lib_state_out": {**st, "returns": 7.75}}
    base = tmp_path / "Public-Tests" / "B01_synthetic"
    (tmp_path / "Public-Tests" / "B01_organic").mkdir(parents=True)
    _battery_case(base, "a_lib", {"go.c": src}, {"1.json": vec})
    _lib_case(base / "a_lib", rs, "double go(const float *a, const double *d);\n")
    [(n, main, vs)] = find_libs(str(tmp_path))
    [(_, kind, _, _)], [row] = run_lib(str(tmp_path), n, main, vs, 2000)
    assert (kind, row["outcome"], row["ubres"]) == ("exact", "pass", "no trap"), row


def test_lib_labels() -> None:
    # the committed file under the semantics: its outcomes, counts, labels and
    # explanations agree with each other, the causes, the docs and README.md
    import re
    from collections import Counter

    from battery import _EXPLAIN, _OUTCOMES, _frac, _subsection
    from battery_lib import _FUEL, _HEAD

    d = os.path.join(_ROOT, "bench", "battery01")
    with open(os.path.join(d, "lib-results.md")) as f:
        lines = f.read().splitlines()
    with open(os.path.join(d, "lib-causes.json")) as f:
        causes = json.load(f)
    with open(os.path.join(_ROOT, "docs", "semantics.md")) as f:
        sub = _subsection(f.read(), _HEAD)
    assert lines[-1] == "unexplained: 0" and "## Unexplained" not in lines
    assert f"fuel: {_FUEL}" in lines

    def table(head: str) -> list[list[str]]:
        rows = []
        for ln in lines[lines.index(head) + 4 :]:
            if not ln.startswith("|"):
                break
            rows.append([c.strip() for c in re.split(r"(?<!\\)\|", ln)[1:-1]])
        return rows

    rows = table("## Vectors")
    # every vector once, those of the native table
    vecs = [r for r in rows if r[1]]
    assert len({(r[0], r[1]) for r in vecs}) == len(vecs)
    for r in table("## Test cases"):
        assert int(r[3]) == sum(v[0] == r[0] for v in vecs), r[0]
    num = {o: sum(r[2] == o for r in rows) for o in _OUTCOMES}
    assert sum(num.values()) == len(rows)
    assert num.pop("unsupported (env)") == 0
    for o, n in num.items():
        assert f"- {o}: {n}" in lines, o
    for why, cases, n in table("## Rejections"):
        rej = [r[0] for r in rows if r[2] == "rejected" and r[3] == why]
        assert (len(set(rej)), len(rej)) == (int(cases), int(n)), why

    # every marked vector: a trap with its entry, rejected, or explained
    ub = {(r[0], r[1]): r for r in table("## UB report") if r[2] != "(not marked)"}
    marked = sum(int(r[4]) for r in table("## Test cases"))
    by = {(r[0], r[1]): r for r in rows}
    assert len(ub) == marked
    for k, r in ub.items():
        if by[k][2] != "rejected":
            assert by[k][2] == "has_ub", k
            assert r[5] and r[6] or by[k][5].startswith("divergence D"), k
    # no label in a driver
    for r in table("## UB report"):
        assert not r[6].startswith("main.c:"), r
    for r in rows:
        if r[2] in _EXPLAIN:
            assert r[5].startswith("divergence D"), r
    expl = {f"{r[0]}/{r[1]}": r[5] for r in rows if r[5]}
    assert expl == {k: f"divergence {e['id']}: {e['cause']}" for k, e in causes.items()}
    for e in causes.values():
        assert re.search(rf"^\*\*{e['id']}\.\*\*", sub, re.M), e
    for p in re.findall(r"^\*\*(D\d+)\.\*\*", sub, re.M):
        assert p in {e["id"] for e in causes.values()}, p

    # the counts as the docs and README.md give them
    lost = sum(r[2] == "rejected" for r in rows if (r[0], r[1]) not in ub)
    n, fuel = len(vecs) - marked, num["out of fuel"]
    out = {r[0] for r in rows if r[2] == "rejected"}
    acc = [r for r in vecs if r[0] not in out and (r[0], r[1]) not in ub]
    doc = " ".join(sub.split())
    for s in (
        f"{_frac(num['pass'], n)} of the vectors not marked",
        f"{_frac(num['pass'], len(acc))} of those of the test cases not rejected",
        f"At the pinned commit {num['pass']} vectors pass, none fails or traps, one "
        f"runs out of fuel, {num['rejected']} are rejected ({marked - num['has_ub']} of "
        f"them marked `has_ub`), {num['has_ub']} are marked `has_ub` and run",
    ):
        assert s in doc, s
    for s in table("## Rejections"):
        assert s[0].split()[-1].rstrip(")").split("'s ")[-1].strip('"') in doc, s
    assert (num["fail"], num["trapped"], fuel) == (0, 0, 1)
    with open(os.path.join(_ROOT, "README.md")) as f:
        readme = " ".join(f.read().split())
    for s in (
        f"{num['pass']} of {n} not marked undefined pass and none fail",
        f"{lost} use C not yet covered and one runs out of fuel",
        f"Of the {marked} marked undefined, {num['has_ub']} stop with",
    ):
        assert s in readme, s
    # passes that trap in detection mode, in the summary and the same sentence
    unm = [r for r in table("## UB report") if r[2] == "(not marked)"]
    both = [r for r in unm if by[(r[0], r[1])][2] == "pass"]
    assert f"- pass, unmarked UB in detection mode: {len(both)}" in lines
    each = Counter((r[0], r[4], r[5], r[6]) for r in both)
    assert [k[0] for k in each] == ["ima_parse_lib", "next_double_lib"]
    s = f"{num['pass']} of {n} not marked undefined pass and none fail, each with"
    s += " gcc's bits, though " + " and ".join(
        f"the {c} of `{case}` (`{trap}`, J.2 {j2}, `{loc}`)"
        for (case, trap, j2, loc), c in each.items()
    )
    assert f"{s} among them trap in detection mode;" in readme


def test_lib_ub_labels_but_vla() -> None:
    # every library vector marked has_ub has its trap, its J.2 entry and a
    # location in the test case's own C, but one, whose C has a variable
    # length array
    text = Path(_ROOT, "bench", "battery01", "lib-results.md").read_text()
    rows = [r for r in _md_rows(text, "UB report") if r[2] != "(not marked)"]
    assert len(rows) == 46
    bare: list[tuple[str, ...]] = []
    for case, vec, _, _, trap, j2, loc in rows:
        file = loc.split(":")[0]
        own = file.endswith(".c") and file != "main.c"
        if not (trap.isalpha() and j2.isdigit() and own):
            bare.append((case, vec, trap, j2, loc))
    vla = ("030_mutable_buffer_overlap_extrahard_lib", "test04.json")
    assert bare == [(*vla, "rejected: RejectVLA", "", "")]


_GLIBC = "ldd (Ubuntu GLIBC 2.43-2ubuntu2.7) 2.43"
_GLIBC_OLD = "ldd (Ubuntu GLIBC 2.39-0ubuntu8.4) 2.39"


def test_glibc_check() -> None:
    # another ubuntu revision of the upstream version passes; another
    # upstream version, none recorded and an ldd not glibc's fail
    assert _check_glibc(_GLIBC, "ldd (Ubuntu GLIBC 2.43-2ubuntu3.1) 2.43") is None
    assert _check_glibc(_GLIBC, _GLIBC) is None
    for rec, run in [
        (_GLIBC_OLD, _GLIBC),
        (_GLIBC, _GLIBC_OLD),
        (_GLIBC, "ldd (Ubuntu GLIBC 2.43.1-0ubuntu1) 2.43.1"),
        ("", _GLIBC),
        (_GLIBC, ""),
        (_GLIBC, "musl libc (x86_64)"),
    ]:
        err = _check_glibc(rec, run)
        assert err and err.startswith("glibc mismatch"), (rec, run)


def test_glibc_check_mode(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # --check on a recorded oracle-env.json: another upstream version exits
    # 1, another revision of the same one passes, writing nothing
    d = tmp_path / "bench" / "baseline"
    d.mkdir(parents=True)
    env = d / "oracle-env.json"
    monkeypatch.setattr("gen_baselines._ROOT", str(tmp_path))
    monkeypatch.setattr("gen_baselines._glibc_version", lambda: _GLIBC)
    monkeypatch.setattr(sys, "argv", ["gen_baselines.py", "--check"])
    env.write_text(json.dumps({"glibc_version": _GLIBC_OLD}))
    with pytest.raises(SystemExit) as e:
        main()
    assert e.value.code == 1
    env.write_text(
        json.dumps({"glibc_version": "ldd (Ubuntu GLIBC 2.43-2ubuntu2.1) 2.43"})
    )
    main()
    assert os.listdir(d) == ["oracle-env.json"]


def test_glibc_recorded() -> None:
    # the committed oracle-env.json records glibc 2.43, as VERSIONS.md says
    with open(os.path.join(_ROOT, "bench", "baseline", "oracle-env.json")) as fh:
        rec = json.load(fh)["glibc_version"]
    assert rec.endswith(") 2.43"), rec


_TCOMMIT = "38352c21068c8ebcf58457ee246cd97feefeea86"


def test_fetch_translations_by_commit(tmp_path: Path) -> None:
    # through a git that logs its arguments and makes the checkout on
    # checkout: the commit itself fetched, the patterns as they are, a clean
    # checkout taken again with no fetch, and nothing left by a failed step
    # or another head
    with open(os.path.join(_ROOT, "scripts", "fetch_translations.sh")) as f:
        assert f"commit={_TCOMMIT}\n" in f.read()
    cases = [
        # the step that fails, the head, exit, stderr
        ("ok", "none", _TCOMMIT, 0, ""),
        ("fetch", "fetch", _TCOMMIT, 1, "fetch of https://"),
        ("sparse", "sparse-checkout", _TCOMMIT, 1, "fetch of https://"),
        ("checkout", "checkout", _TCOMMIT, 1, "fetch of https://"),
        ("head", "none", "0" * 40, 1, f"head is {'0' * 40}, not {_TCOMMIT}"),
    ]
    for case, fails, head, code, err in cases:
        base = tmp_path / case
        log = base / "git.log"
        target = base / "lean-c-semantics" / f"translations-{_TCOMMIT}"
        bin_ = base / "bin"
        bin_.mkdir(parents=True)
        git = bin_ / "git"
        git.write_text(
            "#!/bin/sh\n"
            f'printf "%s\\n" "$*" >> "{log}"\n'
            'if [ "$1" = -C ]; then d=$2; shift 2; else d=$3; fi\n'
            f'[ "$1" = {fails} ] && exit 1\n'
            'case "$1" in\n'
            '  init) mkdir -p "$d/.git" ;;\n'
            '  checkout) mkdir -p "$d/Test-Corpus" ;;\n'
            f"  rev-parse) echo {head} ;;\n"
            "esac\n"
        )
        git.chmod(0o755)

        def run() -> subprocess.CompletedProcess[str]:
            return subprocess.run(
                ["bash", "scripts/fetch_translations.sh"],
                cwd=_ROOT,
                capture_output=True,
                text=True,
                env={
                    **os.environ,
                    "XDG_CACHE_HOME": str(base),
                    "PATH": f"{bin_}:{os.environ['PATH']}",
                },
            )

        r = run()
        want = "" if code else f"{target}\n"
        assert (r.returncode, r.stdout) == (code, want), (case, r.stderr)
        assert err in r.stderr and bool(r.stderr) == bool(err), (case, r.stderr)
        assert target.exists() == (code == 0), case
        if code:
            continue
        calls = log.read_text().splitlines()
        at = f"-C {target}"
        assert calls[1].startswith(f"{at} remote add origin https://"), calls
        assert calls[:1] + calls[2:] == [
            f"init -q {target}",
            f"{at} fetch --depth 1 --filter=blob:none origin {_TCOMMIT}",
            f"{at} sparse-checkout set --no-cone /Test-Corpus/*/B01_synthetic/*_lib/"
            " /Test-Corpus/*/B01_organic/*_lib/ !logs/",
            f"{at} checkout -q FETCH_HEAD",
            f"{at} rev-parse HEAD",
        ]
        log.unlink()
        r = run()
        assert (r.returncode, r.stdout, r.stderr) == (0, want, ""), case
        assert log.read_text().splitlines() == [
            f"{at} status --porcelain --untracked-files=all --ignored",
            f"{at} rev-parse HEAD",
        ]


def test_fetch_translations_refuses(tmp_path: Path) -> None:
    # a target that is not the clean checkout is left as it is, with no fetch
    rel = "Test-Corpus/t/B01_synthetic/a_lib/translated"
    for case in ("stray", "empty_repo", "clean", "edited", "added", "ignored"):
        cache = tmp_path / case
        target = cache / "lean-c-semantics" / f"translations-{_TCOMMIT}"
        target.mkdir(parents=True)
        if case == "stray":
            (target / "x.txt").write_text("keep\n")
        else:
            subprocess.run(["git", "init", "-q", str(target)], check=True)
        dirty = case in ("edited", "added", "ignored")
        if dirty or case == "clean":
            # a repository at another commit
            (target / rel).mkdir(parents=True)
            (target / rel / "result.json").write_text("{}\n")
            (target / ".gitignore").write_text("target/\n")
            git = ["git", "-C", str(target), "-c", "user.name=t", "-c", "user.email=t"]
            subprocess.run(git + ["add", "-A"], check=True)
            subprocess.run(git + ["commit", "-qm", "c"], check=True)
        if case == "edited":
            (target / rel / "result.json").write_text("{} ")
        elif case == "added":
            (target / rel / "Cargo.lock").write_text("")
        elif case == "ignored":
            (target / rel / "target").mkdir()
            (target / rel / "target" / "x.so").write_text("")

        def files() -> dict[str, bytes]:
            return {
                str(p.relative_to(target)): p.read_bytes()
                for p in target.rglob("*")
                if p.is_file() and p != target / ".git" / "index"
            }

        before = files()
        r = subprocess.run(
            ["bash", "scripts/fetch_translations.sh"],
            cwd=_ROOT,
            capture_output=True,
            text=True,
            env={**os.environ, "XDG_CACHE_HOME": str(cache)},
        )
        assert (r.returncode, r.stdout) == (1, ""), (case, r.stdout, r.stderr)
        why = "has local changes" if dirty else "exists and is not the checkout"
        assert f"{target} {why}" in r.stderr, (case, r.stderr)
        assert files() == before, case


_TC = '#include "f.h"\n\nint f(int a) {\n  return a + 1; // one\n}\n'
_TH = "int f(int a);\n"


def _trans_fake(tmp_path: Path) -> tuple[Path, Path]:
    """A fake translations' checkout and a fake battery: translator aa with
    a test case of each set and the renamed one, bb with one, cc_lib lacked
    by both."""
    root, battery = tmp_path / "trans", tmp_path / "battery"
    syn, org = "B01_synthetic", "B01_organic"
    for s, n in [
        (syn, "007_errno_pow_lib"),
        (syn, "a_lib"),
        (org, "b_lib"),
        (org, "cc_lib"),
    ]:
        case = battery / "Public-Tests" / s / n
        for f, text in [
            ("runner/src/main.rs", ""),
            ("test_case/src/f.c", _TC),
            ("test_case/include/f.h", _TH),
        ]:
            (case / f).parent.mkdir(parents=True)
            (case / f).write_text(text)
    for t, s, n, crate in [
        ("aa", syn, "007_errno-pow_lib", "translated"),
        ("aa", syn, "a_lib", "translated"),
        ("aa", org, "b_lib", "verified"),
        ("bb", syn, "a_lib", "translated"),
    ]:
        d = root / "Test-Corpus" / t / s / n / crate
        for f, text in [("src/f.c", _TC), ("include/f.h", _TH)]:
            (d / "c_src" / f).parent.mkdir(parents=True)
            (d / "c_src" / f).write_text(text)
        (d / "result.json").write_text('{"passed": true, "vectors_failed": 0}\n')
        (d / "Cargo.toml").write_text('[package]\nname = "f"\n')
    return root, battery


def test_translations_read(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # a translation's record, the counts, and each stop by its name
    import translations

    root, battery = _trans_fake(tmp_path)
    syn = root / "Test-Corpus" / "aa" / "B01_synthetic"
    a, b = syn / "a_lib", root / "Test-Corpus" / "aa" / "B01_organic" / "b_lib"
    # the crate the translator began with, no result of it read
    (b / "translated").mkdir()
    (b / "translated" / "result.json").write_text("{}")
    (b / "verified" / "result.json").write_text('{"passed": false}')
    (b / "verified" / "rust-toolchain.toml").write_text(
        '[toolchain]\nchannel = "nightly-2025-01-01"\n'
    )
    (syn / "007_errno-pow_lib" / "translated" / "Cargo.toml").unlink()
    bb = root / "Test-Corpus" / "bb" / "B01_synthetic" / "a_lib" / "translated"
    shutil.rmtree(bb / "c_src")

    def read() -> dict[str, dict[str, translations.Trans]]:
        return translations.read_all(str(root), str(battery))

    monkeypatch.setattr(translations, "_EXPECT", (2, 4))
    T = translations.Trans
    pre = str(syn / "007_errno-pow_lib" / "translated")
    a_ = str(a / "translated")
    want = {
        "aa": {
            "007_errno_pow_lib": T(pre, True, None, None, True, ""),
            "a_lib": T(a_, True, None, False, True, ""),
            "b_lib": T(
                str(b / "verified"), False, "nightly-2025-01-01", False, True, ""
            ),
        },
        "bb": {"a_lib": T(str(bb), True, None, False, False, "")},
    }
    assert read() == want
    assert list(read()["aa"]) == ["007_errno_pow_lib", "a_lib", "b_lib"]

    # every table a dependency may be in, and empty ones
    cargo = a / "translated" / "Cargo.toml"
    good = cargo.read_text()
    for text, deps in [
        ("[dependencies]\n", False),
        ("[lib]\npath = 'x.rs'\n", False),
        ("[target.'cfg(unix)'.dependencies]\n", False),
        ("[dependencies]\nlibc = '0.2'\n", True),
        ("[dependencies.libc]\nversion = '0.2'\n", True),
        ("[build-dependencies]\ncc = '1'\n", True),
        ("[dev-dependencies]\nlibloading = '0.8'\n", True),
        ("[target.'cfg(unix)'.dependencies]\nlibc = '0.2'\n", True),
        ("[target.x86_64-unknown-linux-gnu.build-dependencies]\ncc = '1'\n", True),
    ]:
        cargo.write_text(good + text)
        assert read()["aa"]["a_lib"].deps is deps, text
    cargo.write_text(good)

    # the features of the library's root, at cargo's path or the manifest's;
    # none in a comment, another file or a crate with no manifest
    src = a / "translated" / "src"
    src.mkdir()
    (src / "lib.rs").write_text(
        "#![allow(x)]\n#![feature(raw_ref_op)]\n// #![feature(no)]\n"
        "  #![ feature( a , b ) ]\nfn f() {}\n"
    )
    (src / "m.rs").write_text("#![feature(m)]\n")
    assert read()["aa"]["a_lib"].gates == {"raw_ref_op", "a", "b"}
    cargo.write_text(good + "[lib]\npath = 'lib.rs'\n")
    assert read()["aa"]["a_lib"].gates == frozenset()
    (a / "translated" / "lib.rs").write_text("#![feature(raw_ref_op)]\n")
    assert read()["aa"]["a_lib"].gates == {"raw_ref_op"}
    cargo.unlink()
    assert read()["aa"]["a_lib"].gates == frozenset()
    cargo.write_text(good)
    (a / "translated" / "lib.rs").unlink()
    shutil.rmtree(src)

    # the lines, an excluded one last
    (a / "translated" / "c_src" / "src" / "f.c").write_text("int f;\n")
    argv = ["translations.py", "--root", str(root), "--battery", str(battery)]
    monkeypatch.setattr(sys, "argv", argv)
    translations.main()
    assert capsys.readouterr().out == (
        "aa: 3 translations, 1 test cases lacking, 1 excluded, 0 with no copied C,"
        " 1 with a toolchain file, 0 with dependencies, 1 with no Cargo.toml,"
        " 2 published passes\n"
        "bb: 1 translations, 3 test cases lacking, 0 excluded, 1 with no copied C,"
        " 0 with a toolchain file, 0 with dependencies, 0 with no Cargo.toml,"
        " 1 published passes\n"
        "aa/a_lib: excluded, src/f.c differs\n"
    )

    def stops(*says: str) -> None:
        with pytest.raises(SystemExit) as e:
            read()
        assert all(s in str(e.value) for s in says), (says, e.value)

    for exp in [(1, 4), (2, 3), (2, 5)]:
        monkeypatch.setattr(translations, "_EXPECT", exp)
        stops("(2, 4)", str(exp))
    monkeypatch.setattr(translations, "_EXPECT", (2, 4))

    # a file made bad, or removed, then put back
    for f, text, says in [
        ("result.json", None, "result.json"),
        ("result.json", "{", "result.json"),
        ("result.json", "[]", "no passed"),
        ("result.json", '{"success": true}', "no passed"),
        ("result.json", '{"passed": "yes"}', "'yes'"),
        ("result.json", '{"passed": 1}', "passed is 1"),
        ("result.json", '{"passed": null}', "None"),
        ("Cargo.toml", "[package\n", "Cargo.toml"),
        ("Cargo.toml", "a = 1\na = 2\n", "Cargo.toml"),
        ("Cargo.toml", "[lib]\npath = 1\n", "Cargo.toml's lib path is 1"),
        ("rust-toolchain.toml", "1.94.1\n", "rust-toolchain.toml"),
        ("rust-toolchain.toml", "[toolchain]\npath = '/x'\n", "no channel"),
    ]:
        p = a / "translated" / f
        old = p.read_text() if p.exists() else None
        if text is None:
            p.unlink()
        else:
            p.write_text(text)
        stops("aa/a_lib: ", says)
        if old is None:
            p.unlink()
        else:
            p.write_text(old)
    # verified/ is the crate, whatever translated/ has
    (b / "verified" / "result.json").unlink()
    stops("aa/b_lib: ", "result.json")
    (b / "verified" / "result.json").write_text('{"passed": false}')
    # unknown, and known but in the other set
    for n in ("z_lib", "b_lib"):
        shutil.copytree(a, syn / n)
        stops(f"aa/{n}: ", "no such library test case in B01_synthetic")
        shutil.rmtree(syn / n)
    assert read()["bb"] == want["bb"]


def test_translations_copied_c(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # what keeps a copy the battery's, and what excludes it
    import translations

    c = (
        "/* f\n   over lines */\n"
        "#define Q '\"'\n"
        "int f(int a) {\n"
        "  // why\n"
        "\n"
        '  puts("a  b // c /* d */ \\" e");\n'
        "  return a + '/'  *  2; /* no */ // end\n"
        "}\n"
    )
    own = tmp_path / "own"
    copy = tmp_path / "copy"
    for d in (own, copy):
        for s in ("src", "include"):
            (d / s).mkdir(parents=True)
        (d / "include" / "f.h").write_text(_TH)
    (own / "src" / "f.c").write_text(c)

    def why(text: str) -> str:
        (copy / "src" / "f.c").write_bytes(text.encode())
        return translations.diff_c(str(copy), str(own))

    def sub(old: str, new: str) -> str:
        assert c.count(old) == 1, old
        return c.replace(old, new)

    same = [
        c,
        # a comment added, removed, changed
        "// licence\n// more\n" + c,
        sub("int f(int a) {", "int f(int a) { // here"),
        sub("return a", "return /* x */ a"),
        sub("return a", "return /* x\n y */ a"),
        sub("  // why\n", ""),
        sub("/* f\n   over lines */\n", ""),
        sub(" /* no */ // end", ""),
        sub("// why", "// a \"quote, isn't it"),
        sub("// why", "// goes on \\\n  return 0;"),
        # spaces and lines
        sub("  *  ", " * "),
        sub("  *  ", "\t* "),
        sub("  return", "        return"),
        sub("int f(int a) {", "int f(int a) {  "),
        sub("int f(int a) {\n", "int f(int a) {\n\n\n"),
        c.replace("\n", "\r\n"),
        c.rstrip("\n"),
    ]
    for text in same:
        assert why(text) == "", text
    other = [
        sub("2", "3"),
        sub("return a", "returna"),
        sub("  *  ", "*"),
        sub("int f", "long f"),
        sub("a  b", "a b"),
        sub("a  b", "a   b"),
        sub("// c", "//  c"),
        sub("// c", ""),
        sub("/* d */", " "),
        sub("/* d */", "/* e */"),
        sub("'\"'", "'\\''"),
        sub("'/'", "'//'"),
        sub("'/'", "'/*'"),
        sub("  return", "  // return"),
        # a line joined to the next, and one split
        sub("'\"'\n", "'\"' "),
        sub("#define Q ", "#define Q\n"),
        sub('\\" e', '\\"  e'),
        c + "int g;\n",
        "",
    ]
    for text in other:
        assert why(text) == "src/f.c differs", text
    # a mark in a character literal opens no comment
    (own / "src" / "f.c").write_text("int a = '/*', b = 1; /* x */\n")
    assert why("int a = '/*', b = 1;\n") == ""
    assert why("int a = '/*', b = 2; /* x */\n") == "src/f.c differs"
    (own / "src" / "f.c").write_text(c)

    # files: the first in name order, others than .c and .h not looked at
    assert why(c) == ""
    (copy / "CMakeLists.txt").write_text("x\n")
    (copy / "src" / "f.o").write_text("x\n")
    assert why(c) == ""
    (copy / "src" / "g.c").write_text("")
    assert why(c) == "src/g.c is not the battery's"
    assert why("int g;\n") == "src/f.c differs"
    (copy / "a.h").write_text("")
    assert why("int g;\n") == "a.h is not the battery's"
    (copy / "a.h").unlink()
    (copy / "src" / "g.c").unlink()
    (copy / "include" / "f.h").rename(copy / "f.h")
    assert why(c) == "f.h is not the battery's"
    (copy / "f.h").unlink()
    assert why(c) == "include/f.h is missing"

    # through a checkout: a copy that differs is excluded, none is marked
    root, battery = _trans_fake(tmp_path)
    monkeypatch.setattr(translations, "_EXPECT", (2, 4))
    crate = root / "Test-Corpus" / "aa" / "B01_synthetic" / "a_lib" / "translated"
    for act, want in [
        (None, (True, "")),
        ("edit", (True, "include/f.h differs")),
        ("empty", (True, "include/f.h is missing")),
        ("none", (False, "")),
    ]:
        if act == "edit":
            (crate / "c_src" / "include" / "f.h").write_text("int f(long a);\n")
        elif act:
            shutil.rmtree(crate / "c_src")
            if act == "empty":
                (crate / "c_src").mkdir()
        r = translations.read_all(str(root), str(battery))
        assert (r["aa"]["a_lib"].copied, r["aa"]["a_lib"].why) == want, act
        assert r["aa"]["b_lib"].why == "", act


# each logs its call in the home directory; cargo builds, in the workspace,
# as the runner of each package asked for, its fake.sh
_RUSTUP = '#!/bin/sh\necho "rustup $*" >> "$HOME/log"\n'
_CARGO = r"""#!/bin/sh
{
  echo "cargo $*"
  echo "in $PWD"
  env | sed 's/^/env /'
} >> "$HOME/log"
test -f tools/cando2/Cargo.toml -a -f rust-toolchain.toml -a -f Cargo.toml || exit 9
if [ "$1" = generate-lockfile ]; then
  echo made > Cargo.lock
  exit
fi
echo "lock $(cat Cargo.lock)" >> "$HOME/log"
mkdir -p "$CARGO_TARGET_DIR/release"
for m in Public-Tests/*/*/runner; do
  name=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$m/Cargo.toml")
  case " $* " in *" -p $name "*)
    cp "$m/fake.sh" "$CARGO_TARGET_DIR/release/$name"
    chmod +x "$CARGO_TARGET_DIR/release/$name";;
  esac
done
"""

# the corpus's root manifest's workspace
_WORKSPACE = '[workspace]\nmembers = ["*-Tests/*/*_lib/runner", "tools/cando*/"]\n'

# what the real runner prints, taken from runs of it on C that does each
_FAILED = "At least one of the test vectors run failed\n"
_SAYS_PASS = '{"1.json":{"result":"Pass","output":{"stdout":"","stderr":""}}}\n'
_SAYS_STATE = (
    '{"1.json":{"result":"VectorComparisonFailed","diff":"Library State Mismatch.'
    r" Expected:\n{\"a\":580244499,\"returns\":18474}\nGot:\n{\"a\":580244498,"
    r'\"returns\":18475}","output":{"stdout":"","stderr":""}}}'
    "\n"
)
_STATE = (
    'Library State Mismatch. Expected: {"a":580244499,"returns":18474}'
    ' Got: {"a":580244498,"returns":18475}'
)
_SAYS_STDOUT = (
    r'{"1.json":{"result":"VectorComparisonFailed","diff":"Stdout diff: \u001b[1m---'
    r" expected\n+++ got\n\u001b[0m\u001b[36m@@ -1,8 +1,2 @@\u001b[0m\n Calling"
    r" good()...\n 0\n\u001b[31m-2\n\u001b[0m\u001b[31m-Finished good()\n\u001b[0m"
    r"\u001b[31m-Calling bad()...\n\u001b[0m\u001b[31m-0\n\u001b[0m\u001b[31m-0\n"
    r'\u001b[0m\u001b[31m-Finished bad()\n\u001b[0m","output":{"stdout":"Calling'
    r' good()...\n0\n","stderr":""}}}'
    "\n"
)
_STDOUT = (
    "Stdout diff: --- expected +++ got @@ -1,8 +1,2 @@  Calling good()...  0 -2"
    " -Finished good() -Calling bad()... -0 -0 -Finished bad()"
)
_NO_OUT = '"output":{"stdout":"","stderr":""}}}\n'


def _tree(d: Path) -> dict[str, bytes | None]:
    # every path under d, a file's with its contents
    return {
        str(p.relative_to(d)): p.read_bytes() if p.is_file() else None
        for p in d.rglob("*")
    }


def _cando_fake(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, cases: dict[str, str]
) -> Path:
    """A fake battery of library test cases, each with its runner's shell
    text, the workspace's lock file, and a cargo and a rustup first on PATH."""
    import translations

    home, bin_, root = tmp_path / "home", tmp_path / "bin", tmp_path / "battery"
    home.mkdir()
    bin_.mkdir()
    for f, text in [("rustup", _RUSTUP), ("cargo", _CARGO)]:
        (bin_ / f).write_text(text)
        (bin_ / f).chmod(0o755)
    monkeypatch.setenv("PATH", f"{bin_}:{os.environ['PATH']}")
    monkeypatch.setenv("HOME", str(home))
    locks = tmp_path / "locks"
    locks.mkdir()
    monkeypatch.setattr(translations, "_LOCKS", str(locks))
    (root / "tools" / "cando2").mkdir(parents=True)
    (root / "tools" / "cando2" / "Cargo.toml").write_text("")
    (root / "rust-toolchain.toml").write_text("")
    (root / "Cargo.toml").write_text(_WORKSPACE)
    for s in ("B01_synthetic", "B01_organic"):
        (root / "Public-Tests" / s).mkdir(parents=True)
    for i, (n, text) in enumerate(cases.items()):
        base = root / "Public-Tests" / ("B01_organic" if i else "B01_synthetic")
        ub = _sum_vec(1, 1.5, has_ub="why")
        _sum_case(base, n, _SUM, {"1.json": _sum_vec(1, 1.5), "2.json": ub})
        (base / n / "runner" / "Cargo.toml").write_text(f'[package]\nname = "r{n}"\n')
        (base / n / "runner" / "fake.sh").write_text(f"#!/bin/sh\n{text}")
    (locks / "runner.lock").write_text("of the runners\n")
    return root


def _says(d: Path, out: str, err: str, code: int) -> str:
    # a runner's shell text that prints out and err, from files
    d.mkdir()
    (d / "out").write_text(out)
    (d / "err").write_text(err)
    return f'cat "{d}/out"\ncat "{d}/err" >&2\nexit {code}\n'


def _trans_main(monkeypatch: pytest.MonkeyPatch, *args: str) -> int | str:
    import translations

    monkeypatch.setattr(sys, "argv", ["translations.py", *args])
    try:
        translations.main()
    except SystemExit as e:
        assert isinstance(e.code, int | str)
        return e.code
    return 0


def test_cando_build(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # the toolchain, one call of cargo in the workspace with its one lock, a
    # binary a runner, nothing written in a checkout, and each stop by its name
    import translations

    good = _says(tmp_path / "good", _SAYS_PASS, "", 0)
    bad = _says(tmp_path / "bad", _SAYS_STATE, _FAILED, 1)
    root = _cando_fake(tmp_path, monkeypatch, {"a_lib": good, "b_lib": bad})
    trans = tmp_path / "trans"
    (trans / "Test-Corpus").mkdir(parents=True)
    log, locks = tmp_path / "home" / "log", tmp_path / "locks"
    for k in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS", "CARGO_BUILD_RUSTFLAGS"):
        monkeypatch.setenv(k, "-C target-cpu=native")
    monkeypatch.setenv("RUSTUP_TOOLCHAIN", "nightly")
    monkeypatch.setenv("CC", "clang")
    monkeypatch.setenv("CARGO_TARGET_DIR", str(tmp_path / "theirs"))
    monkeypatch.setenv("CARGO_HOME", str(tmp_path / "ch"))
    monkeypatch.setenv("RUSTUP_HOME", str(tmp_path / "rh"))
    monkeypatch.delenv("XDG_CACHE_HOME", raising=False)
    before = _tree(root), _tree(trans), _tree(locks)

    def run(*args: str) -> tuple[int | str, str, str, list[str]]:
        log.unlink(missing_ok=True)
        code = _trans_main(
            monkeypatch, "--root", str(trans), "--battery", str(root), *args
        )
        o = capsys.readouterr()
        assert (_tree(root), _tree(trans)) == before[:2], args
        lines = log.read_text().splitlines() if log.exists() else []
        return code, o.out, o.err, lines

    install = "rustup toolchain install 1.94.1 --profile minimal --no-self-update"
    code, out, err, lines = run("a_lib", "b_lib")
    assert out == (
        "a_lib: 1 passed, 0 failed, 1 not run\nb_lib: 0 passed, 1 failed, 1 not run\n"
    )
    assert (code, err) == (1, f"b_lib/1.json: fail: {_STATE}\n")
    assert [ln for ln in lines if ln.startswith(("rustup", "cargo"))] == [
        install,
        "cargo build --release --locked -p ra_lib -p rb_lib",
    ]
    assert lines[0] == install
    # the committed lock, the one in use
    assert [ln for ln in lines if ln.startswith("lock")] == ["lock of the runners"]
    dirs = [Path(ln[3:]) for ln in lines if ln.startswith("in ")]
    work = dirs[0]
    assert len(dirs) == 1 and root not in work.parents and not work.exists()
    env = {
        "PATH": os.environ["PATH"],
        "HOME": str(tmp_path / "home"),
        "CARGO_HOME": str(tmp_path / "ch"),
        "RUSTUP_HOME": str(tmp_path / "rh"),
        "RUSTUP_TOOLCHAIN": "1.94.1",
        "CARGO_TARGET_DIR": str(work / "target"),
        "CC": "gcc",
        "CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER": "gcc",
    }
    sees = [ln[4:].split("=", 1) for ln in lines if ln.startswith("env ")]
    # the shell's own
    sees = [(k, v) for k, v in sees if k not in ("PWD", "OLDPWD", "SHLVL", "_")]
    assert sorted(sees) == sorted(env.items())

    assert run("a_lib")[:3] == (0, "a_lib: 1 passed, 0 failed, 1 not run\n", "")
    assert [ln for ln in run("a_lib")[3] if ln.startswith("cargo")] == [
        "cargo build --release --locked -p ra_lib"
    ]
    assert run("a_lib", "z_lib")[0] == "battery: z_lib: no such library test case"

    # the lock file: missing, then made, then left as it is
    (locks / "runner.lock").unlink()
    code, out, _, lines = run("b_lib")
    assert str(code).startswith("battery: runner: no ")
    assert str(code).endswith("/runner.lock, which --lock writes") and not out
    code, out, _, lines = run("--lock")
    assert (code, out) == (0, "runner: locked\n")
    assert [ln for ln in lines if ln.startswith(("rustup", "cargo"))] == [
        install,
        "cargo generate-lockfile",
    ]
    assert "env CARGO_RESOLVER_INCOMPATIBLE_RUST_VERSIONS=fallback" in lines
    assert "env RUSTUP_TOOLCHAIN=1.94.1" in lines
    assert _tree(locks) == {"runner.lock": b"made\n"}
    code, out, _, lines = run("--lock", "a_lib")
    assert (code, out) == (0, "") and _tree(locks) == {"runner.lock": b"made\n"}
    assert [ln for ln in lines if ln.startswith(("rustup", "cargo"))] == [install]

    # cargo, then rustup, failing with and without a word, hanging, absent;
    # rustup under its own limit
    monkeypatch.setattr(translations, "_LIMIT", 1)
    monkeypatch.setattr(translations, "_INSTALL", 3)
    ins = "rustup toolchain install 1.94.1"
    for tool, at, s in [("cargo", "runner", 1), ("rustup", ins, 3)]:
        for text, why in [
            ("echo 'error: no such thing' >&2\nexit 101\n", "error: no such thing"),
            ("exit 101\n", "exit status 101"),
            ("sleep 60 &\nwait\n", f"still running after {s} s"),
        ]:
            (tmp_path / "bin" / tool).write_text(f"#!/bin/sh\n{text}")
            code, out, _, _ = run("b_lib")
            assert (code, out) == (f"battery: {at}: {why}", ""), (tool, text)
        (tmp_path / "bin" / tool).write_text("#!/bin/sh\n")
    (tmp_path / "bin" / "rustup").write_text("#!/bin/sh\nsleep 2\n")
    (tmp_path / "bin" / "cargo").write_text("#!/bin/sh\nexit 101\n")
    assert run("b_lib")[:2] == ("battery: runner: exit status 101", "")
    monkeypatch.setenv("PATH", str(tmp_path / "none"))
    assert run("b_lib")[0] == "battery: rustup is not installed"


def test_cando_c_library(tmp_path: Path) -> None:
    # the library where the runner looks, under the name it gives or the test
    # case's, of every unit, with a header and a warning
    import ctypes

    import translations

    own = _SUM_RS.replace('library: "l", symbol: "go", ', "")
    assert own != _SUM_RS
    for n, rs, lib in [("a_lib", _SUM_RS, "libl.so"), ("b_lib", own, "libb_lib.so")]:
        case = tmp_path / n
        _lib_case(case, rs, "int go(int n);\nint twice(int n);\n")
        src = case / "test_case" / "src"
        src.mkdir()
        (src / "own.h").write_text("#define STEP 3\n")
        (src / "go.c").write_text(
            '#include "go.h"\n#include "own.h"\n'
            "int go(int n) { int unused; return twice(n) + STEP; }\n"
        )
        (src / "twice.c").write_text(
            "#include <go.h>\n#include <math.h>\n"
            "int twice(int n) { return (int)floor(2.0 * n); }\n"
        )
        got = translations.build_c(str(case), n)
        assert got == str(case / "build-ninja" / lib)
        assert os.listdir(case / "build-ninja") == [lib]
        assert ctypes.CDLL(got).go(20) == 43, n

    shutil.rmtree(tmp_path / "a_lib" / "build-ninja")
    (tmp_path / "a_lib" / "test_case" / "src" / "twice.c").write_text("int twice(\n")
    with pytest.raises(SystemExit) as e:
        translations.build_c(str(tmp_path / "a_lib"), "a_lib")
    assert str(e.value).startswith("battery: a_lib: compile failed (gcc -std=c11")
    assert "twice.c" in str(e.value)


def test_cando_outcomes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # what the runner says read as an outcome, and nothing else as one
    import time

    import translations

    exe = tmp_path / "runner"

    def run(text: str) -> tuple[str, str]:
        exe.write_text(f"#!/bin/sh\n{text}")
        exe.chmod(0o755)
        return translations.run_cando(str(exe), str(tmp_path), "1.json", "a_lib/1.json")

    says = [
        (_SAYS_PASS, "", 0, ("pass", "")),
        (_SAYS_STATE, _FAILED, 1, ("fail", _STATE)),
        (_SAYS_STDOUT, _FAILED, 1, ("fail", _STDOUT)),
        (
            '{"1.json":{"result":"Panic","output":{"stdout":"","stderr":'
            '"panic in a function that cannot unwind\\n"}}}\n',
            _FAILED,
            1,
            ("fail", "Panic: panic in a function that cannot unwind"),
        ),
        (
            '{"1.json":{"result":"SegmentationFault",' + _NO_OUT,
            _FAILED,
            1,
            ("crash", "SIGSEGV"),
        ),
        (
            '{"1.json":{"result":"UnknownFailure","wait_status":6,' + _NO_OUT,
            _FAILED,
            1,
            ("crash", "SIGABRT"),
        ),
        (
            '{"1.json":{"result":"UnknownFailure","wait_status":512,' + _NO_OUT,
            _FAILED,
            1,
            ("fail", "exit status 2"),
        ),
    ]
    for i, (out, err, code, want) in enumerate(says):
        assert run(_says(tmp_path / f"s{i}", out, err, code)) == want, out

    unknown = [
        # no vector read, one skipped, no library, no symbol, its own failure
        ("{}\n", "", 0),
        ('{"1.json":{"result":"Skip"}}\n', "", 0),
        ("", "Couldn't find artifact with given name: /w/build-ninja/libl.so\n", 2),
        ("", "Couldn't find symbol/function with given name: go\n", 3),
        ("", "Internal failure: No such file or directory (os error 2).\n", 5),
        # a result its exit status does not go with, another vector's, no text
        (_SAYS_PASS, _FAILED, 1),
        (_SAYS_STATE, "", 0),
        (_SAYS_PASS.replace("1.json", "2.json"), "", 0),
        ("[]\n", "", 0),
        ("", "", 0),
        ("ok\n", "", 0),
    ]
    for i, (out, err, code) in enumerate(unknown):
        with pytest.raises(SystemExit) as e:
            run(_says(tmp_path / f"u{i}", out, err, code))
        why = f"battery: a_lib/1.json: unknown output, exit status {code}: "
        assert str(e.value) == why + " ".join((out + err).splitlines()), (out, err)

    # killed itself, and past the limit with a child, which goes too
    assert run("kill -BUS $$\n") == ("crash", "SIGBUS")
    monkeypatch.setattr(translations, "_TIMEOUT", 1)
    pid = tmp_path / "pid"
    start = time.monotonic()
    assert run(f'sleep 60 &\necho $! > "{pid}"\nwait\n') == ("timeout", "")
    assert time.monotonic() - start < 30

    def gone() -> bool:
        try:
            stat = Path(f"/proc/{pid.read_text().strip()}/stat").read_text()
        except (FileNotFoundError, ProcessLookupError):
            return True
        return stat.rpartition(")")[2].split()[0] == "Z"

    for _ in range(100):
        if gone():
            break
        time.sleep(0.05)
    assert gone()

    # through the command: each vector to a runner of its own but a has_ub one
    args = tmp_path / "args"
    note = f'echo "$*" >> "{args}"\n'
    bad = note + _says(tmp_path / "bad", _SAYS_STATE, _FAILED, 1)
    root = _cando_fake(tmp_path, monkeypatch, {"a_lib": bad})
    assert _trans_main(monkeypatch, "--battery", str(root), "a_lib") == 1
    o = capsys.readouterr()
    assert o.out == "a_lib: 0 passed, 1 failed, 1 not run\n"
    assert o.err == f"a_lib/1.json: fail: {_STATE}\n"
    words = args.read_text().split()
    assert args.read_text().count("\n") == 1 and "2.json" not in words
    assert words[:3] == ["-l", "quiet", "-t"] and words[4:] == ["-v", "1.json", "lib"]
    assert words[3].endswith("/Public-Tests/B01_synthetic/a_lib")


def test_runner_locks() -> None:
    # one lock file, the workspace's: a runner a library test case, each
    # package from the registry with its checksum, and the adr's date the
    # script's
    import re
    import tomllib

    import translations

    with open(os.path.join(_ROOT, "bench", "battery01", "lib-results.md")) as f:
        names = re.findall(r"^\| (\w+_lib) \| B01_", f.read(), re.M)
    assert len(names) == 80
    d = Path(_ROOT) / "bench" / "battery01" / "locks"
    assert translations._lock("runner") == str(d / "runner.lock")
    assert not (d / "runner").exists()
    lock = tomllib.loads((d / "runner.lock").read_text())
    own = set()
    for p in lock["package"]:
        if "source" not in p:
            own.add(p["name"])
            continue
        assert p["source"].startswith("registry+https://github.com/rust-lang/"), p
        assert re.fullmatch(r"[0-9a-f]{64}", p["checksum"]), p["name"]
    # the runners, and what the corpus has the source of
    runners = {f"_{n.removesuffix('_lib')}_cando_librunner" for n in names}
    assert own == {"cando2", "procspawn", *runners}
    assert len(lock["package"]) == 80 + 154
    with open(os.path.join(_ROOT, "docs", "adr", "0045-translations.md")) as f:
        adr = f.read()
    assert f"made {translations._LOCKED}" in adr
    assert f"Rust {translations._RUST}" in adr


# logs a line a call, and where; then the crate's own fake.sh, or a lock file
# and a library of its name, called l or after its test case
_CARGO_TRANS = r"""#!/bin/sh
at=$(sed -n 's/^name = "\(.*\)"$/\1/p' Cargo.toml 2>/dev/null)
lock=$(cat Cargo.lock 2>/dev/null || echo none)
echo "$at: $*; $RUSTUP_TOOLCHAIN; $CARGO_RESOLVER_INCOMPATIBLE_RUST_VERSIONS; $lock" >> "$HOME/log"
echo "$PWD" >> "$HOME/dirs"
test "$CARGO_TARGET_DIR" = "$(dirname "$PWD")/target" || exit 9
if [ -f fake.sh ]; then . ./fake.sh; fi
if [ "$1" = generate-lockfile ]; then
  echo "for $at" > Cargo.lock
  exit
fi
test "$TMPDIR" = "$(dirname "$PWD")" || exit 9
mkdir -p "$CARGO_TARGET_DIR/release/deps"
for l in l a_lib b_lib 007_errno_pow_lib; do
  echo "of $at" > "$CARGO_TARGET_DIR/release/lib$l.so"
done
"""

# what the real cargo prints, the version asked for aside
_NO_VERSION = """    Updating crates.io index
error: failed to select a version for the requirement `libc = "^9"`
candidate versions found which didn't match: 0.2.192, 0.2.191, 0.2.190, ...
location searched: crates.io index
required by package `f v0.1.0 ($PWD)`
"""


def _crates_fake(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> tuple[Path, Path, dict[str, Path]]:
    """_trans_fake's checkouts, what the two fetches give, with each crate,
    returned by its translation's name, named so; the runners' locks; and a
    cargo and a rustup first on PATH."""
    import translations

    root, battery = _trans_fake(tmp_path)
    crates = {
        "aa/007_errno_pow_lib": "aa/B01_synthetic/007_errno-pow_lib/translated",
        "aa/a_lib": "aa/B01_synthetic/a_lib/translated",
        "aa/b_lib": "aa/B01_organic/b_lib/verified",
        "bb/a_lib": "bb/B01_synthetic/a_lib/translated",
    }
    out = {at: root / "Test-Corpus" / d for at, d in crates.items()}
    for at, d in out.items():
        (d / "Cargo.toml").write_text(f'[package]\nname = "{at}"\n')
    (battery / "tools" / "cando2").mkdir(parents=True)
    (battery / "rust-toolchain.toml").write_text("")
    (battery / "Cargo.toml").write_text(_WORKSPACE)
    home, bin_, locks = tmp_path / "home", tmp_path / "bin", tmp_path / "locks"
    home.mkdir()
    bin_.mkdir()
    for f, text in [("rustup", _RUSTUP), ("cargo", _CARGO_TRANS)]:
        (bin_ / f).write_text(text)
        (bin_ / f).chmod(0o755)
    locks.mkdir()
    (locks / "runner.lock").write_text("of the runners\n")
    for n in ("007_errno_pow_lib", "a_lib", "b_lib", "cc_lib"):
        for d in ("test_case", "test_vectors"):
            for s in (battery / "Public-Tests").glob(f"*/{n}"):
                (s / d).mkdir(exist_ok=True)
    monkeypatch.setenv("PATH", f"{bin_}:{os.environ['PATH']}")
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setattr(translations, "_LOCKS", str(locks))
    monkeypatch.setattr(translations, "_EXPECT", (2, 4))
    roots = {"fetch_battery.sh": battery, "fetch_translations.sh": root}
    monkeypatch.setattr(translations, "_fetch", lambda s: str(roots[s]))
    # the results, no difference explained, and the commits, there being none
    for k, f, text in [
        ("_OUT", "translations.md", None),
        ("_CAUSES", "causes.json", "[]"),
        ("_DOCS", "semantics.md", ""),
    ]:
        monkeypatch.setattr(translations, k, str(tmp_path / f))
        if text is not None:
            (tmp_path / f).write_text(text)
    monkeypatch.setattr(translations, "_commit", lambda d: f"of {Path(d).name}")
    return root, battery, out


def _explained(tmp_path: Path, ids: dict[str, list[str]]) -> None:
    # the causes file and the docs, an id a paragraph
    es = [{"id": i, "cause": f"c{i}", "translations": t} for i, t in ids.items()]
    (tmp_path / "causes.json").write_text(json.dumps(es))
    (tmp_path / "semantics.md").write_text(
        "### Translations of Battery 01's library programs\n\n"
        + "".join(f"**{i}.** is why.\n\n" for i in ids)
        + "---\n"
    )


def _calls(tmp_path: Path, f: str = "log") -> list[str]:
    # what the fakes logged since the last call, in order of text
    p = tmp_path / "home" / f
    lines = p.read_text().splitlines() if p.exists() else []
    p.unlink(missing_ok=True)
    return sorted(lines)


def test_translation_lock(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # a lock file where there are dependencies, made once, each text kept once
    # and named in the index; why there is none
    import hashlib

    root, battery, crates = _crates_fake(tmp_path, monkeypatch)
    pow_, b, bb = (crates[k] for k in ("aa/007_errno_pow_lib", "aa/b_lib", "bb/a_lib"))
    for d, kind in [(pow_, ""), (b, "dev-"), (bb, "")]:
        with open(d / "Cargo.toml", "a") as f:
            f.write(f"[{kind}dependencies]\nlibc = '0.2'\n")
    (b / "rust-toolchain.toml").write_text('[toolchain]\nchannel = "1.85.0"\n')
    (bb / "c_src" / "src" / "f.c").write_text("int f;\n")
    trees, locks = (_tree(root), _tree(battery)), tmp_path / "locks"
    first = _tree(locks)

    def run(*args: str) -> tuple[int | str, str]:
        code = _trans_main(monkeypatch, *args)
        assert (_tree(root), _tree(battery)) == trees, args
        return code, capsys.readouterr().out

    ins = "rustup toolchain install {} --profile minimal --no-self-update"
    own = ins.format("1.94.1")
    gen = "{}: generate-lockfile; {}; fallback; none"

    # a checkout given and none named: the runners', here all there
    assert run("--root", str(root), "--battery", str(battery), "--lock") == (0, "")
    assert _tree(locks) == first and _calls(tmp_path) == [own]

    def index() -> dict[str, str]:
        return json.loads((locks / "translations.json").read_text())

    # one named, then the rest, then nothing to do
    assert run("--lock", "aa/b_lib", "aa/a_lib") == (0, "aa/b_lib: locked\n")
    assert _calls(tmp_path) == [gen.format("aa/b_lib", "1.85.0"), ins.format("1.85.0")]
    text = "for aa/b_lib\n"
    name = hashlib.sha256(text.encode()).hexdigest()[:16]
    assert index() == {"aa/b_lib": name}
    assert set(_tree(locks)) == {*first, f"{name}.lock", "translations.json"}
    assert (locks / f"{name}.lock").read_text() == text
    # a file there is left as it is, and a second translation with its text
    # named to it, no second file made
    (locks / f"{name}.lock").write_text("kept\n")
    (pow_ / "fake.sh").write_text(
        f'[ "$1" != generate-lockfile ] || {{ echo "{text[:-1]}" > Cargo.lock; exit; }}\n'
    )
    trees = _tree(root), _tree(battery)
    assert run("--lock") == (0, "aa/007_errno_pow_lib: locked\n")
    lines = [gen.format("aa/007_errno_pow_lib", "1.94.1"), own, own]
    assert _calls(tmp_path) == lines
    assert index() == {"aa/007_errno_pow_lib": name, "aa/b_lib": name}
    made = _tree(locks)
    assert set(made) == {*first, f"{name}.lock", "translations.json"}
    assert made[f"{name}.lock"] == b"kept\n"
    assert run("--lock") == (0, "")
    assert _tree(locks) == made and _calls(tmp_path) == [own]

    # a missing one stops the build of any, named: not in the index, or its
    # file gone
    (pow_ / "fake.sh").unlink()
    trees = _tree(root), _tree(battery)
    (locks / "translations.json").write_text(json.dumps({"aa/b_lib": name}))
    for at in ("aa/007_errno_pow_lib", "aa/b_lib"):
        code, out = run("aa/a_lib", at, "bb/a_lib")
        assert code == f"battery: {at}: no lock file, which --lock writes", at
        assert not out and not [ln for ln in _calls(tmp_path) if "build" in ln]
        (locks / f"{name}.lock").unlink(missing_ok=True)
    (locks / f"{name}.lock").write_text("kept\n")

    # unless its dependencies do not resolve: a failure, with cargo's message
    says = _NO_VERSION.replace("`", "\\`")
    (pow_ / "fake.sh").write_text(f"cat >&2 <<E\n{says}E\nexit 101\n")
    trees = _tree(root), _tree(battery)
    why = 'error: failed to select a version for the requirement `libc = "^9"`'
    before = _tree(locks)
    assert run("--lock") == (0, f"aa/007_errno_pow_lib: no lock, {why}\n")
    assert _tree(locks) == before
    _calls(tmp_path)
    assert run("aa/007_errno_pow_lib", "aa/a_lib") == (
        0,
        f"aa/007_errno_pow_lib: build failed, {why}\naa/a_lib: pass, 0/0 (n/a)\n",
    )
    assert [ln.split(";")[0] for ln in _calls(tmp_path) if ":" in ln] == [
        "aa/007_errno_pow_lib: generate-lockfile",
        "aa/a_lib: build --release --jobs 1 --offline",
    ]


def test_translation_build(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # each translation's toolchain and cargo's call, the library where a
    # runner looks, and each outcome, the same from two runs
    import translations

    root, battery, crates = _crates_fake(tmp_path, monkeypatch)
    pow_, a, b, bb = crates.values()
    trees = _tree(root), _tree(battery)

    def run(*args: str) -> tuple[int | str, str]:
        code = _trans_main(monkeypatch, *args)
        assert (_tree(root), _tree(battery)) == trees, args
        # nothing is left where cargo ran
        assert not [d for d in _calls(tmp_path, "dirs") if os.path.exists(d)]
        return code, capsys.readouterr().out

    # toolchains: none named and a feature gate stable in 1.94.1, a version
    # beside such a gate, a date, one that moves
    with open(b / "Cargo.toml", "a") as f:
        f.write("[dependencies]\nlibc = '0.2'\n")
    # the lock the index names, the one in use
    (tmp_path / "locks" / "m.lock").write_text("mine\n")
    (tmp_path / "locks" / "translations.json").write_text('{"aa/b_lib": "m"}')
    main = battery / "Public-Tests" / "B01_synthetic" / "a_lib" / "runner" / "src"
    (main / "main.rs").write_text('Cfg { library: "l", symbol: "go" }\n')
    for d, c in [(a, "1.85.0"), (b, "nightly-2025-01-01"), (bb, "nightly")]:
        (d / "rust-toolchain.toml").write_text(f'[toolchain]\nchannel = "{c}"\n')
    for d in (pow_, a):
        (d / "src").mkdir()
        (d / "src" / "lib.rs").write_text(
            "#![allow(dead_code)]\n#![feature(raw_ref_op)]\n"
        )
    monkeypatch.setattr(translations, "_MOVING", {"nightly": "nightly-2026-08-05"})
    trees = _tree(root), _tree(battery)
    out = tmp_path / "out"
    out.mkdir()
    read = translations.read_all(str(root), str(battery))
    trs = {f"{t}/{n}": r for t, rs in read.items() for n, r in rs.items()}
    libs = translations.find_libs(str(battery))
    res = translations.build_all(trs, libs, str(out))
    assert list(res.items()) == [(at, ("built", "")) for at in crates]
    call = "{}: build --release --jobs 1 --{}; {}; ; {}"
    assert _calls(tmp_path) == sorted(
        [
            call.format(
                "aa/007_errno_pow_lib", "offline", "nightly-2026-01-18", "none"
            ),
            call.format("aa/a_lib", "offline", "1.85.0", "none"),
            call.format("aa/b_lib", "locked", "nightly-2025-01-01", "mine"),
            call.format("bb/a_lib", "offline", "nightly-2026-08-05", "none"),
            *(
                f"rustup toolchain install {c} --profile minimal --no-self-update"
                for c in (
                    "1.85.0",
                    "nightly-2025-01-01",
                    "nightly-2026-01-18",
                    "nightly-2026-08-05",
                )
            ),
        ]
    )
    # the nightly where every gate is one 1.94.1 has, and only there
    T = translations.Trans
    for gates, c in [
        ((), "1.94.1"),
        (("raw_ref_op",), "nightly-2026-01-18"),
        (("raw_ref_op", "c_variadic"), "1.94.1"),
        (("c_variadic",), "1.94.1"),
    ]:
        r = T("", True, None, False, True, "", None, frozenset(gates))
        assert translations._channel("x", r) == c, gates
        assert translations._channel("x", r._replace(channel="1.85.0")) == "1.85.0"
    # the libraries alone are left
    so = {
        "aa/007_errno_pow_lib": "lib007_errno_pow_lib.so",
        "aa/a_lib": "libl.so",
        "aa/b_lib": "libb_lib.so",
        "bb/a_lib": "libl.so",
    }
    assert {k: v for k, v in _tree(out).items() if v is not None} == {
        f"{at}/translated_rust/target/release/{lib}": f"of {at}\n".encode()
        for at, lib in so.items()
    }
    assert sorted(os.listdir(out)) == ["aa", "bb"]

    # a channel that moves and is not in the table
    for c in ("stable", "beta", "stable-x86_64-unknown-linux-gnu"):
        (bb / "rust-toolchain.toml").write_text(f'[toolchain]\nchannel = "{c}"\n')
        trees = _tree(root), _tree(battery)
        code, text = run("bb/a_lib")
        assert str(code).startswith(f"battery: bb/a_lib: channel {c} moves"), c
        assert not text and not _calls(tmp_path), c

    # outcomes: the first error line, paths relative; the last line with no
    # error; no library; and one excluded, whose channel is not looked at
    (pow_ / "fake.sh").write_text(
        "echo 'warning: unused' >&2\n"
        'echo "error: in $PWD/src/f.rs, ($PWD), $CARGO_TARGET_DIR/x" >&2\n'
        "echo 'error: aborting' >&2\nexit 101\n"
    )
    (a / "fake.sh").write_text("echo 'Compiling f' >&2\necho Killed >&2\nexit 101\n")
    (b / "fake.sh").write_text("exit 0\n")
    (bb / "c_src" / "include" / "f.h").unlink()
    trees = _tree(root), _tree(battery)
    lines = (
        "aa/007_errno_pow_lib: build failed, error: in src/f.rs, (.), target/x\n"
        "aa/a_lib: build failed, Killed\n"
        "aa/b_lib: build failed, no shared library libb_lib.so\n"
    )
    real = tmp_path / "t1"
    real.mkdir()
    (tmp_path / "t2").symlink_to(real)
    _calls(tmp_path)
    for d in ("t1", "t2"):
        monkeypatch.setattr(tempfile, "tempdir", str(tmp_path / d))
        assert run(*reversed(crates)) == (
            0,
            lines + "bb/a_lib: excluded, include/f.h is missing\n",
        )
        assert not list(real.iterdir())
        assert not [ln for ln in _calls(tmp_path) if ln.startswith("bb/")]

    # with nothing named: after the control, and not when it fails
    control: list[int] = []

    def run_c(battery: str, libs: list[object]) -> tuple[int, int, int]:
        control.append(len(libs))
        return 1, len(control) - 1, 0

    monkeypatch.setattr(translations, "run_c", run_c)
    _explained(tmp_path, {"T1": [at for at in crates if at != "bb/a_lib"]})
    code, text = run()
    assert code == 0 and text.endswith(
        "bb/a_lib: excluded, include/f.h is missing\n"
        "aa: 0 built, 0 excluded, 3 build failed\n"
        "bb: 0 built, 1 excluded, 0 build failed\n" + lines
    )
    _calls(tmp_path)
    results = (tmp_path / "translations.md").read_text()
    code, text = run()
    assert (tmp_path / "translations.md").read_text() == results
    assert (code, control) == (1, [4, 4])
    assert "build failed" not in text and not _calls(tmp_path)
    assert run("aa/a_lib", "aa/z_lib")[0] == "battery: aa/z_lib: no such translation"

    # one past the limit
    (a / "fake.sh").write_text("echo 'error: no' >&2\nsleep 60 &\nwait\n")
    trees = _tree(root), _tree(battery)
    monkeypatch.setattr(translations, "_LIMIT", 2)
    late = "aa/a_lib: build failed, still running after 2 s\n"
    assert run("aa/a_lib") == (0, late)


# a runner's crate in the workspace has its program, run.sh, and a
# translation's its library, lib.sh, or does not build
_CARGO_RUN = r"""#!/bin/sh
echo "$PWD" >> "$HOME/dirs"
d=$CARGO_TARGET_DIR/release
mkdir -p "$d"
if [ -d Public-Tests ]; then
  echo "$*" >> "$HOME/runners"
  for m in Public-Tests/*/*/runner; do
    n=$(sed -n 's/^name = "\(.*\)"$/\1/p' "$m/Cargo.toml")
    case " $* " in *" -p $n "*) cp "$m/run.sh" "$d/$n";; esac
  done
  exit
fi
if [ ! -f lib.sh ]; then echo "error: in $PWD/src/f.rs" >&2; exit 101; fi
for l in a_lib cc_lib; do cp lib.sh "$d/lib$l.so"; done
"""

# a translation's library says how its vector $v ends, $n the times it ran;
# the c passes, or is without the symbol
_RUNNER = r"""#!/bin/sh
echo "$*" >> "$HOME/args"
v=$6
say() { printf '{"%s":{"result":%s}}\n' "$v" "$1"; exit "$2"; }
fail() { say "\"VectorComparisonFailed\",\"diff\":\"$1\"" 1; }
crash() { say '"SegmentationFault"' 1; }
nosym() { echo "Couldn't find symbol/function with given name: go" >&2; exit 3; }
test -f "$4/test_vectors/$v" || exit 5
if [ "$7" = --rust ]; then
  n=$(($(cat "$4/$v.n" 2>/dev/null || echo 0) + 1))
  echo $n > "$4/$v.n"
  . "$4/translated_rust/target/release/lib$(basename "$4").so"
elif [ -f "$HOME/nosym" ]; then nosym
fi
say '"Pass"' 0
"""


def _run_fake(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    trans: dict[str, tuple[str | None, dict[str, object]]],
) -> Path:
    """_crates_fake with other translations, each its library's text, none
    when it does not build, and its result.json; a_lib then has vectors 1 to
    3 and a has_ub one, the other test cases none. Returns the checkout."""
    import translations

    root, battery, _ = _crates_fake(tmp_path, monkeypatch)
    (tmp_path / "bin" / "cargo").write_text(_CARGO_RUN)
    for d in (battery / "Public-Tests").glob("*/*_lib"):
        (d / "runner" / "Cargo.toml").write_text(f'[package]\nname = "r{d.name}"\n')
        (d / "runner" / "run.sh").write_text(_RUNNER)
        (d / "runner" / "run.sh").chmod(0o755)
    syn = battery / "Public-Tests" / "B01_synthetic"
    for i in "1234":
        v = _sum_vec(1, 1.5, has_ub="why") if i == "4" else _sum_vec(1, 1.5)
        (syn / "a_lib" / "test_vectors" / f"{i}.json").write_text(json.dumps(v))
    shutil.rmtree(root / "Test-Corpus")
    for at, (lib, res) in trans.items():
        t, n = at.split("/")
        s = "B01_organic" if n == "cc_lib" else "B01_synthetic"
        d = root / "Test-Corpus" / t / s / n / "translated"
        d.mkdir(parents=True)
        (d / "Cargo.toml").write_text('[package]\nname = "f"\n')
        (d / "result.json").write_text(json.dumps(res))
        if lib is not None:
            (d / "lib.sh").write_text(lib)
    num = len({at.split("/")[0] for at in trans}), len(trans)
    monkeypatch.setattr(translations, "_EXPECT", num)
    return root


def _md_rows(text: str, head: str) -> list[list[str]]:
    # a section's table, empty when there is none
    rows = text.partition(f"\n## {head}\n\n")[2].split("\n\n")[0].splitlines()[2:]
    return [ln[2:-2].split(" | ") for ln in rows]


def _published(*names: str) -> dict[str, object]:
    # a result.json that names the vectors failing
    fs = [{"vector": n, "reason": "r"} for n in names]
    return {"passed": False, "failures": fs, "vectors_failed": len(fs)}


_PASSED: dict[str, object] = {"passed": True, "vectors_failed": 0}


def test_translation_run(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # each way a translation's runs end, its row and its message
    import translations

    def at2(text: str) -> str:
        return f"if [ $v = 2.json ]; then {text}; fi\n"

    libs: dict[str, str | None] = {
        "bad/a_lib": at2('fail "1 in $4/x, $4 and $TMPDIR"'),
        "both/a_lib": at2("[ $n = 1 ] || crash; fail no"),
        "crash/a_lib": at2("crash"),
        "excl/a_lib": "crash\n",
        "flip/a_lib": at2('[ $n != 2 ] || fail "only then"')
        + "[ $v != 3.json ] || crash",
        "late/a_lib": at2("sleep 60"),
        "nobuild/a_lib": None,
        "nosym/a_lib": "nosym\n",
        "nums/a_lib": at2('fail "size 1$n, id $n.5"'),
        "ok/a_lib": "",
        "ok/cc_lib": "exit 9\n",
    }
    root = _run_fake(
        tmp_path, monkeypatch, {at: (t, _PASSED) for at, t in libs.items()}
    )
    c = root / "Test-Corpus" / "excl" / "B01_synthetic" / "a_lib" / "translated"
    (c / "c_src").mkdir()
    (c / "c_src" / "g.c").write_text("")
    monkeypatch.setattr(translations, "_TIMEOUT", 2)
    file = tmp_path / "translations.md"

    assert _trans_main(monkeypatch) == 1
    o = capsys.readouterr()
    assert o.out.endswith(
        "nosym: 1 built, 0 excluded, 0 build failed\n"
        "nums: 1 built, 0 excluded, 0 build failed\n"
        "ok: 2 built, 0 excluded, 0 build failed\n"
        "nobuild/a_lib: build failed, error: in src/f.rs\n"
    )
    assert o.err == "translations: 8 unexplained\n"
    text = file.read_text()
    assert text.startswith(
        "# Battery 01 of the public test corpus: public translations of the library"
        " programs\n\nbattery commit: of battery\ntranslations commit: of trans\n"
    )
    for ln in [
        "- Rust, where a translation names none: 1.94.1",
        "- where its feature gates are all raw_ref_op: nightly-2026-01-18",
        "- toolchains in use: 1.94.1",
        f"- lock files made: {translations._LOCKED}",
        "- limit a vector: 2 s",
        "- vectors, C build: 3 passed, 0 failed, 1 not run",
    ]:
        assert f"\n{ln}\n" in text, ln
    two = "2/3 (66.7%)"
    want = [
        ("bad", "a_lib", "fail", two),
        ("both", "a_lib", "fail", two),
        ("crash", "a_lib", "fail", two),
        ("excl", "a_lib", "excluded", ""),
        ("flip", "a_lib", "varies", "1/3 (33.3%)"),
        ("late", "a_lib", "fail", two),
        ("nobuild", "a_lib", "build failed", ""),
        ("nosym", "a_lib", "fail", "0/3 (0.0%)"),
        ("nums", "a_lib", "fail", two),
        ("ok", "a_lib", "pass", "3/3 (100.0%)"),
        ("ok", "cc_lib", "pass", "0/0 (n/a)"),
    ]
    same = {"excluded": "excluded", "pass": "same"}
    assert _md_rows(text, "Translations") == [
        [
            t,
            n,
            "" if k == "excluded" else "1.94.1",
            k,
            p,
            "pass",
            same.get(k, "differs"),
            "",
        ]
        for t, n, k, p in want
    ]
    assert "\n| excl | a_lib | g.c is not the battery's |\n" in text
    assert "\n| nobuild | a_lib | error: in src/f.rs |\n" in text
    # cando's message: relative, the failing run's, with numbers as N, or none
    i = text.index("\n## Failing and varying\n")
    assert [
        ln for ln in text[i:].splitlines() if "a_lib | fail" in ln or "flip |" in ln
    ] == [
        "| bad | a_lib | fail | 2.json |  | 2.json | 1 in x, . and bin |",
        "| both | a_lib | fail | 2.json |  | 2.json | the message is not the same in"
        " every run |",
        "| crash | a_lib | fail | 2.json |  | 2.json | SIGSEGV |",
        "| flip | a_lib | varies | 3.json | 2.json | 2.json | only then |",
        "| late | a_lib | fail | 2.json |  | 2.json | timeout |",
        "| nosym | a_lib | fail | 1.json 2.json 3.json |  | 1.json | Couldn't find"
        " symbol/function with given name: go |",
        "| nums | a_lib | fail | 2.json |  | 2.json | size N, id N.N |",
    ]

    # a process a vector: twice, ten more for a message and none for a timeout;
    # the option before the word; no has_ub vector; no runner where none runs
    args = [ln.split() for ln in (tmp_path / "home" / "args").read_text().splitlines()]
    rust = [a for a in args if a[6:] == ["--rust", "lib"]]
    assert len(args) - len(rust) == 3 and {tuple(a[6:]) for a in args} == {
        ("lib",),
        ("--rust", "lib"),
    }
    assert "4.json" not in {a[5] for a in args}
    num = {t: sum(f"/{t}/a_lib" in a[3] for a in rust) for t, *_ in want}
    more = dict.fromkeys(["bad", "both", "crash", "flip", "nosym", "nums"], 16)
    assert num == {**more, "excl": 0, "late": 6, "nobuild": 0, "ok": 6}
    assert not [a for a in rust if a[3].endswith("/cc_lib")]
    # the c's runners in one call, the translations', of a_lib alone, in one
    assert _calls(tmp_path, "runners") == [
        "build --release --locked -p r007_errno_pow_lib -p ra_lib -p rb_lib -p rcc_lib",
        "build --release --locked -p ra_lib",
    ]

    # named: a line each, nothing written, no error
    file.unlink()
    names = ["excl/a_lib", "flip/a_lib", "nobuild/a_lib", "nosym/a_lib", "ok/a_lib"]
    assert _trans_main(monkeypatch, *names, "ok/cc_lib") == 0
    assert capsys.readouterr().out == (
        "excl/a_lib: excluded, g.c is not the battery's\n"
        "flip/a_lib: varies, 1/3 (33.3%), 2.json: only then\n"
        "nobuild/a_lib: build failed, error: in src/f.rs\n"
        "nosym/a_lib: fail, 0/3 (0.0%), 1.json: Couldn't find symbol/function with"
        " given name: go\n"
        "ok/a_lib: pass, 3/3 (100.0%)\n"
        "ok/cc_lib: pass, 0/0 (n/a)\n"
    )
    assert _calls(tmp_path, "runners") == ["build --release --locked -p ra_lib"]
    assert _trans_main(monkeypatch, "excl/a_lib", "nobuild/a_lib", "ok/cc_lib") == 0
    assert not _calls(tmp_path, "runners")
    assert not file.exists()

    # the same status without that message, and the c without the symbol, stop
    ok = root / "Test-Corpus" / "ok" / "B01_synthetic" / "a_lib" / "translated"
    (ok / "lib.sh").write_text("echo 'no go' >&2\nexit 3\n")
    why = "battery: {}/1.json: unknown output, exit status 3: {}"
    assert _trans_main(monkeypatch, "ok/a_lib") == why.format("ok/a_lib", "no go")
    (tmp_path / "home" / "nosym").write_text("")
    msg = "Couldn't find symbol/function with given name: go"
    assert _trans_main(monkeypatch) == why.format("a_lib", msg)
    assert not file.exists()


def test_translation_explain(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # each result against the published one, and what explains a difference
    two = "if [ $v = 2.json ]; then fail no; fi\n"
    unknown = {"passed": False, **_published("unknown"), "vectors_failed": 1}
    trans: dict[str, tuple[str | None, dict[str, object]]] = {
        # reproduced: a pass, a fail, one by name, and two that do not build
        "a/a_lib": ("", _PASSED),
        "b/a_lib": (two, unknown),
        "c/a_lib": (two, _published("2")),
        "d/a_lib": (None, {"passed": False, "error": "build failed"}),
        "e/a_lib": (None, _published("3", "1", "2")),
        # not: a fail of other vectors, of fewer, a pass, a fail
        "f/a_lib": (two, _published("1")),
        "g/a_lib": (None, _published("2")),
        "h/a_lib": ("", unknown),
        "i/a_lib": (two, _PASSED),
        # whatever is published
        "j/a_lib": ("if [ $v$n = 2.json1 ]; then crash; fi\n", unknown),
    }
    root = _run_fake(tmp_path, monkeypatch, trans)
    file, docs = tmp_path / "translations.md", tmp_path / "semantics.md"

    def run(*args: str) -> tuple[int | str, str, str]:
        code = _trans_main(monkeypatch, *args)
        o = capsys.readouterr()
        return code, o.out, o.err

    # one explained, one with no paragraph, one that does not differ, one that
    # does not exist, and a paragraph with no entry
    ids = {"T1": ["f/a_lib"], "T2": ["g/a_lib"], "T3": ["c/a_lib", "z/a_lib"]}
    _explained(tmp_path, {**ids, "T9": ["h/a_lib"]})
    es = json.loads((tmp_path / "causes.json").read_text())
    (tmp_path / "causes.json").write_text(json.dumps(es[:3]))
    text = docs.read_text().replace("**T2.** is why.\n", "")
    docs.write_text(f"### Another\n\n**T2.** is why.\n\n{text}")
    code, _, err = run()
    assert (code, err) == (1, "translations: 7 unexplained\n")
    text = file.read_text()
    assert text.endswith(
        "\n## Unexplained\n\n| what | reason |\n|---|---|\n"
        "| T9 | paragraph, no entry |\n"
        "| c/a_lib | entry T3, same |\n"
        "| g/a_lib | no T2 paragraph in docs/semantics.md |\n"
        "| h/a_lib | no entry |\n"
        "| i/a_lib | no entry |\n"
        "| j/a_lib | no entry |\n"
        "| z/a_lib | entry T3, no such translation |\n"
        "\nunexplained: 7\n"
    )
    assert [(r[0], *r[-2:]) for r in _md_rows(text, "Translations")] == [
        *((t, "same", "") for t in "abcde"),
        ("f", "differs", "T1"),
        *((t, "differs", "") for t in "ghij"),
    ]

    # all explained, and --check
    _explained(
        tmp_path, {"T1": ["f/a_lib", "g/a_lib"], "T2": [f"{t}/a_lib" for t in "hij"]}
    )
    assert run()[::2] == (0, "translations: 0 unexplained\n")
    text = file.read_text()
    assert text.endswith("\n\nunexplained: 0\n") and "## Unexplained" not in text
    assert "\n| T1 | 2 | cT1 |\n| T2 | 3 | cT2 |\n" in text
    assert "\n| a | 1 | 0 | 0 | 1 | 1 | 1 | 0 |\n" in text
    assert "\n| g | 1 | 0 | 1 | 0 | 0 | 0 | 1 |\n" in text
    code, out, _ = run("--check")
    assert code == 0 and "@@" not in out and file.read_text() == text
    bad = text.replace("| T1 | 2 |", "| T1 | 3 |")
    file.write_text(bad)
    code, out, _ = run("--check")
    assert code == 1 and "-| T1 | 3 | cT1 |\n+| T1 | 2 | cT1 |\n" in out
    assert out.endswith("g/a_lib: build failed, error: in src/f.rs\n")
    assert file.read_text() == bad
    file.unlink()

    # what would compare nothing, and names
    battery = str(tmp_path / "battery")
    for args in (["c/a_lib"], ["a_lib"], ["--lock"], ["--root", str(root)]):
        assert run("--check", *args)[0] == 2, args
    assert run("--check", "--battery", battery)[0] == 2
    assert run("f/a_lib") == (0, "f/a_lib: fail, 2/3 (66.7%), 2.json: no\n", "")
    assert run("--root", str(root), "--battery", battery)[0] == 0
    assert not file.exists()

    # malformed entries, before anything runs
    (tmp_path / "home" / "args").unlink()
    e = {"id": "T1", "cause": "c", "translations": ["f/a_lib"]}
    for es, says in [
        (e, "not a list"),
        (["T1"], "entry 'T1' is not"),
        ([{**e, "more": 1}], "is not {id, cause, translations}"),
        ([{"id": "T1", "cause": "c"}], "is not"),
        ([{**e, "id": "D1"}], "is not"),
        ([{**e, "id": "T01"}], "is not"),
        ([{**e, "cause": ""}], "is not"),
        ([{**e, "translations": []}], "is not"),
        ([{**e, "translations": "f/a_lib"}], "is not"),
        ([{**e, "translations": [1]}], "is not"),
        ([e, {**e, "id": "T2"}], "f/a_lib is there twice"),
        ([e, {**e, "translations": ["g/a_lib"]}], "T1 is there twice"),
    ]:
        (tmp_path / "causes.json").write_text(json.dumps(es))
        code, _, _ = run()
        assert str(code).startswith("battery: ") and says in str(code), es

    # malformed failures, naming the translation
    res = root / "Test-Corpus/c/B01_synthetic/a_lib/translated/result.json"
    good = _published("2")
    for v in [
        {**good, "failures": None},
        {**good, "failures": []},
        {**good, "failures": ["2"]},
        {**good, "failures": [{"reason": "r"}]},
        {**good, "failures": [{"vector": 2}]},
        {**good, "vectors_failed": 2},
        {**good, "passed": True},
        {**unknown, "passed": True},
        _published("2", "2"),
        _published("2", "unknown"),
        _published(""),
    ]:
        res.write_text(json.dumps(v))
        assert run("a/a_lib")[0] == (
            "battery: c/a_lib: result.json's failures is malformed"
        ), v
    assert not (tmp_path / "home" / "args").exists() and not file.exists()


def test_translation_results() -> None:
    # the committed results agree with themselves, the causes, the docs, the
    # pinned commits and the library vectors' results
    import re

    import translations
    from battery import _frac, _subsection

    def text(*p: str) -> str:
        return Path(_ROOT, *p).read_text()

    md = text("bench", "battery01", "translations.md")
    lines = md.splitlines()
    for what in ("battery", "translations"):
        pin = re.search(r"^commit=(\w+)$", text("scripts", f"fetch_{what}.sh"), re.M)
        assert pin and f"{what} commit: {pin[1]}" in lines
    lib = _md_rows(text("bench", "battery01", "lib-results.md"), "Test cases")
    vecs, ub = (sum(int(r[i]) for r in lib) for i in (3, 4))
    assert f"- vectors, C build: {vecs - ub} passed, 0 failed, {ub} not run" in lines
    # the nightly, where the results and the pins say
    night = translations._NIGHTLY
    assert f"- where its feature gates are all raw_ref_op: {night}" in lines
    assert f"- toolchains in use: {translations._RUST}, {night}" in lines
    assert f"; {night}, `rustc 1.94.0-nightly (" in text("VERSIONS.md")
    to_run = {r[0]: int(r[3]) - int(r[4]) for r in lib}

    def rows(head: str) -> list[list[str]]:
        return _md_rows(md, head)

    trs = rows("Translations")
    assert len(trs) == 17 * 80 == translations._EXPECT[1]
    # the 60 crates with #![feature(raw_ref_op)], 20 of each of three
    gated = [r[0] for r in trs if r[2] == night]
    assert {t: gated.count(t) for t in gated} == dict.fromkeys(
        ["c2rust", "c2saferrust", "laertes"], 20
    )
    ats = [f"{r[0]}/{r[1]}" for r in trs]
    assert ats == sorted(set(ats), key=lambda a: a.split("/"))
    kinds = {"pass", "fail", "varies", "build failed", "excluded"}
    for r in trs:
        assert r[3] in kinds and r[5] in ("pass", "fail"), r
        # a difference has a cause, and nothing else one
        assert (r[6] == "differs") == bool(r[7]), r
        assert (r[6] == "excluded") == (r[3] == "excluded"), r
        if r[3] == "pass":
            assert r[4] == _frac(to_run[r[1]], to_run[r[1]]), r

    # the translators' rows are the sums
    own = {t: [r for r in trs if r[0] == t] for t in dict.fromkeys(r[0] for r in trs)}
    assert rows("Translators") == [
        [
            t,
            *(
                str(n)
                for n in (
                    len(rs),
                    sum(r[3] == "excluded" for r in rs),
                    sum(r[3] == "build failed" for r in rs),
                    sum(r[3] == "pass" for r in rs),
                    sum(r[5] == "pass" for r in rs),
                    sum(r[6] == "same" for r in rs),
                    sum(r[6] == "differs" for r in rs),
                )
            ),
        ]
        for t, rs in own.items()
    ]

    # the causes: the file's, each with a paragraph and its translations' rows
    es = json.loads(text("bench", "battery01", "translation-causes.json"))
    for e in es:
        assert e["translations"] == [a for a, r in zip(ats, trs) if r[7] == e["id"]]
    assert rows("Causes of the differences") == [
        [e["id"], str(len(e["translations"])), e["cause"]] for e in es
    ]
    sub = _subsection(text("docs", "semantics.md"), translations._HEAD)
    assert re.findall(r"^\*\*(T\d+)\.\*\*", sub, re.M) == [e["id"] for e in es]

    # a row for each that does not pass, its vectors those not passed
    for head, ks in [
        ("Excluded", {"excluded"}),
        ("Build failures", {"build failed"}),
        ("Failing and varying", {"fail", "varies"}),
    ]:
        got = [f"{r[0]}/{r[1]}" for r in rows(head)]
        assert got == [a for a, r in zip(ats, trs) if r[3] in ks], head
    ran = {a: r for a, r in zip(ats, trs)}
    for r in rows("Failing and varying"):
        n, bad = to_run[r[1]], len(r[3].split()) + len(r[4].split())
        row = ran[f"{r[0]}/{r[1]}"]
        assert bad and row[3:5] == [r[2], _frac(n - bad, n)], r
        assert r[5] in (r[3] + " " + r[4]).split() and r[6], r
    assert "## Unexplained" not in lines and lines[-1] == "unexplained: 0"


def test_translation_locks() -> None:
    # the committed lock files: the index naming one for each translation with
    # dependencies, as many a translator as the adr gives, each text kept once
    # under its sha256, with nothing unpinned
    import datetime
    import hashlib
    import re
    import tomllib

    import translations

    def text(*p: str) -> str:
        return Path(_ROOT, *p).read_text()

    results = text("bench", "battery01", "lib-results.md")
    names = set(re.findall(r"^\| (\w+_lib) \| B01_", results, re.M))
    adr = text("docs", "adr", "0045-translations.md")
    table = adr[adr.index("| translator | no copied C |") :].split("\n\n")[0]
    want = {}
    for row in table.splitlines()[2:]:
        t, _, deps = row.strip("| ").split(" | ")[:3]
        want[t] = int(deps)
    assert want.pop("all") == sum(want.values()) and len(want) == 17
    d = Path(_ROOT) / "bench" / "battery01" / "locks"
    idx_name = translations._INDEX
    idx = json.loads((d / idx_name).read_text())
    assert list(idx) == sorted(idx)
    got: dict[str, int] = {}
    for at in idx:
        t, n = at.split("/")
        assert n in names, at
        got[t] = got.get(t, 0) + 1
    assert got == {t: n for t, n in want.items() if n}
    # every file named, the one in use, and none of another's text
    files = sorted(p for p in d.iterdir() if p.name not in ("runner.lock", idx_name))
    assert {f.name for f in files} == {f"{n}.lock" for n in idx.values()}
    for at, n in idx.items():
        assert translations._lock(at) == str(d / f"{n}.lock"), at
    assert len({f.read_bytes() for f in files}) == len(files) < len(idx)
    for f in files:
        assert hashlib.sha256(f.read_bytes()).hexdigest()[:16] == f.stem, f
        own = 0
        for p in tomllib.loads(f.read_text())["package"]:
            if "source" not in p:
                own += 1
                continue
            pin = p.get("checksum", "") + "#" + p["source"].partition("#")[2]
            assert re.fullmatch(r"[0-9a-f]{64}#|#[0-9a-f]{40}", pin), (f, p)
        # the crate itself
        assert own == 1, f
    datetime.date.fromisoformat(translations._LOCKED)
    # the runners' and the translations'
    assert adr.count(f"made {translations._LOCKED}") == 2
    commit = re.search(r"\b[0-9a-f]{40}\b", text("scripts", "fetch_translations.sh"))
    assert commit
    entry = text("THIRD_PARTY_NOTICES").partition("\nbench/battery01/locks\n")[2]
    assert f"\nCommit: {commit[0]}\n" in entry.split("\n====")[0]


def test_translation_subset(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # the named ones alone, built, run and held against their rows
    import translations

    two = "if [ $v = 2.json ]; then fail no; fi\n"
    trans: dict[str, tuple[str | None, dict[str, object]]] = {
        "aa/007_errno_pow_lib": (None, {"passed": False}),
        "aa/a_lib": ("", _PASSED),
        "aa/cc_lib": ("", _PASSED),
        "bb/a_lib": (two, _published("2")),
        "bb/cc_lib": (None, _PASSED),
        "zz/a_lib": (two, _PASSED),
    }
    root = _run_fake(tmp_path, monkeypatch, trans)
    battery, home = tmp_path / "battery", tmp_path / "home"
    subset = [f"{t}/{n}" for t in ("aa", "bb") for n in ("a_lib", "cc_lib")]
    monkeypatch.setattr(translations, "_SUBSET", (("a_lib", "cc_lib"), ("aa", "bb")))
    # a cargo that logs the crate, and a toolchain for one in and one out
    log = "sed -n 's/^name = //p' Cargo.toml >> \"$HOME/built\""
    (tmp_path / "bin" / "cargo").write_text(_CARGO_RUN.replace("\n", f"\n{log}\n", 1))
    for at in trans:
        t, n = at.split("/")
        [d] = (root / "Test-Corpus" / t).glob(f"*/{n}/translated")
        (d / "Cargo.toml").write_text(f'[package]\nname = "{at}"\n')
        c = {"bb/a_lib": "1.90.0", "zz/a_lib": "1.85.0"}.get(at)
        if c:
            (d / "rust-toolchain.toml").write_text(f'[toolchain]\nchannel = "{c}"\n')
    # the c fails its vectors when the file is there
    run_sh = battery / "Public-Tests" / "B01_synthetic" / "a_lib" / "runner" / "run.sh"
    run_sh.write_text(_RUNNER.replace("then nosym\n", "then fail c\n"))

    file = tmp_path / "translations.md"
    trees = _tree(root), _tree(battery), _tree(tmp_path / "locks")

    def run(*args: str) -> tuple[int | str, str, str]:
        old = file.read_bytes() if file.exists() else None
        code = _trans_main(monkeypatch, *args)
        assert (_tree(root), _tree(battery), _tree(tmp_path / "locks")) == trees
        if args:
            assert (file.read_bytes() if file.exists() else None) == old, args
        o = capsys.readouterr()
        return code, o.out, o.err

    # the whole, an unexplained difference and a stray entry outside the subset
    _explained(tmp_path, {"T1": ["bb/cc_lib"], "T2": ["yy/a_lib"]})
    assert run()[::2] == (1, "translations: 2 unexplained\n")
    good = file.read_text()
    for f in ("log", "built", "args", "runners"):
        (home / f).unlink()

    # its rows, in the file's order; a runner for the c and one for the rest
    rows = [
        "| aa | a_lib | 1.94.1 | pass | 3/3 (100.0%) | pass | same |  |\n",
        "| aa | cc_lib | 1.94.1 | pass | 0/0 (n/a) | pass | same |  |\n",
        "| bb | a_lib | 1.90.0 | fail | 2/3 (66.7%) | fail | same |  |\n",
        "| bb | cc_lib | 1.94.1 | build failed |  | pass | differs | T1 |\n",
        "| bb | cc_lib | error: in src/f.rs |\n",
        "| bb | a_lib | fail | 2.json |  | 2.json | no |\n",
    ]
    assert all(good.count(r) == 1 for r in rows)
    control = (
        "a_lib: 3 passed, 0 failed, 1 not run\ncc_lib: 0 passed, 0 failed, 0 not run\n"
    )
    code, out, err = run("--subset")
    assert (code, err) == (0, "translations: 0 unexplained\n")
    assert out.startswith(control + "".join(rows) + "aa: 2 built, ")
    assert _calls(tmp_path, "built") == sorted(f'"{at}"' for at in subset)
    assert _calls(tmp_path, "runners") == [
        "build --release --locked -p ra_lib",
        "build --release --locked -p ra_lib -p rcc_lib",
    ]
    assert {ln.split()[3] for ln in _calls(tmp_path)} == {"1.90.0", "1.94.1"}
    ran = [a.split() for a in _calls(tmp_path, "args")]
    num = {at: sum(a[3].endswith(f"/{at}") for a in ran) for at in trans}
    assert num == {**dict.fromkeys(trans, 0), "aa/a_lib": 6, "bb/a_lib": 16}

    # the committed rows, whatever the others are
    code, out, err = run("--subset", "--check")
    assert (code, err) == (0, "translations: 0 unexplained\n")
    assert out.startswith(control + "aa: 2 built, ")
    other = "| zz | a_lib | 1.85.0 | fail | 2/3 (66.7%) | pass | differs |  |\n"
    assert good.count(other) == 1
    file.write_text(good.replace(other, ""))
    assert run("--subset", "--check")[0] == 0

    # an outcome, a count, the published result, a cause, a failing vector, a
    # message of each kind
    for i, old, new in [
        (0, "| pass | 3", "| varies | 3"),
        (2, "2/3 (66.7%)", "1/3 (33.3%)"),
        (0, "| pass | same", "| fail | same"),
        (3, "T1", "T2"),
        (5, "| 2.json |  |", "| 1.json 2.json |  |"),
        (5, "| no |", "| yes |"),
        (4, "src/f.rs", "src/g.rs"),
    ]:
        bad = rows[i].replace(old, new)
        assert bad != rows[i]
        file.write_text(good.replace(rows[i], bad))
        code, out, err = run("--subset", "--check")
        assert (code, err) == (1, "translations: 0 unexplained\n"), bad
        assert f"-{bad}+{rows[i]}" in out, bad
    # a row missing, and the file
    for r in rows:
        file.write_text(good.replace(r, ""))
        code, out, _ = run("--subset", "--check")
        assert code == 1 and f"\n+{r}" in out and "\n-|" not in out, r
    file.unlink()
    code, out, _ = run("--subset", "--check")
    assert code == 1 and "".join(f"+{r}" for r in rows) in out

    # unexplained, though the rows are the committed ones
    _explained(tmp_path, {"T2": ["zz/a_lib"]})
    run()
    for args in (["--subset"], ["--subset", "--check"]):
        code, out, err = run(*args)
        assert code == 1 and "@@" not in out, args
        assert err == (
            "bb/cc_lib: unexplained, no entry\ntranslations: 1 unexplained\n"
        ), args
    _explained(tmp_path, {"T1": ["bb/cc_lib"]})
    file.write_text(good)

    # a vector the c fails, before any translation is built
    (home / "nosym").write_text("")
    _calls(tmp_path, "built")
    _calls(tmp_path, "runners")
    code, out, err = run("--subset", "--check")
    assert code == 1 and out.startswith("a_lib: 0 passed, 3 failed, 1 not run\n")
    assert err.startswith("a_lib/1.json: fail: c\n")
    assert not _calls(tmp_path, "built")
    assert _calls(tmp_path, "runners") == [
        "build --release --locked -p ra_lib -p rcc_lib"
    ]

    for args in (["aa/a_lib"], ["a_lib"], ["--lock"], ["--root", str(root)]):
        assert run("--subset", *args)[0] == 2, args


def test_translation_job() -> None:
    # the workflow's job against the script, the fetch scripts and the proofs
    # job, and the subset's rows
    import re

    import translations

    def text(*p: str) -> str:
        return Path(_ROOT, *p).read_text()

    head, _, body = text(".github", "workflows", "ci.yml").partition("\njobs:\n")
    parts = re.split(r"^  ([\w-]+):\n", body, flags=re.M)
    jobs = dict(zip(parts[1::2], parts[2::2]))
    names = list(jobs)
    i = names.index("translations")
    assert names[i - 1 : i + 2] == ["battery", "translations", "proofs"]
    job = jobs["translations"]

    def steps(j: str) -> list[str]:
        return re.split(r"^      - ", j.partition("\n    steps:\n")[2], flags=re.M)[1:]

    # its own rust, and the proofs job's the workflow's
    own = re.findall(r"^ +RUST_VERSION: (\S+)$", job, re.M)
    assert own == [translations._RUST]
    everyone = re.findall(r"^  RUST_VERSION: (\S+)$", head, re.M)
    pin = re.search(
        r"^rust: (\S+), installed by rustup in the proofs", text("VERSIONS.md"), re.M
    )
    assert pin and everyone == [pin[1]] and "RUST_VERSION:" not in jobs["proofs"]
    install = [s for s in steps(jobs["proofs"]) if s.startswith("name: install rust\n")]
    assert len(install) == 1 and install[0] in steps(job)

    assert steps(job)[-1].splitlines()[-1].strip() == (
        "run: bash scripts/fetch_battery.sh && bash scripts/fetch_translations.sh"
        " && python3 bench/translations.py --subset --check"
    )

    # each checkout's cache: the directory its script makes, by its commit
    xdg = re.search(r"^      XDG_CACHE_HOME: (\S+)$", job, re.M)
    assert xdg
    cached = []
    for what, key in [("battery", "battery01-lib"), ("translations", "translations")]:
        sh = text("scripts", f"fetch_{what}.sh")
        d = re.search(
            r'^dir="\$\{XDG_CACHE_HOME:-\$HOME/\.cache\}/(\S+-)\$commit"$', sh, re.M
        )
        assert d and len(re.findall(r"^commit=\w{40}$", sh, re.M)) == 1
        get = f"$(sed -n 's/^commit=//p' scripts/fetch_{what}.sh)"
        assert f'echo "{what}={get}" >> "$GITHUB_OUTPUT"\n' in job
        out = "${{ steps.pin.outputs." + what + " }}"
        cached.append(
            "uses: actions/cache@v4\n        with:\n"
            f"          path: {xdg[1]}/{d[1]}{out}\n          key: {key}-{out}\n"
        )
    assert [s for s in steps(job) if "actions/cache" in s] == cached
    # the battery's is the one its own job has
    assert cached[0].replace("outputs.battery", "outputs.commit") in steps(
        jobs["battery"]
    )

    # the subset: rows of the results, and what they show
    md = text("bench", "battery01", "translations.md")
    cases, trs = translations._SUBSET
    assert (len(set(cases)), len(set(trs))) == (5, 3) and "c2rust" in trs
    ats = {f"{t}/{n}" for t in trs for n in cases}
    rows = {f"{r[0]}/{r[1]}": r for r in _md_rows(md, "Translations")}
    assert ats <= set(rows)
    kinds = {rows[at][3] for at in ats}
    assert kinds == {"pass", "fail", "build failed"}
    again = {at for at in ats if rows[at][3:7:2] == ["fail", "fail"]}
    assert any(rows[at][6] == "same" for at in again)
    assert any(os.path.exists(translations._lock(at)) for at in ats)
    lib = _md_rows(text("bench", "battery01", "lib-results.md"), "Test cases")
    assert {r[1] for r in lib if r[0] in cases} == {"B01_synthetic", "B01_organic"}
    # output, a floating array and an array of structs, in the messages
    says = "\n".join(
        r[6] for r in _md_rows(md, "Failing and varying") if f"{r[0]}/{r[1]}" in ats
    )
    for pat in (r"^Stdout diff: ", r'"\w+":\[-?\d+\.\d', r'"\w+":\[\{'):
        assert re.search(pat, says, re.M), pat


def test_translation_counts() -> None:
    # the counts as the docs and README.md give them
    import translations
    from battery import _subsection

    def text(*p: str) -> str:
        return Path(_ROOT, *p).read_text()

    own = _md_rows(text("bench", "battery01", "translations.md"), "Translators")
    num, excl, nobuild, ok, _, same, differ = (
        sum(int(r[i]) for r in own) for i in range(1, 8)
    )
    assert excl == 0 and same + differ == num
    ran = num - nobuild
    readme = " ".join(text("README.md").split())
    for s in (
        f"{num:,}, by {len(own)} translators",
        f"the {ran:,} that build",
        f"{same:,} reproduce their published result and {differ} differ",
        "(`bench/battery01/translations.md`)",
    ):
        assert s in readme, s
    doc = " ".join(
        _subsection(text("docs", "semantics.md"), translations._HEAD).split()
    )
    for s in (
        f"each of {len(own)} translators, {num:,} crates",
        f"of the {num:,}, {ok:,} pass, {ran - ok} fail, {nobuild} do not build",
        f"{same:,} results are the published ones and {differ} differ",
    ):
        assert s in doc, s


def _runner(fields: list[Any], structs: Any = None, enums: Any = None) -> Any:
    from battery_lib import Runner

    return Runner(fields, "go", [], None, structs or {}, enums or {}, None)


def test_fuzz_decode(tmp_path: Path) -> None:
    # bytes by hand for every type, as the arbitrary crate reads them, and
    # encode's bytes decoded back
    import random
    import tomllib

    from battery_lib import _FLOATS, _INTS, read_runner, write_text
    from migration import _SPECIAL, _Draw, decode, encode

    # the version decode was written from, the only one in the runners' lock
    p = Path(_ROOT, "bench", "battery01", "locks", "runner.lock")
    pkgs = tomllib.loads(p.read_text())["package"]
    vers = [(k["name"], k["version"]) for k in pkgs if "arbitrary" in k["name"]]
    assert vers == [("arbitrary", "1.5.0"), ("derive_arbitrary", "1.5.0")], vers

    structs = {"P": [("x", ("f32",)), ("t", ("[]", ("u8",), 2))]}
    enums = {"K": ["A", "B", "C"], "One": ["A"]}
    vec, opt, kind = ("Vec", ("u8",)), ("Option", ("c_int",)), ("enum", "K")
    grid = ("[]", ("[]", ("struct", "P"), 2), 1)
    cases: list[tuple[Any, bytes, Any]] = [
        (("c_char",), b"\xff", -1),
        (("c_uchar",), b"\xff", 255),
        (("c_ushort",), b"\1\2", 0x201),
        (("c_int",), b"\xfe\xff\xff\xff", -2),
        (("c_uint",), b"\xfe\xff\xff\xff", 4294967294),
        (("c_ulonglong",), b"\1\0\0\0\0\0\0\x80", (1 << 63) + 1),
        (("i16",), b"\0\x80", -32768),
        (("i32",), b"\1\2\3\4", 0x4030201),
        (("u8",), b"\x80", 128),
        (("u16",), b"\0\x80", 32768),
        (("u32",), b"\1\2\3\x84", 0x84030201),
        (("u64",), b"\1\2\3\4\5\6\7\x88", 0x8807060504030201),
        (("usize",), b"\1\2\3\4\5\6\7\x88", 0x8807060504030201),
        (("bool",), b"\2", 0),
        (("bool",), b"\xff", 1),
        (("f32",), b"\0\0\x80\x3f", 0x3F800000),
        (("f64",), b"\0\0\0\0\0\0\xf0\x3f", 0x3FF << 52),
        # a nan's payload and sign
        (("c_float",), b"\x23\1\xc0\xff", 0xFFC00123),
        (("c_double",), b"\x23\1\0\0\0\0\xf8\x7f", 0x7FF8000000000123),
        # zeros past the end, a sign not among them
        (("c_int",), b"", 0),
        (("c_int",), b"\xff\xff", 0xFFFF),
        (("usize",), b"\1\2", 0x201),
        (("c_double",), b"\1", 1),
        # an element after each odd byte, until an even one or the end
        (vec, b"", []),
        (vec, b"\1\5\xff\6\2\7", [5, 6]),
        (vec, b"\1\5\1", [5, 0]),
        (("Vec", ("i16",)), b"\1\1\0\1\2", [1, 2]),
        (("CString",), b"\1a\1\0\1b\0c", b"ab"),
        (("CString",), b"\1\0\1", b""),
        (opt, b"", None),
        (opt, b"\2\7", None),
        (opt, b"\1\7", 7),
        (opt, b"\1", 0),
        # a variant of three for each third of the u32
        (kind, b"", 0),
        (kind, b"\x55\x55\x55\x55", 0),
        (kind, b"\x56\x55\x55\x55", 1),
        (kind, b"\xaa\xaa\xaa\xaa", 1),
        (kind, b"\xab\xaa\xaa\xaa", 2),
        (kind, b"\xff\xff\xff\xff", 2),
        (("enum", "One"), b"\xff\xff\xff\xff", 0),
        (
            grid,
            b"\0\0\x80\x3f\1\2\0\0\0\x40\3",
            [[{"x": 0x3F800000, "t": [1, 2]}, {"x": 0x40000000, "t": [3, 0]}]],
        ),
    ]
    for t, data, want in cases:
        r = _runner([("a", t)], structs, enums)
        assert decode(r, data, "t_lib") == {"a": want}, (t, data)
        # the value after it starts where it ends
        assert decode(r, encode(r, {"a": want}, "t_lib"), "t_lib") == {"a": want}
    heads = {t[0] for t, _, _ in cases} | {"struct"}
    scalars = {*_INTS, *_FLOATS, "bool"}
    assert heads == scalars | {"Vec", "CString", "Option", "enum", "struct", "[]"}
    two = _runner([("a", vec), ("b", ("c_ushort",)), ("c", ("bool",))])
    got = decode(two, b"\1\5\0\1\2\1\xff\xff", "t_lib")
    assert got == {"a": [5], "b": 0x201, "c": 1}
    assert decode(_runner([]), b"\1", "t_lib") == {}

    # back again, for each shape and for all of them in a state
    rs = tmp_path / "main.rs"
    rs.write_text(_LIB_RS)
    every = read_runner(str(rs), "t_lib")
    tail = ("z", ("c_int",))
    shapes = [_runner([("a", t), tail], structs, enums) for t, _, _ in cases]
    for r, n in [*((r, 60) for r in shapes), (every, 600)]:
        d = _Draw(r, "t_lib", 1)
        for _ in range(n):
            st = d.shaped()
            back = decode(r, encode(r, st, "t_lib"), "t_lib")
            assert back == st
            # a state battery_lib.py takes
            assert write_text(r, back) == write_text(r, st)
    for fmt, bits in _SPECIAL.items():
        r = _runner([("a", (next(k for k, f in _FLOATS.items() if f == fmt),))])
        for b in bits:
            assert decode(r, encode(r, {"a": b}, "t"), "t") == {"a": b}
    # any bytes are a state, and its encoding the same one
    raw = random.Random(3)
    for n in range(200):
        st = decode(every, raw.randbytes(n), "t_lib")
        assert decode(every, encode(every, st, "t_lib"), "t_lib") == st

    for t in [("*", ("c_int",), True), ("Vec", ("i8",))]:
        r = _runner([("a", t)])
        for act in (
            lambda r=r: decode(r, b"\1", "t_lib"),
            lambda r=r: encode(r, {"a": [1]}, "t_lib"),
            lambda r=r: _Draw(r, "t_lib", 1).value(r.fields[0][1], 1),
        ):
            with pytest.raises(SystemExit) as e:
                act()
            assert "t_lib: no " in str(e.value) and "for type" in str(e.value)


def test_fuzz_inputs(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # the same files every time, what they hold, and the distinct inputs: every
    # vector's, then _COUNT in all or every state
    import hashlib
    import itertools
    import math

    import migration
    from battery_lib import _FLOATS, _float, read_json, read_runner, write_text
    from migration import (
        _COUNT,
        _PATTERNS,
        _SEED,
        _SHARES,
        _SPECIAL,
        decode,
        draw_files,
        make_files,
        make_inputs,
        space,
    )

    rs = tmp_path / "main.rs"
    rs.write_text(_LIB_RS)
    r = read_runner(str(rs), "t_lib")
    js = json.loads(
        "{" + ", ".join(f'"{f}": {x}' for f, (x, _) in _LIB_STATE.items()) + "}"
    )
    own = read_json(r, js, "t_lib/1.json")
    files = make_files(r, "t_lib", [own])
    assert files == make_files(r, "t_lib", [own], _SEED)
    assert list(files) == [f"s{i:04}" for i in range(1, 1001)]
    digest = hashlib.sha256(b"".join(f"{n} {b!r}\n".encode() for n, b in files.items()))
    # another one is another generator, and needs another _VERSION
    assert digest.hexdigest() == (
        "dd2dd6ef4e47e24830fb4dd7cfaa0de11f8fb559eb3889aaf31760febb633453"
    )
    for other in (make_files(r, "t_lib", [own], _SEED + 1), make_files(r, "u", [own])):
        assert list(other) == list(files)
        assert sum(other[n] == b for n, b in files.items()) < 50

    states = [decode(r, b, "t_lib") for b in files.values()]
    raw, shaped = _SHARES["raw"], _SHARES["shaped"]
    assert raw + shaped + _SHARES["vector"] == 1000
    assert len({len(b) for b in list(files.values())[:raw]}) > 3
    mine = states[raw : raw + shaped]
    top, most = (1 << 31) - 1, (1 << 64) - 1
    for k, want in [
        ("c_int", {-top - 1, -top, -2, -1, 0, 1, 2, top - 1, top, 127, 128, 255, 256}),
        ("usize", {0, 1, 2, top, top + 1, 2 * top + 1, 1 << 63, most - 1, most}),
        ("u8", {0, 1, 127, 128, 254, 255}),
    ]:
        q = _runner([("a", (k,))])
        ints = {decode(q, b, "t")["a"] for b in make_files(q, "t", []).values()}
        assert ints >= want and len(ints) > 100, k
    assert {s["c"] for s in mine} >= {-128, -1, 0, 1, 127}
    for f, t in (("f", "f32"), ("d", "c_double")):
        assert {s[f] for s in mine} >= set(_SPECIAL[_FLOATS[t]]), f
        vals = [_float(_FLOATS[t], s[f]) for s in mine]
        assert sum(0 < abs(x) <= 1000 for x in vals) > shaped / 2, f
    for f in ("s", "points"):
        sizes = {len(s[f]) for s in mine}
        assert 0 in sizes and 1 in sizes and max(sizes) > 100, f
        for n in ("n", "u"):
            off = {s[n] - len(s[f]) for s in mine if len(s[f]) > 20}
            assert off >= {-1, 0, 1}, (n, f)
    assert sum(s["s"].isascii() and s["s"].isalnum() for s in mine) > 20
    assert {s["k"] for s in mine} == {0, 1} and {s["b"] for s in mine} == {0, 1}
    assert any(s["o"] is None for s in mine) and any(s["o"] for s in mine)
    # the vector's state but for one field or two
    near = [sum(s[f] != own[f] for f in own) for s in states[raw + shaped :]]
    assert set(near) == {0, 1, 2}
    # with no vector, shaped ones for them
    none = list(make_files(r, "t_lib", []).values())
    assert none[: raw + shaped] == list(files.values())[: raw + shaped]
    assert len(none) == 1000

    # the files go on, the first thousand as they were
    more = list(itertools.islice(draw_files(r, "t_lib", [own]), 2000))
    assert more[:1000] == list(files.values()) and len(set(more)) > 1700
    assert make_files(r, "t_lib", [own], n=1500) == {
        f"s{i:04}": b for i, b in enumerate(more[:1500], 1)
    }

    num, xs = make_inputs(r, "t_lib", {"1": own})
    head = ["vec_1", "zero", *(f"pattern{n}" for n in _PATTERNS)]
    assert [x.name for x in xs[:6]] == head and xs[0].state == own
    first = {write_text(r, x.state): x.name for x in xs[:6]}
    drawn = make_files(r, "t_lib", [own], n=num - 6)
    for n, b in drawn.items():
        first.setdefault(write_text(r, decode(r, b, "t_lib")), n)
    # until the thousandth, and no file more
    assert [x.name for x in xs] == list(first.values()) and len(xs) == _COUNT
    assert xs[-1].name == list(drawn)[-1]
    assert all(x.data == drawn[x.name] for x in xs[6:])
    by = {x.name: x for x in xs}
    assert by["pattern16"].opt == ["--pattern", "16"]
    assert by["pattern16"].state["c"] == 85 and by["pattern16"].state["b"] == 1
    assert len({repr(x.state) for x in xs}) == len(xs) < num

    # 017_signed_length_confusion_lib: one int, its vector's 99 among them,
    # where 300 distinct of a thousand files had none near 100
    q = _runner([("data", ("c_int",))])
    vecs = {"test02": {"data": 99}, "test03": {"data": -1}, "test04": {"data": 99}}
    num, xs = make_inputs(q, "t_lib", vecs)
    assert [x.name for x in xs[:2]] == ["vec_test02", "vec_test03"]
    assert len(xs) == _COUNT and num > 3000
    assert [x.state["data"] for x in xs].count(99) == 1

    # every state where there are fewer: two, one, and each of 512 and of 9
    num, xs = make_inputs(_runner([("b", ("bool",))]), "t_lib", {})
    assert (num, [x.name for x in xs]) == (5, ["zero", "pattern16"])
    num, xs = make_inputs(_runner([]), "t_lib", {"1": {}})
    assert (num, [(x.name, x.state) for x in xs]) == (6, [("vec_1", {})])
    two = _runner([("b", ("bool",)), ("u", ("u8",))])
    num, xs = make_inputs(two, "t_lib", {})
    assert len(xs) == 512 and num == 5 + 512
    assert {(x.state["b"], x.state["u"]) for x in xs} == {
        (b, u) for b in (0, 1) for u in range(256)
    }
    nine = _runner(
        [("e", ("enum", "K")), ("o", ("Option", ("bool",)))], {}, {"K": ["A", "B", "C"]}
    )
    num, xs = make_inputs(nine, "t_lib", {})
    assert len({write_text(nine, x.state) for x in xs}) == len(xs) == 9

    # how many states
    pt = {"P": [("x", ("u8",)), ("t", ("[]", ("bool",), 3))]}
    for fs, want in [
        ([], 1),
        ([("a", ("c_int",))], 1 << 32),
        ([("a", ("f64",)), ("b", ("bool",))], 1 << 65),
        ([("a", ("Option", ("u8",)))], 257),
        ([("a", ("struct", "P")), ("b", ("[]", ("i16",), 2))], (1 << 11) << 32),
        ([("a", ("Vec", ("u8",))), ("b", ("bool",))], math.inf),
        ([("a", ("CString",))], math.inf),
        ([("a", ("[]", ("CString",), 0))], 1),
    ]:
        assert space(_runner(fs, pt)) == want, fs

    # a vector the bytes cannot give, and a generator that cannot give enough
    with pytest.raises(SystemExit, match="t_lib/1: not a name, or its state"):
        make_inputs(_runner([("b", ("bool",))]), "t_lib", {"1": {"b": 2}})
    with pytest.raises(SystemExit, match="t_lib/a-1: not a name"):
        make_inputs(q, "t_lib", {"a-1": {"data": 1}})
    monkeypatch.setattr(migration, "_DRAWS", 2)
    with pytest.raises(
        SystemExit, match=r"t_lib: \d+ distinct inputs after 2000 files"
    ):
        make_inputs(q, "t_lib", {})


# what the real runner prints with -l verbose of a child that leaves no state
def _child(status: int, err: str = "") -> str:
    return (
        "Running with no timeout\nLibRunOutput {\n    state: None,\n"
        "    timed_out: false,\n    exit_status: Some(\n        ExitStatus(\n"
        f"            unix_wait_status(\n                {status},\n            ),\n"
        "        ),\n    ),\n    common_out: CommonOutput {\n"
        f'        stdout: "a\\n}}\\n",\n        stderr: "{err}",\n    }},\n'
        "    _phantom: PhantomData<r::ExpectedState>,\n}\n"
    )


_BACK = ". To enable backtrace set `RUST_BACKTRACE=1`\n"
_NOT_MADE = (
    f"Internal failure: A run with no test vector should return `NoCompare`{_BACK}"
)
_MADE = (
    "Running with no timeout\nLibRunOutput {\n    state: Some(\n        State {\n"
    "            n: 1,\n        },\n    ),\n    timed_out: false,\n"
    "    exit_status: None,\n    common_out: CommonOutput {\n"
    '        stdout: "unix_wait_status(\\n6,\\n",\n        stderr: "",\n    },\n'
    "    _phantom: PhantomData<r::ExpectedState>,\n}\n"
    '{\n  "null": {\n    "result": "NoCompare",\n    "output": {}\n  }\n}\n'
)


def test_fuzz_c_outcomes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # each text of the runner's read as itself, the input state it writes held
    # to the decoded one, what it is given, and nothing written in a checkout
    import migration
    from battery_lib import read_runner
    from migration import Input, make_inputs, run_input

    nan = 0x7FC00123
    rs = tmp_path / "main.rs"
    rs.write_text(_SUM_RS)
    r = read_runner(str(rs), "t_lib")
    log, vec, seen = (tmp_path / f for f in ("log", "vec.json", "seen"))
    case = tmp_path / "case"
    case.mkdir()
    num = iter(range(1000))

    def run(text: str, opt: list[str] | None = None, x: int = nan) -> tuple[str, str]:
        d = tmp_path / f"r{next(num)}"
        d.mkdir()
        exe = d / "runner"
        exe.write_text(f'#!/bin/sh\necho "$PWD $*" >> "{log}"\n{text}')
        exe.chmod(0o755)
        data = b"\1\0\0\0" + x.to_bytes(4, "little")
        state = {"n": 1, "x": x, "returns": 0}
        inp = Input("s0007", opt or [], data, state)
        got = run_input(str(exe), str(case), r, inp, "t_lib/s0007")
        # its directory removed
        assert os.listdir(d) == ["runner"]
        assert (got.vec is not None) == (got.outcome == "returned")
        if got.vec is not None:
            assert got.vec["lib_state_out"] == {"returns": None}
        return got.outcome, got.why

    def says(out: str, err: str, code: int) -> str:
        return _says(tmp_path / f"t{next(num)}", out, err, code)

    def wrote(state: object) -> str:
        vec.write_text(
            json.dumps({"lib_state_in": state, "lib_state_out": {"returns": None}})
        )
        return f'cp "{vec}" "$6"\n{says(_MADE, "", 0)}'

    good = {"n": 1, "x": None, "returns": 0.0}
    internal = "Internal failure: "
    start = "Running with no timeout\n"
    panic = (
        f"{internal}Panic occurred in `state.run()` NOT because of a test vector"
        f" failure. Message: capacity overflow{_BACK}"
    )
    utf8 = f"{internal}stream did not contain valid UTF-8{_BACK}"
    room = "memory allocation of 34359738368 bytes failed\\n"
    lost = "Couldn't find symbol/function with given name: \n"
    for text, want in [
        (wrote(good), ("returned", "")),
        (says(_child(11), _NOT_MADE, 5), ("crash", "SIGSEGV")),
        (says(_child(6), _NOT_MADE, 5), ("crash", "SIGABRT")),
        # a core dumped
        (says(_child(139), _NOT_MADE, 5), ("crash", "SIGSEGV")),
        (says(_child(0), _NOT_MADE, 5), ("exit", "0")),
        (says(_child(7 << 8), _NOT_MADE, 5), ("exit", "7")),
        (says(_child(101 << 8), _NOT_MADE, 5), ("exit", "101")),
        # the status the runner itself has for no symbol
        (says(_child(3 << 8), lost, 3), ("exit", "3")),
        # the processor's time, then the size of a file
        (says(_child(24), _NOT_MADE, 5), ("timeout", "")),
        (says(_child(25), _NOT_MADE, 5), ("unread", "more than 4 MB written")),
        ("kill -XFSZ $$\n", ("unread", "more than 4 MB written")),
        (
            says(_child(6, room), _NOT_MADE, 5),
            ("unread", "the runner is out of memory"),
        ),
        (says(start, panic, 5), ("unread", "the runner panics")),
        (says(start, utf8, 5), ("unread", "output not in UTF-8")),
    ]:
        assert run(text) == want, text
    monkeypatch.setattr(migration, "_TIMEOUT", 1)
    assert run("sleep 30\n") == ("unread", "the runner hangs")
    monkeypatch.undo()

    def stops(text: str, why: str, x: int = nan) -> None:
        with pytest.raises(SystemExit) as e:
            run(text, x=x)
        assert "t_lib/s0007" in str(e.value) and why in str(e.value), (text, e.value)

    for text in [
        says("", "", 0),
        # a report and no vector
        says(_MADE, "", 0),
        says(_child(11), _NOT_MADE, 0),
        says(_child(11), "other", 5),
        says(_child(11), lost, 3),
        says(_child(11) + "x", _NOT_MADE, 5),
        says(start, _NOT_MADE, 5),
        says(start, f"{internal}other{_BACK}", 5),
        says("", lost, 3),
        says("", "Couldn't find artifact with given name: l\n", 2),
        says("", "error: unexpected argument\n", 4),
        "kill -SEGV $$\n",
    ]:
        stops(text, "unknown output")

    # an ordinary float is never null, and a nan never a number
    one = 0x3F800000
    assert run(wrote({**good, "x": 1.0}), x=one) == ("returned", "")
    assert run(wrote(good), x=0xFF800000) == ("returned", "")
    stops(wrote(good), "x: None", x=one)
    stops(wrote({**good, "n": None}), "n: None")
    stops(wrote({"n": 1, "x": None}), "returns: missing")
    stops(wrote(None), "not an object")
    for bad, x in [
        ({**good, "n": 2}, nan),
        ({**good, "x": 0.0}, nan),
        ({**good, "x": 1.5}, one),
        ({**good, "x": 1.00000011920928955078125}, one),
        # a zero's sign
        ({**good, "returns": -0.0}, nan),
    ]:
        stops(wrote(bad), "lib_state_in is not the decoded state", x)
    # inside a vec, an option, an array and a struct
    fs = [("x", ("f32",))]
    deep = _runner([("v", ("Vec", ("[]", ("struct", "P"), 1)))], {"P": fs})
    maybe = _runner([("v", ("Option", ("f32",)))])
    for q, st, ok, no in [
        (deep, [[{"x": nan}], [{"x": one}]], [[{"x": None}], [{"x": 1.0}]], []),
        (deep, [[{"x": nan}]], [[{"x": None}]], [[{"x": 1.0}]]),
        (deep, [[{"x": one}]], [[{"x": 1.0}]], [[{"x": None}]]),
        (maybe, nan, None, 1.0),
        (maybe, one, 1.0, None),
        (maybe, None, None, 1.0),
    ]:
        migration.check_state(q, {"v": st}, {"v": ok}, "t_lib/s1")
        with pytest.raises(SystemExit, match="t_lib/s1"):
            migration.check_state(q, {"v": st}, {"v": no}, "t_lib/s1")

    # the limits, the hard one of the processor's time after the soft
    run(
        f'ulimit -St >> "{log}"\nulimit -Ht >> "{log}"\nulimit -v >> "{log}"\n'
        + wrote(good)
    )
    assert log.read_text().splitlines()[-3:] == ["10", "11", "524288"]
    # the options, and the file
    keep = f'test -f "$9" && cp "$9" "{seen}"\n'
    for opt, tail in [
        (["--zero"], "--zero"),
        (["--pattern", "64"], "--pattern 64"),
        ([], "--fuzzed DIR/s0007"),
    ]:
        log.write_text("")
        assert not seen.exists()
        run(keep + wrote(good), opt)
        cwd, _, args = log.read_text().strip().partition(" ")
        want = f"-l verbose -t {case} --write-json DIR/out.json lib {tail}"
        assert args.replace(cwd, "DIR") == want
        assert cwd.startswith(str(tmp_path / "r"))
    assert seen.read_bytes() == b"\1\0\0\0\x23\1\xc0\x7f"

    # the command: a line a test case, and the checkout as it was
    vec.write_text(json.dumps({"lib_state_in": {}, "lib_state_out": {"returns": None}}))
    root = _cando_fake(
        tmp_path,
        monkeypatch,
        {
            "a_lib": f'cp "{vec}" "$6"\n{says(_MADE, "", 0)}',
            "b_lib": says(_child(11), _NOT_MADE, 5),
        },
    )
    a = root / "Public-Tests" / "B01_synthetic" / "a_lib"
    (a / "runner" / "src" / "main.rs").write_text(_LIB_EMPTY)
    for f in ("1.json", "2.json"):
        p = a / "test_vectors" / f
        p.write_text(json.dumps({**json.loads(p.read_text()), "lib_state_in": {}}))
    monkeypatch.setattr(migration, "_SHARES", {"raw": 4, "shaped": 10, "vector": 6})
    monkeypatch.setattr(migration, "_COUNT", 16)
    old = _tree(root)

    def main_(*names: str) -> str:
        argv = ["migration.py", "--battery", str(root), *names]
        monkeypatch.setattr(sys, "argv", argv)
        migration.main()
        return capsys.readouterr().out

    ours = {"n": 1, "x": 0x3F000000, "returns": 0}
    files, xs = make_inputs(r, "b_lib", {"1": ours, "2": ours})
    assert len(xs) == 16 and files > 16
    # its one state, its vectors' first
    la = (
        "a_lib: 7 files, 1 inputs, 1 returned, 0 crashed, 0 exited, 0 timed out,"
        " 0 with no result from the runner\n"
    )
    lb = (
        f"b_lib: {files} files, 16 inputs, 0 returned, 16 crashed, 0 exited,"
        " 0 timed out, 0 with no result from the runner\n"
    )
    assert main_() == la + lb
    assert main_("b_lib") == lb
    with pytest.raises(SystemExit, match="c_lib: no such library test case"):
        main_("a_lib", "c_lib")
    assert _tree(root) == old


def _native_case(tmp_path: Path, rs: str, header: str, src: str) -> tuple[str, str]:
    # a fake battery's test case t_lib, its c built and its driver beside it;
    # returns the directory of both and that of the driver's source
    from migration import build_driver
    from translations import build_c

    base = tmp_path / "battery" / "Public-Tests" / "B01_synthetic"
    _battery_case(base, "t_lib", {"go.c": f'#include "go.h"\n{src}'}, {})
    main = _lib_case(base / "t_lib", rs, header)
    lib = build_c(str(base / "t_lib"), "t_lib")
    td = str(tmp_path / "td")
    exe = build_driver(str(tmp_path / "battery"), "t_lib", str(main), lib, td)
    return os.path.dirname(exe), td


def _native_lib(d: Path, src: str, driver: str) -> str:
    # a shared library that stands for a translation, and the driver beside it
    d.mkdir(parents=True)
    (d / "go.c").write_text(src)
    flags = ["-std=c11", "-w", "-O0", "-shared", "-fPIC"]
    _compile_one("gcc", flags, str(d / "go.c"), str(d / "libl.so"))
    shutil.copy(driver, d)
    return str(d)


# prints what the process has from the harness, then an address of the stack
# and one of the heap
_SEES = r"""#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <sys/personality.h>
#include <sys/resource.h>
static void show(const char *path) {
  FILE *f = fopen(path, "r");
  for (int c; (c = fgetc(f)) != EOF;) putchar(c ? c : '|');
  puts("");
  fclose(f);
}
float go(int n, float x) {
  int rs[] = {RLIMIT_AS, RLIMIT_FSIZE, RLIMIT_CORE, RLIMIT_STACK};
  struct rlimit l;
  show("/proc/self/cmdline");
  show("/proc/self/environ");
  for (int i = 0; i < 4; i++) {
    getrlimit(rs[i], &l);
    printf("%lu ", (unsigned long)l.rlim_cur);
  }
  printf("%x\n", personality(0xffffffff));
  printf("%p %p\n", (void *)&l, malloc(1));
  return n + x;
}
"""


def test_native_driver(tmp_path: Path) -> None:
    # one executable gives the result of the library beside it, a library
    # without the function one result, and both sides have the same from it
    from battery_lib import read_runner
    from migration import Input, Out, Side, native_pool, run_native, run_trans

    head = "float go(int n, float x);\n"
    c, td = _native_case(tmp_path, _SUM_RS, head, _SUM)
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    exe = os.path.join(c, "driver")
    assert sorted(os.listdir(c)) == ["driver", "libl.so"]
    # the main.c run_lib compiles
    main = (Path(td) / "src" / "main.c").read_text()
    assert main.startswith("/* mirrors Public-Tests/B01_synthetic/t_lib/runner/src/")
    less = _SUM.replace("n + x", "n - x")
    dirs = {
        "aa/t_lib": _native_lib(tmp_path / "aa", less, exe),
        "bb/t_lib": _native_lib(tmp_path / "bb", _SUM.replace(" go(", " og("), exe),
        "cc/t_lib": _native_lib(tmp_path / "cc", _SUM, exe),
        # a symbol of its own that nothing has
        "dd/t_lib": _native_lib(
            tmp_path / "dd",
            "float lost(void);\nfloat go(int n, float x) { return lost(); }\n",
            exe,
        ),
        "long name/t_lib": _native_lib(tmp_path / "long name", _SEES, exe),
    }
    sees = _native_lib(tmp_path / "sees", _SEES, exe)
    assert {Path(d, "driver").read_bytes() for d in (c, *dirs.values())} == {
        Path(exe).read_bytes()
    }
    texts = [f"{n}\n3f000000\n00000000\n" for n in (1, 2, 3)]
    ours = [Out("returned", "", b"", b"", f"{i}\n3f000000\n") for i in (1, 2, 3)]
    sums = ["3fc00000", "40200000", "40600000"]
    subs = ["3f000000", "3fc00000", "40200000"]
    with native_pool() as procs:

        def run(d: str, text: str = texts[0]) -> list[Out]:
            return procs.submit(run_native, d, text, 1).result()

        def each(d: str) -> list[list[Out]]:
            return [run(d, t) for t in texts]

        outs = each(c)
        for d, vals in [(c, sums), (dirs["cc/t_lib"], sums), (dirs["aa/t_lib"], subs)]:
            want = [o._replace(state=f"{o.state}{v}\n") for o, v in zip(ours, vals)]
            assert each(d) == [[w, w] for w in want]

        xs = [
            Input(f"s{i}", [], b"", {"n": i, "x": 0x3F000000, "returns": 0})
            for i in (1, 2, 3)
        ]
        sides = [Side(x, o) for x, o in zip(xs, outs)]
        got = {at: (lacks, ds) for at, lacks, ds in run_trans(r, dirs, sides, procs)}
        assert list(got) == list(dirs)
        assert got["bb/t_lib"] == ("go", []) and got["dd/t_lib"] == ("lost", [])
        assert [d.kind for d in got["cc/t_lib"][1]] == ["exact"] * 3
        assert [d.ds for d in got["aa/t_lib"][1]] == [
            [("returns", a, b)] for a, b in zip(sums, subs)
        ]
        # no input to give
        assert [x[1:] for x in run_trans(r, dirs, [], procs)] == [("", [])] * 5

        # both sides under the same, apart from where the library is
        one, two = (run(d) for d in (sees, dirs["long name/t_lib"]))
        assert one == two
        args, env, bounds, _, _ = one[0].own.decode().split("\n")
        heap = "GLIBC_TUNABLES=glibc.malloc.tcache_count=0|"
        assert (args, env) == ("./driver|", heap)
        assert bounds == f"{512 << 20} {1 << 20} 0 {8 << 20} 40000"
        args, env, again, _, _ = one[1].own.decode().split("\n")
        assert (args, again) == ("./driver|", bounds)
        assert env == f"{heap}MALLOC_PERTURB_=165|PAD={'x' * 3000}|"
        # the same addresses every time, the stack's others under the second
        assert run(sees) == one
        assert one[0].own.split()[-2] != one[1].own.split()[-2]

        # no library at all
        os.remove(os.path.join(sees, "libl.so"))
        with pytest.raises(SystemExit, match="error while loading shared libraries"):
            run(sees)


# what rust prints of a panic in a function that c calls
_SAYS_PANIC = (
    "\nthread '<unnamed>' (2666660) panicked at src/lib.rs:10:49:\n"
    "index out of bounds: the len is 2 but the index is 2\n"
    "note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace\n"
    "\nthread '<unnamed>' (2666660) panicked at /rustc/e408947/library/core/src/"
    "panicking.rs:225:5:\npanic in a function that cannot unwind\nstack backtrace:\n"
    "   0:     0x7dc961ddc0e2 - main\nthread caused non-unwinding panic. aborting.\n"
)

# go's n says how it ends
_ENDS = r"""#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
float go(int n, float x) {
  unsigned char *p;
  int y;
  switch (n) {
    case 1: printf("a\nb"); fputs("e", stderr); return x;
    case 2: printf("a"); exit(0);
    case 3: exit(7);
    case 4: fputs("thread of ours\n", stderr); abort();
    case 5: printf("lost"); fputs(PANIC, stderr); abort();
    case 6: *(volatile int *)0 = 1; break;
    case 7: for (;;) y++; break;
    case 8: for (;;) puts("more"); break;
    case 9:
      p = malloc(1u << 30);
      if (p) return 1;
      fputs("memory allocation of 1073741824 bytes failed\n", stderr);
      abort();
    case 10: p = malloc(64); y = p[40]; free(p); return (float)y;
    case 11: return (float)((uintptr_t)&y >> 4 & 0xffff);
    case 12: exit(2);
    case 13: fputs(PANIC, stderr); return x;
  }
  return 0;
}
"""


def test_native_outcomes(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    # each way to end as itself, what depends on the heap or on an address
    # seen, and what the translations are not given
    from battery_lib import read_runner
    from migration import (
        Got,
        Input,
        Out,
        judge,
        native_pool,
        read_native,
        refused,
        run_c,
        run_native,
    )

    src = f"#define PANIC {json.dumps(_SAYS_PANIC)}\n{_ENDS}"
    c, td = _native_case(tmp_path, _SUM_RS, "float go(int n, float x);\n", src)
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    num = range(1, 14)
    texts = [f"{n}\n3f000000\n00000000\n" for n in num]
    at = {n: f"{n}\n3f000000\n" for n in num}
    with native_pool() as procs:
        fs = [[procs.submit(run_native, c, t, 1) for t in texts] for _ in range(2)]
        one, two = ([f.result() for f in x] for x in fs)
        # the same from two calls
        assert one == two
        outs = dict(zip(num, one))
        panic = "index out of bounds: the len is 2 but the index is 2"
        err = _SAYS_PANIC.replace(" (2666660)", "").encode()
        for n, want in {
            1: Out("returned", "", b"a\nb", b"e", at[1] + "3f000000\n"),
            2: Out("exit", "0", b"a"),
            3: Out("exit", "7"),
            4: Out("crash", "SIGABRT"),
            5: Out("panic", panic),
            6: Out("crash", "SIGSEGV"),
            7: Out("timeout"),
            9: Out("crash", "SIGABRT"),
            12: Out("exit", "2"),
            13: Out("returned", "", b"", err, at[13] + "3f000000\n"),
        }.items():
            assert outs[n] == [want, want], n
        a, b = outs[8]
        assert a == b and a.kind == "output" and a.own.startswith(b"sha256 ")
        # what is the caller's and not the function's
        for n in (10, 11):
            a, b = outs[n]
            assert a.kind == b.kind == "returned" and a.state != b.state, n
            d = judge(r, outs[n], outs[n], "t")
            assert (d.kind, d.varies) == ("exact", "c"), n
            d = judge(r, outs[1], outs[n], "t")
            assert (d.kind, d.varies) == ("stdout", "translation"), n
        assert not judge(r, outs[1], outs[1], "t").varies

        # the c on them, as the runner has it
        vec = {"lib_state_out": {"n": 1, "x": 0.5, "returns": 0.5}}
        got = {
            1: Got("returned", "", vec),
            2: Got("exit", "0"),
            6: Got("crash", "SIGSEGV"),
            7: Got("timeout", ""),
            8: Got("unread", "more than 4 MB written"),
            12: Got("exit", "2"),
        }
        xs = [
            Input(f"s{n}", [], b"", {"n": n, "x": 0x3F000000, "returns": 0})
            for n in got
        ]
        sides = run_c(r, "t_lib", c, td, xs, list(got.values()), procs)
        assert [s.x.name for s in sides] == ["s1", "s2", "s6", "s8", "s12"]
        assert [s.outs for s in sides] == [outs[n] for n in (1, 2, 6, 8, 12)]
        assert capsys.readouterr().out == (
            "t_lib, driver: 1 returned, 1 crashed, 2 exited, 1 timed out, 1 past the"
            " output limit, 0 refused, 0 varying, 0 not as the runner's\n"
        )

    # a driver that refuses, the runner having failed before the call or not
    no = [Out("exit", "2")] * 2
    for why in ("the runner panics", "the runner is out of memory"):
        assert refused(Got("unread", why), no, "t_lib/s1")
    assert not refused(Got("exit", "2"), no, "t_lib/s1")
    assert not refused(Got("unread", "the runner panics"), outs[1], "t_lib/s1")
    for got_ in (Got("returned", "", {}), Got("unread", "the runner hangs")):
        with pytest.raises(SystemExit, match="t_lib/s1: the driver refuses"):
            refused(got_, no, "t_lib/s1")

    # one killed by the clock, a signal, and messages of other shapes
    assert read_native(-9, True, b"a", b"") == Out("timeout")
    assert read_native(-9, False, b"a", b"") == Out("crash", "SIGKILL")
    head = "thread 'main' panicked at library/core/src/a.rs:1:2:\n"
    for text, why in [
        (f"{head}assertion failed\n  left: 1\n right: 2\n", None),
        (f"{head}assertion failed\n  left: 1\n right: 2\nnote: run with\n", None),
        (f"{head}\nnote: run with\n", ""),
        (f"{head}x\n\n{head}y\n", "x"),
        (f"own text\n{head}x", "x"),
    ]:
        why = "assertion failed left: 1 right: 2" if why is None else why
        assert read_native(-6, False, b"", text.encode()) == Out("panic", why), text
        # a message and another signal
        assert read_native(-11, False, b"", text.encode()).kind == "crash"
    # a status of the loader's, and none of its words
    assert read_native(127, False, b"", b"e") == Out("exit", "127", b"", b"e")


_NEAR_RS = _lib_rs(
    "x: f32, v: Vec<f32>, s: CString, n: c_int",
    "(f32, *mut f32, *mut c_char, c_int)",
    "unsafe { (*SYMBOL)(self.x, util::vec_as_mut_ptr(&mut self.v), "
    "self.s.as_ptr() as *mut c_char, self.n) };",
)


def test_native_compare(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # two outcomes compared, the c's against the recorded one, and the lines
    import migration
    from battery_lib import build_lib, read_runner
    from migration import (
        Got,
        Input,
        Out,
        check_c,
        compare_out,
        judge,
        make_inputs,
        native_pool,
        run_c,
    )
    from translations import Trans

    rs = tmp_path / "main.rs"
    rs.write_text(_NEAR_RS)
    r = read_runner(str(rs), "t_lib")

    def out(
        x: str = "3f800000",
        v: str = "3f800000 7fc00000",
        s: str = "2 61 62",
        n: int = 4,
    ) -> Out:
        return Out("returned", "", b"a\nb\n", b"", f"{x}\n2 {v}\n{s}\n{n}\n")

    own = out()
    nan, two = "7fc00000", "3f800000 "
    for ours, theirs, want in [
        (own, own, ("exact", [])),
        # one bit, in a field of its own and in an array
        (own, out(x="3f800001"), ("tolerance", [("x", "3f800000", "3f800001")])),
        (
            own,
            out(v=f"3f800001 {nan}"),
            ("state", [("v[0]", "3f800000", "3f800001")]),
        ),
        (own, out(x="3f810000"), ("state", [("x", "3f800000", "3f810000")])),
        # a nan's bits, there and with a value near
        (own, out(v=f"{two}ffc00001"), ("nan", [("v[1]", nan, "ffc00001")])),
        (out(x=nan), out(x="7fc00001"), ("nan", [("x", nan, "7fc00001")])),
        (
            own,
            out(x="3f800001", v=f"{two}ffc00001"),
            (
                "nan",
                [("v[1]", nan, "ffc00001"), ("x", "3f800000", "3f800001")],
            ),
        ),
        # a nan for a number
        (own, out(x=nan), ("state", [("x", "3f800000", nan)])),
        (own, out(v=f"{two}00000000"), ("state", [("v[1]", nan, "00000000")])),
        # a zero's sign
        (
            out(x="00000000"),
            out(x="80000000"),
            ("tolerance", [("x", "00000000", "80000000")]),
        ),
        # the first of two, and one after a value that is near
        (own, out(s="2 61 63", n=5), ("state", [("s[1]", "98", "99")])),
        (own, out(x="3f800001", n=5), ("state", [("n", "4", "5")])),
        # a zero byte the function wrote
        (out(s="2 00 62"), out(s="2 00 62", x="3f800001"), ("tolerance", None)),
        (own, out(s="2 00 62"), ("state", [("s[0]", "97", "0")])),
        # no state, as a stray write leaves it
        (own, own._replace(state="x\n"), ("state", None)),
        (own, out(s="2 6"), ("state", None)),
        # output before the state
        (own, out(n=5)._replace(own=b"a\nc\n"), ("stdout", [("line 2", "'b'", "'c'")])),
        (own, own._replace(own=b"a\nb"), ("stdout", [("line 3", "''", "''")])),
        (own, own._replace(err=b"\xff"), ("stderr", [("line 1", "''", r"'\xff'")])),
        (own, Out("exit", "0", b"a\nb\n"), ("outcome", [("", "returned", "exit 0")])),
        (Out("exit", "0"), Out("exit", "3"), ("outcome", [("", "exit 0", "exit 3")])),
        (Out("exit", "0", b"a"), Out("exit", "0"), ("stdout", None)),
        (
            Out("crash", "SIGSEGV"),
            Out("panic", "no"),
            ("outcome", [("", "crash SIGSEGV", "panic no")]),
        ),
    ]:
        got = compare_out(r, ours, theirs, "t")
        assert got.kind == want[0], (ours, theirs)
        assert want[1] is None or got.ds == want[1], (ours, theirs)

    # the worse of the two, the first when alike
    both = [own, own]
    near, far, last = out(x="3f800001"), out(n=5), out(n=6)
    for ts, kind, d in [
        ([own, own], "exact", None),
        ([own, near], "tolerance", "3f800001"),
        ([near, far], "state", "5"),
        ([far, last], "state", "5"),
        ([last, far], "state", "6"),
    ]:
        got = judge(r, [own, own], ts, "t")
        assert (got.kind, got.varies) == (kind, "translation" if ts[0] != ts[1] else "")
        assert got.ds == [] if d is None else got.ds[0][2] == d

    far_, apart = (judge(r, c, [far, far], "t") for c in (both, [own, near]))
    assert (far_.varies, apart.varies) == ("", "c")
    assert migration._tally([far_, apart, apart]) == (
        "3 inputs, 0 exact, 0 with other nan bits, 0 within the tolerance,"
        " 1 different, 2 varying in the C; 0 in the translation"
    )

    # the recorded state, its numbers exact and a nan null
    st = {"x": 1.0, "v": [1.0, None], "s": [97, 98], "n": 4}
    for new, why in [
        ({}, ""),
        ({"v": [1.0, 1.0]}, "another state"),
        ({"x": None}, "another state"),
        ({"x": 1.00000011920928955078125}, "another state"),
        ({"s": [97, 0]}, "another state"),
    ]:
        rec = Got("returned", "", {"lib_state_out": {**st, **new}})
        assert check_c(r, rec, both, "t") == (why, False), new
        # its own two outcomes differ
        assert check_c(r, rec, [own, near], "t") == (why, True), new
    zero = Got("returned", "", {"lib_state_out": {**st, "s": [0, 98]}})
    assert check_c(r, zero, [out(s="2 00 62")] * 2, "t") == ("", False)
    ok = Got("returned", "", {"lib_state_out": st})
    for rec, o, want in [
        (Got("unread", "the runner hangs"), own, ("", False)),
        (ok, own._replace(state="x"), ("no state", False)),
        (Got("crash", "SIGABRT"), Out("crash", "SIGSEGV"), ("", True)),
        (ok, Out("crash", "SIGABRT"), ("crash SIGABRT, not returned", True)),
        (Got("crash", "SIGSEGV"), own, ("returned, not crash SIGSEGV", True)),
        (Got("timeout", ""), own, ("returned, not timeout", True)),
        (ok, Out("exit", "0"), ("exit 0, not returned", False)),
        (Got("exit", "3"), Out("exit", "0"), ("exit 0, not exit 3", False)),
        (Got("exit", "3"), Out("exit", "3"), ("", False)),
    ]:
        assert check_c(r, rec, [o, o], "t") == want, (rec, o)

    # a difference that a sanitizer explains is a note; another stops, with
    # the program and the input
    past = (
        "#include <stdlib.h>\nfloat go(int n, float x) {\n"
        "  int *p = malloc(8);\n  p[0] = p[1] = 0;\n"
        "  x += 0 * p[n];\n  free(p);\n  return x;\n}\n"
    )
    c, td = _native_case(tmp_path, _SUM_RS, "float go(int n, float x);\n", past)
    main = str(next((tmp_path / "battery").rglob("main.rs")))
    q = read_runner(main, "t_lib")
    with native_pool() as procs:
        for n, stops in [(4, False), (1, True)]:
            x = Input(f"s000{n}", [], b"", {"n": n, "x": 0x3F000000, "returns": 0})
            rec = {"lib_state_out": {"n": n, "x": 0.5, "returns": 7}}
            shutil.rmtree(td)
            build_lib(str(tmp_path / "battery"), "t_lib", main, td)
            gots = [Got("returned", "", rec)]
            if stops:
                with pytest.raises(SystemExit) as e:
                    run_c(q, "t_lib", c, td, [x], gots, procs)
                assert str(e.value) == (
                    "battery: t_lib/s0001: the driver's outcome is not the runner's:"
                    " another state"
                )
                continue
            assert len(run_c(q, "t_lib", c, td, [x], gots, procs)) == 1
            assert capsys.readouterr().out == (
                "t_lib, driver: 1 returned, 0 crashed, 0 exited, 0 timed out, 0 past the"
                " output limit, 0 refused, 0 varying, 1 not as the runner's\n"
                "  s0004: another state, heap-buffer-overflow\n"
            )

    # the command, each translation's library gcc's
    (tmp_path / "fake").mkdir()
    root = _cando_fake(
        tmp_path / "fake",
        monkeypatch,
        {f"{n}_lib": _says(tmp_path / n, _child(11), _NOT_MADE, 5) for n in "ab"},
    )
    less = "#include <math.h>\n" + _SUM.replace(
        "(float)n + x", "n == 1 ? nextafterf(n + x, 9) : n > 1 ? x : n + x"
    )
    own_libs = {
        "aa/a_lib": _SUM,
        "aa/b_lib": None,
        "bb/a_lib": less,
        "bb/b_lib": _SUM.replace(" go(", " og("),
    }
    tr = Trans("", True, None, False, False, "")
    read = {t: {f"{n}_lib": tr for n in "ab"} for t in ("aa", "bb")}
    monkeypatch.setattr(migration, "read_all", lambda *_: read)

    def build(trs: dict[str, Trans], _: object, d: str) -> dict[str, tuple[str, str]]:
        res = {}
        for at in trs:
            src = own_libs[at]
            res[at] = ("built", "") if src else ("build failed", "error: no")
            if src:
                to = Path(d, at, "translated_rust", "target", "release")
                _native_lib(to, src, "/dev/null")
        return res

    monkeypatch.setattr(migration, "build_all", build)
    monkeypatch.setattr(migration, "_SHARES", {"raw": 4, "shaped": 40, "vector": 6})
    monkeypatch.setattr(migration, "_COUNT", 40)
    old = _tree(root)

    def main_(*names: str) -> list[str]:
        argv = ["migration.py", "--battery", str(root), "--root", "none", *names]
        monkeypatch.setattr(sys, "argv", argv)
        migration.main()
        return capsys.readouterr().out.splitlines()

    ours = {"n": 1, "x": 0x3F000000, "returns": 0}
    num = {n: make_inputs(q, n, {"1": ours, "2": ours}) for n in ("a_lib", "b_lib")}
    files = num["a_lib"][0]
    lines = main_()
    assert lines[:3] == [
        "aa: 1 built, 0 excluded, 1 build failed",
        "bb: 2 built, 0 excluded, 0 build failed",
        "aa/b_lib: build failed, error: no",
    ]
    same = (
        "{0} inputs, {0} exact, 0 with other nan bits, 0 within the tolerance,"
        " 0 different, 0 varying in the C; 0 in the translation"
    )
    k = len(num["a_lib"][1])
    assert k == 40
    says = f"a_lib: {files} files, {k} inputs, 0 returned, {k} crashed"
    assert lines[3].startswith(says)
    assert lines[4].startswith(f"a_lib, driver: {k} returned, 0 crashed")
    assert lines[4].endswith(f", {k} not as the runner's")
    assert lines[5].endswith(": returned, not crash SIGSEGV")
    assert lines[6] == f"aa/a_lib: {same.format(k)}"
    i = lines.index("bb/b_lib: no symbol go")
    body = lines[7:i]
    assert body[0].startswith(f"bb/a_lib: {k} inputs, ")
    shown = [ln for ln in body if ln.startswith("  ")]
    kinds = [ln.split(": ")[1].split(" ")[0] for ln in shown]
    assert "state" in kinds and len(set(kinds)) == len(kinds), shown
    tally = body[0].removeprefix("bb/a_lib: ")
    assert lines[i + 1 :] == [
        f"translator aa: 1 translations run, {same.format(k)}",
        f"translator bb: 1 translations run, {tally}",
        f"test case a_lib: 2 translations run, {2 * k} inputs,"
        + lines[-2].partition("inputs,")[2],
        f"test case b_lib: 0 translations run, {same.format(0)}",
    ]
    # the named alone, and no totals
    assert main_("aa/a_lib") == [
        "aa: 1 built, 0 excluded, 0 build failed",
        *lines[3:7],
    ]
    assert len([ln for ln in main_("b_lib") if "/b_lib" in ln]) == 2
    for name, why in [("cc/a_lib", "translation"), ("c_lib", "library test case")]:
        with pytest.raises(SystemExit, match=f"{name}: no such {why}"):
            main_("a_lib", name)
    assert _tree(root) == old


def test_policy_file(tmp_path: Path) -> None:
    # the committed file, each shape that is refused, and what the two kinds
    # accept
    from migration import (
        _POLICY,
        Cmp,
        Entry,
        Found,
        Out,
        Sem,
        classify,
        compare_out,
        judge,
        read_policy,
    )

    tol_why = (
        "the benchmark's runner takes two values of a floating field as equal where"
        " their difference, rounded to the field's type, is at most 1e-6, or at most"
        " the type's machine epsilon (f32's for a float, f64's for a double) times the"
        " larger magnitude: its approx::Relative::default().epsilon(1e-6), not a ratio"
        " of 1e-6"
    )
    text_why = (
        "a translation that keeps text as a Rust String prints the C's bytes decoded"
        " as UTF-8, each invalid sequence replaced by U+FFFD, as"
        " String::from_utf8_lossy does: each stream is exactly that, and the outcome"
        " and the state are the C's"
    )
    assert read_policy(_POLICY) == {
        "float-tolerance": Entry("P1", tol_why, 1e-6),
        "bytes-text": Entry("P2", text_why, None),
    }

    f = tmp_path / "policy.json"
    tol = {"id": "P1", "kind": "float-tolerance", "why": "near", "value": 0.5}
    text = {"id": "P2", "kind": "bytes-text", "why": "it reads"}
    f.write_text(json.dumps([tol, text]))
    pol = read_policy(str(f))
    assert pol == {
        "float-tolerance": Entry("P1", "near", 0.5),
        "bytes-text": Entry("P2", "it reads", None),
    }
    f.write_text("[]")
    assert read_policy(str(f)) == {}

    for es, says in [
        (tol, "not a list"),
        (["P1"], "no known kind"),
        ([{**tol, "kind": "anything"}], "no known kind"),
        ([{**tol, "kind": ["bytes-text"]}], "no known kind"),
        ([{"id": "P1", "why": "near", "value": 1}], "no known kind"),
        # a kind no project needs yet is no kind
        ([{**text, "kind": "wrap-panic"}], "no known kind"),
        ([{**text, "kind": "sentinel-err"}], "no known kind"),
        ([{**text, "kind": "null-panic"}], "no known kind"),
        ([{**tol, "where": "here"}], r"is not \{id, kind, value, why\}"),
        ([{**text, "value": 1}], r"is not \{id, kind, why\}"),
        ([{k: v for k, v in tol.items() if k != "value"}], r"is not \{id, kind, value"),
        ([{k: v for k, v in text.items() if k != "why"}], r"is not \{id, kind, why\}"),
        ([tol, {**text, "id": "P1"}], "P1: its id or its kind is there twice"),
        ([tol, {**tol, "id": "P2"}], "P2: its id or its kind is there twice"),
        ([{**tol, "id": "T1"}], "'T1' is not an id"),
        ([{**tol, "id": 1}], "1 is not an id"),
        ([{**tol, "why": ""}], "P1: no sentence"),
        *(
            ([{**tol, "value": v}], "P1: .* is not a tolerance")
            for v in (0, -1e-6, True, None, "1e-6", float("nan"), float("inf"))
        ),
    ]:
        f.write_text(json.dumps(es))
        with pytest.raises(SystemExit, match=says):
            read_policy(str(f))

    # a kind accepts its own difference alone
    run = Found(Sem("defined", out=Out("returned")), "")
    near = Cmp("tolerance", [("x", "3f800000", "3f800001")])
    read = Cmp("stdout", [("line 1", "'\\x80'", "'\\xef\\xbf\\xbd'")], text=True)
    for d, entry, kind in [(near, "P1", "float-tolerance"), (read, "P2", "bytes-text")]:
        for own in (pol, {kind: pol[kind]}):
            got = classify(d, run, own)
            assert got == d._replace(cls="accepted", entry=entry)
        less = {k: e for k, e in pol.items() if k != kind}
        assert classify(d, run, less) == d._replace(cls="divergence")
    # an overflow panic is accepted by none
    for says in ("panic attempt to add with overflow", "crash SIGABRT"):
        d = Cmp("outcome", [("", "returned", says)])
        assert classify(d, run, pol).cls == "divergence", says

    # bytes-text's condition: each stream the c's bytes as utf-8 text, each
    # invalid sequence one U+FFFD as rust's from_utf8_lossy has it, all else
    # the same. 003_string_slicing_lib's c prints 0x80, translations U+FFFD;
    # 027_ctype_ascii_lib's tolower(0xff), and a translation U+00FF
    r = _runner([("v", ("c_int",))])
    c = Out("returned", "", b"\x80\n", b"", "0\n")
    fffd = "\ufffd".encode()
    unicode = bytes.fromhex("61f18080e180c262806380bf64")
    for x, y, cls in [
        (b"\x80\n", fffd + b"\n", "accepted"),
        (b"\x80\n", b"?\n", "divergence"),
        (b"\x80\n", b"\n", "divergence"),
        (b"to lower: \xff\n", b"to lower: \xc3\xbf\n", "divergence"),
        (b"to lower: \xff\n", b"to lower: " + fffd + b"\n", "accepted"),
        # its examples: a sequence cut short is one, each other byte one
        (b"Hello \xf0\x90\x80World", "Hello \ufffdWorld".encode(), "accepted"),
        (
            b"Hello \xf0\x90\x80World",
            "Hello \ufffd\ufffd\ufffdWorld".encode(),
            "divergence",
        ),
        (unicode, "a\ufffd\ufffd\ufffdb\ufffdc\ufffd\ufffdd".encode(), "accepted"),
        (unicode, "a\ufffd\ufffdb\ufffdc\ufffdd".encode(), "divergence"),
    ]:
        d = compare_out(r, c._replace(own=x), c._replace(own=y), "t")
        assert (d.kind, classify(d, run, pol).cls) == ("stdout", cls), (x, y)
        assert classify(d, run, {"float-tolerance": pol["float-tolerance"]}).cls == (
            "divergence"
        )
    t = c._replace(own=fffd + b"\n")
    # stderr too, and both; not with another state, stream or outcome
    for c2, t2, ok in [
        (c._replace(own=b"", err=b"\xfe"), c._replace(own=b"", err=fffd), True),
        (c._replace(err=b"e\x80"), t._replace(err=b"e" + fffd), True),
        (c, t._replace(state="1\n"), False),
        (c, t._replace(err=b"e"), False),
        (c._replace(err=b"\x80"), t._replace(err=b"\x80"), False),
    ]:
        d = compare_out(r, c2, t2, "t")
        assert d.text == ok and d.kind in ("stdout", "stderr"), (c2, t2)
    assert compare_out(r, c, t._replace(kind="exit", why="1"), "t").kind == "outcome"
    # the worse of two environments is one it does not excuse
    no = t._replace(own=b"?\n")
    for ts in ([t, no], [no, t]):
        d = judge(r, [c, c], ts, "t")
        assert (d.text, classify(d, run, pol).cls) == (False, "divergence")
    assert classify(judge(r, [c, c], [t, t], "t"), run, pol).entry == "P2"


# go's n says what it does, a translation's where T is 1
_PICKS = r"""static int a[2];
float go(int n, float x) {
  int y = 2147483647;
  unsigned u = 1;
  switch (n) {
    case 1: y += n; return T ? 7 : x;
    case 2: return x + (float)(T ? 7 : a[n]);
    case 3: u -= 2; STOP return u ? x : 0;
    case 4: return T ? x + 0.0000005f : x;
    case 5: return T ? -x : x;
    case 6: return T ? x + 1 : x;
    case 7: STOP return x;
    case 8: return T ? x + 0.25f : x;
  }
  return x;
}
"""


def _pick(t: int) -> str:
    stop = f"fputs({json.dumps(_SAYS_PANIC)}, stderr); abort();" if t else ""
    libs = "#include <stdio.h>\n#include <stdlib.h>\n" if t else ""
    return f"{libs}#define T {t}\n#define STOP {stop}\n{_PICKS}"


def _sem_rep(n: int, ret: str = "3f000000", **over: object) -> dict[str, Any]:
    # a defined run of the semantics that leaves go's state
    state = f"== state\n{n}\n3f000000\n{ret}\n".encode()
    rep = {"outcome": "exit", "status": 0, "stdout": state, "stderr": b""}
    return {**rep, **over}


def test_migration_classes(tmp_path: Path) -> None:
    # each class, from a c program and a changed one, the semantics' run once
    # an input whatever the translations
    import battery
    import migration
    from battery_lib import read_runner
    from migration import (
        _OPEN,
        Cmp,
        Entry,
        Found,
        Input,
        Out,
        Side,
        classify,
        compare_out,
        find_all,
        judge,
        native_pool,
        needs,
        run_native,
        run_trans,
    )

    c, td = _native_case(tmp_path, _SUM_RS, "float go(int n, float x);\n", _pick(0))
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    exe = os.path.join(c, "driver")
    dirs = {f"{t}/t_lib": _native_lib(tmp_path / t, _pick(1), exe) for t in ("a", "b")}
    tol = Entry("P1", "", 1e-6)
    half, nan = 0x3F000000, 0x7FC00000
    runs = []

    def counted(src: str, v: dict, fuel: int, at: str) -> dict:
        assert v["ub"] and fuel == migration._FUEL
        runs.append(at)
        return battery._run(src, v, fuel, at)

    num = range(1, 10)
    with native_pool() as procs:
        sides = []
        for n in num:
            st = {"n": n, "x": nan if n == 5 else half, "returns": 0}
            text = f"{n}\n{st['x']:08x}\n00000000\n"
            outs = procs.submit(run_native, c, text, 1).result()
            sides.append(Side(Input(f"s{n}", [], b"", st), outs))
        both = {
            eps: [ds for _, _, ds in run_trans(r, dirs, sides, procs, eps)]
            for eps in (1e-6, None)
        }
    ask = [s for s, ds in zip(sides, zip(*both[1e-6])) if needs(s, ds)]
    found = find_all(r, "t_lib", td, ask, {}, counted)
    # all but the last, where both are exact, and each once
    assert sorted(runs) == [f"t_lib/s{n}" for n in num[:-1]]

    def classes(pol: dict[str, Entry]) -> dict[int, tuple[str, str, str]]:
        eps = 1e-6 if "float-tolerance" in pol else None
        one, two = (
            [classify(d, found.get(s.x.name), pol) for s, d in zip(sides, ds)]
            for ds in both[eps]
        )
        assert one == two
        return {n: (d.kind, d.cls, d.entry) for n, d in zip(num, one)}

    off = "divergence", ""
    want = {
        1: ("state", "undefined", ""),
        2: ("state", "undefined", ""),
        3: ("outcome", *off),
        4: ("tolerance", "accepted", "P1"),
        5: ("nan", *off),
        6: ("state", *off),
        7: ("outcome", *off),
        8: ("state", *off),
        9: ("exact", "agrees", ""),
    }
    assert classes({"float-tolerance": tol}) == want
    # with no tolerance what is near differs
    far = {4: ("state", *off), 5: ("nan", *off)}
    assert classes({}) == want | far
    one, two = found["s1"].sem, found["s2"].sem
    assert (one.kind, one.why, one.j2) == ("undefined", "signedOverflow", "36")
    assert (two.kind, two.why, two.j2) == ("undefined", "indexOOB", "49")
    assert not any(found[f"s{n}"].wrong or found[f"s{n}"].did for n in num[2:-1])

    # a semantics of the test's own, on an input or more
    pol = {"float-tolerance": tol}
    home = os.path.join(td, "src")
    same = sides[-1].outs

    def verdict(
        rep: dict[str, Any],
        outs: list[Out] = same,
        causes: dict[str, str] | None = None,
    ) -> Found:
        x = sides[-1].x
        given = find_all(r, "t_lib", td, [Side(x, outs)], causes or {}, lambda *_: rep)
        return given[x.name]

    exact, near, panic, far_ = (
        Cmp("exact", []),
        Cmp("tolerance", [("returns", "3f000000", "3f000001")]),
        Cmp("outcome", [("", "returned", "panic attempt to add with overflow")]),
        Cmp("state", [("returns", "3f000000", "40000000")]),
    )

    def each(f: Found) -> list[str]:
        return [classify(d, f, pol).cls for d in (exact, near, panic, far_)]

    assert each(verdict(_sem_rep(9))) == ["agrees", "accepted", *["divergence"] * 2]
    oob = "panic index out of bounds: the len is 2 but the index is 7"
    assert classify(
        Cmp("outcome", [("", "returned", oob)]), verdict(_sem_rep(9)), pol
    ) == Cmp("outcome", [("", "returned", oob)], cls="divergence")

    # the c is not what the semantics says it must be
    crash, late = [Out("crash", "SIGSEGV")] * 2, [Out("timeout")] * 2
    other = same[0]._replace(own=b"a")
    for rep, outs, wrong in [
        (_sem_rep(9), crash, "crash SIGSEGV not returned"),
        (_sem_rep(9), late, "timeout not returned"),
        (_sem_rep(9), [same[0], other], "varying"),
        (_sem_rep(9, "3f000001"), same, "returns"),
        (_sem_rep(9, stderr=b"e"), same, "stderr"),
        (_sem_rep(9), [other] * 2, "stdout"),
        ({**_sem_rep(9), "status": 2, "stdout": b""}, same, "returned not exit 2"),
    ]:
        f = verdict(rep, outs)
        assert (f.wrong, f.sem.kind) == (wrong, "defined")
        # before anything a translation does, exact or not
        assert each(f) == ["semantics defect"] * 4, wrong

    # no result: the trap comes before every entry, and a limit too
    trap = {"outcome": "undefined", "trap": "oobDeref", "j2": [47], "loc": "go.c:3:1"}
    fuel = {"outcome": "resource", "limit": "fuel", "loc": f"{home}/go.c:3:1"}
    rej = {"rejected": "RejectVLA", "at": "go.c:3:1: "}
    long = _sem_rep(9, stdout=b"x" * (1 << 20) + b"y")
    for rep, cls, says in [
        (trap, "undefined", "undefined, oobDeref, J.2 47, go.c:3:1"),
        (fuel, "unjudged", "limit, fuel, go.c:3:1"),
        (long, "unjudged", "limit, output"),
        (rej, "unjudged", "rejected, RejectVLA, go.c:3:1"),
    ]:
        for outs in (same, crash):
            f = verdict(rep, outs)
            assert (f.sem.says(), f.wrong) == (says, ""), says
            assert (
                f.did
                == f"{outs[0].says()}"
                + ("; returns = 3f000000; " if outs is same else "; ")
                + "no sanitizer report"
            )
            # an exact one agrees where the semantics gives no result
            assert each(f) == [cls if cls == "undefined" else "agrees"] + [cls] * 3
    # a trap that is known to be wrong, there alone
    at = "oobDeref at go.c:3:1"
    f = verdict(trap, causes={f"t_lib: {at}": "S1"})
    assert f.wrong == at and each(f) == ["semantics defect"] * 4
    assert not verdict(trap, causes={f"u_lib: {at}": "S1"}).wrong
    # a rejection is the program's, for all its inputs
    runs.clear()

    def no(src: str, v: dict, fuel: int, at: str) -> dict:
        runs.append(at)
        return rej

    got = find_all(r, "t_lib", td, sides, {}, no)
    assert runs == ["t_lib/s1"] and len(got) == len(sides)
    assert {f.sem.kind for f in got.values()} == {"rejected"}

    # what c leaves open, in the one program that prints it
    free, clause = _OPEN["027_ctype_ascii_lib"]
    assert clause == "7.4.1p1"
    own = Out("returned", "", b"alphabetic: 0\ndigit: 2048\nto lower: 7\n", b"", "0\n")
    for text, kind, is_open in [
        (b"alphabetic: 0\ndigit: 2048\nto lower: 7\n", "exact", False),
        (b"alphabetic: 0\ndigit: 1\nto lower: 7\n", "stdout", True),
        (b"alphabetic: 0\ndigit: -1\nto lower: 7\n", "stdout", True),
        (b"alphabetic: 1\ndigit: 2048\nto lower: 7\n", "stdout", False),
        (b"alphabetic: 0\ndigit: 0\nto lower: 7\n", "stdout", False),
        (b"alphabetic: 0\ndigit: 1\nto lower: 8\n", "stdout", False),
        (b"alphabetic: 0\ndigit: 1\n", "stdout", False),
    ]:
        t = own._replace(own=text)
        d = compare_out(r, own, t, "t", free=free)
        assert (d.kind, d.open) == (kind, is_open), text
        assert not compare_out(r, own, t, "t").open
    one = own._replace(own=own.own.replace(b"2048", b"1"))
    assert not compare_out(r, own, one._replace(err=b"e"), "t", free=free).open
    # the worse of two environments
    bad = own._replace(own=b"digit: 0\n")
    for ts, is_open in [([one, one], True), ([one, bad], False), ([bad, one], False)]:
        d = judge(r, [own, own], ts, "t", free=free)
        assert d.open == is_open
        # no entry names it, so it is no less a divergence
        assert classify(d, verdict(_sem_rep(9)), pol).cls == "divergence"
        assert classify(d, verdict(trap), pol).cls == "undefined"
    assert not needs(Side(sides[-1].x, same), [exact])
    for outs, ds in [(crash, [exact]), ([same[0], other], []), (same, [exact, near])]:
        assert needs(Side(sides[-1].x, outs), ds)

    # a nan's bits, no entry's, worse than a value near and grouped apart
    def mk(x: str, ret: str) -> Out:
        return same[0]._replace(state=f"9\n{x}\n{ret}\n")

    cn = mk("3f000000", "7fc00000")
    bits, close = mk("3f000000", "ffc00000"), mk("3f000001", "7fc00000")
    both_ = mk("3f000001", "ffc00000")
    for ts in ([bits, close], [close, bits], [both_, both_]):
        d = judge(r, [cn, cn], ts, "t")
        assert (d.kind, d.ds[0]) == ("nan", ("returns", "7fc00000", "ffc00000"))
        assert classify(d, verdict(_sem_rep(9)), pol).cls == "divergence"
        assert migration._what(d) == "returns, nan bits"
        assert migration._note("t_lib", d).startswith("differs in a NaN's bits")
    d = judge(r, [cn, cn], [close, close], "t")
    assert classify(d, verdict(_sem_rep(9)), pol).entry == "P1"
    assert (migration._what(d), migration._note("t_lib", d)) == ("x", "")

    # a defect of the semantics by its field and its kind, every field whose
    # nan's bits alone differ: to_barycentric_lib's cause S2 names a nan's bits
    # in returns, and a value there that is not a nan is no such defect
    def sem(x: str, ret: str) -> dict[str, Any]:
        return _sem_rep(9, stdout=f"== state\n9\n{x}\n{ret}\n".encode())

    s2 = {"t_lib: returns, nan bits": "S2"}
    for rep, wrong in [
        (sem("3f000000", "ffc00000"), "returns, nan bits"),
        (sem("3f000000", "3f800000"), "returns"),
        (sem("3f000000", "7fc00001"), "returns, nan bits"),
        (sem("ffc00000", "ffc00000"), "x"),
        (sem("3f000001", "ffc00000"), "x"),
    ]:
        f = verdict(rep, [cn, cn], s2)
        assert f.wrong == wrong, rep
        assert each(f) == ["semantics defect"] * 4
        docs = f"{migration._HEAD}\n\n**S2.** Two.\n"
        unx = migration.explain({"t_lib": {f.wrong}}, s2, docs, False)
        assert unx == (
            [] if wrong == "returns, nan bits" else [[f"t_lib: {wrong}", "no entry"]]
        )
    nan2 = mk("7fc00000", "7fc00000")
    f = verdict(sem("ffc00000", "ffc00001"), [nan2, nan2], s2)
    assert f.wrong == "x, returns, nan bits"
    f = verdict(sem("ffc00000", "3f800000"), [nan2, nan2], s2)
    assert f.wrong == "returns"


# go's n says how it ends, what it prints not the same in every process
_DOES = r"""#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
float go(int n, float x) {
  int y = 2147483647;
  volatile int z = 0;
  switch (n) {
    case 1:
      printf("%p /tmp/12/a ==12== %d\n", (void *)malloc(1), 7);
      fputs("e", stderr);
      y += n;
      return 1;
    case 2: *(volatile int *)0 = 1; break;
    case 3: for (;;) z = 1; break;
    case 4: for (int i = 0; i < 90; i++) putchar('a'); return x;
    case 5: return (float)((uintptr_t)&y >> 4 & 0xffff);
    case 6: for (;;) puts("more"); break;
    case 7: printf("a"); exit(3);
    case 8: malloc(8); return x;
  }
  return z;
}
"""


def test_migration_undefined(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # what the compiled c did on an input the semantics gives no result for, in
    # the same words from two runs
    import migration
    from battery_lib import read_runner
    from migration import (
        Found,
        Input,
        Side,
        find_all,
        native_pool,
        run_native,
        show_sem,
    )

    c, td = _native_case(tmp_path, _SUM_RS, "float go(int n, float x);\n", _DOES)
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    # a second for what does not end
    assert "--cpu=10:11" in migration._LIMITS
    less = [a.replace("--cpu=10:11", "--cpu=1:2") for a in migration._LIMITS]
    monkeypatch.setattr(migration, "_LIMITS", less)
    trap = {"outcome": "undefined", "trap": "nullDeref", "j2": [43], "loc": "go.c:9:3"}

    def sem(src: str, v: dict, fuel: int, at: str) -> dict:
        # two traps
        return trap if at.endswith("/s1") else {**trap, "loc": "go.c:4:1"}

    def once() -> dict[str, Found]:
        with native_pool() as procs:
            fs = {}
            for n in range(1, 9):
                text = f"{n}\n3f000000\n00000000\n"
                fs[n] = procs.submit(run_native, c, text, 1)
            sides = []
            for n, f in fs.items():
                st = {"n": n, "x": 0x3F000000, "returns": 0}
                sides.append(Side(Input(f"s{n}", [], b"", st), f.result()))
        return find_all(r, "t_lib", td, sides, {}, sem)

    one = once()
    none = "no sanitizer report"
    long = "'" + "a" * 79 + "... (92 characters)"
    assert {k: f.did for k, f in one.items()} == {
        "s1": "returned; stdout '_ _ _ 7\\n'; stderr 'e'; returns = 3f800000;"
        " signed-integer-overflow",
        "s2": "crash SIGSEGV; null-pointer-use",
        "s3": f"timeout; {none}",
        "s4": f"returned; stdout {long}; returns = 3f000000; {none}",
        "s5": f"returned; varying; {none}",
        "s6": f"past the output limit; {none}",
        "s7": f"exit 3; stdout 'a'; {none}",
        # a leak is none
        "s8": f"returned; returns = 3f000000; {none}",
    }
    assert once() == one
    # the first input of each trap
    show_sem("t_lib", one, {})
    assert capsys.readouterr().out == (
        "t_lib, semantics: 8 inputs, 0 defined, 8 undefined, 0 rejected, 0 past a"
        " limit, 0 defects\n"
        "  s1: undefined, nullDeref, J.2 43, go.c:9:3: the C, returned; stdout"
        " '_ _ _ 7\\n'; stderr 'e'; returns = 3f800000; signed-integer-overflow\n"
        "  s2: undefined, nullDeref, J.2 43, go.c:4:1: the C, crash SIGSEGV;"
        " null-pointer-use\n"
    )
    show_sem("t_lib", {}, {})
    assert capsys.readouterr().out == ""


def test_migration_causes(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    # every defect of the semantics has its cause, and the committed causes
    # their paragraphs
    from battery import _DOCS
    from migration import (
        _CAUSES,
        _HEAD,
        Found,
        Out,
        Sem,
        explain,
        read_causes,
        show_sem,
    )

    f = tmp_path / "causes.json"
    e = {"id": "S1", "cause": "c", "defects": ["a_lib: returns", "a_lib: t at b.c:1:2"]}
    f.write_text(json.dumps([e, {**e, "id": "S2", "defects": ["b_lib: stdout"]}]))
    cs = read_causes(str(f))
    assert cs == {
        "a_lib: returns": "S1",
        "a_lib: t at b.c:1:2": "S1",
        "b_lib: stdout": "S2",
    }
    shape = r"is not \{id, cause, defects\}"
    for es, says in [
        (e, "not a list"),
        ([{**e, "x": 1}], shape),
        ([{k: v for k, v in e.items() if k != "cause"}], shape),
        ([{**e, "id": "D1"}], shape),
        ([{**e, "cause": ""}], shape),
        ([{**e, "defects": []}], shape),
        ([{**e, "defects": ["a_lib"]}], shape),
        ([{**e, "defects": [1]}], shape),
        ([e, {**e, "defects": ["b_lib: x"]}], "S1 is there twice"),
        ([e, {**e, "id": "S2"}], "a_lib: returns is there twice"),
    ]:
        f.write_text(json.dumps(es))
        with pytest.raises(SystemExit, match=says):
            read_causes(str(f))

    docs = f"{_HEAD}\n\n**S1.** One.\n\n**S2.** Two.\n\n### Next\n\n**S3.** Not here.\n"
    all_ = {"a_lib": {"returns", "t at b.c:1:2"}, "b_lib": {"stdout"}}
    for got, text, every, want in [
        (all_, docs, True, []),
        # one with no entry
        (
            {**all_, "c_lib": {"crash SIGSEGV not returned"}},
            docs,
            False,
            [["c_lib: crash SIGSEGV not returned", "no entry"]],
        ),
        ({**all_, "b_lib": {"stdout", "y"}}, docs, True, [["b_lib: y", "no entry"]]),
        # an entry with no defect, when every input ran
        (
            {**all_, "a_lib": {"returns"}},
            docs,
            True,
            [["a_lib: t at b.c:1:2", "entry S1, no such defect"]],
        ),
        ({**all_, "a_lib": {"returns"}}, docs, False, []),
        # and its test case is among them
        ({"b_lib": {"stdout"}}, docs, True, []),
        (
            all_,
            docs.replace("**S2.**", "S2."),
            True,
            [["S2", "no paragraph in docs/semantics.md"]],
        ),
        (
            all_,
            docs.replace("### Next\n", ""),
            True,
            [["S3", "paragraph, no entry"]],
        ),
    ]:
        assert explain(got, cs, text, every) == want

    ran = Sem("defined", out=Out("returned"))
    bad = {
        "s1": Found(ran, "returns"),
        "s2": Found(ran, "returns"),
        "s3": Found(ran, "x"),
    }
    show_sem("a_lib", bad, cs)
    assert capsys.readouterr().out == (
        "a_lib, semantics: 3 inputs, 3 defined, 0 undefined, 0 rejected, 0 past a"
        " limit, 3 defects\n"
        "  s1: defined: defect S1: returns\n"
        "  s3: defined: defect unexplained: x\n"
    )

    own = read_causes(_CAUSES)
    with open(_DOCS) as fh:
        text = fh.read()
    assert explain({}, own, text, False) == []
    results = Path(_ROOT, "bench", "battery01", "lib-results.md").read_text()
    for k in own:
        assert f"\n| {k.split(': ')[0]} | B01_" in results, k


_CUT_RS = "state_member! { struct Px { r: u8, tag: [i16; 2] } }\n" + _lib_rs(
    "v: Vec<c_int>, n: usize, k: c_int, x: f32, g: [[Px; 2]; 2], s: CString, "
    "returns: c_int",
    "(*const c_int, usize, c_int, f32, *const Px, *const c_char) -> c_int",
    "self.returns = unsafe { (*SYMBOL)(util::vec_as_ptr(&self.v), self.n, self.k, "
    "self.x, &raw const self.g as *const Px, self.s.as_ptr()) };",
)
_CUT_H = (
    "#include <stddef.h>\n"
    "typedef struct { unsigned char r; short tag[2]; } px;\n"
    "int go(const int *v, size_t n, int k, float x, const px *g, const char *s);\n"
)
# the c's T is 0, each other one a bug of its own
_CUT = r"""#include <stdio.h>
int go(const int *v, size_t n, int k, float x, const px *g, const char *s) {
  int high = 0, low = 0, text = 0, y = 2147483647;
  for (size_t i = 0; i < n; i++) {
    high += v[i] > 700;
    low += v[i] < -50;
  }
  while (*s) text += *s++ == 'q';
  if (k > 0 && k < 100) y += k;
  switch (T) {
    case 1: return high > 0;
    case 2: return high && low;
    case 3: return k >= 1000;
    case 4: return x > 0.3f && x < 0.9f;
    case 5: return g[3].tag[1] >= 9;
    case 6: return text > 0;
    case 7: return k >= 10;
    case 8: if (k >= 200 && k < 50000) puts("small"); return k >= 10;
    case 9: return n && v[n - 1] > 700;
  }
  return 0;
}
"""


def _cut_lib(t: int) -> str:
    return f'#include "go.h"\n#define T {t}\n{_CUT}'


def test_reduce(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # each kind of field made small, by the native runs of libraries gcc builds
    # and the semantics, and then the order and the steps alone
    from concurrent.futures import ThreadPoolExecutor

    import battery
    import migration
    from battery_lib import read_runner
    from migration import (
        _SPECIAL,
        Cmp,
        Entry,
        Input,
        Repro,
        _Reduce,
        _size,
        native_pool,
        reduce_all,
    )

    c, td = _native_case(tmp_path, _CUT_RS, _CUT_H, f"#define T 0\n{_CUT}")
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    exe, src = os.path.join(c, "driver"), os.path.join(td, "src")
    zero = {"r": 0, "tag": [0, 0]}
    dirs = {}
    for t in range(1, 10):
        # the header's text in the library, which is built outside the case
        text = _cut_lib(t).replace('#include "go.h"\n', _CUT_H)
        dirs[f"{t}/t_lib"] = _native_lib(tmp_path / str(t), text, exe)
    vs = [(i * 7919) % 1500 - 100 for i in range(60)]
    start = {
        "v": [*vs, 800],
        "n": 61,
        "k": 123456,
        "x": 0x3F39FEC2,
        "g": [[{"r": 7, "tag": [i, j + 20]} for j in (1, 2)] for i in (3, 4)],
        "s": b"no quiet text",
        "returns": -5,
    }
    least = {"v": [], "n": 0, "k": 0, "x": 0, "s": b"", "returns": 0}
    least["g"] = [[zero, zero], [zero, zero]]
    want = {
        # one of sixty, its number with it; two; a last one
        1: {"v": [701], "n": 1},
        2: {"v": [-51, 701], "n": 2},
        9: {"v": [701], "n": 1},
        3: {"k": 1000},
        4: {"x": 0x3F333333},
        5: {"g": [[zero, zero], [zero, {"r": 0, "tag": [0, 9]}]]},
        6: {"s": b"q"},
        # under 100 the c is undefined, and under 50000 another thing differs
        7: {"k": 100},
        8: {"k": 50000},
    }
    pol = {"float-tolerance": Entry("P1", "", 1e-6)}
    asked: list[str] = []

    def sem(src: str, v: dict, fuel: int, at: str) -> dict:
        asked.append(v["stdin"])
        return battery._run(src, v, fuel, at)

    def run(
        starts: dict[int, dict[str, Any]], procs: Any, ask: Any = sem
    ) -> dict[int, Repro]:
        gs = {
            f"{t}/t_lib": {"returns": [Input("s1", [], b"", st)]}
            for t, st in starts.items()
        }
        ps = reduce_all(r, "t_lib", src, c, dirs, gs, pol, {}, procs, ask)
        return {int(p.at.split("/")[0]): p for p in ps}

    with native_pool() as procs:
        one = run(dict.fromkeys(want, start), procs)
        for t, diff in want.items():
            p = one[t]
            st = {**p.state, "v": sorted(p.state["v"])}
            assert st == least | diff, t
            assert (p.what, p.names, p.full) == ("returns", ["s1"], False)
            assert 0 < p.tries < 2000, t
            assert (p.d.cls, p.d.ds) == ("divergence", [("returns", "0", "1")])
            assert p.cs[0].state != p.ts[0].state
        # no state asked of the semantics twice, and the same from a second call
        assert len(asked) == len(set(asked))
        assert run(dict.fromkeys(want, start), procs) == one

        # no step more: an element, with its number or not, or a scalar nearer
        # to zero, is no divergence of the group
        steps = []
        for t, p in one.items():
            st = p.state
            near = [{**st, "v": [], "n": n} for n in (0, st["n"]) if st["v"]]
            for i, x in enumerate(st["v"]):
                rest = [*st["v"][:i], *st["v"][i + 1 :]]
                near += [{**st, "v": rest, "n": n} for n in (len(rest), st["n"])]
                for y in {0, int(x / 2), x - (1 if x > 0 else -1)}:
                    near.append({**st, "v": [*st["v"][:i], y, *st["v"][i + 1 :]]})
            for f in ("n", "k"):
                near += [{**st, f: y} for y in {0, st[f] // 2, st[f] - 1} if st[f]]
            near += [{**st, "x": y} for y in (0, 0x3F800000) if st["x"]]
            for y in (0, 4, 8):
                if t == 5:
                    last = [zero, {"r": 0, "tag": [0, y]}]
                    near.append({**st, "g": [[zero, zero], last]})
            near += [{**st, "s": y} for y in (b"", b"\1", b"p") if st["s"]]
            assert near, t
            assert all(_size(r, new) < _size(r, st) for new in near), t
            steps += [(t, new) for new in near]

        def stops(at: tuple[int, dict[str, Any]]) -> None:
            with pytest.raises(SystemExit, match=f"{at[0]}/t_lib/s1: does not div"):
                run(dict([at]), procs)

        with ThreadPoolExecutor(8) as pool:
            assert len(list(pool.map(stops, steps))) > 40

        # a semantics for which the c is undefined from some length on
        def short(src: str, v: dict, fuel: int, at: str) -> dict:
            if v["stdin"].startswith(("0", "1 ", "2 ")):
                trap = {"outcome": "undefined", "trap": "t", "j2": [1], "loc": "a"}
                return trap
            return battery._run(src, v, fuel, at)

        assert run({3: start}, procs, short)[3].state["v"] == [0, 0, 0]

    # the steps alone, will saying which states will do
    none = Cmp("state", [("a", "0", "1")], cls="divergence")

    def cut(q: Any, vals: dict[str, Any], will: Any) -> _Reduce:
        return _Reduce(q, vals, lambda v: ([], [], none) if will(v) else None, "t")

    i32, f32 = ("i32",), ("f32",)
    kinds = {"Kind": ["One", "Two", "Three", "Four"]}
    sp, dp = _SPECIAL["f"], _SPECIAL["d"]
    for ty, v, will, low in [
        (("Option", i32), 5, lambda a: True, None),
        (("Option", i32), 5, lambda a: a is not None, 0),
        (("Option", i32), -50, lambda a: a is not None and a <= -3, -3),
        (("enum", "Kind"), 3, lambda a: True, 0),
        (("enum", "Kind"), 3, lambda a: a > 0, 1),
        (("bool",), 1, lambda a: True, 0),
        (("bool",), 1, lambda a: a, 1),
        (("u64",), 2**64 - 1, lambda a: a > 2**53, 2**53 + 1),
        (f32, 0x3F39FEC2, lambda a: True, 0),
        (f32, 0x3F39FEC2, lambda a: a != 0, sp[2]),
        # below a half, so to one digit; of a great one the exponent too
        (f32, 0x3EA3D70A, lambda a: 0x3E800000 <= a < 0x3F000000, 0x3E99999A),
        (f32, sp[7], lambda a: sp[2] < a < 1 << 31, 0x40400000),
        # nothing finite will do, then nothing but a nan, the plain one first
        (f32, sp[10], lambda a: a & sp[9] == sp[9], sp[9]),
        (f32, sp[9], lambda a: sp[2] < a < 1 << 31, 0x40400000),
        (f32, sp[12], lambda a: a & 0x7FFFFFFF > sp[9], sp[11]),
        (("f64",), dp[12], lambda a: a & (1 << 63) - 1 > dp[9], dp[11]),
        (("f64",), dp[12], lambda a: a == dp[12], dp[12]),
        (("Vec", ("Option", i32)), [3, None, 4], lambda a: None in a, [None]),
        (("Vec", ("Option", i32)), [3, None, 4], lambda a: any(a), [1]),
        (("Vec", ("Vec", i32)), [[3], [4, 5]], lambda a: [*map(len, a)] == [1, 2], 0),
        (("CString",), b"abc", lambda a: len(a) > 1, b"\1\1"),
        (("[]", ("[]", i32, 2), 2), [[1, 2], [3, 4]], lambda a: a[1][0], 0),
    ]:
        got = cut(_runner([("a", ty)], None, kinds), {"a": v}, lambda s: will(s["a"]))
        if ty[0] == "Vec" and ty[1][0] == "Vec":
            low = [[0], [0, 0]]
        elif ty[0] == "[]":
            low = [[0, 0], [1, 0]]
        assert got.vals == {"a": low}, (ty, v)

    # two fields that are the old length, one of them the length
    q = _runner([("v", ("Vec", i32)), ("a", i32), ("b", i32)])
    vals = {"v": [1, 2, 3, 4], "a": 4, "b": 4}
    got = cut(q, vals, lambda s: s["b"] == 4 and len(s["v"]) == s["a"] > 0)
    assert got.vals == {"v": [0], "a": 1, "b": 4}

    # the order: elements first, an option's value one, then the scalars
    q = _runner([("v", ("Vec", i32)), ("o", ("Option", i32)), ("x", f32)])
    sts = [([], None, 0), ([], None, sp[2]), ([], None, 0x40400000), ([], None, sp[3])]
    sts += [([], None, 0x3FC00000), ([], None, sp[7]), ([], None, sp[9])]
    sts += [([], None, sp[11]), ([0], None, 0), ([1], None, 0), ([-1], None, 0)]
    sts += [([9], None, 0), ([0], 0, 0)]
    order = [_size(q, dict(zip("vox", st))) for st in sts]
    assert order == sorted(set(order))

    # the bound: the state so far, and said; one that ends in as many is not cut
    q = _runner([("v", ("Vec", i32))])
    vals = {"v": [*range(1, 100)]}
    whole = cut(q, vals, lambda s: 50 in s["v"])
    assert whole.vals == {"v": [50]} and not whole.full
    monkeypatch.setattr(migration, "_TRIES", whole.tries)
    assert not cut(q, vals, lambda s: 50 in s["v"]).full
    monkeypatch.setattr(migration, "_TRIES", 3)
    part = cut(q, vals, lambda s: 50 in s["v"])
    assert (part.full, part.tries) == (True, 3)
    assert 50 in part.vals["v"] and 1 < len(part.vals["v"]) < 99
    with pytest.raises(SystemExit, match="t: does not diverge again"):
        cut(q, vals, lambda s: False)


# go's two bugs, T 1 the translation's
_TWO = r"""#include <stdio.h>
float go(int n, float x) {
  if (T && n > 100) return x + 1;
  if (T && n < -4) puts("less");
  return x;
}
"""


def test_reduce_groups(tmp_path: Path) -> None:
    # a translation's inputs by what differs first, the elements of one array
    # alike, each group from its smallest input
    from battery_lib import read_runner
    from migration import (
        _OPEN,
        Cmp,
        Entry,
        Found,
        Input,
        Out,
        Sem,
        Side,
        _what,
        classify,
        compare_out,
        find_groups,
        native_pool,
        reduce_all,
        run_native,
        run_trans,
    )

    head = "float go(int n, float x);\n"
    c, td = _native_case(tmp_path, _SUM_RS, head, f"#define T 0\n{_TWO}")
    r = read_runner(str(next((tmp_path / "battery").rglob("main.rs"))), "t_lib")
    exe = os.path.join(c, "driver")
    dirs = {"a/t_lib": _native_lib(tmp_path / "a", f"#define T 1\n{_TWO}", exe)}
    tol = Entry("P1", "", 1e-6)
    pol = {"float-tolerance": tol}
    ok = Found(Sem("defined", out=Out("returned")), "")
    with native_pool() as procs:
        sides = []
        for i, n in enumerate((3, 900, -90, 101, 500, -7, -5, 101, 0)):
            st = {"n": n, "x": 0x3F000000, "returns": 0}
            outs = procs.submit(run_native, c, f"{n}\n3f000000\n00000000\n").result()
            sides.append(Side(Input(f"s{i}", [], b"", st), outs))
        ((_, _, ds),) = run_trans(r, dirs, sides, procs)
        ds = [classify(d, ok, pol) for d in ds]
        gs = find_groups(r, sides, ds)
        # in the order of the first input; of two of one size the first name
        assert {k: [x.name for x in xs] for k, xs in gs.items()} == {
            "returns": ["s3", "s1", "s4", "s7"],
            "stdout": ["s6", "s2", "s5"],
        }
        assert list(gs) == ["returns", "stdout"]
        src = os.path.join(td, "src")
        ps = reduce_all(r, "t_lib", src, c, dirs, {"a/t_lib": gs}, pol, {}, procs)
    assert [(p.name(), p.what, p.state["n"]) for p in ps] == [
        ("a/t_lib", "returns", 101),
        ("a/t_lib-2", "stdout", -5),
    ]
    assert [len(p.names) for p in ps] == [4, 3]
    # only the divergences are in a group
    assert find_groups(r, sides, [d._replace(cls="undefined") for d in ds]) == {}

    for d, what in [
        (Cmp("state", [("v[3]", "1", "2")]), "v"),
        (Cmp("state", [("v[4]", "1", "2")]), "v"),
        (Cmp("state", [("g[1][0].tag[2]", "1", "2")]), "g.tag"),
        (Cmp("state", [("g[1][0].r", "1", "2")]), "g.r"),
        (Cmp("state", [("", "'x'", "'y'")]), "state"),
        (Cmp("tolerance", [("x", "3f800000", "3f800001")]), "x"),
        (Cmp("stdout", [("line 3", "'a'", "'b'")]), "stdout"),
        (
            Cmp("stdout", [("line 3", "'a: 8'", "'a: 1'")], open=True),
            "stdout, open value",
        ),
        (Cmp("stderr", [("line 1", "'a'", "'b'")]), "stderr"),
        (Cmp("outcome", [("", "returned", "panic no")]), "panic not returned"),
        (Cmp("outcome", [("", "returned", "panic yes")]), "panic not returned"),
        (Cmp("outcome", [("", "returned", "crash SIGSEGV")]), "crash not returned"),
        (Cmp("outcome", [("", "exit 3", "exit 4")]), "exit not exit"),
    ]:
        assert _what(d) == what

    # the line shown is the first that differs in more than a value c leaves open
    free, _ = _OPEN["027_ctype_ascii_lib"]
    own = Out("returned", "", b"control: 2\nprinting: 0\n", b"", "")
    for text, line, is_open in [
        (b"control: 1\nprinting: 1\n", ("line 2", "'printing: 0'", "'printing: 1'"), 0),
        (b"control: 1\nprinting: 0\n", ("line 1", "'control: 2'", "'control: 1'"), 1),
        (b"control: 0\nprinting: 1\n", ("line 1", "'control: 2'", "'control: 0'"), 0),
    ]:
        d = compare_out(r, own, own._replace(own=text), "t", free=free)
        assert (d.ds, d.open) == ([line], is_open)


# go's n says how each side ends, the c's T 0 and a translation's 1
_ABORT_ENDS = r"""float go(int n, float x) {
  if (n == 1) abort();
  if (n == 2) { fputs("last", stderr); abort(); }
  if (n == 3) { STOP abort(); }
  if (n == 4) { if (T) abort(); return x; }
  if (n > 100 && !T) abort();
  return x;
}
"""


def test_abort_outcome(tmp_path: Path) -> None:
    # abort is defined: a vector whose run ends so is no undefined one, and the
    # c's abort is what the semantics has and a translation must do
    from battery import run_battery
    from battery_lib import read_runner
    from migration import (
        Entry,
        Input,
        Out,
        Side,
        classify,
        confirm,
        decode,
        find_all,
        find_groups,
        make_repro,
        native_pool,
        needs,
        reduce_all,
        run_native,
        run_trans,
    )

    base = tmp_path / "corpus" / "Public-Tests" / "B01_synthetic"
    src = (
        "#include <stdlib.h>\n"
        "int main(int argc, char **argv) {\n"
        "  (void)argv;\n"
        "  int x = 2147483645 + argc;\n"
        "  x += argc;\n"
        "  if (argc > 1) abort();\n"
        "  return x & 0;\n"
        "}\n"
    )
    _battery_case(
        base,
        "a_abort",
        {"main.c": src},
        # the third overflows before it, seen in detection mode
        {
            "1.json": {},
            "2.json": {"argv": ["x"]},
            "3.json": {"argv": ["x"], "has_ub": True},
        },
    )
    over = src.replace("2147483645 + argc", "0")
    vecs: dict[str, object] = {
        "1.json": {"argv": ["x"]},
        "2.json": {"argv": ["x"], "has_ub": True},
    }
    _battery_case(base, "b_abort", {"main.c": over}, vecs)
    rows = run_battery(str(tmp_path / "corpus"), 1000, (2, 2))
    keys = "case", "vec", "outcome", "detail", "ubres", "j2", "unmarked", "expl"
    trap = "signedOverflow", "36"
    end = "abort at main.c:6:17"
    assert [tuple(r[k] for k in keys) for r in rows] == [
        ("a_abort", "1.json", "pass", "", "no trap", "", False, ""),
        ("a_abort", "2.json", "fail", end, *trap, True, "unexplained"),
        ("a_abort", "3.json", "has_ub", trap[0], *trap, False, ""),
        ("b_abort", "1.json", "fail", end, "no trap", "", False, "unexplained"),
        ("b_abort", "2.json", "has_ub", "no trap", "no trap", "", False, ""),
    ]

    head = "float go(int n, float x);\n"
    libs = "#include <stdio.h>\n#include <stdlib.h>\n"
    stop = f"fputs({json.dumps(_SAYS_PANIC)}, stderr);"
    mine, other = (
        f"{libs}#define T {t}\n#define STOP {s}\n{_ABORT_ENDS}"
        for t, s in ((0, ""), (1, stop))
    )
    c, td = _native_case(tmp_path, _SUM_RS, head, mine)
    main = next((tmp_path / "battery").rglob("main.rs"))
    r = read_runner(str(main), "t_lib")
    lib = _native_lib(tmp_path / "a", other, os.path.join(c, "driver"))
    dirs, pol = {"a/t_lib": lib}, {"float-tolerance": Entry("P1", "", 1e-6)}
    died = Out("crash", "SIGABRT")
    with native_pool() as procs:
        sides = []
        for n in (1, 2, 3, 4, 900, 5):
            st = {"n": n, "x": 0x3F000000, "returns": 0}
            outs = procs.submit(run_native, c, f"{n}\n3f000000\n00000000\n").result()
            sides.append(Side(Input(f"s{n}", [], b"", st), outs))
        ((_, _, ds),) = run_trans(r, dirs, sides, procs)
        ask = [s for s, d in zip(sides, ds) if needs(s, [d])]
        assert [s.x.name for s in ask] == ["s1", "s2", "s3", "s4", "s900"]
        found = find_all(r, "t_lib", td, ask, {})
        for s in ask:
            f = found[s.x.name]
            assert (f.sem.kind, f.wrong, f.did) == ("defined", "", ""), s
            assert (f.sem.out == died) == (s.x.name != "s4"), s
            assert s.outs[0] == f.sem.out, s
        ds = [classify(d, found.get(s.x.name), pol) for s, d in zip(sides, ds)]
        panic = "panic index out of bounds: the len is 2 but the index is 2"
        assert [(d.cls, d.kind, d.ds) for d in ds] == [
            ("agrees", "exact", []),
            ("agrees", "exact", []),
            ("divergence", "outcome", [("", died.says(), panic)]),
            ("divergence", "outcome", [("", "returned", died.says())]),
            ("divergence", "outcome", [("", died.says(), "returned")]),
            ("agrees", "exact", []),
        ]

        # an abort that only one of the compiled c and the semantics has
        rep = {"outcome": "abort", "loc": "go.c:1:1", "stdout": b"", "stderr": b""}
        reps: list[tuple[Side, dict[str, Any], str]] = [
            (sides[0], _sem_rep(1), "crash SIGABRT not returned"),
            (sides[-1], rep, "returned not crash SIGABRT"),
        ]
        for side, given, wrong in reps:
            f = find_all(r, "t_lib", td, [side], {}, lambda *_: given)[side.x.name]
            assert f.wrong == wrong
            assert {classify(d, f, pol).cls for d in ds} == {"semantics defect"}

        # the c that aborts leaves a reproducer no state
        gs = find_groups(r, sides, ds)
        assert {k: [x.name for x in xs] for k, xs in gs.items()} == {
            "panic not crash": ["s3"],
            "crash not returned": ["s4"],
            "returned not crash": ["s900"],
        }
        home = os.path.join(td, "src")
        ps = reduce_all(r, "t_lib", home, c, dirs, {"a/t_lib": gs}, pol, {}, procs)
    p = ps[-1]
    assert (p.what, p.state) == (
        "returned not crash",
        {"n": 101, "x": 0, "returns": 0},
    )
    assert p.cs == [died] * 2
    files = make_repro(r, p)
    assert list(files) == [".json", ".bin"]
    assert decode(r, files[".bin"], "t") == p.state
    assert json.loads(files[".json"]) == {
        "why": "the C leaves no state: crash SIGABRT",
        "bits_in": {"n": "101", "x": "00000000", "returns": "00000000"},
        "outcome": "crash SIGABRT",
    }
    d = tmp_path / "run"
    d.mkdir()
    exe, case, crate = str(d / "runner"), str(d / "case"), str(d / "crate")
    vec = {"n": 101, "x": 0.0, "returns": 0.0}
    (d / "v.json").write_text(json.dumps({"lib_state_in": vec, "lib_state_out": vec}))
    dies = _says(d / "dies", _child(6), _NOT_MADE, 5)
    segv = _says(d / "segv", _child(11), _NOT_MADE, 5)
    made = f'cp "{d}/v.json" "$o"\n' + _says(d / "made", _MADE, "", 0)
    for own, want in [
        (dies, (True, "fail")),
        # another signal is not the abort
        (segv, (False, "the C: crash SIGABRT, not crash SIGSEGV")),
        (made, (False, "the C: crash SIGABRT, not returned")),
    ]:
        Path(exe).write_text(
            '#!/bin/sh\nfor a; do [ "$b" = --write-json ] && o=$a; b=$a; done\n'
            f'case "$*" in *--rust*) {made};; esac\n{own}'
        )
        os.chmod(exe, 0o755)
        assert confirm(r, exe, case, crate, p) == want


def test_reproducers(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # a reproducer's files read back, what a runner says of it, and the command
    import battery
    import migration
    from battery_lib import load_lib_vector, read_json
    from migration import Cmp, Out, Repro, confirm, decode, make_repro, show_repro
    from translations import Trans

    r = _runner([("n", ("c_int",)), ("x", ("f64",)), ("s", ("CString",))])
    one = 0x3FB999999999999A
    st = {"n": 5, "x": one, "s": b"a\xe9"}
    text = "6\n3fb999999999999b\n2 61 e9\n"
    c = Out("returned", "", b"so\n", b"e", text)
    t = c._replace(state=text.replace("6", "7", 1))

    def repro(c: Out = c, t: Out = t, st: dict[str, Any] = st, num: int = 1) -> Repro:
        d = Cmp("state", [("n", "6", "7")], cls="divergence")
        return Repro(
            "a/t_lib", num, "n", ["s7", "s1"], st, [c] * 2, [t] * 2, d, 9, False
        )

    files = make_repro(r, repro())
    assert list(files) == [".json"]
    f = tmp_path / "v.json"
    f.write_bytes(files[".json"])
    v = load_lib_vector(str(f), "v")
    assert read_json(r, v["lib_state_in"], "v") == st
    out = {"n": 6, "x": one + 1, "s": b"a\xe9"}
    assert read_json(r, v["lib_state_out"], "v") == out
    assert (v["stdout"], v["stderr"], v["ub"]) == ((False, "so\n"), (False, "e"), False)
    # nothing of what the function does not print, and no field refused
    v = json.loads(make_repro(r, repro(c._replace(own=b"", err=b"")))[".json"])
    assert list(v) == ["lib_state_in", "lib_state_out"]

    # what no vector holds
    nan, inf = 0x7FF8000000000123, 0x7FF << 52
    for c_, st_, why in [
        (c, {**st, "x": nan}, "in: x: nan has no JSON number"),
        (c, {**st, "x": inf}, "in: x: inf has no JSON number"),
        (
            c._replace(state=text.replace("3fb999999999999b", f"{inf:016x}")),
            st,
            "out: x: inf has no JSON number",
        ),
        (c._replace(state=text.replace("61", "00")), st, "without a zero byte"),
        (c._replace(own=b"\xe9"), st, "the C's output is not UTF-8"),
        (Out("exit", "3", b"a"), st, "the C leaves no state: exit 3"),
    ]:
        files = make_repro(r, repro(c_, st=st_))
        assert list(files) == [".json", ".bin"], why
        assert decode(r, files[".bin"], "t") == st_
        v = json.loads(files[".json"])
        assert why in v["why"] and "lib_state_in" not in v
        assert v["bits_in"] == {"n": "5", "x": f"{st_['x']:016x}", "s": "2 61 e9"}
        assert v["outcome"] == c_.says()
        assert ("bits_out" in v) == bool(c_.state)
        assert v["stdout"] == c_.own.decode("latin-1")

    # names for one group and for two
    assert [repro(num=n).name() for n in (1, 2, 3)] == [
        "a/t_lib",
        "a/t_lib-2",
        "a/t_lib-3",
    ]

    # a runner that keeps its arguments and says as it is told, the vector's
    # name the argument after -v
    d = tmp_path / "run"
    d.mkdir()
    exe, case, crate = str(d / "runner"), str(d / "case"), str(d / "crate")
    for p in (case, crate):
        os.mkdir(p)
    fails = '"result":"VectorComparisonFailed","diff":"Stdout diff: a"'
    panics = '"result":"Panic","output":{"stderr":"thread 12"}'
    signal_ = '"result":"UnknownFailure","wait_status":%d'
    log = d / "log"

    def says(own: tuple[str, int], other: tuple[str, int]) -> None:
        Path(exe).write_text(
            f'#!/bin/sh\necho "$*" >> {log}\nfor a; do [ "$b" = -v ] && v=$a; b=$a; done\n'
            f'case "$*" in *--rust*) printf \'{{"%s":{{%s}}}}\' "$v" \'{other[0]}\';'
            f" exit {other[1]};; esac\n"
            f"printf '{{\"%s\":{{%s}}}}' \"$v\" '{own[0]}'\nexit {own[1]}\n"
        )
        os.chmod(exe, 0o755)

    ok = '"result":"Pass"', 0
    panic, crash = Out("panic", "no"), Out("crash", "SIGABRT")
    for own, other, t_, want in [
        (ok, (fails, 1), t, (True, "fail")),
        (ok, (panics, 1), panic, (True, "fail")),
        (ok, (signal_ % 6, 1), panic, (True, "crash SIGABRT")),
        (ok, (signal_ % 6, 1), crash, (True, "crash SIGABRT")),
        (ok, (signal_ % (3 << 8), 1), Out("exit", "3"), (True, "fail")),
        # it takes an exit for a pass, and looks at what is printed alone
        (ok, ok, Out("exit", "0"), (True, "pass")),
        (ok, (fails, 1), Out("exit", "0"), (True, "fail")),
        # another end than the driver's
        (ok, (panics, 1), t, (True, "fail, not as under the driver")),
        (ok, (fails, 1), crash, (True, "fail, not as under the driver")),
        (
            ok,
            (signal_ % 11, 1),
            crash,
            (True, "crash SIGSEGV, not as under the driver"),
        ),
        (ok, ok, t, (True, "pass")),
        ((fails, 1), (fails, 1), t, (False, "the C: fail Stdout diff: a")),
    ]:
        says(own, other)
        log.unlink(missing_ok=True)
        assert confirm(r, exe, case, crate, repro(t=t_)) == want, (other, t_)
        ran = log.read_text().splitlines()
        # the c first, and alone when it does not pass
        assert [("--rust" in ln) for ln in ran] == [False, True][: 1 + (own == ok)]
        assert f"-t {case} " in ran[0] and f"-t {crate} " in ran[-1] or own != ok
    assert sorted(os.listdir(d)) == ["case", "crate", "log", "runner"]

    # the bytes, through the verbose report of both
    p = repro(c._replace(state=text.replace("3fb999999999999b", f"{nan:016x}")))
    st_in = {"n": 5, "x": 0.1, "s": [97, 233]}
    vec = {"lib_state_in": st_in, "lib_state_out": {**st_in, "n": 6, "x": None}}
    got = {}
    for k, n in (("c", 6), ("t", 7)):
        (d / f"{k}.json").write_text(
            json.dumps({**vec, "lib_state_out": {**vec["lib_state_out"], "n": n}})
        )
        got[k] = d / f"{k}.json"
    made = _says(d / "made", _MADE, "", 0)
    body = (
        f'#!/bin/sh\necho "$*" >> {log}\nfor a; do [ "$b" = --write-json ] && o=$a;'
        ' b=$a; done\ncase "$*" in *--rust*) cp %s "$o";; *) cp %s "$o";; esac\n'
    )
    t_ = t._replace(state=t.state.replace("3fb999999999999b", f"{nan:016x}"))
    for k, t1, want in [
        ("t", t_, "fail"),
        ("c", t_, "pass"),
        (
            "t",
            t_._replace(state=t_.state.replace("7", "8", 1)),
            "fail, not as under the driver",
        ),
    ]:
        log.unlink(missing_ok=True)
        Path(exe).write_text(body % (got[k], got["c"]) + made)
        assert confirm(r, exe, case, crate, p._replace(ts=[t1] * 2)) == (True, want)
        ran = log.read_text().splitlines()
        assert ["--rust lib --fuzzed" in ln for ln in ran] == [False, True]
    # its c is another, then a status of the translation's own
    Path(exe).write_text(body % (got["t"], got["t"]) + made)
    assert confirm(r, exe, case, crate, p) == (False, "the C: another state")
    dies = _says(d / "dies", _child(11), _NOT_MADE, 5)
    text_ = (
        body % (got["t"], got["c"]) + f'case "$*" in *--rust*) {dies};; esac\n{made}'
    )
    Path(exe).write_text(text_)
    for out_, want in [
        (Out("crash", "SIGSEGV"), ""),
        (t_, ", not as under the driver"),
    ]:
        says_ = confirm(r, exe, case, crate, p._replace(ts=[out_] * 2))
        assert says_ == (True, f"crash SIGSEGV{want}")
    # output that it cannot read
    bad = _says(
        d / "bad",
        "Running with no timeout\n",
        "x: stream did not contain valid UTF-8",
        5,
    )
    Path(exe).write_text("#!/bin/sh\n" + bad)
    assert confirm(r, exe, case, crate, repro(c._replace(own=b"\xe9"))) == (
        True,
        "no result for the C, output not in UTF-8",
    )

    # a group's lines, one that the bound ended and one that the runner has not
    show_repro(r, repro()._replace(full=True, num=2), True, "pass")
    show_repro(r, p, False, "the C: fail")
    assert capsys.readouterr().out == (
        "a/t_lib-2: n: 2 inputs, from s7, stopped at the bound\n"
        "  n = 5\n  x = 0.1\n  s = [97, 233]\n  state n: 7 not 6\n"
        "  the runner: pass\n"
        "a/t_lib: n: 2 inputs, from s7\n"
        "  n = 5\n  x = 3fb999999999999a\n  s = 2 61 e9\n  state n: 7 not 6\n"
        "  the runner, not confirmed: the C: fail\n"
    )

    # the command: one translation with a bug, nothing written; the semantics
    # is built before HOME is another
    battery._build()
    (tmp_path / "fake").mkdir()
    (tmp_path / "a").mkdir()
    text = _says(tmp_path / "a" / "c", _child(11), _NOT_MADE, 5)
    say = 'printf \'{"%s":{%s}}\' "$v" '
    text = (
        'for a; do [ "$b" = -v ] && v=$a; b=$a; done\n'
        f"case \"$*\" in *--rust*) {say}'{fails}'; exit 1;;"
        f' *-v*) {say}\'"result":"Pass"\'; exit 0;; esac\n{text}'
    )
    root = _cando_fake(tmp_path / "fake", monkeypatch, {"a_lib": text})
    tr = Trans("", True, None, False, False, "")
    read = {t: {"a_lib": tr} for t in ("aa", "bb")}
    monkeypatch.setattr(migration, "read_all", lambda *_: read)
    less = _SUM.replace("return ", "return n > 20 ? x : ")

    def build(trs: dict[str, Trans], _: object, d: str) -> dict[str, tuple[str, str]]:
        for at in trs:
            to = Path(d, at, "translated_rust", "target", "release")
            _native_lib(to, less if at[0] == "a" else _SUM, "/dev/null")
        return dict.fromkeys(trs, ("built", ""))

    monkeypatch.setattr(migration, "build_all", build)
    monkeypatch.setattr(migration, "_SHARES", {"raw": 1, "shaped": 12, "vector": 1})
    monkeypatch.setattr(migration, "_COUNT", 14)
    old = _tree(root)

    def main_(*names: str) -> list[str]:
        argv = ["migration.py", "--battery", str(root), "--root", "none", *names]
        monkeypatch.setattr(sys, "argv", argv)
        migration.main()
        return capsys.readouterr().out.splitlines()

    lines = main_("--reduce", "a_lib")
    i = next(j for j, ln in enumerate(lines) if ln.startswith("aa/a_lib: returns: "))
    assert lines[i + 1 :] == [
        "  n = 21",
        "  x = 0.0",
        "  returns = 0.0",
        "  state returns: 00000000 not 41a80000",
        "  the runner: fail",
    ]
    assert lines == main_("--reduce", "a_lib")
    # the rest as without it
    assert lines[:i] == main_("a_lib")
    # a runner that has it otherwise fails the command
    runner = next(root.rglob("fake.sh"))
    good = runner.read_text()
    runner.write_text(good.replace('"result":"Pass"\'; exit 0', f"{fails}'; exit 1"))
    with pytest.raises(SystemExit) as e:
        main_("--reduce", "aa/a_lib")
    assert e.value.code == 1
    says_ = "unexplained: aa/a_lib: not confirmed by the runner, the C: fail Stdout"
    assert says_ in capsys.readouterr().err
    runner.write_text(good)
    assert _tree(root) == old


def test_migration_report(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    # the report's two forms from a small set, its ranges and order, --check on
    # each way a file can differ, and the exit status
    import battery
    import migration
    from migration import Case, Cmp, Found, Out, Repro, Sem, _ranges
    from translations import Trans

    names = ["s0001", "s0002", "s0003", "s0005", "s0006", "zero", "pattern16"]
    assert _ranges(names) == "s0001-s0003 s0005-s0006 zero pattern16"
    assert _ranges(["s0009", "s0010", "s0012"]) == "s0009-s0010 s0012"
    assert _ranges([]) == ""

    out = tmp_path / "out"
    monkeypatch.setattr(migration, "_OUT", str(out))
    monkeypatch.setattr(migration, "_commit", lambda d: f"of {Path(d).name}")

    def main_(*args: str) -> tuple[object, str, str]:
        monkeypatch.setattr(sys, "argv", ["migration.py", *args])
        code: object = 0
        try:
            migration.main()
        except SystemExit as e:
            code = e.code
        got = capsys.readouterr()
        return code, got.out, got.err

    # a run of two test cases by two translators, as run_cases gives it
    (tmp_path / "f").mkdir()
    fake = _cando_fake(tmp_path / "f", monkeypatch, {"a_lib": "", "b_lib": ""})
    roots = {"fetch_battery.sh": str(fake), "fetch_translations.sh": "none"}
    monkeypatch.setattr(migration, "_fetch", lambda s: roots[s])
    tr = Trans("", True, None, False, False, "")
    read = {"aa": {"a_lib": tr, "b_lib": tr}, "bb": {"a_lib": tr, "b_lib": tr}}
    read["bb"]["a_lib"] = tr._replace(passed=False)
    monkeypatch.setattr(migration, "read_all", lambda *_: read)
    ex = Cmp("exact", [], cls="agrees")
    near = Cmp("tolerance", [("x", "3f800000", "3f800001")], cls="accepted", entry="P1")
    off = Cmp("state", [("n", "6", "7")], cls="divergence")
    said = Cmp("stdout", [("line 1", "'a'", "'0x7ffd1234'")], cls="divergence")
    und = Cmp("state", [("n", "6", "0")], cls="undefined")
    unj = Cmp("state", [("n", "6", "5")], cls="unjudged")
    c = Out("returned", "", b"", b"", "6\n")
    ps = [
        Repro(
            "aa/a_lib", 1, "n", ["s0003", "s0001"], {}, [c] * 2, [c] * 2, off, 3, False
        ),
        Repro("bb/a_lib", 1, "stdout", ["s0002"], {}, [c] * 2, [c] * 2, said, 1, False),
    ]
    trap = Sem("undefined", "indexOOB", "49", "go.c:3:1")
    report = {
        "a_lib": Case(
            1005,
            ["s0001", "s0002", "s0003", "s0005", "zero", "pattern16"],
            ["s0001", "s0002", "s0003", "s0005", "pattern16"],
            ["zero"],
            [],
            {
                "aa/a_lib": ("run", "", [off, ex, off, und, ex]),
                "bb/a_lib": ("run", "", [ex, said, near, und, unj]),
            },
            {
                "s0005": Found(trap, "", "crash SIGSEGV; stdout 'a'; stack-overflow"),
                "pattern16": Found(
                    Sem("rejected", "RejectVLA", "", "go.c:2:1"),
                    "",
                    "returned; n = 6; no sanitizer report",
                ),
            },
            [(ps[0], True, "fail"), (ps[1], True, "fail")],
            {"aa/a_lib.json": b"{}\n", "bb/a_lib.json": b"[]\n", "bb/a_lib.bin": b"1"},
        ),
        "b_lib": Case(
            1,
            ["s0001"],
            [],
            [],
            ["s0001"],
            {
                "aa/b_lib": ("build failed", "error: no", []),
                "bb/b_lib": ("no symbol", "go", []),
            },
            {},
            [],
            {},
        ),
    }
    unx: list[list[str]] = []
    real = migration.run_cases

    def runs(*a: Any) -> tuple[list[list[str]], dict[str, Case]]:
        # the report reduces
        assert a[4]
        return list(unx), {n: report[n] for n, *_ in a[1]}

    monkeypatch.setattr(migration, "run_cases", runs)
    assert main_() == (0, "", "")
    md = (out / "migration.md").read_text()
    lines = md.splitlines()
    assert lines[2:4] == ["battery commit: of battery", "translations commit: of none"]
    for ln in (
        "- distinct inputs: 7",
        "- distinct inputs given to the translations: 5",
        "- translations run: 2",
        "- translations not run: 2",
        "- inputs run, each once for each translation: 10",
        "- inputs exact: 3",
        "- inputs accepted by P1: 1",
        "- inputs accepted by P2: 0",
        "- inputs unjudged: 1",
        "- inputs divergence: 3",
        "- divergence groups, a reproducer each: 2",
        "- published passes with a divergence, translations: 1",
        "- translations whose every divergence is in a value C leaves unspecified: 0",
        "- published passes whose every divergence is in a value C leaves"
        " unspecified, translations: 0",
        "- translations with an unjudged difference: 1",
        "- published passes with an unjudged difference, translations: 0",
        "- test cases whose every translation that builds ran, and was judged on"
        " every input: 0",
    ):
        assert ln in lines, ln
    assert _md_rows(md, "Translators") == [
        ["aa", "1", "1", "5", "2", "0", "0", "1", "0", "0", "2", "1", "1"],
        ["bb", "1", "1", "5", "1", "1", "0", "1", "1", "0", "1", "1", "0"],
    ]
    assert _md_rows(md, "Test cases") == [
        ["a_lib", "1,005", "6", "5", "2", "0", "10", "3", "1", "0", "2", "1", "0"]
        + ["3", "2"],
        ["b_lib", "1", "1", "0", "0", "2", "0", *["0"] * 8],
    ]
    # a translation not exact where the semantics has no verdict
    assert _md_rows(md, "Unjudged differences") == [["bb", "a_lib", "1", "fail"]]
    # each group, its result without the address, and its files
    assert _md_rows(md, "Divergences") == [
        ["aa", "a_lib", "1", "2", "state n", "6", "7", "reproducers/aa/a_lib.json"]
        + ["fail"],
        ["bb", "a_lib", "1", "1", "stdout line 1", "'a'", "'_'"]
        + ["reproducers/bb/a_lib.json reproducers/bb/a_lib.bin", "fail"],
    ]
    # a published pass with a divergence, and not a published fail
    assert _md_rows(md, "Published passes with a divergence") == [
        ["aa", "a_lib", "2", "1", "no"]
    ]
    # an accepted input with both sides' bits
    assert _md_rows(md, "Accepted differences") == [
        ["bb", "a_lib", "P1", "1", "s0003", "x", "3f800000", "3f800001", "1.19e-07"]
    ]
    assert _md_rows(md, "Undefined inputs") == [
        ["a_lib", "indexOOB", "49", "go.c:3:1", "1", "s0005"]
        + ["crash SIGSEGV; stdout 'a'", "stack-overflow"]
    ]
    # one not built, with its reason
    assert _md_rows(md, "Translations not run") == [
        ["aa", "b_lib", "build failed", "error: no"],
        ["bb", "b_lib", "no symbol", "go"],
    ]
    one = json.loads((out / "migration" / "a_lib.json").read_text())
    assert list(one) == [
        "test case",
        "files",
        "state space",
        "distinct inputs",
        "given to the translations",
        "the C does not finish",
        "refused by the driver",
        "classes",
        "translations",
        "divergence groups",
        "undefined",
        "unjudged",
        "semantics defects",
    ]
    assert one["given to the translations"] == "s0001-s0003 s0005 pattern16"
    assert one["the C does not finish"] == "zero"
    assert one["state space"] == "more than 2^64"
    # no exact list; the classes of the first of those most translations have,
    # aa's of one each, and bb's own
    cols = migration._cols(migration.read_policy(migration._POLICY))
    assert list(one["classes"]) == cols[1:] and "exact" not in cols[1:]
    assert one["classes"] == {
        "accepted by P1": "",
        "accepted by P2": "",
        "undefined": "s0005",
        "unjudged": "",
        "semantics defect": "",
        "divergence": "s0001 s0003",
    }
    assert "classes" not in one["translations"]["aa"]
    assert one["translations"]["bb"]["classes"] == {
        "accepted by P1": "s0003",
        "accepted by P2": "",
        "undefined": "s0005",
        "unjudged": "pattern16",
        "semantics defect": "",
        "divergence": "s0002",
    }
    # accepted inputs where there are any
    assert "accepted" not in one["translations"]["aa"]
    assert one["translations"]["bb"]["accepted"] == {
        "s0003": {"entry": "P1", "values": [["x", "3f800000", "3f800001"]]}
    }
    # an input a line
    text = (out / "migration" / "a_lib.json").read_text()
    for ln in (
        '        "s0003": {"entry": "P1", "values": [["x", "3f800000", "3f800001"]]}',
        '    "pattern16": {"verdict": "rejected, RejectVLA, go.c:2:1", "did":'
        ' "returned; n = 6", "check": "no sanitizer report"}',
    ):
        assert ln in text.splitlines(), ln
    assert len(text.splitlines()) < 60
    # one alike in each: the test case's classes, and none of either's
    same = report["a_lib"]._replace(
        trans={
            "aa/a_lib": ("run", "", [off, ex, off, und, ex]),
            "bb/a_lib": ("run", "", [off, ex, off, und, ex]),
        }
    )
    trs = {f"{t}/{n}": x for t, xs in read.items() for n, x in xs.items()}
    v = json.loads(migration.render_case("a_lib", same, trs, cols, {}))
    assert v["classes"] == one["classes"]
    assert [list(r) for r in v["translations"].values()] == [
        ["published", "outcome", "inputs run"]
    ] * 2
    # an array on one line, of objects an object a line
    assert migration._dump(
        {"a": [1, [2, 3]], "b": [{"x": 1}, {"y": [4]}], "c": {}, "d": {"e": []}}
    ) == (
        b'{\n  "a": [1, [2, 3]],\n  "b": [\n    {"x": 1},\n    {"y": [4]}\n  ],\n'
        b'  "c": {},\n  "d": {\n    "e": []\n  }\n}\n'
    )
    assert one["unjudged"] == {
        "pattern16": {
            "verdict": "rejected, RejectVLA, go.c:2:1",
            "did": "returned; n = 6",
            "check": "no sanitizer report",
        }
    }
    assert one["undefined"] == {
        "s0005": {
            "trap": "indexOOB",
            "j2": "49",
            "loc": "go.c:3:1",
            "did": "crash SIGSEGV; stdout 'a'",
            "check": "stack-overflow",
        }
    }
    groups = one["divergence groups"]
    assert [(g["translator"], g["names"], g["reduced from"]) for g in groups] == [
        ("aa", "s0001 s0003", "s0003"),
        ("bb", "s0002", "s0002"),
    ]
    assert [g["note"] for g in groups] == ["", ""]
    two = json.loads((out / "migration" / "b_lib.json").read_text())
    assert two["translations"] == {
        "aa": {"published": "pass", "outcome": "build failed", "why": "error: no"},
        "bb": {"published": "pass", "outcome": "no symbol", "why": "go"},
    }
    assert (out / "reproducers" / "bb" / "a_lib.bin").read_bytes() == b"1"

    # the same bytes again, and --check passes them
    old = _tree(out)
    assert main_() == (0, "", "")
    assert _tree(out) == old
    assert main_("--check") == (0, "", "")
    # a file changed, missing or one too many: a diff, exit 1, nothing written
    path = out / "migration.md"
    path.write_text(md.replace("of battery", "of x"))
    code, said_, _ = main_("--check")
    assert code == 1
    assert "\n-battery commit: of x\n+battery commit: of battery\n" in said_
    assert said_.startswith("--- ") and "migration.md (regenerated)\n" in said_
    assert "of x" in path.read_text()
    # with a name, that test case's files alone
    assert main_("--check", "a_lib") == (0, "", "")
    (out / "migration" / "b_lib.json").unlink()
    code, said_, _ = main_("--check", "b_lib")
    assert code == 1 and said_.startswith("--- /dev/null\n+++ ")
    assert "b_lib.json (regenerated)\n" in said_ and "migration.md" not in said_
    extra = out / "reproducers" / "zz" / "a_lib-2.json"
    extra.parent.mkdir()
    extra.write_text("{}\n")
    code, said_, _ = main_("--check", "a_lib")
    assert code == 1 and "a_lib-2.json\n+++ /dev/null\n@@ -1 +0,0 @@\n-{}\n" in said_
    assert main_("--check", "a_lib", "--battery", "x")[0] == 2
    assert main_("--check", "aa/a_lib")[0] == 2
    # a binary file by its bytes
    (out / "reproducers" / "bb" / "a_lib.bin").write_bytes(b"2")
    code, said_, _ = main_("--check")
    assert code == 1 and "\n-32\n+31\n" in said_
    # the run writes them all again, and one no longer made goes
    assert main_() == (0, "", "")
    assert _tree(out) == old
    # an unexplained defect and an unconfirmed reproducer fail it; a divergence
    # does not
    for why in (
        ["b_lib: returns", "no entry"],
        ["aa/a_lib", "not confirmed by the runner, the C: fail"],
    ):
        unx[:] = [why]
        for args in [(), ("--check",)]:
            code, _, err = main_(*args)
            assert code == 1 and err == f"unexplained: {': '.join(why)}\n", args
    assert _tree(out) == old
    unx.clear()
    # a file of a megabyte or more stops it
    n = len((out / "migration.md").read_bytes())
    monkeypatch.setattr(migration, "_MB", n)
    assert main_()[0] == f"battery: migration.md: {n} bytes, not less than {n}"
    monkeypatch.setattr(migration, "_MB", 1 << 20)
    code, said_, _ = main_("--help")
    assert code == 0
    for opt in ("--battery", "--root", "--reduce", "--check", "name"):
        assert f"  {opt}" in said_, opt

    # the whole, twice, by a runner and libraries gcc builds: one translation
    # with a bug and a published pass, one with a bug and a published fail, one
    # not built; the semantics is built before HOME is another
    battery._build()
    monkeypatch.setattr(migration, "run_cases", real)
    shutil.rmtree(out)
    (tmp_path / "e").mkdir()
    (tmp_path / "a").mkdir()
    text = _says(tmp_path / "a" / "c", _child(11), _NOT_MADE, 5)
    say = 'printf \'{"%s":{%s}}\' "$v" '
    fails = '"result":"VectorComparisonFailed","diff":"Stdout diff: a"'
    text = (
        'for a; do [ "$b" = -v ] && v=$a; b=$a; done\n'
        f"case \"$*\" in *--rust*) {say}'{fails}'; exit 1;;"
        f' *-v*) {say}\'"result":"Pass"\'; exit 0;; esac\n{text}'
    )
    roots["fetch_battery.sh"] = str(
        _cando_fake(tmp_path / "e", monkeypatch, {"a_lib": text})
    )
    read.clear()
    read |= {t: {"a_lib": tr._replace(passed=t == "aa")} for t in ("aa", "bb", "cc")}
    less = _SUM.replace("return ", "return n > 20 ? x : ")

    def build(trs: dict[str, Trans], _: object, d: str) -> dict[str, tuple[str, str]]:
        for at in trs:
            to = Path(d, at, "translated_rust", "target", "release")
            if at[0] != "c":
                _native_lib(to, less, "/dev/null")
        return {
            at: ("build failed", "error: no") if at[0] == "c" else ("built", "")
            for at in trs
        }

    monkeypatch.setattr(migration, "build_all", build)
    monkeypatch.setattr(migration, "_SHARES", {"raw": 1, "shaped": 12, "vector": 1})
    monkeypatch.setattr(migration, "_COUNT", 14)
    assert main_()[0] == 0
    first = _tree(out)
    assert main_("--check")[0] == 0
    assert _tree(out) == first
    md = (out / "migration.md").read_text()
    assert [r[:2] for r in _md_rows(md, "Divergences")] == [
        ["aa", "a_lib"],
        ["bb", "a_lib"],
    ]
    assert [r[:2] for r in _md_rows(md, "Published passes with a divergence")] == [
        ["aa", "a_lib"]
    ]
    assert _md_rows(md, "Translations not run") == [
        ["cc", "a_lib", "build failed", "error: no"]
    ]
    assert sorted(k for k, v in first.items() if v is not None) == [
        "migration.md",
        "migration/a_lib.json",
        "reproducers/aa/a_lib.json",
        "reproducers/bb/a_lib.json",
    ]


def _expand(s: str) -> list[str]:
    # input names from the report's ranges
    out = []
    for w in s.split():
        a, _, b = w.partition("-")
        out += [f"s{i:04}" for i in range(int(a[1:]), int(b[1:]) + 1)] if b else [w]
    return out


def _summary(md: str) -> dict[str, str]:
    # the report's summary, each line's number by its label
    lines = md.partition("\n## Summary\n\n")[2].split("\n\n")[0].splitlines()
    return dict(ln[2:].rsplit(": ", 1) for ln in lines)


def test_migration_results() -> None:
    # the committed report agrees with itself, the translations' results, the
    # policy and its reproducers
    import migration
    from battery_lib import load_lib_vector

    d = Path(_ROOT, "bench", "battery01")
    md = (d / "migration.md").read_text()
    cases = [r[0] for r in _md_rows((d / "lib-results.md").read_text(), "Test cases")]
    each = {p.stem: json.loads(p.read_text()) for p in (d / "migration").glob("*.json")}
    # a file a test case, and none of a megabyte
    assert sorted(each) == sorted(cases) and len(cases) == 80
    for p in [d / "migration.md", *(d / "migration").rglob("*")]:
        assert p.stat().st_size < 1 << 20, p
    for p in (d / "reproducers").rglob("*"):
        assert p.stat().st_size < 1 << 20, p
    pol = migration.read_policy(migration._POLICY)
    cols = migration._cols(pol)
    assert [c.removeprefix("accepted by ") for c in cols[1 : 1 + len(pol)]] == [
        e.id for e in pol.values()
    ]
    vecs = {
        r[0]: int(r[3])
        for r in _md_rows((d / "lib-results.md").read_text(), "Test cases")
    }
    trans: dict[str, dict[str, Any]] = {}
    # each translation run's inputs by class, exact among them
    split: dict[str, dict[str, list[str]]] = {}
    for n, v in each.items():
        assert v["test case"] == n
        # _COUNT distinct inputs, or every state, each vector's among them
        sp = v["state space"]
        assert sp == "more than 2^64" or isinstance(sp, int) and 0 < sp < 1 << 64, n
        want = migration._COUNT if isinstance(sp, str) else min(migration._COUNT, sp)
        assert v["distinct inputs"] >= want, n
        given = _expand(v["given to the translations"])
        own = [*given, *_expand(v["the C does not finish"])]
        own += _expand(v["refused by the driver"])
        assert len(set(own)) == len(own) == v["distinct inputs"], n
        named = [x for x in own if x.startswith("vec_")]
        assert (0 < len(named) <= vecs[n]) if vecs[n] else not named, n
        # the classes most translations run have, once, and a translation's
        # own where they differ
        runs = [row for row in v["translations"].values() if row["outcome"] == "run"]
        maps = [row.get("classes", v.get("classes")) for row in runs]
        assert ("classes" in v) == bool(runs), n
        if runs:
            assert max(maps.count(m) for m in maps) == maps.count(v["classes"]), n
            assert maps.index(v["classes"]) == min(
                maps.index(m) for m in maps if maps.count(m) == maps.count(v["classes"])
            ), n
        for t, row in v["translations"].items():
            trans[f"{t}/{n}"] = row
            if row["outcome"] != "run":
                assert row["outcome"] in ("build failed", "excluded", "no symbol")
                assert row["why"], (t, n)
                continue
            assert row.get("classes") != v["classes"], (t, n)
            cls = row.get("classes", v["classes"])
            # each input in one class, the classes in their order, exact the rest
            assert list(cls) == cols[1:], (t, n)
            got = [x for k in cols[1:] for x in _expand(cls[k])]
            assert len(set(got)) == len(got) and set(got) <= set(given), (t, n)
            assert row["inputs run"] == len(given)
            rest = [x for x in given if x not in set(got)]
            split[f"{t}/{n}"] = {"exact": rest} | {k: _expand(cls[k]) for k in cols[1:]}
            # each accepted input with its entry and both sides' values
            ok = {
                x: k.removeprefix("accepted by ")
                for k in cols[1 : 1 + len(pol)]
                for x in _expand(cls[k])
            }
            acc = row.get("accepted", {})
            assert ("accepted" in row) == bool(ok), (t, n)
            assert {x: a["entry"] for x, a in acc.items()} == ok, (t, n)
            for x, a in acc.items():
                assert a["values"] and all(len(v) == 3 for v in a["values"]), (n, x)
        for x, u in v["undefined"].items():
            assert list(u) == ["trap", "j2", "loc", "did", "check"], (n, x)
            assert all(u.values()), (n, x)
        # each unjudged input with its verdict and what the compiled c did
        for x, u in v["unjudged"].items():
            assert list(u) == ["verdict", "did", "check"], (n, x)
            assert all(u.values()) and x not in v["undefined"], (n, x)
            assert u["verdict"].startswith(("rejected", "limit")), (n, x)
        for t in v["translations"]:
            for x in split.get(f"{t}/{n}", {}).get("unjudged", []):
                assert x in v["unjudged"], (n, x)
        for w in v["semantics defects"]:
            assert w["distinct inputs"] == len(_expand(w["names"])), (n, w)
            assert w["cause"] != "unexplained", (n, w)
        # a group of open values alone or of nan bits says so
        for g in v["divergence groups"]:
            noted = g["differs"].endswith((", open value", ", nan bits"))
            assert bool(g["note"]) == noted, (n, g)
        # an input a line: its file is what the report writes
        line = migration._Line
        flat = {**v, "undefined": {x: line(u) for x, u in v["undefined"].items()}}
        flat["unjudged"] = {x: line(u) for x, u in v["unjudged"].items()}
        flat["translations"] = {
            t: {**row, "accepted": {x: line(a) for x, a in row["accepted"].items()}}
            if "accepted" in row
            else row
            for t, row in v["translations"].items()
        }
        assert migration._dump(flat) == (d / "migration" / f"{n}.json").read_bytes(), n

    # every translation of the translations' results, run or not
    tm = _md_rows((d / "translations.md").read_text(), "Translations")
    assert sorted(f"{r[0]}/{r[1]}" for r in tm) == sorted(trans)
    for r in tm:
        row = trans[f"{r[0]}/{r[1]}"]
        assert row["published"] == r[5], r
        if r[3] in ("build failed", "excluded"):
            assert row["outcome"] == r[3], r
        else:
            assert row["outcome"] in ("run", "no symbol"), r

    # the markdown's tables are the sums of the files'
    def nums(ats: list[str]) -> list[int]:
        run = [at for at in ats if at in split]
        div = [at for at in run if split[at]["divergence"]]
        own = [
            len(run),
            len(ats) - len(run),
            sum(trans[at]["inputs run"] for at in run),
        ]
        own += [sum(len(split[at][k]) for at in run) for k in cols]
        return own + [len(div), sum(trans[at]["published"] == "pass" for at in div)]

    def f(xs: list[int]) -> list[str]:
        return [f"{x:,}" for x in xs]

    ts = sorted({at.split("/")[0] for at in trans})
    assert _md_rows(md, "Translators") == [
        [t, *f(nums([at for at in trans if at.startswith(f"{t}/")]))] for t in ts
    ]
    by = {r[0]: r[1:] for r in _md_rows(md, "Test cases")}
    assert sorted(by) == sorted(each)
    for n, v in each.items():
        top = [v["files"], v["distinct inputs"]]
        top.append(len(_expand(v["given to the translations"])))
        ats = [f"{t}/{n}" for t in v["translations"]]
        assert by[n] == f([*top, *nums(ats)[:-1]]), n
    says = _summary(md)
    tot = nums(list(trans))
    gen = f"version {migration._VERSION}, seed {migration._SEED}, {migration._COUNT:,}"
    assert says["generator"].startswith(gen)
    for k, x in [
        ("test cases", 80),
        ("files", sum(v["files"] for v in each.values())),
        ("distinct inputs", sum(v["distinct inputs"] for v in each.values())),
        ("translations", len(trans)),
        ("translations run", tot[0]),
        ("translations not run", tot[1]),
        ("inputs run, each once for each translation", tot[2]),
        *((f"inputs {c}", x) for c, x in zip(cols, tot[3:])),
        ("translations with a divergence", tot[-2]),
        ("published passes with a divergence, translations", tot[-1]),
    ]:
        assert says[k] == f"{x:,}", k

    # each group's reproducer is there and reads, and each file is a group's
    groups = [(n, g) for n, v in each.items() for g in v["divergence groups"]]
    assert says["divergence groups, a reproducer each"] == f"{len(groups):,}"
    assert len(_md_rows(md, "Divergences")) == len(groups)
    named = {f"{g['translator']}/{n}" for n, g in groups}
    assert named == {at for at, v in split.items() if v["divergence"]}
    # a translation failing a public vector diverges on that vector's input
    k = "017_signed_length_confusion_lib"
    got = split[f"kimi/{k}"]["divergence"]
    assert "vec_test05" in got and trans[f"kimi/{k}"]["published"] == "fail"
    files = set()
    for n, g in groups:
        assert g["reproducer"] and "not confirmed" not in g["the runner"], (n, g)
        for k in g["reproducer"]:
            files.add(k)
            p = d / k
            if p.suffix == ".json":
                own = json.loads(p.read_text())
                if "lib_state_in" in own:
                    load_lib_vector(str(p), k)
                else:
                    assert own["why"] and p.with_suffix(".bin").exists(), k
    have = {
        str(p.relative_to(d)) for p in (d / "reproducers").rglob("*") if p.is_file()
    }
    assert have == files
    # each published pass listed is one, with a divergence
    rows = _md_rows(md, "Published passes with a divergence")
    tm_ = {f"{r[0]}/{r[1]}": r for r in tm}
    assert [f"{r[0]}/{r[1]}" for r in rows] == [
        at
        for at in sorted(trans, key=lambda a: a.split("/"))
        if tm_[at][5] == "pass" and at in named
    ]
    assert len(rows) == tot[-1]
    # those whose every group differs only in a value c leaves unspecified
    notes: dict[str, list[str]] = {}
    for n, g in groups:
        notes.setdefault(f"{g['translator']}/{n}", []).append(g["note"])
    noted = [at for at, xs in notes.items() if all(xs)]
    assert [r[4] for r in rows] == [
        "yes" if f"{r[0]}/{r[1]}" in noted else "no" for r in rows
    ]
    k = "translations whose every divergence is in a value C leaves unspecified"
    assert says[k] == f"{len(noted):,}"
    k = "published passes whose every divergence is in a value C leaves unspecified,"
    up = sum(trans[at]["published"] == "pass" for at in noted)
    assert says[k + " translations"] == f"{up:,}"
    # the accepted inputs' table, a row a translation and entry
    acc = _md_rows(md, "Accepted differences")
    want = []
    for at, v in sorted(trans.items(), key=lambda a: a[0].split("/")):
        by: dict[str, list[str]] = {}
        for x, a in v.get("accepted", {}).items():
            by.setdefault(a["entry"], []).append(x)
        for e, xs in by.items():
            first = v["accepted"][xs[0]]["values"][0]
            want.append([*at.split("/"), e, f"{len(xs):,}", xs[0], *first])
    # a cell as the table escapes it
    from battery import _cell

    assert [r[:-1] for r in acc] == [[_cell(c) for c in w] for w in want]
    # each translation not exact where the semantics has no verdict
    unj = {
        at: len(v["unjudged"])
        for at, v in sorted(split.items(), key=lambda a: a[0].split("/"))
        if v["unjudged"]
    }
    assert _md_rows(md, "Unjudged differences") == [
        [*at.split("/"), f"{x:,}", trans[at]["published"]] for at, x in unj.items()
    ]
    assert says["translations with an unjudged difference"] == f"{len(unj):,}"
    up = sum(trans[at]["published"] == "pass" for at in unj)
    assert says["published passes with an unjudged difference, translations"] == (
        f"{up:,}"
    )
    # the translations not run, with their reasons
    assert _md_rows(md, "Translations not run") == [
        [*at.split("/"), v["outcome"], v["why"]]
        for at, v in sorted(trans.items(), key=lambda a: a[0].split("/"))
        if v["outcome"] != "run"
    ]


def test_migration_counts() -> None:
    # the numbers in README.md and docs/semantics.md are the report's
    import migration
    from battery import _subsection

    def text(*p: str) -> str:
        return Path(_ROOT, *p).read_text()

    says = _summary(text("bench", "battery01", "migration.md"))
    readme = " ".join(text("README.md").split())
    doc = " ".join(_subsection(text("docs", "semantics.md"), migration._HEAD).split())
    assert doc
    for k, form in [
        ("test cases", "{} library programs"),
        ("distinct inputs", "{} distinct inputs"),
        ("translations run", "{} translations"),
        ("inputs run, each once for each translation", "{} inputs in all"),
        ("inputs divergence", "{} diverge"),
        ("divergence groups, a reproducer each", "{} groups"),
        ("translations with a divergence", "{} translations have a divergence"),
        ("published passes with a divergence, translations", "{} published passes"),
        (
            "translations whose every divergence is in a value C leaves unspecified",
            "{} translations differ only in a value C leaves unspecified",
        ),
        (
            "published passes whose every divergence is in a value C leaves"
            " unspecified, translations",
            "{} published passes among those",
        ),
        ("inputs unjudged", "{} inputs differ where the semantics has no verdict"),
        ("translations with an unjudged difference", "{} translations,"),
        (
            "published passes with an unjudged difference, translations",
            "{} of them published passes",
        ),
    ]:
        assert form.format(says[k]) in readme, k
        assert form.format(says[k]) in doc, k
    assert "(`bench/battery01/migration.md`)" in readme
    for gone in ("*(List planned.)*", "*(Compiled-C result planned.)*"):
        assert gone not in readme


def test_migration_covered() -> None:
    # no input is unjudged for a construct the semantics has; each rejection
    # left is the library vectors' own, and the docs name its construct
    import migration
    from battery import _subsection

    d = Path(_ROOT, "bench", "battery01")
    rows = _md_rows((d / "lib-results.md").read_text(), "Vectors")
    vecs: dict[str, set[str]] = {}
    for n, _, outcome, detail, *_ in rows:
        vecs.setdefault(n, set()).add(detail if outcome == "rejected" else outcome)
    left: dict[str, str] = {}
    for p in sorted((d / "migration").glob("*.json")):
        for x, u in json.loads(p.read_text())["unjudged"].items():
            says = u["verdict"]
            for gone in ("math.h's", "abort", "defined in a block"):
                assert gone not in says, (p.stem, x)
            if says.startswith("rejected, "):
                # the reason without its place
                why = says.removeprefix("rejected, ").rsplit(", ", 1)[0]
                assert left.setdefault(p.stem, why) == why, (p.stem, x)
    assert left
    for n, why in left.items():
        assert vecs[n] in ({why}, {"no vectors"}), (n, why)
    # each construct left, as the docs name it
    names = {
        "RejectVLA": "a variable-length array",
        "RejectUnsupported(srand undeclared)": "`srand`",
        "RejectUnsupported(include <alloca.h>)": "`alloca.h`",
        'TypeError TypeError.BadFormat "printf" "%llx: argument 2 does not have'
        ' the type it takes"': "`%llx`",
    }
    assert set(left.values()) == set(names)
    text = Path(_ROOT, "docs", "semantics.md").read_text()
    doc = " ".join(_subsection(text, migration._HEAD).split())
    says = doc.partition("The rejected inputs are those of ")[2].split(". ")[0]
    assert says.startswith(
        f"{['no', 'one', 'two', 'three', 'four', 'five'][len(left)]} "
    )
    for w in names.values():
        assert w in says, w
    for gone in ("sqrtf", "fabsf", "floorf", "expf", "abort", "in a block"):
        assert gone not in says, gone


def test_ci_local_act(tmp_path: Path) -> None:
    # every workflow job by act, one at a time, in its order, on fake act and
    # docker; a failing job, named jobs, an unknown one, missing tools
    import re

    wf = Path(_ROOT, ".github", "workflows", "ci.yml").read_text()
    body = wf.split("\njobs:\n", 1)[1]
    names = re.findall(r"^  ([A-Za-z0-9_-]+):\s*$", body, re.M)
    assert "translations" in names and "proofs" in names, names
    tools = tmp_path / "tools"
    tools.mkdir()
    for t in ("bash", "awk", "mktemp", "dirname", "grep", "tail", "sed", "timeout"):
        (tools / t).symlink_to(shutil.which(t) or t)

    def run(
        case: str, *args: str, act: str | None = "", docker: str = "exit 0"
    ) -> tuple[int, list[str], list[str]]:
        bin_ = tmp_path / case
        bin_.mkdir()
        log = bin_ / "act.log"
        fakes = {"docker": docker, "gh": "exit 1"}
        if act is not None:
            fakes["act"] = f'printf "%s\\n" "$*" >> "{log}"\n{act}'
        for n, s in fakes.items():
            (bin_ / n).write_text(f"#!/bin/sh\n{s}\n")
            (bin_ / n).chmod(0o755)
        r = subprocess.run(
            ["bash", "scripts/ci_local.sh", *args],
            cwd=_ROOT,
            capture_output=True,
            text=True,
            env={
                **os.environ,
                "PATH": f"{bin_}:{tools}",
                "DOCKER_HOST": "unix:///fake.sock",
            },
        )
        calls = log.read_text().splitlines() if log.exists() else []
        return r.returncode, r.stdout.splitlines(), calls

    def call(j: str) -> str:
        img = "catthehacker/ubuntu:act-latest"
        return f"push --pull=false -W .github/workflows/ci.yml -j {j} -P ubuntu-latest={img}"

    code, out, calls = run("all")
    assert code == 0 and out[-1] == "CI LOCAL PASS", out
    jobs = [ln.split()[1] for ln in out if ln.startswith(("PASS ", "FAIL "))]
    assert jobs == names and all(ln.startswith("PASS ") for ln in out[:-2]), out
    assert calls == [call(j) for j in names], calls
    # a failing job is reported with its log's tail, and the rest still run
    fails = 'case "$*" in *"-j battery "*) echo boom; exit 1 ;; esac'
    code, out, calls = run("fail", act=fails)
    assert code == 1 and out[-1] == "CI LOCAL FAIL", out
    marks = [ln.split()[0] for ln in out if ln.split()[1:2] == ["battery"]]
    assert marks == ["FAIL"] and "  boom" in out and len(calls) == len(names), out
    code, out, calls = run("named", "proofs", "python-lint")
    assert (code, out[-1]) == (0, "CI LOCAL PASS"), out
    assert calls == [call("proofs"), call("python-lint")], calls
    code, out, calls = run("unknown", "python-lint", "nope")
    assert code == 1 and out[-1] == "CI LOCAL FAIL", out
    assert "FAIL nope: no such job in .github/workflows/ci.yml" in out
    assert calls == [call("python-lint")], calls
    # act or docker missing, or docker not answering
    for case, act, docker, want in [
        ("noact", None, "exit 0", "act not found on PATH"),
        ("nodocker", "", "exit 1", "docker is not running or not answering"),
    ]:
        code, out, calls = run(case, act=act, docker=docker)
        assert (code, calls, out[-1]) == (1, [], "CI LOCAL FAIL"), out
        assert out[0].startswith(want), out


def test_adr_numbers() -> None:
    import re

    names = sorted(os.listdir(os.path.join(_ROOT, "docs", "adr")))
    for n in names:
        assert re.fullmatch(r"\d{4}-[a-z0-9]+(-[a-z0-9]+)*\.md", n), n
    nums = [n[:4] for n in names]
    assert sorted({x for x in nums if nums.count(x) > 1}) == [], names

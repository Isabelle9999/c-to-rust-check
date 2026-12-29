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
        "in /proc/cpuinfo, which this host lacks: glibc then runs its pow "
        "and fma for a processor without one, other bits and nans than "
        "the ones pinned here (VERSIONS.md)"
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

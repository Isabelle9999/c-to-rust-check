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

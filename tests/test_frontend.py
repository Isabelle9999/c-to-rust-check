"""golden and rejection tests for frontend/c_to_json.py."""

from __future__ import annotations

import json
import os
import subprocess
from typing import Any

import pytest

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_FRONTEND = os.path.join(_ROOT, "frontend", "c_to_json.py")
_CORPUS = os.path.join(_ROOT, "bench", "corpus")
_GOLDENS = os.path.join(_ROOT, "tests", "golden")
_REJECTS = os.path.join(_ROOT, "tests", "reject")
_LOCATIONS = os.path.join(_ROOT, "tests", "locations")

_PROGRAMS = [
    "max2",
    "clamp01",
    "abs_i",
    "fact",
    "gcd",
    "sum_array",
    "bin_search",
    "weekday",
    "accumulate",
    "min3",
    "pow2sum",
]

_REJECTIONS = [
    ("goto", "RejectGoto"),
    ("preprocessor", "RejectPreprocessor"),
    ("float", "RejectFloat"),
    ("union", "RejectUnion"),
    ("struct", "RejectStruct"),
    ("pointer", "RejectPointer"),
    ("vla", "RejectVLA"),
    ("bitfield", "RejectBitfield"),
    ("continue", "RejectContinue"),
    ("unsupported", "RejectUnsupported(Cast)"),
]

_LOCATION_FIXTURES = [
    "div_zero",
    "loop_retest",
    "no_return",
    "temp_trap",
    "unbound",
    "fallthrough",
    "for_step_trap",
]

# statement kind strings emitted by the frontend
_STMT_KINDS = {
    "decl",
    "assign",
    "if",
    "while",
    "return",
    "break",
    "exprstmt",
    "switch",
    "dowhile",
    "for",
}


@pytest.mark.parametrize("name", _PROGRAMS)
def test_golden(name: str) -> None:
    src = os.path.join(_CORPUS, name, "prog.c")
    golden = os.path.join(_GOLDENS, f"{name}.json")
    result = subprocess.run(
        ["python3", _FRONTEND, src],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, f"exporter failed: {result.stderr}"
    with open(golden) as f:
        expected = f.read()
    assert result.stdout == expected


@pytest.mark.parametrize("name,error", _REJECTIONS)
def test_reject(name: str, error: str) -> None:
    src = os.path.join(_REJECTS, f"{name}.c")
    result = subprocess.run(
        ["python3", _FRONTEND, src],
        capture_output=True,
        text=True,
    )
    assert (
        result.returncode == 2
    ), f"expected exit 2, got {result.returncode}; stderr={result.stderr!r}"
    stderr = result.stderr.strip()
    # Accept GNU-format prefix (file:line:col: Error) or bare error name
    assert stderr == error or stderr.endswith(
        f": {error}"
    ), f"expected {error!r} (possibly with location prefix), got {stderr!r}"


def test_golden_schema_version() -> None:
    """Every golden JSON must carry schema_version: 2."""
    for name in _PROGRAMS:
        golden = os.path.join(_GOLDENS, f"{name}.json")
        with open(golden) as f:
            data = json.load(f)
        assert data.get("schema_version") == 2, f"{name}.json missing schema_version: 2"


def test_reject_goto_full_message() -> None:
    """goto rejection emits an exact GNU-format error with file:line:col."""
    result = subprocess.run(
        ["python3", _FRONTEND, "tests/reject/goto.c"],
        capture_output=True,
        text=True,
        cwd=_ROOT,
    )
    assert result.returncode == 2
    stderr = result.stderr.strip()
    assert (
        stderr == "tests/reject/goto.c:3:9: RejectGoto"
    ), f"unexpected full message: {stderr!r}"


def _collect_stmts(obj: Any) -> list[dict]:  # type: ignore[type-arg]
    """Collect body-position statements from a parsed JSON program.

    Recurses into statement-container fields only: body/then/else/cases, plus
    for-header init and step (which are statements, not expressions).
    Never descends into expression sub-fields like rhs/lhs/cond/first/second.
    """
    stmts: list[dict] = []  # type: ignore[type-arg]
    if isinstance(obj, dict):
        if obj.get("kind") in _STMT_KINDS:
            stmts.append(obj)
            # recurse into nested statement-list fields
            for key in ("body", "then", "else"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
            for case in obj.get("cases", []):
                if isinstance(case, dict) and "body" in case:
                    stmts.extend(_collect_stmts(case["body"]))
            # for-header statements (init/step are statements, not expressions)
            for key in ("init", "step"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
        else:
            # top-level program or function: walk into functions/body
            for key in ("functions", "body"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
    elif isinstance(obj, list):
        for item in obj:
            stmts.extend(_collect_stmts(item))
    return stmts


@pytest.mark.parametrize("name", _PROGRAMS)
def test_golden_all_stmts_have_loc(name: str) -> None:
    """Every statement object in every corpus golden must have a 'loc' field."""
    with open(os.path.join(_GOLDENS, f"{name}.json")) as f:
        data = json.load(f)
    stmts = _collect_stmts(data)
    for s in stmts:
        assert (
            "loc" in s
        ), f"{name}.json: statement kind={s.get('kind')!r} has no loc: {s}"
    assert len(stmts) > 0, f"{name}.json: no statements found"


def test_div_zero_loc_line_col() -> None:
    """div_zero.c: three statements have exactly the expected line and column."""
    golden = os.path.join(_LOCATIONS, "div_zero.json")
    with open(golden) as f:
        data = json.load(f)
    body = data["functions"][0]["body"]
    assert len(body) == 3, f"expected 3 statements, got {len(body)}"
    # decl r at line 2
    assert body[0]["kind"] == "decl"
    assert body[0]["loc"]["line"] == 2
    assert body[0]["loc"]["col"] == 9
    # assign r = 1/x at line 3
    assert body[1]["kind"] == "assign"
    assert body[1]["loc"]["line"] == 3
    assert body[1]["loc"]["col"] == 5
    # return r at line 4
    assert body[2]["kind"] == "return"
    assert body[2]["loc"]["line"] == 4
    assert body[2]["loc"]["col"] == 5


@pytest.mark.parametrize("name", _LOCATION_FIXTURES)
def test_location_fixture_golden(name: str) -> None:
    """Each location fixture regenerates byte-identically from its .c source."""
    src = os.path.join(_LOCATIONS, f"{name}.c")
    golden = os.path.join(_LOCATIONS, f"{name}.json")
    result = subprocess.run(
        ["python3", _FRONTEND, src],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, f"exporter failed for {name}: {result.stderr}"
    with open(golden) as f:
        expected = f.read()
    assert result.stdout == expected, f"output mismatch for {name}"

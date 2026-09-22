"""golden and rejection tests for frontend/c_to_json.py."""

from __future__ import annotations

import os
import subprocess

import pytest

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_FRONTEND = os.path.join(_ROOT, "frontend", "c_to_json.py")
_CORPUS = os.path.join(_ROOT, "bench", "corpus")
_GOLDENS = os.path.join(_ROOT, "tests", "golden")
_REJECTS = os.path.join(_ROOT, "tests", "reject")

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
    assert (
        result.stderr.strip() == error
    ), f"expected {error!r}, got {result.stderr.strip()!r}"

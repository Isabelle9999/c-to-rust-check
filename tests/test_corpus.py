"""Consistency checks between bench/corpus, bench/spec.py, and the generated
tests/golden and bench/baseline files.

bench/corpus is the single source of truth for "every program"; bench/spec.py
keeps each program's input spec and is read by bench/gen_baselines.py.
"""

from __future__ import annotations

import os
import re
import sys

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_CORPUS = os.path.join(_ROOT, "bench", "corpus")
_GOLDENS = os.path.join(_ROOT, "tests", "golden")
_BASELINE = os.path.join(_ROOT, "bench", "baseline")
_PERF_BASELINE = os.path.join(_ROOT, "bench", "perf-baseline.txt")
_NOTICES = os.path.join(_ROOT, "THIRD_PARTY_NOTICES")

sys.path.insert(0, os.path.join(_ROOT, "bench"))

from spec import PROGRAMS  # noqa: E402


def _corpus_names() -> set[str]:
    return {
        name
        for name in os.listdir(_CORPUS)
        if os.path.isfile(os.path.join(_CORPUS, name, "prog.c"))
    }


def test_spec_matches_corpus() -> None:
    spec_names = {name for name, _ in PROGRAMS}
    corpus_names = _corpus_names()
    only_in_spec = sorted(spec_names - corpus_names)
    only_in_corpus = sorted(corpus_names - spec_names)
    assert not only_in_spec and not only_in_corpus, (
        f"bench/spec.py PROGRAMS and bench/corpus disagree: "
        f"only in spec.py={only_in_spec}, only in corpus={only_in_corpus}"
    )


def test_every_program_has_golden_and_baseline() -> None:
    missing: list[str] = []
    for name in sorted(_corpus_names()):
        if not os.path.isfile(os.path.join(_GOLDENS, f"{name}.json")):
            missing.append(f"tests/golden/{name}.json")
        if not os.path.isfile(os.path.join(_BASELINE, f"{name}.txt")):
            missing.append(f"bench/baseline/{name}.txt")
        if not os.path.isfile(os.path.join(_BASELINE, f"{name}.sha256")):
            missing.append(f"bench/baseline/{name}.sha256")
    assert not missing, f"missing generated files: {missing}"


def test_perf_baseline_matches_corpus() -> None:
    with open(_PERF_BASELINE) as f:
        rows = [ln.rstrip("\n") for ln in f if ln.strip() and not ln.startswith("#")]
    names = set()
    for row in rows:
        assert "n/a" not in row, f"bench/perf-baseline.txt row has n/a: {row!r}"
        name = row.split()[0]
        if name != "TOTAL":
            names.add(name)
    corpus_names = _corpus_names()
    only_in_perf = sorted(names - corpus_names)
    only_in_corpus = sorted(corpus_names - names)
    assert not only_in_perf and not only_in_corpus, (
        f"bench/perf-baseline.txt and bench/corpus disagree: "
        f"only in perf-baseline.txt={only_in_perf}, only in corpus={only_in_corpus}"
    )


def _adapted(name: str) -> bool:
    with open(os.path.join(_CORPUS, name, "prog.c")) as f:
        f.readline()
        return f.readline().startswith("/* adapted")


def test_adapted_programs_have_notices() -> None:
    with open(_NOTICES) as f:
        text = f.read()
    path_re = re.compile(r"bench/corpus/(\w+)/prog\.c(:.*)?")
    noted = {m.group(1) for ln in text.splitlines() if (m := path_re.fullmatch(ln))}
    corpus_names = _corpus_names()
    adapted = {name for name in corpus_names if _adapted(name)}
    missing = sorted(adapted - noted)
    not_adapted = sorted(noted - adapted)
    assert not missing and not not_adapted, (
        f"THIRD_PARTY_NOTICES and the adapted headers disagree: "
        f"no entry={missing}, entry for no adapted program={not_adapted}"
    )
    bad: list[str] = []
    for block in re.split(r"^=+$", text, flags=re.M):
        lines = block.strip().splitlines()
        paths = [ln for ln in lines if path_re.fullmatch(ln)]
        if not paths or lines[0].startswith("Public-domain sources"):
            continue
        if not any(re.fullmatch(r"Commit: [0-9a-f]{40}", ln) for ln in lines):
            bad.append(f"{paths[0]}: no Commit line of 40 hex digits")
        if not any(ln.startswith("License: ") for ln in lines):
            bad.append(f"{paths[0]}: no License line")
    assert not bad, f"THIRD_PARTY_NOTICES entries incomplete: {bad}"

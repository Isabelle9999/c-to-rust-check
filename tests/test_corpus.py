"""Consistency checks between bench/corpus, bench/spec.py, and the generated
tests/golden and bench/baseline files.

bench/corpus is the single source of truth for "every program"; bench/spec.py
keeps each program's input spec and is read by bench/gen_baselines.py.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import struct
import sys

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_CORPUS = os.path.join(_ROOT, "bench", "corpus")
_GOLDENS = os.path.join(_ROOT, "tests", "golden")
_BASELINE = os.path.join(_ROOT, "bench", "baseline")
_PERF_BASELINE = os.path.join(_ROOT, "bench", "perf-baseline.txt")
_NOTICES = os.path.join(_ROOT, "THIRD_PARTY_NOTICES")

sys.path.insert(0, os.path.join(_ROOT, "bench"))

from spec import PROGRAMS  # noqa: E402


# the programs whose first unit is f: prog.c, function-level; main.c, program-level
def _names(f: str) -> set[str]:
    return {
        name
        for name in os.listdir(_CORPUS)
        if os.path.isfile(os.path.join(_CORPUS, name, f))
    }


def _corpus_names() -> set[str]:
    return _names("prog.c") | _names("main.c")


def test_spec_matches_corpus() -> None:
    spec_names = {name for name, _ in PROGRAMS}
    corpus_names = _names("prog.c")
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


def test_program_vectors() -> None:
    bad: list[str] = []
    for name in sorted(_names("main.c")):
        vdir = os.path.join(_CORPUS, name, "vectors")
        vecs = (
            {
                f"bench/corpus/{name}/vectors/{f}"
                for f in os.listdir(vdir)
                if f.endswith(".json")
            }
            if os.path.isdir(vdir)
            else set()
        )
        if not vecs:
            bad.append(f"{name}: no vectors/*.json")
        for path in sorted(vecs):
            with open(os.path.join(_ROOT, path)) as f:
                v = json.load(f)
            ok = (
                isinstance(v, dict)
                and set(v) == {"argv", "stdin"}
                and isinstance(v["argv"], list)
                and all(isinstance(a, str) for a in v["argv"])
                and isinstance(v["stdin"], str)
            )
            if not ok:
                bad.append(
                    f"{path}: not argv (a list of strings) and stdin (a string) only"
                )
        # every baseline input one of its vectors, and every vector in one line
        inputs: list[str] = []
        for suffix in (".txt", ".ub.txt", ".resource.txt"):
            p = os.path.join(_BASELINE, name + suffix)
            if os.path.isfile(p):
                with open(p) as f:
                    inputs += [
                        ln.split("\t")[0]
                        for ln in f.read().splitlines()
                        if ln and not ln.startswith("#")
                    ]
        bad += [
            f"{name}: baseline input {i} is not one of its vectors"
            for i in inputs
            if i not in vecs
        ]
        bad += [
            f"{name}: vector {p} has no baseline line"
            for p in sorted(vecs - set(inputs))
        ]
    assert not bad, f"program-level vectors: {bad}"


# the program's first unit
def _adapted(name: str) -> bool:
    first = (
        "prog.c" if os.path.isfile(os.path.join(_CORPUS, name, "prog.c")) else "main.c"
    )
    with open(os.path.join(_CORPUS, name, first)) as f:
        f.readline()
        return f.readline().startswith("/* adapted")


def test_adapted_programs_have_notices() -> None:
    with open(_NOTICES) as f:
        text = f.read()
    path_re = re.compile(r"bench/corpus/(\w+)/(?:prog|main)\.c(:.*)?")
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


# per entry: commit, sha256 of its text
_PINS = {
    "bench/corpus/is_digit_c/prog.c": (
        "9b2d8a1646391d5217f9a358555aebcaab5b8aaf",
        "7146c18290f6f956797b776c99a1096eca16070d406f195518369e56389d92a4",
    ),
    "bench/corpus/fls32/prog.c": (
        "37caa6a62450429dc22bdf5fd7bc7c998c6db339",
        "7b36134d92019383031080d544f521835d568531e6202e53d8aad24b3b01bf4f",
    ),
    "bench/corpus/ffs_linear/prog.c": (
        "9382df1cc06626da662b871712677558c35959a7",
        "1b29f78af338009a6c34349d1f00da20fbe7a938edf5de91e4f72167536a3492",
    ),
    "bench/corpus/ht_hash/prog.c": (
        "2d9180983a363308a618468d587b7522a505e260",
        "aca094845a35a01536ab28bcd718edfa436ba055f4c284dc5ba77f9a3fce62d6",
    ),
    "bench/corpus/murmur/prog.c": (
        "10ba9c25abbcf8952b5f4abecf9bf4fc148e8e65",
        "1f766a2943bfbd2431b6a9cda580059da6298579fb69dcbbe088a0ceb864fd4f",
    ),
    "bench/corpus/sparse_bits/prog.c": (
        "bc6c8c5a29c8248b6e0c2b71ad3da498b9e0ab86",
        "0d8258d08b19257c40b268a968836d6a3c5bbd0173f56dbcbedfe2fca9eea172",
    ),
    "bench/corpus/parse_int/prog.c": (
        "d89c4b1c52e25ddafe047bc78bbee5c1e24b1809",
        "e8b79412b20048cd6aa7ee0d82737b1796b12f3c2c1e6218ebdb7e2dc86d9fb8",
    ),
    "bench/corpus/json_hex/prog.c": (
        "6d9f2443ab071f86e5d9b43025a40929ec41c46c",
        "3afca3262eab528361fc4e066fa0b65e9347d02c2bb53f114311af175e916687",
    ),
    "bench/corpus/utf8_check/prog.c": (
        "39f2a5da237f0ef079471cd9905f6b9bbee62ca4",
        "031a58abd7fd9ec078c076b2563975919a4c7f6e5c8c47f2418f9df6871c4071",
    ),
    "bench/corpus/buffer_grow/prog.c": (
        "736ba3cc161d6ab2ac64303ed3c14ccce42e12a5",
        "68313e219409fccc21bab8584bbe64edc88aa9833c6ffcc5caa34a6033c456f1",
    ),
    "bench/corpus/vec_ops/prog.c": (
        "20e84224ceb29a8f76d2b9d0ccfc547258a14ec5",
        "d2ed5ec433c65ffc81853349a97feb58f7954f1334b10e66f15785793c9700bc",
    ),
    "bench/corpus/ht_table/prog.c": (
        "2d9180983a363308a618468d587b7522a505e260",
        "f0abeda343319f673ea2b536dd171389eb20a270a26d88157742a09b81971e3a",
    ),
    "bench/corpus/char_trie/prog.c": (
        "30926033ababaa2431d33aaf29ea7f67af2b2ca6",
        "90e28ca614983e1a4c2b4c74fd353a5efa0694a3518ffcb5bb6df05b0d065c84",
    ),
    "bench/corpus/holdem_hands/prog.c": (
        "e85c0132cc0620b5c9f2e7a49b438fc525099007",
        "699be75e2c703fd0d24cd986ffb4f69656d7223833125399b08768a26c2047c1",
    ),
    "bench/corpus/tree_utoa/prog.c": (
        "95d8992968a18ae957fef723f103b416d0843398",
        "a2a09b821b2886145e0622481c45889b02ed4e237fe5d40f50331973710f639b",
    ),
}


# license by its own phrase
def _license(text: str) -> str | None:
    if "Permission is hereby granted, free of charge" in text:
        return "MIT"
    if "Permission to use, copy, modify, and/or distribute" in text:
        return "ISC"
    if "Redistribution and use in source and binary forms" in text:
        return "BSD-3-Clause" if "3. Neither the name" in text else "2-clause BSD"
    return None


def test_notices_pinned() -> None:
    with open(_NOTICES) as f:
        text = f.read()
    path_re = re.compile(r"bench/corpus/(\w+)/(?:prog|main)\.c(:.*)?")
    bad: list[str] = []
    seen: set[str] = set()
    for block in re.split(r"^=+$", text, flags=re.M):
        body = block.strip()
        lines = body.splitlines()
        paths = [ln for ln in lines if path_re.fullmatch(ln)]
        if not paths or lines[0].startswith("Public-domain sources"):
            continue
        key = paths[0]
        seen.add(key)
        if key not in _PINS:
            bad.append(f"{key}: no pin")
            continue
        commit, digest = _PINS[key]
        if f"Commit: {commit}" not in lines:
            bad.append(f"{key}: commit is not {commit}")
        lic = [i for i, ln in enumerate(lines) if ln.startswith("License: ")]
        if lic:
            named = lines[lic[0]][len("License: ") :]
            is_ = _license("\n".join(lines[lic[0] + 1 :]))
            if named != is_:
                bad.append(f"{key}: License line names {named}, the text is {is_}")
        if hashlib.sha256(body.encode()).hexdigest() != digest:
            bad.append(f"{key}: text differs from the pinned sha256")
    bad += [f"{key}: pinned, no entry" for key in sorted(set(_PINS) - seen)]
    assert not bad, f"THIRD_PARTY_NOTICES entries differ from their pins: {bad}"


# per entry: commit, sha256 of its text
_LIB_PINS = {
    "frontend/lib/math.c": (
        "9b2d8a1646391d5217f9a358555aebcaab5b8aaf",
        "6de673541252b9ec9876e6fa40ee9a266e5257110deded3bebf48e74dd997b22",
    ),
    "frontend/lib/mathf.c": (
        "9b2d8a1646391d5217f9a358555aebcaab5b8aaf",
        "51472fdba083769ed0d6ba049d92c693c897f4249802c87d7ff1a0ff4c2e39f0",
    ),
}

# per unit: the count of its constants, sha256 of their bits in order,
# big-endian, computed from the upstream data files
_LIB_CONSTS = {
    "math.c": (657, "1782e1e3d29a6ce204cad249c6802bd5a5a8512962a090b693caa7758372e1a4"),
    "mathf.c": (37, "17a58772ff923de09f1cf8389f9780c687472cdf3d279627081a570e5d11a93a"),
}


def test_lib_notices() -> None:
    lib = os.path.join(_ROOT, "frontend", "lib")
    adapted: set[str] = set()
    for name in os.listdir(lib):
        with open(os.path.join(lib, name)) as f:
            if "adapted" in f.read().split("*/")[0]:
                adapted.add(f"frontend/lib/{name}")
    with open(_NOTICES) as f:
        text = f.read()
    bad: list[str] = []
    seen: set[str] = set()
    for block in re.split(r"^=+$", text, flags=re.M):
        body = block.strip()
        lines = body.splitlines()
        for key in [ln for ln in lines if re.fullmatch(r"frontend/lib/\S+", ln)]:
            seen.add(key)
            commit, digest = _LIB_PINS.get(key, ("", ""))
            if f"Commit: {commit}" not in lines:
                bad.append(f"{key}: commit is not {commit}")
            if f"License: {_license(body)}" not in lines:
                bad.append(f"{key}: the text is {_license(body)}")
            if hashlib.sha256(body.encode()).hexdigest() != digest:
                bad.append(f"{key}: text differs from the pinned sha256")
    assert not bad, f"THIRD_PARTY_NOTICES entries differ from their pins: {bad}"
    assert adapted == seen == set(_LIB_PINS), (adapted, seen)

    # their tables and polynomials, each constant's bits
    for unit, want in _LIB_CONSTS.items():
        with open(os.path.join(lib, unit)) as f:
            src = f.read()
        data = b""
        for ty, init in re.findall(
            r"^static const (\w+) \w+(?:\[\d+\])* = (.*?);$", src, flags=re.M | re.S
        ):
            for item in re.findall(r"[^{},]+", init):
                if not item.strip():
                    continue
                if ty == "uint64_t":
                    data += struct.pack(">Q", int(item, 16))
                    continue
                x = 1.0
                for p in item.split("*"):
                    x *= float.fromhex(p) if "0x" in p else float(p)
                data += struct.pack(">d", x)
        got = (len(data) // 8, hashlib.sha256(data).hexdigest())
        assert got == want, unit


# every call's name in a golden's node
def _called(node: object) -> set[str]:
    if isinstance(node, list):
        return set().union(*map(_called, node))
    if not isinstance(node, dict):
        return set()
    own = {node["name"]} if node.get("kind") == "call" else set()
    return own.union(*map(_called, node.values()))


def test_lib_coverage_programs() -> None:
    goldens = {}
    for name in ("block_tags", "float_shade", "float_blur"):
        with open(os.path.join(_GOLDENS, f"{name}.json")) as f:
            goldens[name] = json.load(f)

    # calls in the programs' own functions, a library unit's left out
    calls: set[str] = set()
    for g in goldens.values():
        calls |= _called([fn for fn in g["functions"] if "file" not in fn["loc"]])
    want = {"fabsf", "sqrtf", "ceilf", "floorf", "roundf", "truncf"}
    want |= {"fmodf", "fmaf", "expf", "abort"}
    assert want <= calls, sorted(want - calls)

    # a struct and a name for each tag a block defines, one more untagged
    tags = goldens["block_tags"]
    structs = {s["name"] for s in tags["structs"]}
    blocks = sorted(tags["names"][s] for s in structs if s in tags["names"])
    assert blocks == ["arm", "arm", "cell", "node", "pair", "pair", "step", "tally"]
    assert "cell" in structs
    assert sum(s.startswith("__anon_s") for s in structs) == 1

    # every vector defined, some with a nonzero status
    for name in ("float_shade", "float_blur"):
        for suffix in (".ub.txt", ".resource.txt"):
            assert not os.path.exists(os.path.join(_BASELINE, name + suffix)), name
        with open(os.path.join(_BASELINE, f"{name}.txt")) as f:
            rows = [ln.rstrip("\n").split("\t") for ln in f if not ln.startswith("#")]
        vecs = os.listdir(os.path.join(_CORPUS, name, "vectors"))
        assert [os.path.basename(p) for p, _ in rows] == sorted(vecs), name
        assert {r.split(";")[0] for _, r in rows} == {"rc=0", "rc=1", "rc=2", "rc=3"}

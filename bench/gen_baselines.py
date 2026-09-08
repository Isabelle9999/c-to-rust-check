#!/usr/bin/env python3
"""Generate committed native baseline transcripts for all corpus programs.

Run from the repository root:
    python3 bench/gen_baselines.py

Writes bench/baseline/<name>.txt and bench/baseline/<name>.sha256 for every
program in bench/spec.py.  The generator is deterministic: given the same
committed seed and Python version it produces byte-identical output on every
run.  Boundary cases come first (all combinations of per-parameter boundary
values), then N_RANDOM seeded random cases.

Methodology: Cedar (AWS) committed differential-test corpora and Csmith
(Yang et al., PLDI 2011) seeded randomized differential testing.
"""
from __future__ import annotations

import hashlib
import itertools
import os
import random
import subprocess
import sys
import tempfile

_HERE = os.path.dirname(os.path.abspath(__file__))
_ROOT = os.path.dirname(_HERE)
sys.path.insert(0, _HERE)

from spec import N_RANDOM, PROGRAMS, SEED  # noqa: E402


def _interesting(lo: int, hi: int) -> list[int]:
    # min, max, plus 0 and +-1 where they fall inside [lo, hi]
    s = {lo, hi}
    for v in (-1, 0, 1):
        if lo <= v <= hi:
            s.add(v)
    return sorted(s)


def _bp(p: dict) -> list:
    # boundary options for one parameter
    if p["kind"] == "scalar":
        return _interesting(p["lo"], p["hi"])
    # array: empty and a single-element array (element = 0 if in range, else lo_elem)
    e0 = 0 if p["lo_elem"] <= 0 <= p["hi_elem"] else p["lo_elem"]
    return [(0, []), (1, [e0])]


def _boundary(params: list) -> list[list]:
    # cartesian product of per-parameter boundary sets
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
        parr: tuple | None = None  # most recent array param value
        for p in params:
            if p["kind"] == "array":
                n = rng.randint(p["lo_len"], p["hi_len"])
                els = [rng.randint(p["lo_elem"], p["hi_elem"]) for _ in range(n)]
                if p.get("sorted"):
                    els = sorted(els)
                v: object = (n, els)
                parr = (n, els)
            else:
                # hit_key: even cases pick key from array (hit), odd cases random (miss)
                if p.get("hit_key") and parr is not None and parr[0] > 0 and i % 2 == 0:
                    v = parr[1][rng.randint(0, parr[0] - 1)]
                else:
                    v = rng.randint(p["lo"], p["hi"])
            row.append(v)
        rows.append(row)
    return rows


def _compile(name: str, td: str) -> str:
    prog = os.path.join(_ROOT, "bench", "corpus", name, "prog.c")
    h = os.path.join(td, "harness.c")
    exe = os.path.join(td, "prog")
    gen = os.path.join(_ROOT, "oracle", "gen_harness.py")
    with open(h, "w") as fh:
        subprocess.run(["python3", gen, prog, td], stdout=fh, check=True)
    subprocess.run(
        ["gcc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-O0", "-o", exe, h],
        check=True,
        capture_output=True,
    )
    return exe


def _run(exe: str, stdin: str) -> str:
    r = subprocess.run(
        [exe], input=stdin + "\n", capture_output=True, text=True, timeout=10
    )
    if r.returncode != 0:
        raise RuntimeError(f"binary failed ({r.returncode}): {r.stderr.strip()}")
    return r.stdout.strip()


def generate(name: str, params: list) -> None:
    outdir = os.path.join(_ROOT, "bench", "baseline")
    os.makedirs(outdir, exist_ok=True)
    txt = os.path.join(outdir, f"{name}.txt")
    sha = os.path.join(outdir, f"{name}.sha256")

    with tempfile.TemporaryDirectory() as td:
        exe = _compile(name, td)
        rng = random.Random(SEED)
        brows = _boundary(params)
        rrows = _random_rows(params, rng)
        all_rows = brows + rrows
        lines = [f"# seed={SEED} count={len(all_rows)}"]
        for row in all_rows:
            s = _encode(params, row)
            out = _run(exe, s)
            lines.append(f"{s}\t{out}")

    content = "\n".join(lines) + "\n"
    with open(txt, "w") as fh:
        fh.write(content)
    digest = hashlib.sha256(content.encode()).hexdigest()
    with open(sha, "w") as fh:
        fh.write(f"{digest}  {name}.txt\n")
    print(f"{name}: {len(brows)} boundary + {len(rrows)} random = {len(all_rows)}")


def main() -> None:
    for name, params in PROGRAMS:
        generate(name, params)


if __name__ == "__main__":
    main()

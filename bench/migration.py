"""Inputs beyond the public vectors for Battery 01's library programs, and what
the battery's own C does on each under the battery's own runners.

    python3 bench/migration.py [--battery DIR] [<test case>...]

Without --battery the battery is fetched by scripts/fetch_battery.sh. Each
test case named, or each of all, gets the same inputs on every run: _SHARES
seeded byte files for its runner's --fuzzed, named s0001 and on, then the
runner's --zero and a --pattern of each size in _PATTERNS. A file is raw random
bytes, or the bytes of a state drawn by its types, or those of a public
vector's input state with one or two fields drawn again. Files that decode to
one state are one input, under the first one's name.

The runner builds its state from the bytes by the arbitrary crate, at the
version bench/battery01/locks/runner pins; decode does the same here, so the
state is known where the runner writes none, and with a nan's bits, which the
runner writes as null. A state is battery_lib.py's, in memory.

Each input runs in a process of its own, the C built as translations.py's.
Prints a line a test case: its files, its distinct inputs, and how many the C
returns from, crashes on, exits on and does not finish in the oracle's time
limit, of the processor's time, and how many the runner itself gives no result
for. Where it writes a
vector, the vector's input state must be the decoded one; one that is not, and
any output unknown here, stops the command.
"""

from __future__ import annotations

import argparse
import functools
import hashlib
import json
import math
import os
import random
import re
import signal
import struct
import tempfile
from collections.abc import Sequence
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from typing import Any, NamedTuple, TypeVar

from battery import _stop
from battery_lib import (
    _FLOATS,
    _INTS,
    Fields,
    Runner,
    Ty,
    _bits,
    _float,
    _int,
    _ranged,
    find_libs,
    load_lib_vector,
    read_json,
    read_runner,
    write_text,
)
from gen_baselines import _TIMEOUT
from translations import (
    _RUST,
    Lib,
    _fetch,
    _run,
    build_c,
    build_runners,
    copy_cases,
    install,
)

# the generator's; a change of what it makes is a new version
_VERSION = 1
_SEED = 20261220

# of a program's files; a program with no vector has shaped ones for them
_SHARES = {"raw": 100, "shaped": 600, "vector": 300}

# bytes of a raw file
_RAW = (1, 4, 16, 64, 256, 1024, 4096)
# bytes of the runner's patterns
_PATTERNS = (16, 64, 256, 1024)

# weights: an integer's kind, a float's, a length's, a text's, and where an
# integer field comes from
_INT = {"zero": 3, "edge": 3, "small": 4, "any": 3}
_FLOAT = {"special": 2, "unit": 4, "plain": 3, "any": 1}
_LEN = {(0, 0): 1, (1, 8): 5, (9, 40): 3, (41, 300): 1}
_TEXT = {"print": 6, "digits": 1, "hex": 1, "any": 2}
_FROM = {"own": 1, "length": 3}
# what a length is divided by, then what is added
_PART = (1, 1, 1, 1, 2, 4)
_OFF = (0, 0, 0, -1, 1)

_CHARS = {
    "print": bytes(range(32, 127)),
    "digits": b"0123456789+-. ",
    "hex": b"0123456789abcdefABCDEF",
}

# zeros, ones, subnormals, the least normal, the largest, infinities, nans,
# the last with a payload
_SPECIAL = {
    "f": (
        *(0, 0x80000000, 0x3F800000, 0xBF800000, 1, 0x807FFFFF, 0x00800000),
        *(0x7F7FFFFF, 0xFF7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000, 0xFFC00123),
    ),
    "d": (
        *(0, 1 << 63, 0x3FF << 52, 0xBFF << 52, 1, (1 << 63) + (1 << 52) - 1),
        *(1 << 52, (0x7FF << 52) - 1, (0xFFF << 52) - 1, 0x7FF << 52, 0xFFF << 52),
        *(0x7FF8 << 48, (0xFFF8 << 48) + 0x123),
    ),
}

# a runner's address space and the files it and the c write, in bytes; its
# temporary files may be in memory
_MEM, _SIZE = 512 << 20, 4 << 20
# a c that does not end uses its seconds, as a runner that hangs does not
_LIMITS = [
    *("prlimit", f"--cpu={_TIMEOUT}:{_TIMEOUT + 1}", f"--as={_MEM}"),
    *(f"--fsize={_SIZE}", "--core=0"),
]

# cando2's verbose report of the child it ran the c in, then its json
_DUMP = re.compile(
    r"Running with no timeout\nLibRunOutput \{\n(.*?)^\}\n(.*)", re.S | re.M
)
_STATUS = re.compile(
    r"^    exit_status: Some\(\s+ExitStatus\(\s+unix_wait_status\(\s+(\d+),$", re.M
)
_NO_ROOM = re.compile(r'^        stderr: "memory allocation of \d+ bytes failed', re.M)

# what it says of a run without a vector that leaves no state
_NO_STATE = "A run with no test vector should return `NoCompare`"
_STARTED = "Running with no timeout\n"
_BIG = f"more than {_SIZE >> 20} MB written"
# its failures before it can report on the child
_UNREAD = {
    "Panic occurred in `state.run()`": "the runner panics",
    "stream did not contain valid UTF-8": "output not in UTF-8",
}

# the lines' words for each outcome
_KINDS = {
    "returned": "returned",
    "crash": "crashed",
    "exit": "exited",
    "timeout": "timed out",
    "unread": "with no result from the runner",
}

T = TypeVar("T")


class Input(NamedTuple):
    name: str
    # the runner's option, none for a file
    opt: list[str]
    data: bytes
    state: dict[str, Any]


class Got(NamedTuple):
    # one of _KINDS
    outcome: str
    # a crash's signal, an exit's status, why there is no result
    why: str
    # the vector the runner wrote, its numbers exact
    vec: dict[str, Any] | None = None


def decode(r: Runner, data: bytes, at: str) -> dict[str, Any]:
    """The state the arbitrary crate builds from data, at the test case."""
    i = 0

    def take(n: int) -> int:
        # zeros past the end
        nonlocal i
        i += n
        return int.from_bytes(data[i - n : i], "little")

    def value(t: Ty) -> Any:
        k = t[0]
        if k in _INTS:
            bits, signed = _INTS[k]
            return _wrap(take(bits // 8), bits, signed)
        if k in _FLOATS:
            return take(struct.calcsize(_FLOATS[k]))
        if k == "bool":
            return take(1) & 1
        if k == "Vec":
            out = []
            while take(1) & 1:
                out.append(value(t[1]))
            return out
        if k == "CString":
            return bytes(c for c in value(("Vec", ("u8",))) if c)
        if k == "Option":
            return value(t[1]) if take(1) & 1 else None
        if k == "enum":
            return take(4) * len(r.enums[t[1]]) >> 32
        if k == "struct":
            return {f: value(u) for f, u in r.structs[t[1]]}
        if k == "[]":
            return [value(t[1]) for _ in range(t[2])]
        _stop(f"{at}: no decoder for type {k}")

    return {f: value(t) for f, t in r.fields}


def encode(r: Runner, vals: dict[str, Any], at: str) -> bytes:
    """Bytes that decode to a state."""

    def value(t: Ty, v: Any) -> bytes:
        k = t[0]
        if k in _INTS:
            return v.to_bytes(_INTS[k][0] // 8, "little", signed=_INTS[k][1])
        if k in _FLOATS:
            return v.to_bytes(struct.calcsize(_FLOATS[k]), "little")
        if k == "bool":
            return bytes([v])
        if k in ("Vec", "CString"):
            e = t[1] if k == "Vec" else ("u8",)
            return b"".join(b"\1" + value(e, x) for x in v) + b"\0"
        if k == "Option":
            return b"\0" if v is None else b"\1" + value(t[1], v)
        if k == "enum":
            # the least of the variant's
            n = len(r.enums[t[1]])
            return (((v << 32) + n - 1) // n).to_bytes(4, "little")
        if k == "struct":
            return b"".join(value(u, v[f]) for f, u in r.structs[t[1]])
        if k == "[]":
            return b"".join(value(t[1], x) for x in v)
        _stop(f"{at}: no encoder for type {k}")

    return b"".join(value(t, vals[f]) for f, t in r.fields)


def _wrap(x: int, bits: int, signed: bool) -> int:
    x &= (1 << bits) - 1
    return x - (1 << bits) if signed and x >> bits - 1 else x


class _Draw:
    """Draws a state's values, from getrandbits alone: the generator's own
    output, not the methods over it, which another Python may change."""

    def __init__(self, r: Runner, name: str, seed: int) -> None:
        key = hashlib.sha256(f"{_VERSION} {seed} {name}".encode()).digest()
        self.r = r
        self.at = name
        self.bits = random.Random(int.from_bytes(key, "big")).getrandbits

    def below(self, n: int) -> int:
        return self.bits(64) * n >> 64

    def pick(self, xs: Sequence[T]) -> T:
        return xs[self.below(len(xs))]

    def kind(self, weights: dict[T, int]) -> T:
        return self.pick([k for k, w in weights.items() for _ in range(w)])

    def raw(self) -> bytes:
        n = self.pick(_RAW)
        return self.bits(8 * n).to_bytes(n, "little")

    def int(self, k: str) -> int:
        bits, signed = _INTS[k]
        match self.kind(_INT):
            case "zero":
                return 0
            case "edge":
                # zero and the type's ends, or a narrower type's, and up to two off
                x = 1 << self.pick((bits - 1, bits - 1, 7, 8, 15, 16, 31, 32, 63))
                x = x * self.pick((0, 1, 1)) + self.below(5) - 2
            case "small":
                x = self.below(17) - 4 * signed
            case _:
                # of any magnitude
                x = self.bits(bits) >> self.below(bits)
        return _wrap(x, bits, signed)

    def float(self, fmt: str) -> int:
        size = 8 * struct.calcsize(fmt)
        match self.kind(_FLOAT):
            case "special":
                return self.pick(_SPECIAL[fmt])
            case "unit":
                x = self.bits(20) / (1 << 20)
            case "plain":
                x = (self.below(16001) - 8000) / 8
            case _:
                return self.bits(size)
        b = _bits(fmt, x)
        assert b is not None
        return b

    def size(self) -> int:
        lo, hi = self.kind(_LEN)
        return lo + self.below(hi - lo + 1)

    def text(self, n: int) -> bytes:
        k = self.kind(_TEXT)
        if k == "any":
            return bytes(self.below(255) + 1 for _ in range(n))
        return bytes(self.pick(_CHARS[k]) for _ in range(n))

    def value(self, t: Ty, n: int | None = None) -> Any:
        """A value, a Vec or a string of length n when it is given."""
        k = t[0]
        if k in _INTS:
            return self.int(k)
        if k in _FLOATS:
            return self.float(_FLOATS[k])
        if k == "bool":
            return self.bits(1)
        if k in ("Vec", "CString"):
            n = self.size() if n is None else n
            if k == "CString":
                return self.text(n)
            if t[1][0] == "c_char":
                return [_wrap(c, 8, True) for c in self.text(n)]
            return [self.value(t[1]) for _ in range(n)]
        if k == "Option":
            return self.value(t[1]) if self.below(4) else None
        if k == "enum":
            return self.below(len(self.r.enums[t[1]]))
        if k == "struct":
            return {f: self.value(u) for f, u in self.r.structs[t[1]]}
        if k == "[]":
            return [self.value(t[1]) for _ in range(t[2])]
        _stop(f"{self.at}: no generator for type {k}")

    def length(self, f: str, vals: dict[str, Any]) -> None:
        """An integer field of a state made a Vec's or a string's length, a
        part of it or one off, at times, where there is one; not a char."""
        k = dict(self.r.fields)[f][0]
        sizes = [len(vals[g]) for g, t in self.r.fields if t[0] in ("Vec", "CString")]
        if k in _INTS and k != "c_char" and sizes and self.kind(_FROM) == "length":
            x = self.pick(sizes) // self.pick(_PART) + self.pick(_OFF)
            if _ranged(k, x):
                vals[f] = x

    def shaped(self) -> dict[str, Any]:
        # half the time every length the same
        n = self.size() if self.bits(1) else None
        vals = {f: self.value(t, n) for f, t in self.r.fields}
        for f in vals:
            self.length(f, vals)
        return vals

    def again(self, vals: dict[str, Any]) -> dict[str, Any]:
        """A state with one or two of its fields drawn again, a struct's own
        field or an element at times."""

        def inner(fs: Fields, v: dict[str, Any]) -> tuple[str, dict[str, Any]]:
            f, t = self.pick(fs)
            return f, {**v, f: redraw(t, v[f])}

        def redraw(t: Ty, v: Any) -> Any:
            if t[0] == "struct":
                return inner(self.r.structs[t[1]], v)[1]
            if t[0] in ("[]", "Vec") and v and self.bits(1):
                j = self.below(len(v))
                return [*v[:j], redraw(t[1], v[j]), *v[j + 1 :]]
            # the length kept at times
            keep = t[0] in ("Vec", "CString") and self.bits(1)
            return self.value(t, len(v) if keep else None)

        for _ in range(1 + self.bits(1)):
            f, vals = inner(self.r.fields, vals)
            self.length(f, vals)
        return vals


def make_files(
    r: Runner, name: str, vecs: list[dict[str, Any]], seed: int = _SEED
) -> dict[str, bytes]:
    """Test case name's byte files by their names, vecs the input states of
    its vectors."""
    d = _Draw(r, name, seed)
    out: list[bytes] = []
    for k, n in _SHARES.items():
        for _ in range(n):
            if k == "raw":
                out.append(d.raw())
            else:
                again = k == "vector" and vecs and r.fields
                vals = d.again(d.pick(vecs)) if again else d.shaped()
                out.append(encode(r, vals, name))
    return {f"s{i:04}": b for i, b in enumerate(out, 1)}


def make_inputs(
    r: Runner, name: str, vecs: list[dict[str, Any]], seed: int = _SEED
) -> tuple[int, list[Input]]:
    """How many files a test case has, the runner's own options counted, and
    its distinct inputs, each the first file of its state."""
    files = [(n, [], b) for n, b in make_files(r, name, vecs, seed).items()]
    files.append(("zero", ["--zero"], b""))
    for n in _PATTERNS:
        files.append((f"pattern{n}", ["--pattern", str(n)], b"U" * n))
    got: dict[str, Input] = {}
    for n, opt, b in files:
        x = Input(n, opt, b, decode(r, b, name))
        got.setdefault(write_text(r, x.state), x)
    return len(files), list(got.values())


def check_state(r: Runner, want: dict[str, Any], got: object, at: str) -> None:
    """Stops unless got, the input state's JSON in a vector the runner wrote,
    is the decoded one, a null there for a nan or an infinity alone."""

    def both(t: Ty, v: Any, x: Any) -> tuple[Any, Any]:
        # the two values, each such null and its float zero
        k = t[0]
        if k in _FLOATS and x is None and not math.isfinite(_float(_FLOATS[k], v)):
            return 0, 0
        if k == "struct":
            return each(r.structs[t[1]], v, x)
        if k in ("[]", "Vec") and isinstance(x, list) and len(x) == len(v):
            ps = [both(t[1], e, y) for e, y in zip(v, x)]
            return [a for a, _ in ps], [b for _, b in ps]
        return both(t[1], v, x) if k == "Option" and v is not None else (v, x)

    def each(fs: Fields, v: dict[str, Any], x: Any) -> tuple[Any, Any]:
        if not isinstance(x, dict) or x.keys() != v.keys():
            return v, x
        ps = {f: both(t, v[f], x[f]) for f, t in fs}
        return {f: a for f, (a, _) in ps.items()}, {f: b for f, (_, b) in ps.items()}

    own, js = each(r.fields, want, got)
    if read_json(r, js, at) != own:
        _stop(f"{at}: lib_state_in is not the decoded state")


def _report(text: str) -> bool:
    """Whether a runner's JSON says it made a vector."""
    try:
        return json.loads(text)["null"]["result"] == "NoCompare"
    except (ValueError, KeyError, TypeError):
        return False


def read_run(run: tuple[int, str, str, bool], out: str, at: str) -> Got:
    """What a runner's run says of the C, the vector in the file out; stops on
    anything else it prints."""
    rc, so, err, late = run
    if late:
        # as it does on a state of 500 kB
        return Got("unread", "the runner hangs")
    if rc == -signal.SIGXFSZ:
        return Got("unread", _BIG)
    dump = _DUMP.fullmatch(so)
    if dump:
        m = _STATUS.search(dump[1])
        if rc == 0 and not m and _report(dump[2]) and os.path.exists(out):
            with open(out, encoding="utf-8") as f:
                vec = json.load(f, parse_float=Decimal, parse_int=_int)
            return Got("returned", "", vec)
        # without a vector to compare with, a child that leaves no state is
        # the runner's own failure, and only the dump has its status
        w = int(m[1]) if m else 0
        if (
            m
            and not dump[2]
            and (rc == 5 and _NO_STATE in err or rc == 3 and w == 3 << 8)
        ):
            if not os.WIFSIGNALED(w):
                return Got("exit", str(os.WEXITSTATUS(w)))
            if os.WTERMSIG(w) == signal.SIGXCPU:
                return Got("timeout", "")
            if os.WTERMSIG(w) == signal.SIGXFSZ:
                return Got("unread", _BIG)
            if _NO_ROOM.search(dump[1]):
                return Got("unread", "the runner is out of memory")
            return Got("crash", signal.Signals(os.WTERMSIG(w)).name)
    elif rc == 5 and so == _STARTED:
        for says, why in _UNREAD.items():
            if says in err:
                return Got("unread", why)
    _stop(f"{at}: unknown output, exit status {rc}: {(so + err)[:2000]}")


def run_input(exe: str, case: str, r: Runner, x: Input, at: str) -> Got:
    """The C's result on one input, by the runner exe of the test case in the
    directory case, in a directory of its own."""
    with tempfile.TemporaryDirectory(dir=os.path.dirname(exe)) as d:
        out = os.path.join(d, "out.json")
        opt = x.opt
        if not opt:
            opt = ["--fuzzed", os.path.join(d, x.name)]
            with open(opt[1], "wb") as f:
                f.write(x.data)
        cmd = [*_LIMITS, exe, "-l", "verbose", "-t", case, "--write-json", out]
        # a killed runner leaves temporary files
        run = _run([*cmd, "lib", *opt], d, 2 * _TIMEOUT, TMPDIR=d)
        got = read_run(run, out, at)
    if got.vec is not None:
        check_state(r, x.state, got.vec.get("lib_state_in"), at)
    return got


def run_cases(battery: str, libs: list[Lib]) -> None:
    """Runs every input of the test cases, and prints each one's line."""
    install(_RUST)
    with tempfile.TemporaryDirectory() as work:
        cases = copy_cases(battery, libs, work)
        exes = build_runners(cases, work)
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            for n, main_rs, vs in libs:
                r = read_runner(main_rs, n)
                vecs = []
                for p in vs:
                    at = f"{n}/{os.path.basename(p)}"
                    vecs.append(
                        read_json(r, load_lib_vector(p, at)["lib_state_in"], at)
                    )
                files, xs = make_inputs(r, n, vecs)
                build_c(cases[n], n)
                own = functools.partial(run_input, exes[n], cases[n], r)
                res = list(pool.map(own, xs, [f"{n}/{x.name}" for x in xs]))
                kinds = [g.outcome for g in res]
                says = [f"{kinds.count(k)} {s}" for k, s in _KINDS.items()]
                line = f"{n}: {files} files, {len(xs)} inputs, " + ", ".join(says)
                print(line, flush=True)


def main() -> None:
    ap = argparse.ArgumentParser(description="Inputs beyond Battery 01's vectors")
    ap.add_argument("--battery")
    ap.add_argument("case", nargs="*")
    a = ap.parse_args()
    battery = os.path.abspath(a.battery or _fetch("fetch_battery.sh"))
    libs = find_libs(battery)
    for n in a.case:
        if n not in [x[0] for x in libs]:
            _stop(f"{n}: no such library test case")
    run_cases(battery, [x for x in libs if not a.case or x[0] in a.case])


if __name__ == "__main__":
    main()

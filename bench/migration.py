"""Inputs beyond the public vectors for Battery 01's library programs, what
the battery's own C does on each under the battery's own runners, and what each
public translation does on each, compared with the C, both run natively by one
driver.

    python3 bench/migration.py [--battery DIR] [--root DIR] [--reduce] [<name>...]
    python3 bench/migration.py [--check] [<test case>...]

A name is <test case>, with all its translations, or <translator>/<test case>.
Without --battery the battery is fetched by scripts/fetch_battery.sh, without
--root the translations by scripts/fetch_translations.sh; with --battery alone
only the battery's runners run, on the C.

With nothing named and neither checkout given, every divergence is reduced and
the report written: bench/battery01/migration.md, by translator and by test
case; bench/battery01/migration/<test case>.json, every input of each; and the
reproducers, bench/battery01/reproducers/<translator>/<test case>[-<n>], one
no longer made removed. A file would be 1 MB or more stops the command. --check
writes nothing and also exits 1, printing a unified diff, when a file is not
what the run gives, is missing or is one too many; with test cases named, only
their files are looked at.

Each test case gets the same inputs on every run: the input state of each
public vector, named vec_<its file's name>, the runner's --zero and a --pattern
of each size in _PATTERNS, then seeded byte files for its runner's --fuzzed,
named s0001 and on, until it has _COUNT distinct inputs, or every state where it
has no more. A file is raw random bytes, or the bytes of a state drawn by its
types, or those of a public vector's input state with one or two fields drawn
again, in _SHARES's parts of each thousand; where the states are no more than
_COUNT, the files are every state in turn. Files that decode to one state are
one input, under the first one's name.

The runner builds its state from the bytes by the arbitrary crate, at the
version bench/battery01/locks/runner.lock pins; decode does the same here, so the
state is known where the runner writes none, and with a nan's bits, which the
runner writes as null. A state is battery_lib.py's, in memory.

Each input runs in a process of its own, the C built as translations.py's.
Prints a line a test case: its files, its distinct inputs, and how many the C
returns from, crashes on, exits on and does not finish in the oracle's time
limit, of the processor's time, and how many the runner itself gives no result
for. Where it writes a
vector, the vector's input state must be the decoded one; one that is not, and
any output unknown here, stops the command.

Then each translation not excluded is built, as translations.py does. The
driver is battery_lib.py's main.c, compiled once a test case and linked with
the shared library by its file name, and copied beside the C's library and each
translation's, so that one caller calls both. Every input runs twice on each
side, under _ENVS's two environments, with one address layout and one set of
bounds, in _TIMEOUT seconds of the processor's time, or one where the runner's C
did not finish; an input the C does not finish, or that the driver refuses as
the runner does, is not given to the translations. The C's outcome must be the
runner's, unless it fails, there or in one of the oracle's sanitizer builds, or
its two runs differ, which is noted; any other difference, and an input the
driver alone refuses, stops the command.

A run is compared with the C's under the same environment: exact, every bit the
same; tolerance, as battery_lib.py's compare has it with the policy's value; nan,
a nan's bits differ, the rest the same or as tolerance; or what differs first,
the outcome, stdout, stderr or the state. An input counts as the worse of its
two, in that order, or apart when the C's own two
runs differ: its values may not be the same the next time, as those it reads from
a stack canary are not. One that varies in the translation alone is counted and
also marked.

An input on which a translation is not exact, or the C does anything but return
the same twice, then runs once on the semantics in detection mode, one verdict
for all its translations, and is for each of them the first of these that holds:
- undefined, a trap: the translation may do anything;
- semantics defect, a defined result that is not the compiled C's, or a trap
  that bench/battery01/migration-causes.json says is wrong;
- agrees, exact;
- unjudged, the program rejected or a limit reached;
- accepted, a difference that an entry of bench/battery01/policy.json names,
  its condition seen: floats within its tolerance, or streams that are the C's
  bytes as UTF-8 text, each invalid sequence U+FFFD, the rest the same;
- divergence, a difference only in a value C leaves open, which _OPEN has by
  hand, or in a nan's bits, among them and noted in its group.
Where the semantics gives no result, what the compiled C did is told, and the
check that the oracle's gcc sanitizer build names, for each unjudged input too.

With --reduce a translation's divergences are grouped by what differs first: both
outcomes' kinds, the stream, or the field. Each group's smallest input, by _size,
is made smaller: the elements of each Vec and string by ddmin, with the integer
fields that are their number where the C needs that, then every scalar toward
zero, again until nothing changes or _TRIES states ran. A state is kept where it
is smaller and is still a divergence of the group by the native runs and the
semantics. The result is a vector of the battery's, or, where none can hold it,
the runner's bytes and a json with the bits. The runner must pass the C on it,
and then says what the translation does: it fails, or passes where the runner
looks at less. Nothing is written.

Prints a line a test case for the C, then a line a translation
that built and one for the first difference of each kind and class, then a line
for the semantics' verdicts and one for the first of each, and with nothing
named a total a translator and a test case. With --reduce a group's number of
inputs, its reduced state, both results and what the runner says of the
translation follow. A divergence changes no exit status. Exits 1 when the runner
does not pass a reproducer's C, when
a defect of the semantics has no entry in migration-causes.json, or, with
nothing named, an entry no defect, or an id no paragraph in docs/semantics.md, or
a paragraph no entry.
"""

from __future__ import annotations

import argparse
import collections
import ctypes
import difflib
import functools
import glob
import hashlib
import itertools
import json
import math
import multiprocessing
import os
import random
import re
import resource
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
from collections.abc import Callable, Collection, Iterator, Sequence
from concurrent.futures import Future, ProcessPoolExecutor, ThreadPoolExecutor
from decimal import Decimal
from typing import Any, NamedTuple, TypeVar

from battery import _DOCS, _ROOT, _rel, _stop, _subsection, _table, _trap
from battery import _run as _run_sem
from battery_lib import (
    _EPS,
    _FLOATS,
    _FUEL,
    _INTS,
    Fields,
    Runner,
    Ty,
    _bits,
    _float,
    _int,
    _ranged,
    _text,
    build_lib,
    compare,
    find_libs,
    load_lib_vector,
    read_json,
    read_runner,
    read_text,
    split_state,
    write_json,
    write_text,
)
from gen_baselines import (
    _BASE_FLAGS,
    _BUILDS,
    _LEAK_RE,
    _SAN_ENV,
    _SANS,
    _SUMMARY_RE,
    _TIMEOUT,
    _compile_one,
    _run_program,
)
from translations import (
    _NIGHTLY,
    _RUST,
    _STABLE,
    Lib,
    Trans,
    _commit,
    _fetch,
    _run,
    build_all,
    build_c,
    build_runners,
    copy_cases,
    install,
    read_all,
    run_cando,
    show_builds,
)

# the generator's; a change of what it makes is a new version
_VERSION = 1
_SEED = 20261220

# distinct inputs a test case gets, where it has as many states
_COUNT = 1000
# the files it draws in each thousand; with no vector shaped ones for them
_SHARES = {"raw": 100, "shaped": 600, "vector": 300}
# files drawn for each distinct input wanted, at most
_DRAWS = 50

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
# a c that does not end uses its seconds, as a runner that hangs does not; one
# layout, so that what a stray write hits is the same in every run
_LIMITS = [
    *("setarch", "--addr-no-randomize"),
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
_PANICS, _NO_MEM = "the runner panics", "the runner is out of memory"
# its failures before it can report on the child
_UNREAD = {
    "Panic occurred in `state.run()`": _PANICS,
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

# the heap without its cache, which puts a random key in what is freed
_HEAP = {"GLIBC_TUNABLES": "glibc.malloc.tcache_count=0"}
# a native run's two environments: no more, then one that moves the stack and
# fills the heap
_ENVS = (_HEAP, {**_HEAP, "MALLOC_PERTURB_": "165", "PAD": "x" * 3000})
# its bounds; a library that prints a line a call takes a second for a few MB,
# and where the memory maps start depends on the stack's
_BOUNDS = {
    resource.RLIMIT_AS: _MEM,
    resource.RLIMIT_FSIZE: 1 << 20,
    resource.RLIMIT_CORE: 0,
    resource.RLIMIT_STACK: 8 << 20,
}
# personality's ADDR_NO_RANDOMIZE, and its argument that only reads
_FIXED, _READ = 0x0040000, 0xFFFFFFFF

# a panic's message, after the line with its thread and place
_PANIC = re.compile(
    r"^thread '[^'\n]*'(?: \(\d+\))? panicked at [^\n]*:\n"
    r"(.*?)(?=\nnote: |\n+thread |\nstack backtrace:|\n*\Z)",
    re.S | re.M,
)
_TID = re.compile(rb"(^thread '[^'\n]*') \(\d+\)", re.M)
_LOADER = re.compile(
    rb"\./driver: (?:symbol lookup error: .*undefined symbol: (\S+)"
    rb"|error while loading shared libraries: )"
)

# a comparison's kinds where only floats differ, and the lines' words
_SAME = {
    "exact": "exact",
    "nan": "with other nan bits",
    "tolerance": "within the tolerance",
}

_POLICY = os.path.join(_ROOT, "bench", "battery01", "policy.json")
_CAUSES = os.path.join(_ROOT, "bench", "battery01", "migration-causes.json")
_HEAD = "### Battery 01's library programs beyond the vectors"
# the report and its files, each less than _MB bytes
_OUT = os.path.join(_ROOT, "bench", "battery01")
_MD, _EACH, _REPROS = "migration.md", "migration", "reproducers"
_MB = 1 << 20

# the kinds of accepted differences, each with its condition observed here,
# and whether each has a value
_APPLIED = {"float-tolerance": True, "bytes-text": False}

# the classes of an input that does not simply agree, in the order decided
_CLASSES = (
    *("undefined", "unjudged", "semantics defect"),
    *("accepted", "divergence"),
)

# what a test case prints that C leaves unspecified, the rest of the line in the
# group, and the clause: a difference there alone is still a divergence, noted
# in its group, as no entry names it. found by reading the programs that diverge
_OPEN = {
    # a class function's result, where it is true, is nonzero and no more is
    # said; the two converted characters' lines stay
    "027_ctype_ascii_lib": (re.compile(rb"^(\w+: )-?[1-9]\d*$", re.M), "7.4.1p1"),
}

# the semantics' verdicts
_SEM = ("defined", "undefined", "rejected", "limit")

# what an undefined input's line cuts a text at
_CUT = 80
# an address, a process number and a path in what a program prints
_OURS = re.compile(r"0x[0-9a-f]+|==\d+==|(?:/[\w.+-]+){2,}")

# the states one reduction runs at the most
_TRIES = 5_000

# a string's byte, with its least value
_BYTE = "u8", 1

# battery.py's _run, or a test's
SemRun = Callable[[str, dict[str, Any], int, str], dict[str, Any]]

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


class Out(NamedTuple):
    # returned, exit, panic, crash, timeout, output or no symbol
    kind: str
    # an exit's status, a panic's message, a crash's signal, the symbol
    why: str = ""
    # the function's own output; of one past the limit the digests, and none
    # of a run that ends otherwise
    own: bytes = b""
    err: bytes = b""
    # its text
    state: str = ""

    def says(self) -> str:
        return f"{self.kind} {self.why}".rstrip()


class Side(NamedTuple):
    # an input and the c's two outcomes
    x: Input
    outs: list[Out]


class Cmp(NamedTuple):
    # one of _SAME's, or what differs first: outcome, stdout, stderr, state
    kind: str
    # where, the c's value and the translation's: each one that is near, or
    # the first that differs
    ds: list[tuple[str, str, str]]
    # the side whose two outcomes are not one, c or else translation
    varies: str = ""
    # whether only what _OPEN has differs
    open: bool = False
    # whether the translation's streams are the c's as utf-8 text, each
    # invalid sequence U+FFFD, and the rest the same
    text: bool = False
    # one of _CLASSES, agrees, or none before classify
    cls: str = ""
    # the policy entry that accepts it
    entry: str = ""


class Entry(NamedTuple):
    # of a policy file, by its kind
    id: str
    why: str
    value: float | None


class Sem(NamedTuple):
    # what the semantics says of an input: defined, undefined, rejected, limit
    kind: str
    # the trap, the construct or which limit
    why: str = ""
    j2: str = ""
    loc: str = ""
    # a defined run's outcome
    out: Out | None = None

    def says(self) -> str:
        """Every part but a defined run's."""
        j2 = f"J.2 {self.j2}" if self.j2 else ""
        return ", ".join(w for w in (self.kind, self.why, j2, self.loc) if w)


class Found(NamedTuple):
    # an input's verdict, one for all its translations
    sem: Sem
    # what a defect of the semantics is in: a trap, an outcome, a field
    wrong: str
    # what the compiled C did where the semantics gives no result
    did: str = ""


class Repro(NamedTuple):
    # a group of a translation's diverging inputs: the translation, its number
    # there, what differs, and the inputs' names, the one reduced first
    at: str
    num: int
    what: str
    names: list[str]
    # the reduced state, both sides' outcomes on it and their comparison
    state: dict[str, Any]
    cs: list[Out]
    ts: list[Out]
    d: Cmp
    # how many states ran, and whether _TRIES ended it
    tries: int
    full: bool

    def name(self) -> str:
        """Its file's, with no ending."""
        return self.at + (f"-{self.num}" if self.num > 1 else "")


class Case(NamedTuple):
    # a test case's run: its number of files and its distinct inputs
    files: int
    names: list[str]
    # those the translations are given, those the c does not finish and those
    # the driver refuses; none where no translation builds
    given: list[str]
    late: list[str]
    refused: list[str]
    # each translation's outcome, run or why not, the reason, and its
    # comparisons with their classes
    trans: dict[str, tuple[str, str, list[Cmp]]]
    found: dict[str, Found]
    # each group's reproducer, whether the runner has its c, what it says, and
    # its files by their names under _REPROS
    repros: list[tuple[Repro, bool, str]]
    made: dict[str, bytes]
    # how many states it has
    space: float = math.inf


# a group's check of a state: both sides' outcomes and their comparison where it
# diverges as the group does, else none
Check = Callable[[dict[str, Any]], tuple[list[Out], list[Out], Cmp] | None]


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


def draw_files(
    r: Runner, name: str, vecs: list[dict[str, Any]], seed: int = _SEED
) -> Iterator[bytes]:
    """Test case name's byte files, without end, vecs the input states of its
    vectors: in each thousand, _SHARES's parts in turn."""
    d = _Draw(r, name, seed)
    while True:
        for k, n in _SHARES.items():
            for _ in range(n):
                if k == "raw":
                    yield d.raw()
                else:
                    again = k == "vector" and vecs and r.fields
                    vals = d.again(d.pick(vecs)) if again else d.shaped()
                    yield encode(r, vals, name)


def make_files(
    r: Runner, name: str, vecs: list[dict[str, Any]], seed: int = _SEED, n: int = 1000
) -> dict[str, bytes]:
    """draw_files's first n by their names."""
    fs = itertools.islice(draw_files(r, name, vecs, seed), n)
    return {f"s{i:04}": b for i, b in enumerate(fs, 1)}


def space(r: Runner, fs: Fields | None = None) -> float:
    """How many states of a runner there are, or of the fields fs; inf where
    a Vec or a string has no bound."""

    def one(t: Ty) -> float:
        k = t[0]
        if k in _INTS:
            return 1 << _INTS[k][0]
        if k in _FLOATS:
            return 1 << 8 * struct.calcsize(_FLOATS[k])
        if k == "bool":
            return 2
        if k in ("Vec", "CString"):
            return math.inf
        if k == "Option":
            return 1 + one(t[1])
        if k == "enum":
            return len(r.enums[t[1]])
        if k == "struct":
            return space(r, r.structs[t[1]])
        if k == "[]":
            return one(t[1]) ** t[2]
        _stop(f"no size for type {k}")

    out = 1
    for _, t in r.fields if fs is None else fs:
        # an integer, which no float holds
        x = one(t)
        if x == math.inf:
            return x
        out *= x
    return out


def every(r: Runner, fs: Fields | None = None) -> Iterator[dict[str, Any]]:
    """Each state of a runner, or of the fields fs, where it has few."""

    def one(t: Ty) -> list[Any]:
        k = t[0]
        if k in _INTS:
            bits, signed = _INTS[k]
            low = -(1 << bits - 1) if signed else 0
            return list(range(low, low + (1 << bits)))
        if k == "bool":
            return [0, 1]
        if k == "Option":
            return [None, *one(t[1])]
        if k == "enum":
            return list(range(len(r.enums[t[1]])))
        if k == "struct":
            return list(every(r, r.structs[t[1]]))
        if k == "[]":
            # of none, the empty one, whatever the element
            es = one(t[1]) if t[2] else []
            return [list(v) for v in itertools.product(es, repeat=t[2])]
        _stop(f"no states of type {k}")

    fs = r.fields if fs is None else fs
    for vs in itertools.product(*(one(t) for _, t in fs)):
        yield dict(zip([f for f, _ in fs], vs))


def make_inputs(
    r: Runner, name: str, vecs: dict[str, dict[str, Any]], seed: int = _SEED
) -> tuple[int, list[Input]]:
    """How many files a test case has, the runner's own options and its
    vectors, by their names, counted, and its distinct inputs, each the first
    file of its state: _COUNT, or every state where it has fewer."""
    files: list[tuple[str, list[str], bytes]] = []
    for k, v in vecs.items():
        b = encode(r, v, name)
        if not re.fullmatch(r"\w+", k) or decode(r, b, name) != v:
            _stop(f"{name}/{k}: not a name, or its state not its bytes' state")
        files.append((f"vec_{k}", [], b))
    files.append(("zero", ["--zero"], b""))
    for n in _PATTERNS:
        files.append((f"pattern{n}", ["--pattern", str(n)], b"U" * n))
    got: dict[str, Input] = {}
    for n, opt, b in files:
        x = Input(n, opt, b, decode(r, b, name))
        got.setdefault(write_text(r, x.state), x)
    want = min(_COUNT, space(r))
    if want < _COUNT:
        more = (encode(r, v, name) for v in every(r))
    else:
        more = draw_files(r, name, list(vecs.values()), seed)
    i = 0
    while len(got) < want:
        b = next(more, None)
        i += 1
        if b is None or i > _DRAWS * _COUNT:
            _stop(f"{name}: {len(got)} distinct inputs after {i - 1} files")
        x = Input(f"s{i:04}", [], b, decode(r, b, name))
        got.setdefault(write_text(r, x.state), x)
        files.append((x.name, [], b))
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
                return Got("unread", _NO_MEM)
            return Got("crash", signal.Signals(os.WTERMSIG(w)).name)
    elif rc == 5 and so == _STARTED:
        for says, why in _UNREAD.items():
            if says in err:
                return Got("unread", why)
    _stop(f"{at}: unknown output, exit status {rc}: {(so + err)[:2000]}")


def run_input(
    exe: str, case: str, r: Runner, x: Input, at: str, rust: bool = False
) -> Got:
    """The C's result on one input, or with rust the translation's, by the runner
    exe of the test case in the directory case, in a directory of its own."""
    with tempfile.TemporaryDirectory(dir=os.path.dirname(exe)) as d:
        out = os.path.join(d, "out.json")
        opt = x.opt
        if not opt:
            opt = ["--fuzzed", os.path.join(d, x.name)]
            with open(opt[1], "wb") as f:
                f.write(x.data)
        cmd = [*_LIMITS, exe, "-l", "verbose", "-t", case, "--write-json", out]
        # a killed runner leaves temporary files
        run = _run([*cmd, *["--rust"] * rust, "lib", *opt], d, 2 * _TIMEOUT, TMPDIR=d)
        got = read_run(run, out, at)
    if got.vec is not None:
        check_state(r, x.state, got.vec.get("lib_state_in"), at)
    return got


def build_driver(battery: str, n: str, main_rs: str, lib: str, td: str) -> str:
    """Test case n's driver, main.c as battery_lib.py builds it in td, linked
    with the shared library lib by its name and put beside it."""
    build_lib(battery, n, main_rs, td)
    src, (d, so) = os.path.join(td, "src"), os.path.split(lib)
    flags = [f for f in _BASE_FLAGS if f != "-Werror"]
    flags += ["-I", src, "-Wl,-rpath,$ORIGIN", "-Wl,-z,now"]
    exe = os.path.join(d, "driver")
    main = os.path.join(src, "main.c")
    _compile_one("gcc", flags, [main, "-L", d, f"-l:{so}"], exe)
    return exe


def _late(*_: object) -> None:
    raise TimeoutError


def _settle() -> None:
    """What every run of a worker process has from it, and its own alarm."""
    signal.signal(signal.SIGALRM, _late)
    for k, n in _BOUNDS.items():
        resource.setrlimit(k, (n, n))
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.personality(libc.personality(_READ) | _FIXED) == -1:
        raise OSError(ctypes.get_errno(), "no fixed address layout")


def _memfd(name: str) -> int:
    """A file in memory, from libc, as a python built on an older libc has no
    os.memfd_create."""
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.memfd_create(name.encode(), 0)
    if fd == -1:
        raise OSError(ctypes.get_errno(), "no file in memory")
    return fd


def native_pool() -> ProcessPoolExecutor:
    """The processes that start the drivers. Spawned, as one forked would have
    this process's memory in its bound."""
    ctx = multiprocessing.get_context("spawn")
    return ProcessPoolExecutor(os.cpu_count(), ctx, _settle)


def read_native(rc: int, late: bool, out: bytes, err: bytes) -> Out:
    """A driver's outcome, from its returncode, whether it was killed by the
    clock, and its output."""
    if late or rc == -signal.SIGXCPU:
        return Out("timeout")
    if rc == -signal.SIGXFSZ:
        own, e = (hashlib.sha256(b).hexdigest()[:16].encode() for b in (out, err))
        return Out("output", "", b"sha256 " + own, b"sha256 " + e)
    if rc < 0:
        m = _PANIC.search(err.decode("utf-8", "replace"))
        if rc == -signal.SIGABRT and m:
            return Out("panic", " ".join(m[1].split()))
        return Out("crash", signal.Signals(-rc).name)
    m = _LOADER.match(err)
    if rc == 127 and m:
        if not m[1]:
            _stop(err.decode("utf-8", "replace").strip())
        return Out("no symbol", m[1].decode("utf-8", "replace"))
    err = _TID.sub(rb"\1", err)
    own, state = split_state(out)
    if rc or state is None:
        return Out("exit", str(rc), out, err)
    return Out("returned", "", own, err, state)


def run_native(d: str, text: str, secs: int = _TIMEOUT) -> list[Out]:
    """The outcomes of the driver in the directory d on a state's text, one
    under each of _ENVS, in secs seconds of the processor's time."""
    outs = []
    for env in _ENVS:
        # files in memory, as a disk is slow for lines
        with (
            open(_memfd("in"), "r+b", 0) as i,
            open(_memfd("out"), "r+b") as o,
            open(_memfd("err"), "r+b") as e,
        ):
            i.write(text.encode())
            i.seek(0)
            p = subprocess.Popen(
                ["./driver"], cwd=d, env=env, stdin=i, stdout=o, stderr=e
            )
            # not the worker's own, which its runs would share
            resource.prlimit(p.pid, resource.RLIMIT_CPU, (secs, secs + 1))
            # for one that sleeps
            late = False
            signal.alarm(2 * _TIMEOUT)
            try:
                rc = p.wait()
            except TimeoutError:
                late = True
                p.kill()
                rc = p.wait()
            signal.alarm(0)
            o.seek(0)
            e.seek(0)
            outs.append(read_native(rc, late, o.read(), e.read()))
    return outs


def _plain(r: Runner) -> Runner:
    """A runner whose strings are bytes, any of them zero."""
    byte = "Vec", ("u8",)
    fs = [(f, byte if t == ("CString",) else t) for f, t in r.fields]
    return r._replace(fields=fs)


def read_state(r: Runner, text: str, at: str) -> dict[str, Any] | None:
    """A state a driver printed, _plain's; none for one that is no state, as
    the C may leave where it is undefined."""
    rows = text.split("\n")
    try:
        for i, (_, t) in enumerate(r.fields):
            if t == ("CString",):
                n, *bs = rows[i].split(" ")
                rows[i] = " ".join([n, *(str(int(b, 16)) for b in bs)])
        return read_text(_plain(r), "\n".join(rows), at)
    except (SystemExit, ValueError, IndexError):
        return None


def check_c(r: Runner, got: Got, outs: list[Out], at: str) -> tuple[str, bool]:
    """How the C's outcome under the driver is not the runner's, got, empty
    when it is or the runner has none, and whether the C fails or differs
    between its two runs."""
    out = outs[0]
    why = ""
    if got.outcome == "unread":
        return "", False
    if got.outcome != out.kind or out.kind == "exit" and got.why != out.why:
        why = f"{out.says()}, not {got.outcome} {got.why}".rstrip()
    elif got.vec is not None:
        st = read_state(r, out.state, at)
        try:
            if st is None:
                why = "no state"
            else:
                check_state(_plain(r), st, got.vec.get("lib_state_out"), at)
        except SystemExit:
            why = "another state"
    fails = {got.outcome, out.kind} - {"returned", "exit"}
    return why, bool(fails) or outs[0] != outs[1]


def build_sans(td: str, sans: Sequence[str] = _SANS) -> list[str]:
    """The oracle's sanitizer builds of the C and its driver, in td/src."""
    src, exes = os.path.join(td, "src"), []
    flags = [f for f in _BASE_FLAGS if f != "-Werror"] + ["-I", src]
    for b, cc, extra in _BUILDS:
        if b in sans:
            exes.append(os.path.join(td, b, "driver"))
            os.makedirs(os.path.dirname(exes[-1]), exist_ok=True)
            files = sorted(glob.glob(os.path.join(src, "*.c")))
            _compile_one(cc[0], flags + extra, files, exes[-1])
    return exes


def ask_sans(exes: list[str], text: str) -> str:
    """The first report of the sanitizer builds on a state's text, its check's
    name, a leak's aside; empty when there is none."""
    for exe in exes:
        rc, _, err, _ = _run_program(exe, [], text)
        says = err.decode("utf-8", "replace")
        m = _SUMMARY_RE.search(says)
        if rc and m and not _LEAK_RE.search(says):
            return m[1]
    return ""


def _entries(path: str) -> list[Any]:
    with open(path, encoding="utf-8") as f:
        es = json.load(f)
    if not isinstance(es, list):
        _stop(f"{path}: not a list")
    return es


def read_policy(path: str) -> dict[str, Entry]:
    """The policy file's entries by their kinds, each {id, kind, why}, and value
    where the kind has one; stops on any other shape, and on a kind with no
    condition observed here, which would accept what it should not."""
    out: dict[str, Entry] = {}
    for e in _entries(path):
        kind = e.get("kind") if isinstance(e, dict) else None
        if not isinstance(kind, str) or kind not in _APPLIED:
            _stop(f"{path}: entry {e!r} has no known kind")
        keys = {"id", "kind", "why"} | ({"value"} if _APPLIED[kind] else set())
        if set(e) != keys:
            _stop(f"{path}: entry {e!r} is not {{{', '.join(sorted(keys))}}}")
        i, why, v = e["id"], e["why"], e.get("value")
        if not (isinstance(i, str) and re.fullmatch(r"P[1-9]\d*", i)):
            _stop(f"{path}: {i!r} is not an id")
        if not (isinstance(why, str) and why):
            _stop(f"{path}: {i}: no sentence")
        ok = (
            isinstance(v, (int, float)) and not isinstance(v, bool) and 0 < v < math.inf
        )
        if _APPLIED[kind] and not ok:
            _stop(f"{path}: {i}: {v!r} is not a tolerance")
        if kind in out or i in [x.id for x in out.values()]:
            _stop(f"{path}: {i}: its id or its kind is there twice")
        out[kind] = Entry(i, why, v)
    return out


def read_causes(path: str) -> dict[str, str]:
    """The cause's id of each defect of the semantics, from entries {id, cause,
    defects}, a defect a test case and a trap or what differs; an id and a
    defect in one entry only. Stops on any other shape."""
    out: dict[str, str] = {}
    for e in _entries(path):
        if (
            not isinstance(e, dict)
            or set(e) != {"id", "cause", "defects"}
            or not (isinstance(e["id"], str) and re.fullmatch(r"S[1-9]\d*", e["id"]))
            or not (isinstance(e["cause"], str) and e["cause"])
            or not (isinstance(e["defects"], list) and e["defects"])
            or not all(isinstance(k, str) and ": " in k for k in e["defects"])
        ):
            _stop(f"{path}: entry {e!r} is not {{id, cause, defects}}")
        if e["id"] in out.values():
            _stop(f"{path}: {e['id']} is there twice")
        for k in e["defects"]:
            if k in out:
                _stop(f"{path}: {k} is there twice")
            out[k] = e["id"]
    return out


def explain(
    got: dict[str, set[str]], causes: dict[str, str], docs: str, every: bool
) -> list[list[str]]:
    """What is unexplained, with the reason: a defect in got, by its test case,
    with no entry; an id that leads no paragraph of the subsection _HEAD; a
    paragraph with no entry; and, when got has every input, an entry of one of
    its test cases with no defect."""
    paras = set(re.findall(r"^\*\*(S\d+)\.\*\*", _subsection(docs, _HEAD), re.M))
    ids = set(causes.values())
    have = {f"{n}: {w}" for n, ws in got.items() for w in ws}
    unx = [[i, "paragraph, no entry"] for i in paras - ids]
    unx += [[i, "no paragraph in docs/semantics.md"] for i in ids - paras]
    unx += [[k, "no entry"] for k in have - causes.keys()]
    for k, i in causes.items():
        if every and k.split(": ")[0] in got and k not in have:
            unx.append([k, f"entry {i}, no such defect"])
    return sorted(unx)


def ask_sem(src: str, text: str, at: str, run: SemRun = _run_sem) -> Sem:
    """What the semantics in detection mode says of the driver in src on a
    state's text."""
    rep = run(src, {"argv": [], "stdin": text, "ub": True}, _FUEL, at)
    if "rejected" in rep:
        return Sem("rejected", rep["rejected"], "", rep["at"].removesuffix(": "))
    if rep["outcome"] == "undefined":
        return Sem("undefined", *_trap(rep))
    if rep["outcome"] == "resource":
        return Sem("limit", rep["limit"], "", _rel(rep["loc"] or "", src))
    if max(len(rep["stdout"]), len(rep["stderr"])) > _BOUNDS[resource.RLIMIT_FSIZE]:
        # a native run has no more
        return Sem("limit", "output")
    if rep["outcome"] == "abort":
        # what read_native has of a compiled one
        return Sem("defined", out=Out("crash", signal.SIGABRT.name))
    out = read_native(rep["status"] & 255, False, rep["stdout"], rep["stderr"])
    return Sem("defined", out=out)


def ask_sems(
    src: str, texts: dict[str, str], n: str, run: SemRun = _run_sem
) -> dict[str, Sem]:
    """ask_sem for each of test case n's inputs, its text by its name; in
    threads here, where _BOUNDS are not set."""
    if not texts:
        return {}
    (k, text), *rest = texts.items()
    # the first alone: it builds crun, and a rejection is the program's
    one = ask_sem(src, text, f"{n}/{k}", run)
    if one.kind == "rejected":
        return dict.fromkeys(texts, one)
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        own = pool.map(lambda kt: ask_sem(src, kt[1], f"{n}/{kt[0]}", run), rest)
        return dict(zip(texts, [one, *own]))


def ask_check(exe: str, text: str) -> str:
    """The check that the sanitizer build exe names on a state's text, or that
    it reports none, a leak aside."""
    cmd = [*(a for a in _LIMITS if not a.startswith("--as=")), "./driver"]
    with tempfile.TemporaryFile() as i, tempfile.TemporaryFile() as e:
        i.write(text.encode())
        i.seek(0)
        try:
            # its output may have no end
            subprocess.run(
                cmd,
                cwd=os.path.dirname(exe),
                env=os.environ | _SAN_ENV,
                stdin=i,
                stdout=subprocess.DEVNULL,
                stderr=e,
                timeout=2 * _TIMEOUT,
            )
        except subprocess.TimeoutExpired:
            pass
        e.seek(0)
        says = e.read().decode("utf-8", "replace")
    m = _SUMMARY_RE.search(says)
    return m[1] if m and not _LEAK_RE.search(says) else "no sanitizer report"


def _cut(s: str) -> str:
    return s if len(s) <= _CUT else f"{s[:_CUT]}... ({len(s)} characters)"


def show_did(r: Runner, side: Side, check: str) -> str:
    """What the compiled C did on an input: how it ended, what it printed, each
    field of the state it changed, then the sanitizer's check. Of one whose two
    runs differ no values, which the next run may not give."""
    out = side.outs[0]
    says = ["past the output limit" if out.kind == "output" else out.says()]
    if side.outs[0] != side.outs[1]:
        says.append("varying")
    else:
        # past the limit it has digests alone
        own = [("stdout", out.own), ("stderr", out.err)] * (out.kind != "output")
        for k, b in own:
            if b:
                says.append(f"{k} {_cut(ascii(_OURS.sub('_', b.decode('latin-1'))))}")
        old, new = (s.split("\n") for s in (write_text(r, side.x.state), out.state))
        if out.state and len(old) != len(new):
            says.append(f"state {_cut(ascii(out.state))}")
        elif out.state:
            fs = zip(r.fields, old, new)
            says += [f"{f} = {_cut(ascii(b)[1:-1])}" for (f, _), a, b in fs if a != b]
    return "; ".join([*says, check])


def find_wrong(
    r: Runner, outs: list[Out], sem: Sem, n: str, causes: dict[str, str]
) -> str:
    """What is wrong in the semantics' verdict on an input of test case n: what
    the compiled C has that a defined result has not, its outcome, its output,
    the first field that differs or every one whose nan's bits alone do, as
    _what has them, or a trap that causes has; empty when nothing is."""
    if sem.out is None:
        trap = f"{sem.why} at {sem.loc}"
        return trap if f"{n}: {trap}" in causes else ""
    if outs[0] != outs[1]:
        return "varying"
    d = compare_out(r, outs[0], sem.out, n, None)
    if d.kind == "exact":
        return ""
    if d.kind == "outcome":
        return f"{outs[0].says()} not {sem.out.says()}"
    if d.kind == "nan":
        return ", ".join([*dict.fromkeys(_field(w) for w, _, _ in d.ds), "nan bits"])
    return _what(d) if d.kind == "state" else d.kind


def find_all(
    r: Runner,
    n: str,
    td: str,
    sides: list[Side],
    causes: dict[str, str],
    run: SemRun = _run_sem,
) -> dict[str, Found]:
    """The verdict on each of test case n's inputs sides, by its name."""
    texts = {s.x.name: write_text(r, s.x.state) for s in sides}
    sems = ask_sems(os.path.join(td, "src"), texts, n, run)
    none = [k for k, sem in sems.items() if sem.out is None]
    checks = {}
    if none:
        own = functools.partial(ask_check, *build_sans(td, ["gcc_san"]))
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            checks = dict(zip(none, pool.map(own, [texts[k] for k in none])))
    out = {}
    for s in sides:
        k = s.x.name
        did = show_did(r, s, checks[k]) if k in checks else ""
        wrong = find_wrong(r, s.outs, sems[k], n, causes)
        out[k] = Found(sems[k], wrong, did)
    return out


def needs(side: Side, ds: Sequence[Cmp]) -> bool:
    """Whether an input needs a verdict, ds its comparisons: the C fails, exits
    or varies, or a translation does not give its every bit."""
    a, b = side.outs
    return a.kind != "returned" or a != b or any(d.kind != "exact" for d in ds)


def classify(d: Cmp, f: Found | None, pol: dict[str, Entry]) -> Cmp:
    """A comparison with its class, by its input's verdict f, if it has one."""
    if f is None:
        return d._replace(cls="agrees")
    if f.wrong:
        # a trap known to be wrong too
        return d._replace(cls="semantics defect")
    if f.sem.kind == "undefined":
        return d._replace(cls="undefined")
    if d.kind == "exact":
        return d._replace(cls="agrees")
    if f.sem.out is None:
        return d._replace(cls="unjudged")
    tol, text = pol.get("float-tolerance"), pol.get("bytes-text")
    if tol and d.kind == "tolerance":
        return d._replace(cls="accepted", entry=tol.id)
    if text and d.text:
        return d._replace(cls="accepted", entry=text.id)
    return d._replace(cls="divergence")


def refused(got: Got, outs: list[Out], at: str) -> bool:
    """Whether the driver refused its input, as the runner failed before the
    call; stops when the runner did not."""
    if outs[0][:2] != ("exit", "2") or got[:2] == ("exit", "2"):
        return False
    if got.outcome != "unread" or got.why not in (_PANICS, _NO_MEM):
        _stop(f"{at}: the driver refuses the input, the runner: {got.outcome}")
    return True


def _nans(
    r: Runner, a: dict[str, Any], b: dict[str, Any]
) -> tuple[dict[str, Any], list[tuple[str, str, str]]]:
    """b with each nan that is a nan in a given that one's bits, and where
    they were others, as compare's."""
    ds = []

    def value(t: Ty, x: Any, y: Any, at: str) -> Any:
        k = t[0]
        if x == y:
            return y
        if k in _FLOATS:
            if all(math.isnan(_float(_FLOATS[k], v)) for v in (x, y)):
                ds.append((at, _text(r, t, x), _text(r, t, y)))
                return x
        elif k == "struct":
            return {f: value(u, x[f], y[f], f"{at}.{f}") for f, u in r.structs[t[1]]}
        elif k in ("Vec", "[]") and len(x) == len(y):
            es = enumerate(zip(x, y))
            return [value(t[1], v, w, f"{at}[{j}]") for j, (v, w) in es]
        elif k == "Option" and x is not None and y is not None:
            return value(t[1], x, y, at)
        return y

    return {f: value(t, a[f], b[f], f) for f, t in r.fields}, ds


def _lossy(b: bytes) -> bytes:
    """Bytes as UTF-8 text, each invalid sequence U+FFFD."""
    return b.decode("utf-8", "replace").encode()


def compare_out(
    r: Runner,
    c: Out,
    t: Out,
    at: str,
    eps: float | None = _EPS,
    free: re.Pattern[bytes] | None = None,
) -> Cmp:
    """A translation's outcome against the C's under one environment, its floats
    as _close has them with eps, free the test case's of _OPEN."""
    if c == t:
        return Cmp("exact", [])
    if c[:2] != t[:2]:
        return Cmp("outcome", [("", c.says(), t.says())])
    # without what is open
    u, v = (z._replace(own=free.sub(rb"\1", z.own)) if free else z for z in (c, t))
    # the c's bytes as rust's String::from_utf8_lossy has them
    lossy = (_lossy(c.own), _lossy(c.err), c.state) == (t.own, t.err, t.state)
    for k, x, y in (("stdout", c.own, t.own), ("stderr", c.err, t.err)):
        if x != y:
            xs, ys = x.split(b"\n"), y.split(b"\n")
            # the first line of more than an open value, where there is one
            cut = k == "stdout" and u.own != v.own
            both = [z.own.split(b"\n") for z in (u, v)] if cut else [xs, ys]
            j = len(os.path.commonprefix(both))
            a, b = (ascii(b"\n".join(z[j : j + 1]))[1:] for z in (xs, ys))
            return Cmp(k, [(f"line {j + 1}", a, b)], open=u == v, text=lossy)
    a, b = read_state(r, c.state, at), read_state(r, t.state, at)
    if a is None or b is None:
        return Cmp("state", [("", ascii(c.state), ascii(t.state))])
    q = _plain(r)
    b, nans = _nans(q, a, b)
    kind, ds = compare(q, a, b, eps=eps)
    if kind == "differs":
        return Cmp("state", ds)
    return Cmp("tolerance" if ds and not nans else "nan", nans + ds)


def judge(
    r: Runner,
    cs: list[Out],
    ts: list[Out],
    at: str,
    eps: float | None = _EPS,
    free: re.Pattern[bytes] | None = None,
) -> Cmp:
    """An input's comparison, the worse of the two environments', the first
    where they are alike."""
    both = [compare_out(r, c, t, at, eps, free) for c, t in zip(cs, ts)]
    # a nan's bits are accepted by no entry
    rank = ["exact", "tolerance", "nan"]
    worst = max(
        both,
        key=lambda d: rank.index(d.kind) if d.kind in rank else 9 - d.open - d.text,
    )
    side = "c" if cs[0] != cs[1] else "translation" if ts[0] != ts[1] else ""
    return worst._replace(varies=side)


def run_c(
    r: Runner,
    n: str,
    d: str,
    td: str,
    xs: list[Input],
    gots: list[Got],
    procs: ProcessPoolExecutor,
    late: list[Side] | None = None,
) -> list[Side]:
    """The C's outcomes on test case n's inputs by the driver in d, checked
    against the runner's, gots; prints its line, and returns the inputs the
    translations get, those the C does not finish going to late. Stops where the
    two are not the same and neither the C nor a sanitizer build of the files in
    td/src says why."""
    texts = [write_text(r, x.state) for x in xs]
    own = functools.partial(run_native, d)
    secs = [1 if g.outcome == "timeout" else _TIMEOUT for g in gots]
    sides, notes = [], {}
    ask = {}
    num = collections.Counter()
    for x, got, outs in zip(xs, gots, procs.map(own, texts, secs, chunksize=4)):
        at = f"{n}/{x.name}"
        if outs[0].kind == "no symbol":
            _stop(f"{n}: the C has no {outs[0].why}")
        if refused(got, outs, at):
            num["refused"] += 1
            continue
        num[outs[0].kind] += 1
        num["varying"] += outs[0] != outs[1]
        why, known = check_c(r, got, outs, at)
        if why:
            notes[x.name] = why
            if not known:
                ask[x.name] = write_text(r, x.state)
        if "timeout" not in (outs[0].kind, outs[1].kind):
            sides.append(Side(x, outs))
        elif late is not None:
            late.append(Side(x, outs))
    if ask:
        own = functools.partial(ask_sans, build_sans(td))
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            for k, san in zip(ask, pool.map(own, ask.values())):
                if not san:
                    why = f"the driver's outcome is not the runner's: {notes[k]}"
                    _stop(f"{n}/{k}: {why}")
                notes[k] += f", {san}"
    words = {k: s for k, s in _KINDS.items() if k != "unread"}
    words |= {"output": "past the output limit", "refused": "refused"}
    says = [f"{num[k]} {s}" for k, s in {**words, "varying": "varying"}.items()]
    print(f"{n}, driver: " + ", ".join(says) + f", {len(notes)} not as the runner's")
    for k, why in list(notes.items())[:1]:
        print(f"  {k}: {why}")
    return sides


def run_trans(
    r: Runner,
    dirs: dict[str, str],
    sides: list[Side],
    procs: ProcessPoolExecutor,
    eps: float | None = _EPS,
) -> Iterator[tuple[str, str, list[Cmp]]]:
    """Each translation of a test case, by the directory of its library and
    driver: the symbol it lacks, if any, and its comparisons with the C."""
    texts = [write_text(r, s.x.state) for s in sides]
    own = {at: functools.partial(run_native, d) for at, d in dirs.items()}
    # the symbols are bound at the start, whatever the input
    first = {at: procs.submit(f, texts[0]) for at, f in own.items() if texts}
    lacks = {}
    for at, f in first.items():
        out = f.result()[0]
        if out.kind == "no symbol":
            lacks[at] = out.why
    left = {at: f for at, f in own.items() if at not in lacks}
    res = {at: procs.map(f, texts, chunksize=4) for at, f in left.items()}
    for at in dirs:
        ds = []
        if at in res:
            free, _ = _OPEN.get(at.split("/")[1], (None, ""))
            for s, ts in zip(sides, res.pop(at)):
                ds.append(judge(r, s.outs, ts, f"{at}/{s.x.name}", eps, free))
        yield at, lacks.get(at, ""), ds


def _what(d: Cmp) -> str:
    """What differs in a comparison: the kinds of both outcomes, the stream, and
    whether only what C leaves open, or the field, its path without an element's
    index, and whether a nan's bits."""
    where, c, t = d.ds[0]
    if d.kind == "outcome":
        return " not ".join(v.split(" ")[0] for v in (t, c))
    if d.kind in ("stdout", "stderr"):
        return f"{d.kind}, open value" if d.open else d.kind
    w = _field(where)
    return f"{w}, nan bits" if d.kind == "nan" else w


def _field(where: str) -> str:
    """A field's path without an element's index."""
    return re.sub(r"\[\d+\]", "", where) or "state"


def _digits(fmt: str, v: int) -> Iterator[tuple[int, int, int]]:
    """A finite float to one decimal digit, then to one more each, the last its
    own bits: the bits, the digits and the exponent of ten."""
    x = _float(fmt, v)
    for n in range(1, 18):
        s = f"{x:.{n - 1}e}"
        b = _bits(fmt, Decimal(s))
        if b is not None:
            yield b, n, int(s.split("e")[1])
        if b == v:
            return


@functools.lru_cache(1 << 16)
def _far(k: str, v: int) -> int:
    """How far a scalar of type k is from zero: an integer by its size, then its
    sign; a float zero, one, then by its digits, its exponent and its sign, an
    infinity after every finite one and a nan last."""
    if k not in _FLOATS:
        return 2 * abs(v) + (v < 0)
    fmt = _FLOATS[k]
    sp = _SPECIAL[fmt]
    if v in (sp[0], sp[2]):
        return int(v != 0)
    x = _float(fmt, v)
    if not math.isfinite(x):
        # the plain ones first
        return 100_000 * (1 + math.isnan(x)) + (v not in (sp[9], sp[11]))
    *_, (_, n, e) = _digits(fmt, v)
    return 1000 * n + 2 * abs(e) + (x < 0)


def _size(r: Runner, vals: dict[str, Any]) -> tuple[int, int]:
    """A state's place in the order of size: the elements of its Vecs and
    strings, an Option's value one, then how far its scalars are from zero."""
    num = far = 0

    def value(t: Ty, v: Any) -> None:
        nonlocal num, far
        k = t[0]
        if k == "struct":
            for f, u in r.structs[t[1]]:
                value(u, v[f])
        elif k == "Option":
            if v is not None:
                num += 1
                value(t[1], v)
        elif k in ("Vec", "CString", "[]"):
            num += len(v) * (k != "[]")
            for x in v:
                value(_BYTE if k == "CString" else t[1], x)
        else:
            far += _far(k, v)

    for f, t in r.fields:
        value(t, vals[f])
    return num, far


def _near(low: int, v: int) -> Iterator[int]:
    """An integer brought to low, then half of the way there, a quarter and so on
    to one less."""
    d = abs(v - low)
    while d:
        yield v - d if v > low else v + d
        d //= 2


def _less(t: Ty, v: int) -> Iterator[int]:
    """What to try for a scalar: an integer nearer to its least value; a float's
    zero, one with either sign, itself to a few digits, and those with an exponent
    of ten nearer to zero, or of one that is not finite the largest, then the plain
    infinity and nan."""
    if t[0] not in _FLOATS:
        yield from _near(t[1] if t == _BYTE else 0, v)
        return
    fmt = _FLOATS[t[0]]
    sp = _SPECIAL[fmt]
    yield from (sp[0], sp[2], sp[3])
    if not math.isfinite(_float(fmt, v)):
        yield from (*sp[7:10], sp[11])
        return
    n = e = 0
    for b, n, e in _digits(fmt, v):
        yield b
    m = f"{_float(fmt, v):.{n - 1}e}".split("e")[0]
    for q in _near(0, e):
        b = _bits(fmt, Decimal(f"{m}e{q}"))
        assert b is not None
        yield b


def _put(v: Any, path: Sequence[Any], new: Any) -> Any:
    """A state, or a value in one, with new at the path."""
    if not path:
        return new
    i, x = path[0], _put(v[path[0]], path[1:], new)
    if isinstance(v, dict):
        return {**v, i: x}
    return type(v)([*v[:i], x, *v[i + 1 :]])


def _ddmin(xs: list[int], test: Callable[[list[int]], bool]) -> None:
    """Delta debugging: tries each of two parts of xs, then each of more and
    what is left without it, and goes on from one that will do, until no one of
    xs can go. test says whether a part will do, and has then taken it."""
    if not xs or test([]):
        return
    n = 2
    while len(xs) > 1:
        cuts = [len(xs) * i // n for i in range(n + 1)]
        for i in range(n if n == 2 else 2 * n):
            a, b = cuts[i % n], cuts[i % n + 1]
            part = xs[a:b] if i < n else xs[:a] + xs[b:]
            if test(part):
                xs, n = part, 2 if i < n else n - 1
                break
        else:
            if n == len(xs):
                return
            n = min(2 * n, len(xs))


class _Reduce:
    """One state made smaller, in passes over its fields until one changes
    nothing. Each state taken is smaller than the one before, and check gives
    its outcomes."""

    def __init__(self, r: Runner, vals: dict[str, Any], check: Check, at: str) -> None:
        self.r, self.vals, self.check = r, vals, check
        got = check(vals)
        if got is None:
            _stop(f"{at}: does not diverge again as its group does")
        self.got = got
        self.tries, self.full = 0, False
        # the states that will not do, by their digests
        self.no: set[bytes] = set()
        old = None
        while self.vals != old and not self.full:
            old = self.vals
            for f, t in r.fields:
                self.walk(t, f)

    def at(self, path: Sequence[Any]) -> Any:
        return functools.reduce(lambda v, k: v[k], path, self.vals)

    def take(self, vals: dict[str, Any]) -> bool:
        """Makes vals the state, where it is smaller and will do."""
        if self.full or _size(self.r, vals) >= _size(self.r, self.vals):
            return False
        key = hashlib.sha256(write_text(self.r, vals).encode()).digest()
        if key in self.no:
            return False
        if self.tries == _TRIES:
            self.full = True
            return False
        self.tries += 1
        got = self.check(vals)
        if got is None:
            self.no.add(key)
            return False
        self.vals, self.got = vals, got
        return True

    def keep(self, path: Sequence[Any], xs: list[Any]) -> bool:
        """Takes the state with the elements xs alone at the path; where it will
        not do, with the integer fields that are their number now made the new
        one, all and then each, as a C that goes by the length is undefined with
        fewer."""
        old = self.at(path)
        new = _put(self.vals, path, type(old)(xs))
        if self.take(new):
            return True
        fs = [f for f, t in self.r.fields if t[0] in _INTS and new[f] == len(old)]
        own = [fs, *([f] for f in fs)] if len(fs) > 1 else [fs] * len(fs)
        return any(self.take({**new, **dict.fromkeys(g, len(xs))}) for g in own)

    def walk(self, t: Ty, *path: Any) -> None:
        """Makes the value at the path smaller."""
        v, k = self.at(path), t[0]
        if k == "struct":
            for f, u in self.r.structs[t[1]]:
                self.walk(u, *path, f)
        elif k == "Option":
            if v is not None and not self.take(_put(self.vals, path, None)):
                self.walk(t[1], *path)
        elif k in ("Vec", "CString", "[]"):
            if k != "[]":
                js = list(range(len(v)))
                _ddmin(js, lambda own: self.keep(path, [v[j] for j in own]))
            if k != "CString":
                self.clear(t[1], path)
            for i in range(len(self.at(path))):
                self.walk(_BYTE if k == "CString" else t[1], *path, i)
        else:
            while any(self.take(_put(self.vals, path, x)) for x in _less(t, v)):
                v = self.at(path)

    def clear(self, t: Ty, path: Sequence[Any]) -> None:
        """Makes what it can of the elements at the path zero, many at once."""
        v = self.at(path)
        zero = decode(self.r._replace(fields=[("", t)]), b"", "")[""]

        def test(js: list[int]) -> bool:
            own = {*js}
            xs = [x if j in own else zero for j, x in enumerate(v)]
            return self.take(_put(self.vals, path, xs))

        _ddmin([j for j, x in enumerate(v) if x != zero], test)


def find_groups(r: Runner, sides: list[Side], ds: list[Cmp]) -> dict[str, list[Input]]:
    """A translation's diverging inputs by what differs, in the order of each
    one's first input; in each the smallest, then the others."""
    out: dict[str, list[Input]] = {}
    for s, d in zip(sides, ds):
        if d.cls == "divergence":
            out.setdefault(_what(d), []).append(s.x)
    for xs in out.values():
        low = min(xs, key=lambda x: (_size(r, x.state), x.name))
        xs.remove(low)
        xs.insert(0, low)
    return out


def reduce_all(
    r: Runner,
    n: str,
    src: str,
    c: str,
    dirs: dict[str, str],
    groups: dict[str, dict[str, list[Input]]],
    pol: dict[str, Entry],
    causes: dict[str, str],
    procs: ProcessPoolExecutor,
    run: SemRun = _run_sem,
) -> list[Repro]:
    """A reproducer for each group of each translation of test case n. src has
    the driver's source, c the C's library and driver, dirs the translations'.
    The native sides run first, and the semantics runs a state once, whichever
    group asks."""
    tol = pol.get("float-tolerance")
    eps = tol.value if tol else None
    # a defined run: what diverges under it alone is worth asking
    plain = Found(Sem("defined", out=Out("returned")), "")
    free, _ = _OPEN.get(n, (None, ""))
    sems: dict[str, Future[Sem]] = {}
    lock = threading.Lock()

    def one(at: str, num: int, what: str, xs: list[Input]) -> Repro:
        def check(vals: dict[str, Any]) -> tuple[list[Out], list[Out], Cmp] | None:
            text = write_text(r, vals)
            runs = [procs.submit(run_native, d, text) for d in (c, dirs[at])]
            cs, ts = (f.result() for f in runs)
            d = judge(r, cs, ts, at, eps, free)
            if classify(d, plain, pol).cls != "divergence" or _what(d) != what:
                return None
            with lock:
                if text not in sems:
                    sems[text] = asks.submit(ask_sem, src, text, at, run)
            sem = sems[text].result()
            f = Found(sem, find_wrong(r, cs, sem, n, causes))
            d = classify(d, f, pol)
            return (cs, ts, d) if d.cls == "divergence" else None

        got = _Reduce(r, xs[0].state, check, f"{at}/{xs[0].name}")
        names = [x.name for x in xs]
        return Repro(at, num, what, names, got.vals, *got.got, got.tries, got.full)

    num = os.cpu_count()
    todo = [
        (at, i, *g) for at, gs in groups.items() for i, g in enumerate(gs.items(), 1)
    ]
    with ThreadPoolExecutor(num) as asks, ThreadPoolExecutor(num) as pool:
        return list(pool.map(lambda a: one(*a), todo))


class _Line(dict[str, Any]):
    """An object _dump writes on one line."""


def _dump(v: dict[str, Any]) -> bytes:
    """JSON with a key a line, an array on one line, or of objects an object a
    line, and a _Line on one."""

    def one(x: Any, pad: str) -> str:
        if isinstance(x, _Line) or not isinstance(x, (dict, list)) or not x:
            return json.dumps(x)
        if isinstance(x, list):
            if not any(isinstance(e, dict) for e in x):
                return json.dumps(x)
            es = ",\n".join(f"{pad}  {json.dumps(e)}" for e in x)
            return f"[\n{es}\n{pad}]"
        ks = ",\n".join(
            f"{pad}  {json.dumps(k)}: {one(y, pad + '  ')}" for k, y in x.items()
        )
        return f"{{\n{ks}\n{pad}}}"

    return (one(v, "") + "\n").encode()


def make_repro(r: Runner, p: Repro) -> dict[str, bytes]:
    """A reproducer's files by their endings: a vector of the battery's, or where
    none can hold it the runner's bytes, and a json with the reason and the bits."""
    c = p.cs[0]
    vec: dict[str, Any] = {}
    out = read_state(r, c.state, p.at) if c.kind == "returned" else None
    try:
        if out is None:
            _stop(f"the C leaves no state: {c.says()}")
        vec["lib_state_in"] = write_json(r, p.state, "in")
        vec["lib_state_out"] = write_json(_plain(r), out, "out")
        # refuses a string's zero byte
        read_json(r, vec["lib_state_out"], "out")
        for k, b in (("stdout", c.own), ("stderr", c.err)):
            if b:
                vec[k] = {"pattern": b.decode()}
        return {".json": _dump(vec)}
    except UnicodeDecodeError:
        why = "the C's output is not UTF-8"
    except SystemExit as e:
        why = str(e).removeprefix("battery: ")

    def bits(text: str) -> dict[str, str]:
        return dict(zip([f for f, _ in r.fields], text.split("\n")))

    own = {"why": why, "bits_in": bits(write_text(r, p.state)), "outcome": c.says()}
    own |= {"bits_out": bits(c.state)} if c.state else {}
    for k, b in (("stdout", c.own), ("stderr", c.err)):
        if b:
            own[k] = b.decode("latin-1")
    return {".json": _dump(own), ".bin": encode(r, p.state, p.at)}


def _like(t: Out, kind: str, why: str) -> bool:
    """Whether run_cando's outcome of a translation that does not pass is the
    driver's, t."""
    match t.kind:
        case "returned":
            return kind == "fail" and not why.startswith(("Panic: ", "exit status"))
        case "panic":
            # one that is not at the border of the two languages is an abort
            return why.startswith("Panic: ") or (kind, why) == ("crash", "SIGABRT")
        case "crash":
            return (kind, why) == ("crash", t.why)
        case "exit" if t.why == "0":
            # what it printed
            return kind == "fail" and why.startswith("Std")
        case "exit":
            return why == f"exit status {t.why}"
        case "timeout":
            return kind == "timeout"
    return kind in ("fail", "timeout")


def confirm(r: Runner, exe: str, case: str, crate: str, p: Repro) -> tuple[bool, str]:
    """Whether the runner exe has a reproducer's C as the driver does, and what it
    says of the translation: the C first, in the test case's directory case,
    which it must pass, then the translation in the directory crate, which fails,
    or passes where the runner looks at less. One that ends otherwise than under
    the driver reads what its caller leaves, and that is said too."""
    files = make_repro(r, p)
    if ".bin" in files:
        x = Input("repro", [], files[".bin"], p.state)
        c = run_input(exe, case, r, x, p.name())
        why = check_c(r, c, p.cs, p.at)[0]
        if c.outcome == p.cs[0].kind == "crash" and c.why != p.cs[0].why:
            # an abort is defined, so another signal is not it
            why = f"{p.cs[0].says()}, not crash {c.why}"
        if why:
            return False, f"the C: {why}"
        if c.outcome == "unread":
            return True, f"no result for the C, {c.why}"
        t = run_input(exe, crate, r, x, p.name(), True)
        keys = "lib_state_out", "stdout", "stderr"
        own, other = ([(g.vec or {}).get(k) for k in keys] for g in (c, t))
        if c[:2] == t[:2] and own == other:
            return True, "pass"
        says = "fail" if t.outcome == "returned" else f"{t.outcome} {t.why}".rstrip()
        like = not check_c(r, t, p.ts, p.at)[0]
    else:
        with tempfile.TemporaryDirectory(dir=os.path.dirname(exe)) as d:
            path = os.path.join(d, "repro.json")
            with open(path, "wb") as f:
                f.write(files[".json"])
            kind, why = run_cando(exe, case, path, p.name())
            if kind != "pass":
                return False, f"the C: {kind} {why}".rstrip()
            kind, why = run_cando(exe, crate, path, p.name(), rust=True)
        # a message has a process number
        says = f"{kind} {why}" if kind == "crash" else kind
        like = kind == "pass" or _like(p.ts[0], kind, why)
    return True, says + ("" if like else ", not as under the driver")


def show_repro(r: Runner, p: Repro, ok: bool, says: str) -> None:
    """A group's lines: its inputs, the reduced state, both sides' results and
    what the runner says."""
    full = ", stopped at the bound" if p.full else ""
    print(f"{p.name()}: {p.what}: {len(p.names)} inputs, from {p.names[0]}{full}")
    own = json.loads(make_repro(r, p)[".json"])
    for f, v in own.get("lib_state_in", own.get("bits_in")).items():
        print(f"  {f} = {v if isinstance(v, str) else json.dumps(v)}")
    where, c, t = p.d.ds[0]
    print(f"  {p.d.kind} {where}".rstrip() + f": {_cut(t)} not {_cut(c)}")
    print(f"  the runner{'' if ok else ', not confirmed'}: {_cut(says)}")


def _tally(ds: list[Cmp]) -> str:
    num = collections.Counter(d.kind for d in ds if d.varies != "c")
    says = [f"{len(ds)} inputs", *(f"{num[k]} {s}" for k, s in _SAME.items())]
    says.append(f"{sum(n for k, n in num.items() if k not in _SAME)} different")
    c, t = (sum(d.varies == k for d in ds) for k in ("c", "translation"))
    says = ", ".join([*says, f"{c} varying in the C"]) + f"; {t} in the translation"
    num = collections.Counter(d.cls for d in ds)
    if any(num[k] for k in _CLASSES):
        says += "; " + ", ".join(f"{num[k]} {k}" for k in ("agrees", *_CLASSES))
    return says


def show_trans(at: str, lacks: str, sides: list[Side], ds: list[Cmp]) -> None:
    """A translation's line, then the first difference of each kind and class,
    its value before the C's."""
    if lacks:
        print(f"{at}: no symbol {lacks}")
        return
    print(f"{at}: {_tally(ds)}")
    seen = set()
    for s, d in zip(sides, ds):
        if d.kind == "exact" or d.varies == "c":
            continue
        where, c, t = d.ds[0]
        # a panic and a crash apart, and not two messages
        key = d.cls, d.kind, *(v.split(" ")[0] for v in (c, t) if d.kind == "outcome")
        if key not in seen:
            seen.add(key)
            c, t = (v if len(v) <= 100 else f"{v[:100]}..." for v in (c, t))
            says = [s.x.name, f"{d.kind} {where}".rstrip(), f"{t} not {c}"]
            print("  " + ": ".join([*says, f"{d.cls} {d.entry}".rstrip()]))


def show_sem(n: str, found: dict[str, Found], causes: dict[str, str]) -> None:
    """The line for the semantics' verdicts on test case n's inputs, when there
    are any, then the first of each trap, limit, rejection and defect."""
    if not found:
        return
    num = collections.Counter(f.sem.kind for f in found.values())
    words = {"limit": "past a limit"}
    says = [f"{num[k]} {words.get(k, k)}" for k in _SEM]
    says.append(f"{sum(f.wrong != '' for f in found.values())} defects")
    print(f"{n}, semantics: {len(found)} inputs, " + ", ".join(says))
    seen = set()
    for k, f in found.items():
        what = f.wrong or f.sem[:4]
        if what in seen or not (f.wrong or f.did):
            continue
        seen.add(what)
        says = [k, f.sem.says()]
        if f.did:
            says.append(f"the C, {f.did}")
        if f.wrong:
            says.append(f"defect {causes.get(f'{n}: {f.wrong}', 'unexplained')}")
            says.append(f.wrong)
        print("  " + ": ".join(says))


def run_cases(
    battery: str,
    libs: list[Lib],
    trs: dict[str, Trans],
    every: bool,
    reduce: bool = False,
) -> tuple[list[list[str]], dict[str, Case]]:
    """Runs every input of the test cases and their translations trs, and
    prints each one's lines, with every the totals too and with reduce each
    group's reproducer; returns explain's, and the reproducers whose C the runner
    does not pass, then each test case's run."""
    pol, causes = read_policy(_POLICY), read_causes(_CAUSES)
    tol = pol.get("float-tolerance")
    got: dict[str, set[str]] = {}
    unx: list[list[str]] = []
    report: dict[str, Case] = {}
    install(_RUST)
    with (
        tempfile.TemporaryDirectory() as tmp,
        ThreadPoolExecutor(os.cpu_count()) as pool,
        native_pool() as procs,
    ):
        work = os.path.realpath(tmp)
        cases = copy_cases(battery, libs, work)
        exes = build_runners(cases, work)
        out = os.path.join(work, "trans")
        os.mkdir(out)
        built = build_all(trs, libs, out) if trs else {}
        show_builds(built, False)
        done: dict[str, list[Cmp]] = {}
        for n, main_rs, vs in libs:
            r = read_runner(main_rs, n)
            vecs = {}
            for p in vs:
                at = f"{n}/{os.path.basename(p)}"
                k = os.path.splitext(os.path.basename(p))[0]
                vecs[k] = read_json(r, load_lib_vector(p, at)["lib_state_in"], at)
            files, xs = make_inputs(r, n, vecs)
            lib = build_c(cases[n], n)
            own = functools.partial(run_input, exes[n], cases[n], r)
            res = list(pool.map(own, xs, [f"{n}/{x.name}" for x in xs]))
            kinds = [g.outcome for g in res]
            says = [f"{kinds.count(k)} {s}" for k, s in _KINDS.items()]
            line = f"{n}: {files} files, {len(xs)} inputs, " + ", ".join(says)
            print(line, flush=True)
            dirs = {}
            trans: dict[str, tuple[str, str, list[Cmp]]] = {}
            for at, (k, why) in built.items():
                if at.split("/")[1] == n:
                    trans[at] = k, why, []
                if k == "built" and at.split("/")[1] == n:
                    to = "translated_rust", "target", "release"
                    dirs[at] = os.path.join(out, at, *to)
            names = [x.name for x in xs]
            report[n] = Case(files, names, [], [], [], trans, {}, [], {}, space(r))
            if not dirs:
                continue
            td = os.path.join(work, "c", n)
            exe = build_driver(battery, n, main_rs, lib, td)
            late: list[Side] = []
            sides = run_c(r, n, os.path.dirname(exe), td, xs, res, procs, late)
            for d in dirs.values():
                shutil.copy(exe, d)
            ran = list(run_trans(r, dirs, sides, procs, tol.value if tol else None))
            cmps = list(zip(*(ds for _, lacks, ds in ran if not lacks)))
            # with no translation the c's own failures alone
            cmps = cmps or [()] * len(sides)
            ask = [s for s, ds in zip(sides, cmps) if needs(s, ds)] + late
            found = find_all(r, n, td, ask, causes)
            groups = {}
            for at, lacks, ds in ran:
                fs = [found.get(s.x.name) for s in sides]
                ds = [classify(d, f, pol) for d, f in zip(ds, fs)]
                show_trans(at, lacks, sides, ds)
                trans[at] = ("no symbol", lacks, []) if lacks else ("run", "", ds)
                if not lacks:
                    done[at] = ds
                    groups[at] = find_groups(r, sides, ds)
            show_sem(n, found, causes)
            given = [s.x.name for s in sides]
            gone = {*given, *(s.x.name for s in late)}
            refused = [k for k in names if k not in gone]
            repros, made = [], {}
            if reduce:
                src, c = os.path.join(td, "src"), os.path.dirname(exe)
                ps = reduce_all(r, n, src, c, dirs, groups, pol, causes, procs)
                for p in ps:
                    crate = os.path.join(out, p.at)
                    ok, says = confirm(r, exes[n], cases[n], crate, p)
                    show_repro(r, p, ok, says)
                    repros.append((p, ok, says))
                    for end, b in make_repro(r, p).items():
                        made[p.name() + end] = b
                    if not ok:
                        unx.append([p.name(), f"not confirmed by the runner, {says}"])
            late_ = [s.x.name for s in late]
            report[n] = Case(
                files,
                names,
                given,
                late_,
                refused,
                trans,
                found,
                repros,
                made,
                space(r),
            )
            got[n] = {f.wrong for f in found.values() if f.wrong}
        for i, what in enumerate(("translator", "test case") if every else ()):
            for k in dict.fromkeys(at.split("/")[i] for at in trs):
                own = [ds for at, ds in done.items() if at.split("/")[i] == k]
                num = f"{len(own)} translations run"
                print(f"{what} {k}: {num}, {_tally([d for ds in own for d in ds])}")
    with open(_DOCS, encoding="utf-8") as f:
        return explain(got, causes, f.read(), every) + unx, report


def _seq(k: str) -> int | None:
    return int(k[1:]) if re.fullmatch(r"s\d+", k) else None


def _ranges(names: Sequence[str]) -> str:
    """Input names in their order, files in a row as a range, s0001-s0003."""
    runs: list[list[str]] = []
    for k in names:
        i = _seq(k)
        if runs and i is not None and _seq(runs[-1][-1]) == i - 1:
            runs[-1].append(k)
        else:
            runs.append([k])
    return " ".join(r[0] if len(r) == 1 else f"{r[0]}-{r[-1]}" for r in runs)


def _key(d: Cmp) -> str:
    """A comparison's column: its class, exact for one that agrees, and an
    accepted one by its entry."""
    if d.cls == "agrees":
        return "exact"
    return f"accepted by {d.entry}" if d.cls == "accepted" else d.cls


def _cols(pol: dict[str, Entry]) -> list[str]:
    """The classes' columns, what is accepted beside the exact count."""
    own = [f"accepted by {e.id}" for e in pol.values()]
    return ["exact", *own, *_CLASSES[:3], "divergence"]


def _scrub(s: str) -> str:
    """A run's text without its addresses, paths and process numbers."""
    return _OURS.sub("_", s)


def _diverges(ds: list[Cmp]) -> bool:
    return any(d.cls == "divergence" for d in ds)


def _note(n: str, d: Cmp) -> str:
    """A group's note: where only a value C leaves open differs, the clause, and
    where a nan's bits do."""
    if d.kind == "nan":
        return "differs in a NaN's bits, which C leaves unspecified (Annex F)"
    return f"differs only in a value {_OPEN[n][1]} leaves open" if d.open else ""


def _files(case: Case, p: Repro) -> list[str]:
    return [f"{_REPROS}/{k}" for k in case.made if os.path.splitext(k)[0] == p.name()]


def render_case(
    n: str, case: Case, trs: dict[str, Trans], cols: list[str], causes: dict[str, str]
) -> bytes:
    """Test case n's file: every input of each translation in its class but
    exact, as ranges, the classes most translations have once and a
    translation's own where they differ, each accepted input with its entry
    and both sides' values, each group with its reproducer, each undefined
    input with its label and each unjudged one with its verdict, what the
    compiled C did and the sanitizer's check, and the inputs that are a defect
    of the semantics; an input a line."""
    maps: dict[str, str] = {}
    for at, (k, _, ds) in case.trans.items():
        if k == "run":
            split: dict[str, list[str]] = {c: [] for c in cols[1:]}
            for x, d in zip(case.given, ds):
                if d.cls != "agrees":
                    split[_key(d)].append(x)
            maps[at] = json.dumps({c: _ranges(xs) for c, xs in split.items()})
    # the first of those most have
    most = collections.Counter(maps.values()).most_common(1)
    own: dict[str, Any] = {}
    for at, (k, why, ds) in case.trans.items():
        row: dict[str, Any] = {"published": "pass" if trs[at].passed else "fail"}
        row["outcome"] = k
        if k == "run":
            row["inputs run"] = len(ds)
            if maps[at] != most[0][0]:
                row["classes"] = json.loads(maps[at])
            acc = {
                x: _Line(entry=d.entry, values=[list(v) for v in d.ds])
                for x, d in zip(case.given, ds)
                if d.cls == "accepted"
            }
            if acc:
                row["accepted"] = acc
        else:
            row["why"] = why
        own[at.split("/")[0]] = row
    order = {k: i for i, k in enumerate(case.names)}
    groups = []
    for p, ok, says in case.repros:
        where, c, t = p.d.ds[0]
        groups.append(
            {
                "translator": p.at.split("/")[0],
                "group": p.num,
                "differs": p.what,
                "note": _note(n, p.d),
                "inputs": len(p.names),
                "names": _ranges(sorted(p.names, key=order.__getitem__)),
                "reduced from": p.names[0],
                "where": f"{p.d.kind} {where}".rstrip(),
                "the C": _scrub(c),
                "the translation": _scrub(t),
                "reproducer": _files(case, p),
                "the runner": says if ok else f"not confirmed, {says}",
                "stopped at the bound": p.full,
            }
        )
    undef: dict[str, Any] = {}
    unj: dict[str, Any] = {}
    bad: dict[str, list[str]] = {}
    for k in case.names:
        f = case.found.get(k)
        if f is None:
            continue
        if f.wrong:
            bad.setdefault(f.wrong, []).append(k)
        elif f.sem.out is None:
            did, check = f.did.rsplit("; ", 1)
            if f.sem.kind == "undefined":
                undef[k] = _Line(trap=f.sem.why, j2=f.sem.j2, loc=f.sem.loc)
                undef[k] |= {"did": did, "check": check}
            else:
                unj[k] = _Line(verdict=f.sem.says(), did=did, check=check)
    v = {
        "test case": n,
        "files": case.files,
        "state space": case.space if case.space < 1 << 64 else "more than 2^64",
        "distinct inputs": len(case.names),
        "given to the translations": _ranges(case.given),
        "the C does not finish": _ranges(case.late),
        "refused by the driver": _ranges(case.refused),
        **({"classes": json.loads(most[0][0])} if most else {}),
        "translations": own,
        "divergence groups": groups,
        "undefined": undef,
        "unjudged": unj,
        "semantics defects": [
            {
                "differs": w,
                "cause": causes.get(f"{n}: {w}", "unexplained"),
                "distinct inputs": len(xs),
                "names": _ranges(xs),
            }
            for w, xs in bad.items()
        ],
    }
    return _dump(v)


def _num(x: int) -> str:
    return f"{x:,}"


def render(
    commits: tuple[str, str],
    trs: dict[str, Trans],
    report: dict[str, Case],
    pol: dict[str, Entry],
    causes: dict[str, str],
) -> str:
    """The report as Markdown: the commits and the inputs, a table by translator
    and one by test case, then the divergences, the published passes with one,
    the accepted differences with their exact values, the translations with
    unjudged differences, the undefined inputs, the
    unjudged test cases, the semantics' defects and the translations not run."""
    cols = _cols(pol)
    every = {at: v for c in report.values() for at, v in c.trans.items()}
    ran = {at: ds for at, (k, _, ds) in every.items() if k == "run"}

    def nums(ats: list[str]) -> list[int]:
        run = [at for at in ats if at in ran]
        ks = collections.Counter(_key(d) for at in run for d in ran[at])
        div = [at for at in run if _diverges(ran[at])]
        own = [len(run), len(ats) - len(run), sum(len(ran[at]) for at in run)]
        return (
            own + [ks[c] for c in cols] + [len(div), sum(trs[at].passed for at in div)]
        )

    tot = nums(list(every))
    names = [k for c in report.values() for k in c.names]
    repros = [x for c in report.values() for x in c.repros]
    ok = [says for _, k, says in repros if k]
    none = sum(s.startswith("no result") for s in ok)
    # every translation that builds run on inputs, and each of them judged
    judged = []
    for n, c in report.items():
        built = [v for v in c.trans.values() if v[0] in ("run", "no symbol")]
        ds = [d for _, _, xs in built for d in xs]
        no = any(d.cls in ("unjudged", "semantics defect") for d in ds)
        if built and all(k == "run" and xs for k, _, xs in built) and not no:
            judged.append(n)
    div = [at for at in ran if _diverges(ran[at])]
    # those whose every group has a note
    notes = {
        at: [_note(at.split("/")[1], p.d) for p, _, _ in repros if p.at == at]
        for at in div
    }
    noted = [at for at in div if notes[at] and all(notes[at])]
    unjd = [at for at in ran if any(d.cls == "unjudged" for d in ran[at])]
    lines = [
        "# Battery 01 of the public test corpus: the library programs' translations"
        " on seeded inputs",
        "",
        f"battery commit: {commits[0]}",
        f"translations commit: {commits[1]}",
        "",
        "## Summary",
        "",
        f"- Rust, where a translation names none: {_RUST}",
        f"- where its feature gates are all {', '.join(sorted(_STABLE))}: {_NIGHTLY}",
        f"- generator: version {_VERSION}, seed {_SEED}, {_num(_COUNT)} distinct inputs"
        " a test case, or every state where it has fewer, each public vector's among"
        " them",
    ]
    says = {
        "test cases": len(report),
        "files": sum(c.files for c in report.values()),
        "distinct inputs": len(names),
        "distinct inputs given to the translations": sum(
            len(c.given) for c in report.values()
        ),
        "distinct inputs the C does not finish": sum(
            len(c.late) for c in report.values()
        ),
        "distinct inputs the driver refuses": sum(
            len(c.refused) for c in report.values()
        ),
        "translations": len(every),
        "translations run": tot[0],
        "translations not run": tot[1],
        "inputs run, each once for each translation": tot[2],
        **{f"inputs {c}": x for c, x in zip(cols, tot[3:])},
        "translations with a divergence": len(div),
        "test cases with a divergence": len({at.split("/")[1] for at in div}),
        "translators with a divergence": len({at.split("/")[0] for at in div}),
        "divergence groups, a reproducer each": len(repros),
        "groups whose C the runner passes": len(ok) - none,
        "groups whose C the runner has no result for": none,
        "groups the runner does not confirm": len(repros) - len(ok),
        "groups whose translation the runner passes": ok.count("pass"),
        "published passes with a divergence, translations": tot[-1],
        "translations whose every divergence is in a value C leaves unspecified": len(
            noted
        ),
        "published passes whose every divergence is in a value C leaves unspecified,"
        " translations": sum(trs[at].passed for at in noted),
        "translations with an unjudged difference": len(unjd),
        "published passes with an unjudged difference, translations": sum(
            trs[at].passed for at in unjd
        ),
        "test cases whose every translation that builds ran, and was judged on"
        " every input": len(judged),
    }
    lines += [f"- {k}: {_num(x)}" for k, x in says.items()]
    lines += [
        "",
        "A translation with no divergence has none on these inputs; that does not"
        " show it correct. An input is counted",
        "once for each translation run on it: the columns from exact to divergence"
        " count inputs, the others",
        "translations. Accepted inputs are not exact, and a reader who refuses an"
        " entry counts them as divergences.",
        "",
        "## Translators",
        "",
    ]
    head = ["translations run", "translations not run", "inputs run", *cols]
    head += ["translations with a divergence", "published passes with a divergence"]
    lines += _table(
        ["translator", *head],
        [
            [t, *map(_num, nums([at for at in every if at.split("/")[0] == t]))]
            for t in dict.fromkeys(at.split("/")[0] for at in trs if at in every)
        ],
    )
    lines += ["", "## Test cases", ""]
    body = []
    for n, c in report.items():
        own = nums(list(c.trans))[:-1]
        body.append(
            [n, *map(_num, (c.files, len(c.names), len(c.given), *own))],
        )
    head = ["files", "distinct inputs", "given to the translations", *head[:-1]]
    lines += _table(["test case", *head], body)
    lines += ["", "## Divergences", ""]
    body = []
    for n, c in report.items():
        for p, k, says in c.repros:
            where, x, y = p.d.ds[0]
            row = [*p.at.split("/"), str(p.num), _num(len(p.names))]
            dif = [f"{p.d.kind} {where}".rstrip(), _note(n, p.d)]
            row += [", ".join(filter(None, dif)), _cut(_scrub(x)), _cut(_scrub(y))]
            row += [" ".join(_files(c, p)), says if k else f"not confirmed, {says}"]
            body.append(row)
    head = ["translator", "test case", "group", "inputs", "differs", "the C"]
    lines += _table([*head, "the translation", "reproducer", "the runner"], body)
    lines += [
        "",
        "A row a group of a translation's diverging inputs, by what differs first;"
        " both results on its reproducer, cut at",
        f"{_CUT} characters, and what the corpus's runner says of the translation"
        " there.",
    ]
    lines += ["", "## Published passes with a divergence", ""]
    body = []
    for at in trs:
        if at in div and trs[at].passed:
            k = sum(d.cls == "divergence" for d in ran[at])
            g = sum(p.at == at for p, _, _ in repros)
            only = "yes" if at in noted else "no"
            body.append([*at.split("/"), _num(k), str(g), only])
    head = ["translator", "test case", "inputs diverging", "groups"]
    lines += _table([*head, "only unspecified values"], body)
    lines += [
        "",
        "Only unspecified values: every group of the translation differs only in a"
        " value C leaves unspecified, a",
        "NaN's bits or one a clause leaves open, as its note says.",
    ]
    lines += ["", "## Accepted differences", ""]
    body = []
    for at in trs:
        if at not in ran:
            continue
        given = report[at.split("/")[1]].given
        by: dict[str, list[tuple[str, Cmp]]] = {}
        for x, d in zip(given, ran[at]):
            if d.cls == "accepted":
                by.setdefault(d.entry, []).append((x, d))
        for e, xs in by.items():
            x, d = xs[0]
            where, c, t = d.ds[0]
            # of the floats, by their bits
            far = []
            for _, y in xs:
                if y.kind == "tolerance":
                    for _, v, w in y.ds:
                        f = "f" if len(v) == 8 else "d"
                        far.append(abs(_float(f, int(v, 16)) - _float(f, int(w, 16))))
            most = f"{max(far):.3g}" if far else ""
            row = [*at.split("/"), e, _num(len(xs)), x, where]
            body.append([*row, _cut(_scrub(c)), _cut(_scrub(t)), most])
    head = ["translator", "test case", "entry", "inputs", "first", "where", "the C"]
    lines += _table([*head, "the translation", "largest difference"], body)
    lines += [
        "",
        "A row a translation and an entry: its accepted inputs, the first of them, its"
        " first value within the",
        "tolerance or its stream's first line that differs, both sides' exact bits or"
        " text, and the largest absolute",
        "difference of a float.",
        f"Each input is in {_EACH}/<test case>.json with every value that differs.",
    ]
    lines += ["", "## Unjudged differences", ""]
    body = []
    for at in trs:
        if at in unjd:
            k = sum(d.cls == "unjudged" for d in ran[at])
            body.append([*at.split("/"), _num(k), "pass" if trs[at].passed else "fail"])
    lines += _table(["translator", "test case", "inputs not exact", "published"], body)
    lines += [
        "",
        "A row a translation not exact on inputs the semantics gives no verdict on,"
        " rejecting the program or",
        "stopping at a limit: no divergence is counted there, and none is excused."
        f" Each input is in {_EACH}/<test case>.json",
        "with what the compiled C did and the check the gcc sanitizer build names.",
    ]
    lines += ["", "## Undefined inputs", ""]
    body = []
    unj: dict[tuple[str, str], int] = {}
    bad: dict[tuple[str, str], int] = {}
    for n, c in report.items():
        traps: dict[tuple[str, ...], list[str]] = {}
        for k in c.names:
            f = c.found.get(k)
            if f is None:
                continue
            if f.wrong:
                bad[n, f.wrong] = bad.get((n, f.wrong), 0) + 1
            elif f.sem.kind == "undefined":
                traps.setdefault(f.sem[1:4], []).append(k)
            elif f.sem.out is None:
                unj[n, f.sem.says()] = unj.get((n, f.sem.says()), 0) + 1
        for t, xs in traps.items():
            did, check = c.found[xs[0]].did.rsplit("; ", 1)
            body.append([n, *t, _num(len(xs)), xs[0], did, check])
    head = ["test case", "trap", "J.2", "location", "distinct inputs", "first"]
    lines += _table([*head, "what the compiled C did", "sanitizer"], body)
    lines += [
        "",
        "By test case, trap, Annex J.2 entry and location: the distinct inputs, the"
        " first of them and what the",
        "compiled C did there, with the check the gcc sanitizer build names. Each"
        f" input is in {_EACH}/<test case>.json.",
    ]
    lines += ["", "## Unjudged test cases", ""]
    body = [[n, w, _num(x)] for (n, w), x in unj.items()]
    lines += _table(["test case", "verdict", "distinct inputs"], body)
    lines += ["", "## Defects of the semantics", ""]
    why = {e["id"]: e["cause"] for e in _entries(_CAUSES)}
    body = []
    for (n, w), x in bad.items():
        i = causes.get(f"{n}: {w}", "unexplained")
        body.append([n, w, i, why.get(i, ""), _num(x)])
    lines += _table(["test case", "differs", "id", "cause", "distinct inputs"], body)
    lines += ["", "## Translations not run", ""]
    body = [[*at.split("/"), *every[at][:2]] for at in trs if at in every]
    body = [r for r in body if r[2] != "run"]
    lines += _table(["translator", "test case", "outcome", "reason"], body)
    return "\n".join([*lines, ""])


def make_report(
    commits: tuple[str, str],
    trs: dict[str, Trans],
    report: dict[str, Case],
    every: bool,
) -> dict[str, bytes]:
    """The report's files by their paths under bench/battery01: with every the
    markdown, then each test case's and its reproducers. Stops on one of _MB
    bytes or more."""
    pol, causes = read_policy(_POLICY), read_causes(_CAUSES)
    out = {_MD: render(commits, trs, report, pol, causes).encode()} if every else {}
    for n, c in report.items():
        out[f"{_EACH}/{n}.json"] = render_case(n, c, trs, _cols(pol), causes)
        out |= {f"{_REPROS}/{k}": b for k, b in c.made.items()}
    for k, b in out.items():
        if len(b) >= _MB:
            _stop(f"{k}: {len(b)} bytes, not less than {_MB}")
    return out


def _case(k: str) -> str:
    """The test case of a file of the report's."""
    return re.sub(r"-\d+$", "", os.path.splitext(os.path.basename(k))[0])


def _lines(k: str, b: bytes | None) -> list[str]:
    if b is None:
        return []
    if k.endswith(".bin"):
        return [b[i : i + 16].hex() + "\n" for i in range(0, len(b), 16)]
    return b.decode("utf-8").splitlines(True)


def report_files(
    files: dict[str, bytes], check: bool, cases: Collection[str] = ()
) -> bool:
    """Writes the report's files, and removes each under its directories that is
    no longer made, or with check prints how the committed ones differ; whether
    they were the same. With cases, the files of those test cases alone."""
    have = {_MD} if os.path.exists(os.path.join(_OUT, _MD)) else set()
    for d in (_EACH, _REPROS):
        for k in glob.glob("**", root_dir=os.path.join(_OUT, d), recursive=True):
            if os.path.isfile(os.path.join(_OUT, d, k)):
                have.add(f"{d}/{k}")
    if cases:
        have = {k for k in have if _case(k) in cases}
    same = True
    for k in sorted(have | files.keys()):
        p = os.path.join(_OUT, k)
        old = None
        if k in have:
            with open(p, "rb") as f:
                old = f.read()
        new = files.get(k)
        if old == new:
            continue
        same = False
        if check:
            rel = os.path.relpath(p, _ROOT)
            a = rel if old is not None else "/dev/null"
            b = rel + " (regenerated)" if new is not None else "/dev/null"
            diff = difflib.unified_diff(_lines(k, old), _lines(k, new), a, b)
            sys.stdout.writelines(list(diff) or [f"--- {a}\n", f"+++ {b}\n"])
        elif new is None:
            os.remove(p)
        else:
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "wb") as f:
                f.write(new)
    if not check:
        for d, _, _ in os.walk(os.path.join(_OUT, _REPROS), topdown=False):
            if not os.listdir(d):
                os.rmdir(d)
    return same


def main() -> None:
    ap = argparse.ArgumentParser(description="Inputs beyond Battery 01's vectors")
    ap.add_argument("--battery", help="the battery's checkout, not fetched; no report")
    ap.add_argument("--root", help="the translations' checkout, not fetched; no report")
    ap.add_argument(
        "--reduce", action="store_true", help="a reproducer for each divergence group"
    )
    ap.add_argument(
        "--check",
        action="store_true",
        help="write nothing; exit 1, printing a unified diff, where a file of the"
        " report is not what the run gives, is missing or is one too many",
    )
    ap.add_argument(
        "name",
        nargs="*",
        help="<test case> or <translator>/<test case>; with --check test cases",
    )
    a = ap.parse_args()
    given = bool(a.battery or a.root)
    if a.check and (given or any("/" in n for n in a.name)):
        ap.error("--check runs on the fetched checkouts, with test cases named alone")
    # the report, of all or of the test cases named
    out = not given and (a.check or not a.name)
    battery = os.path.abspath(a.battery or _fetch("fetch_battery.sh"))
    libs = find_libs(battery)
    trs: dict[str, Trans] = {}
    root = ""
    # a battery given alone: the c under its runners
    if a.root or not a.battery:
        root = a.root or _fetch("fetch_translations.sh")
        read = read_all(root, battery)
        trs = {f"{t}/{n}": r for t, rs in read.items() for n, r in rs.items()}
    for at in a.name:
        if "/" in at and at not in trs:
            _stop(f"{at}: no such translation")
        if "/" not in at and at not in [x[0] for x in libs]:
            _stop(f"{at}: no such library test case")
    if a.name:
        cases = {at.split("/")[-1] for at in a.name}
        libs = [x for x in libs if x[0] in cases]
        trs = {at: r for at, r in trs.items() if {at, at.split("/")[1]} & {*a.name}}
    unx, report = run_cases(battery, libs, trs, not a.name, a.reduce or out)
    same = True
    if out:
        files = make_report((_commit(battery), _commit(root)), trs, report, not a.name)
        same = report_files(files, a.check, a.name) or not a.check
    for k, why in unx:
        print(f"unexplained: {k}: {why}", file=sys.stderr)
    if unx or not same:
        sys.exit(1)


if __name__ == "__main__":
    main()

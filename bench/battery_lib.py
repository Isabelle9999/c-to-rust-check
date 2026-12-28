"""Battery 01's library programs: a runner's harness read, a vector's state
turned from JSON into text and back, two states compared, and a C driver a
program, checked natively on its vectors, then run under the semantics.

    python3 bench/battery_lib.py [--root DIR] [--check | <test case>...]

Without --root the corpus is fetched by scripts/fetch_battery.sh. Each test
case's C is built by gcc with its driver, bench/battery01/drivers/<test
case>.c or else the one gen_driver writes, and run on each vector not marked
has_ub. Prints on stderr a line a vector that fails or is only within the
tolerance; exits 1 when one fails or a test case has no driver.

With no test case named, all of them run and the results are written to
bench/battery01/lib-results.md; it stops unless the corpus has the pinned
commit's numbers of test cases and has_ub vectors. --check regenerates the
results in memory, without writing, and also exits 1, printing a unified
diff, when they differ from the committed file. With test cases named, a
line each is printed instead.

With neither --root nor a test case named, each vector also runs under the
semantics, as bench/battery.py's do, from the same directory: one not marked
has_ub in defined mode, and again in detection mode when it exits, one
marked in detection mode. It passes when it matches the vector as the gcc
build must and its exit code, stdout and stderr are that build's byte for
byte, so a last bit the tolerance hides is a fail. A vector that fails,
traps or runs out, or is marked has_ub and does not trap, needs an entry in
bench/battery01/lib-causes.json, a divergence that docs/semantics.md's
library subsection names; the command exits 1 when one is unexplained. A
trap located in the driver, in either mode, is unexplained whatever its
entry.

A library program's runner, runner/src/main.rs, declares the state its
vectors hold and the C function it calls, on the corpus's tool cando2.
read_runner reads that declaration by its fixed forms and stops on any
other; the run function's body only when it is one call with plain
arguments, alone or in one of the shapes _RUN has. A struct is the header's
of its name, as the front end reads it.

A driver reads the state's text on stdin, calls the function as the runner's
run does and prints what the function left: its own output, the line
== state, the state's text.

A state's text is one line a field, in the harness's order, its tokens
separated by single spaces: an integer in decimal, a bool 0 or 1, an
enumeration its variant's number from 0, a float its bits, 8 or 16
hexadecimal digits, a CString its byte count then each byte as two
hexadecimal digits, a Vec its count then its elements, an Option 0, or 1
then its value, an array's elements and a struct's fields in order.

In memory a state maps each field to its value: an integer, a bool or an
enumeration an int, a float the int of its bits, a CString bytes, a Vec or
an array a list, an absent Option None, a struct a dict.
"""

from __future__ import annotations

import argparse
import ctypes
import difflib
import glob
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from typing import Any, NamedTuple, NoReturn

from battery import (
    _DOCS,
    _EXPLAIN,
    _KEYS,
    _OUTCOMES,
    _ROOT,
    _build,
    _entry,
    _frac,
    _matches,
    _row,
    _stop,
    _subsection,
    _table,
    load_vector,
    run_vector,
    sections,
    unneeded,
)
from gen_baselines import _BASE_FLAGS, _compile_one, _run_program

_DRIVERS = os.path.join(_ROOT, "bench", "battery01", "drivers")
_FRONT = os.path.join(_ROOT, "frontend", "c_to_json.py")
_OUT = os.path.join(_ROOT, "bench", "battery01", "lib-results.md")
_CAUSES = os.path.join(_ROOT, "bench", "battery01", "lib-causes.json")
_HEAD = "### Battery 01's library vectors"
# six times the longest finishing run; crun's stack ends past 14 million
_FUEL = 1_000_000

_SETS = ("B01_synthetic", "B01_organic")

# each set's test cases, and the has_ub vectors, at the pinned commit
_EXPECT = ((42, 38), 46)

# a type's head and arguments: (scalar,), (Vec, t), (Option, t), ([], t, n),
# (*, t, mut), (struct, name), (enum, name)
Ty = tuple[Any, ...]
Fields = list[tuple[str, Ty]]

# bits, signed; x86-64
_INTS = {
    "c_char": (8, True),
    "c_uchar": (8, False),
    "c_ushort": (16, False),
    "c_int": (32, True),
    "c_uint": (32, False),
    "c_ulonglong": (64, False),
    "i16": (16, True),
    "i32": (32, True),
    "u8": (8, False),
    "u16": (16, False),
    "u32": (32, False),
    "u64": (64, False),
    "usize": (64, False),
}

# struct's format
_FLOATS = {"f32": "f", "c_float": "f", "f64": "d", "c_double": "d"}

# the c type, as the function's header has it
_CTYPES = {
    "c_char": "char",
    "c_uchar": "unsigned char",
    "c_ushort": "unsigned short",
    "c_int": "int",
    "c_uint": "unsigned int",
    "c_ulonglong": "unsigned long long",
    "i16": "short",
    "i32": "int",
    "u8": "unsigned char",
    "u16": "unsigned short",
    "u32": "unsigned int",
    "u64": "unsigned long",
    "usize": "size_t",
    "bool": "_Bool",
    "f32": "float",
    "c_float": "float",
    "f64": "double",
    "c_double": "double",
}

# a run body that is one call, its tokens joined by spaces: before it a vec
# zeroed or a struct built, after it that struct's members copied back
_RUN = re.compile(
    r"(?:self \. (?P<vec>\w+) = vec ! \[ (?P<zero>0(?: \. 0)?) ; "
    r"(?P<p>\( )?self \. (?P<n>\w+) as usize(?(p) \))"
    r"(?P<times> \* [1-9]\d*)?(?P<plus> \+ [1-9]\d*)? \] ; "
    r"|let mut (?P<var>\w+) = (?P<type>\w+) \{ (?P<init>[^{}]*) \} ; )?"
    r"(?P<ret>self \. returns = )?"
    r"unsafe \{ \( \* SYMBOL \) \( (?:(?P<args>.*) )?\) \}(?: ;)?"
    r"(?P<back>(?: self \. \w+ = \w+ \. \w+ ;)*)"
)

# its arguments' forms, each over one field, with the field's types; a second
# group is the type a pointer is cast to
_ARGS = {
    "value": (r"self \. (\w+)", (*_CTYPES, "struct")),
    "string": (
        r"self \. (\w+) \. as_ptr \( \)(?: as \* mut c_char)?",
        ("CString",),
    ),
    "byte": (r"self \. (\w+) \. as_bytes \( \) \[ 0 \] as c_char", ("CString",)),
    "vec": (
        r"util : : vec_as_(?:ptr \( &|mut_ptr \( & mut) self \. (\w+) \)",
        ("Vec",),
    ),
    "array": (
        r"self \. (\w+) \. as_ptr \( \)(?: as \* const (\w+))?"
        r"|self \. (\w+) \. as_mut_ptr \( \)(?: as \* mut (\w+))?",
        ("[]",),
    ),
    "addr": (
        r"&(?: raw)? mut self \. (\w+) as \* mut (\w+)"
        r"|& raw const self \. (\w+) as \* const (\w+)",
        ("[]", "struct"),
    ),
}

_TOK = re.compile(r'\s+|//[^\n]*|/\*.*?\*/|(\w+|"[^"\n]*"|->|[^\s\w])', re.S)


class Call(NamedTuple):
    # whether returns takes its result
    ret: bool
    # each argument's form and field, or built and the struct's variable
    args: list[tuple[str, str]]
    # a vec zeroed before it, and its count in c
    zero: tuple[str, str] | None
    # a struct built before it: its variable, type and members' forms and fields
    built: tuple[str, str, list[tuple[str, str]]] | None
    # the fields set after it, each from a member
    back: list[tuple[str, str]]


class CStruct(NamedTuple):
    # the front end's name, the spelling in c
    tag: str
    ctype: str
    # types as the front end's json
    fields: list[tuple[str, Any]]


class Runner(NamedTuple):
    # the state's
    fields: Fields
    symbol: str
    params: list[Ty]
    ret: Ty | None
    structs: dict[str, Fields]
    # variants in order
    enums: dict[str, list[str]]
    # run's one call; none for any other body
    call: Call | None


def find_libs(root: str) -> list[tuple[str, str, list[str]]]:
    """The library test cases as (name, main.rs, vector files), the synthetic
    then the organic, each in name order."""
    out = []
    for b in _SETS:
        base = os.path.join(root, "Public-Tests", b)
        for n in sorted(os.listdir(base)):
            main = os.path.join(base, n, "runner", "src", "main.rs")
            if os.path.exists(main):
                vs = glob.glob(os.path.join(base, n, "test_vectors", "*.json"))
                out.append((n, main, sorted(vs)))
    return out


def _flat(t: Ty) -> tuple[Ty, int]:
    """An array's innermost type and its count, all dimensions together."""
    n = 1
    while t[0] == "[]":
        t, n = t[1], n * t[2]
    return t, n


def _call(
    body: str, state: dict[str, Ty], alias: dict[str, Ty], structs: dict[str, Fields]
) -> Call | None:
    """A run body's one call."""
    m = _RUN.fullmatch(body)
    if not m or m["ret"] and "returns" not in state:
        return None
    var, made = m["var"], m["type"]

    def points(t: Ty, to: str | None) -> bool:
        # no cast, or one to void or to what t holds
        e = _flat(t)[0]
        if to is None:
            return t[0] != "[]" or t[1] == e
        own = ("struct", to) if to in structs else (to,)
        return to == "c_void" or alias.get(to, own) == e

    def args(text: str) -> list[tuple[str, str]] | None:
        out = []
        for a in text.removesuffix(" ,").split(" , ") if text else []:
            if var and a.replace("& raw", "&") == f"& mut {var} as * mut {made}":
                out.append(("built", var))
                continue
            # at most one, the forms being disjoint
            hit = []
            for form, (pat, heads) in _ARGS.items():
                if f := re.fullmatch(pat, a):
                    x, to = ([g for g in f.groups() if g] + [None])[:2]
                    t = state.get(x, ("",))
                    if t[0] in heads and points(t, to):
                        hit.append((form, x))
            if not hit:
                return None
            out += hit
        return out

    xs = args(m["args"] or "")
    if xs is None:
        return None
    zero = built = None
    if m["vec"]:
        t, n = state.get(m["vec"], ("",)), state.get(m["n"], ("",))
        kinds = _INTS if m["zero"] == "0" else _FLOATS
        if t[0] != "Vec" or t[1][0] not in kinds or n[0] not in _INTS:
            return None
        zero = m["vec"], f"(size_t)s_{m['n']}{m['times'] or ''}{m['plus'] or ''}"
    members = dict(structs.get(made, []))
    if var:
        init = [x.split(" : ", 1) for x in m["init"].removesuffix(" ,").split(" , ")]
        vals = args(" , ".join(x[-1] for x in init))
        if vals is None or [x[0] for x in init] != list(members):
            return None
        if ("built", var) in vals or ("built", var) not in xs:
            return None
        built = var, made, vals
    back = re.findall(r"self \. (\w+) = (\w+) \. (\w+) ;", m["back"])
    for f, v, x in back:
        t = members.get(x, ("",))
        if v != var or t[0] not in _CTYPES or state.get(f) != t:
            return None
    return Call(bool(m["ret"]), xs, zero, built, [(f, x) for f, _, x in back])


def read_runner(path: str, name: str) -> Runner:
    """Test case name's runner; stops on any item, type or syntax outside
    the few the corpus uses."""
    with open(path, encoding="utf-8") as f:
        toks = [m[1] for m in _TOK.finditer(f.read()) if m[1]]
    i = 0
    alias: dict[str, Ty] = {}
    structs: dict[str, Fields] = {}
    enums: dict[str, list[str]] = {}
    # structs outside state_member, pointers allowed
    plain: set[str] = set()
    got: Runner | None = None

    def bad(why: str) -> NoReturn:
        _stop(f"{name}: runner: {why}")

    def opt(*want: str) -> bool:
        nonlocal i
        if toks[i : i + len(want)] != list(want):
            return False
        i += len(want)
        return True

    def match(pat: str, what: str) -> str:
        nonlocal i
        t = toks[i] if i < len(toks) else "end of file"
        if i >= len(toks) or not re.fullmatch(pat, t):
            bad(f"{t} where {what} is due")
        i += 1
        return t

    def take(*want: str) -> None:
        for w in want:
            match(re.escape(w), w)

    def ident() -> str:
        return match(r"[A-Za-z_]\w*", "a name")

    def ty(ptr: bool) -> Ty:
        if opt("["):
            t = ty(ptr)
            take(";")
            n = int(match("[1-9][0-9]*", "a length"))
            take("]")
            return "[]", t, n
        if ptr and opt("*"):
            mut = opt("mut")
            if not mut:
                take("const")
            return "*", ("c_void",) if opt("c_void") else ty(ptr), mut
        n = ident()
        if not ptr and n in ("Vec", "Option"):
            take("<")
            t = ty(ptr)
            take(">")
            return n, t
        if n in alias:
            return alias[n]
        if n in structs and (ptr or n not in plain):
            return "struct", n
        if n in enums:
            return "enum", n
        if n in _INTS or n in _FLOATS or n == "bool" or not ptr and n == "CString":
            return (n,)
        bad(f"unknown type {n}")

    def fields(ptr: bool) -> Fields:
        out: Fields = []
        take("{")
        while not opt("}"):
            if ptr:
                opt("pub")
            f = ident()
            take(":")
            out.append((f, ty(ptr)))
            if not opt(","):
                take("}")
                break
        return out

    def string() -> str:
        return match('".+"', "a string")[1:-1]

    def harness() -> Runner:
        take("state", ":")
        state = fields(False)
        take(",")
        if opt("library", ":"):
            string()
            take(",", "symbol", ":")
            symbol = string()
            take(",")
        elif name.endswith("_lib"):
            symbol = name.removesuffix("_lib")
        else:
            bad("no symbol")
        take("signature", ":", "unsafe", "extern", '"C"', "fn", "(")
        params = []
        while not opt(")"):
            params.append(ty(True))
            if not opt(","):
                take(")")
                break
        ret = ty(True) if opt("->") else None
        take(",", "fn", "run", "(", "&", "mut", "self", ")", "{")
        start = i
        depth = 1
        while depth:
            t = match(".+", "}")
            depth += (t == "{") - (t == "}")
        call = _call(" ".join(toks[start : i - 1]), dict(state), alias, structs)
        take("}")
        return Runner(state, symbol, params, ret, structs, enums, call)

    opt("#", "!", "[", "cfg_attr", "(", "fuzzing", ",", "no_main", ")", "]")
    while i < len(toks):
        if opt("use"):
            while not opt(";"):
                match(".+", ";")
        elif opt("type"):
            n = ident()
            take("=")
            alias[n] = ty(False)
            take(";")
        elif opt("state_member", "!", "{"):
            opt("#", "[", "derive", "(", "Copy", ")", "]")
            if opt("enum"):
                n = ident()
                take("{")
                enums[n] = []
                while not opt("}"):
                    enums[n].append(ident())
                    if not opt(","):
                        take("}")
                        break
            else:
                take("struct")
                n = ident()
                structs[n] = fields(False)
            take("}")
        elif opt("#", "[", "repr", "(", "C", ")", "]"):
            opt("#", "[", "derive", "(", "Clone", ")", "]")
            opt("pub")
            take("struct")
            n = ident()
            plain.add(n)
            # a pointer to itself
            structs[n] = []
            structs[n] = fields(True)
        elif got is None and opt("harness", "!", "{"):
            got = harness()
        else:
            bad(f"unknown item {toks[i]}")
    if got is None:
        bad("no harness")
    return got


def _int(s: str) -> int | Decimal:
    # a float's -0 keeps its sign
    return Decimal(s) if s == "-0" else int(s)


def load_lib_vector(path: str, name: str) -> dict:
    """load_vector's fields, an absent stdout or stderr the empty one as
    cando2 has it, with lib_state_in and lib_state_out, their JSON with
    exact decimals; the second None only when marked has_ub."""
    v = load_vector(path, name, keys=_KEYS | {"lib_state_in", "lib_state_out"})
    for k in ("stdin", "argv", "env"):
        if v[k]:
            _stop(f"{name}: {k} in a library vector")
    for k in ("stdout", "stderr"):
        v[k] = v[k] or (False, "")
    with open(path, encoding="utf-8") as f:
        raw = json.load(f, parse_float=Decimal, parse_int=_int)
    for k in ("lib_state_in", "lib_state_out"):
        v[k] = raw.get(k)
        if v[k] is None and not (k == "lib_state_out" and v["ub"]):
            _stop(f"{name}: no {k}")
    return v


def _ranged(k: str, x: int) -> bool:
    bits, signed = _INTS[k]
    lo = -(1 << bits - 1) if signed else 0
    return lo <= x < lo + (1 << bits)


def _float(fmt: str, bits: int) -> float:
    return struct.unpack(f">{fmt}", bits.to_bytes(struct.calcsize(fmt), "big"))[0]


def _bits(fmt: str, x: int | float | Decimal) -> int | None:
    """x rounded once, to nearest even; None when not finite."""
    q = Decimal(x)
    d = float(q)
    if not math.isfinite(d):
        return None
    if fmt == "f":
        # inexact to the odd neighbor, so the second rounding is the only one
        if Decimal(d) != q and not struct.pack(">d", d)[7] & 1:
            d = math.nextafter(d, math.inf if q > Decimal(d) else -math.inf)
        d = ctypes.c_float(d).value
        if math.isinf(d):
            return None
    return int.from_bytes(struct.pack(f">{fmt}", d), "big")


def read_json(r: Runner, state: object, name: str) -> dict[str, Any]:
    """A JSON state's values; name is the test case and vector a refusal
    gives before the field's path."""

    def fields(fs: Fields, x: object, at: str) -> dict[str, Any]:
        if not isinstance(x, dict):
            _stop(f"{name}: {at or 'state'}: {x!r} is not an object")
        pre = f"{at}." if at else ""
        for k in x:
            if k not in dict(fs):
                _stop(f"{name}: {pre}{k}: unknown field")
        for k, _ in fs:
            if k not in x:
                _stop(f"{name}: {pre}{k}: missing")
        return {k: value(t, x[k], pre + k) for k, t in fs}

    def value(t: Ty, x: Any, at: str) -> Any:
        def bad(what: str) -> NoReturn:
            _stop(f"{name}: {at}: {x!r} is not {what}")

        k = t[0]
        if k in _INTS:
            # a bool is an int
            if type(x) is not int or not _ranged(k, x):
                bad(f"in {k}'s range")
            return x
        if k in _FLOATS:
            num = isinstance(x, (int, float, Decimal)) and not isinstance(x, bool)
            b = _bits(_FLOATS[k], x) if num else None
            if b is None:
                bad(f"in {k}'s range")
            return b
        if k == "bool":
            if not isinstance(x, bool):
                bad("a bool")
            return int(x)
        if k == "CString":
            # a string, or its bytes' numbers, as cando2 writes it
            if not isinstance(x, (str, list)) or any(isinstance(c, bool) for c in x):
                bad("a string's bytes")
            try:
                b = x.encode() if isinstance(x, str) else bytes(x)
            except (TypeError, ValueError):
                bad("a string's bytes")
            if 0 in b:
                bad("without a zero byte")
            return b
        if k == "Option":
            return None if x is None else value(t[1], x, at)
        if k == "enum":
            if x not in r.enums[t[1]]:
                bad(f"a variant of {t[1]}")
            return r.enums[t[1]].index(x)
        if k == "struct":
            return fields(r.structs[t[1]], x, at)
        if not isinstance(x, list) or k == "[]" and len(x) != t[2]:
            bad(f"{t[2]} elements" if k == "[]" else "an array")
        return [value(t[1], e, f"{at}[{j}]") for j, e in enumerate(x)]

    return fields(r.fields, state, "")


def write_json(r: Runner, vals: dict[str, Any], name: str) -> dict[str, Any]:
    """A state's JSON, as cando2 writes it but for a nan or an infinity,
    which it writes null and here stops."""

    def value(t: Ty, v: Any, at: str) -> Any:
        k = t[0]
        if k in _FLOATS:
            x = _float(_FLOATS[k], v)
            if not math.isfinite(x):
                _stop(f"{name}: {at}: {x} has no JSON number")
            return x
        if k == "bool":
            return bool(v)
        if k == "CString":
            return list(v)
        if k == "Option":
            return None if v is None else value(t[1], v, at)
        if k == "enum":
            return r.enums[t[1]][v]
        if k == "struct":
            return {f: value(u, v[f], f"{at}.{f}") for f, u in r.structs[t[1]]}
        if k in ("Vec", "[]"):
            return [value(t[1], e, f"{at}[{j}]") for j, e in enumerate(v)]
        return v

    return {f: value(t, vals[f], f) for f, t in r.fields}


def _text(r: Runner, t: Ty, v: Any) -> str:
    """A value's tokens."""
    k = t[0]
    if k in _FLOATS:
        return f"{v:0{2 * struct.calcsize(_FLOATS[k])}x}"
    if k == "CString":
        return " ".join([str(len(v)), *(f"{c:02x}" for c in v)])
    if k == "Option":
        return "0" if v is None else f"1 {_text(r, t[1], v)}"
    if k == "struct":
        return " ".join(_text(r, u, v[f]) for f, u in r.structs[t[1]])
    if k in ("Vec", "[]"):
        n = [str(len(v))] if k == "Vec" else []
        return " ".join(n + [_text(r, t[1], e) for e in v])
    return str(v)


def write_text(r: Runner, vals: dict[str, Any]) -> str:
    """A state's text."""
    return "".join(f"{_text(r, t, vals[f])}\n" for f, t in r.fields)


def read_text(r: Runner, text: str, name: str) -> dict[str, Any]:
    """A state's text's values; name as read_json's."""

    def value(t: Ty, toks: Iterator[str], at: str) -> Any:
        def tok(pat: str, what: str) -> str:
            s = next(toks, None)
            if s is None:
                _stop(f"{name}: {at}: no token where {what} is due")
            if not re.fullmatch(pat, s):
                _stop(f"{name}: {at}: {s!r} is not {what}")
            return s

        def num(what: str) -> int:
            return int(tok("0|-?[1-9][0-9]{0,19}", what))

        def count() -> int:
            return int(tok("0|[1-9][0-9]{0,19}", "a count"))

        k = t[0]
        if k in _INTS:
            x = num(f"a {k}")
            if not _ranged(k, x):
                _stop(f"{name}: {at}: {x} is not in {k}'s range")
            return x
        if k in _FLOATS:
            n = 2 * struct.calcsize(_FLOATS[k])
            return int(tok(f"[0-9a-f]{{{n}}}", f"{n} hexadecimal digits"), 16)
        if k == "bool":
            return int(tok("[01]", "0 or 1"))
        if k == "CString":
            two = "(?!00)[0-9a-f]{2}", "a nonzero byte"
            return bytes(int(tok(*two), 16) for _ in range(count()))
        if k == "Option":
            return value(t[1], toks, at) if tok("[01]", "0 or 1") == "1" else None
        if k == "enum":
            x = num(f"a {t[1]}")
            if not 0 <= x < len(r.enums[t[1]]):
                _stop(f"{name}: {at}: {x} is not a variant of {t[1]}")
            return x
        if k == "struct":
            return {f: value(u, toks, f"{at}.{f}") for f, u in r.structs[t[1]]}
        n = t[2] if k == "[]" else count()
        return [value(t[1], toks, f"{at}[{j}]") for j in range(n)]

    lines = text.split("\n")
    if lines.pop():
        _stop(f"{name}: state: no final newline")
    if len(lines) > len(r.fields):
        _stop(f"{name}: state: {len(lines)} lines, not {len(r.fields)}")
    out = {}
    for j, (f, t) in enumerate(r.fields):
        if j == len(lines):
            _stop(f"{name}: {f}: missing")
        toks = iter(lines[j].split(" "))
        out[f] = value(t, toks, f)
        for s in toks:
            _stop(f"{name}: {f}: extra token {s!r}")
    return out


# what cando2 allows two floats to differ by
_EPS = 1e-6


def _close(fmt: str, a: int, b: int, top: bool, eps: float | None = _EPS) -> bool:
    """Whether cando2 takes two floats as equal. tools/cando2/src/approx_eq.rs
    compares with Relative::default().epsilon(1e-6), and src/lib.rs's eq
    calls it only on a field whose own type is a float: equal, or neither
    infinite and the difference, rounded to the type, at most 1e-6 itself or
    the type's machine epsilon times the larger. A float inside a Vec, an
    Option, an array or a struct is compared by ==. No nan is equal. eps is
    that 1e-6; without one no two different bit patterns are equal."""
    if eps is None:
        return False
    x, y = _float(fmt, a), _float(fmt, b)
    if x == y:
        return True
    if not top or math.isinf(x) or math.isinf(y):
        return False

    def rnd(v: float) -> float:
        return ctypes.c_float(v).value if fmt == "f" else v

    d = rnd(abs(x - y))
    ulp = 2.0 ** (-23 if fmt == "f" else -52)
    return d <= rnd(eps) or d <= rnd(max(abs(x), abs(y)) * ulp)


def compare(
    r: Runner, want: dict[str, Any], got: dict[str, Any], *, eps: float | None = _EPS
) -> tuple[str, list[tuple[str, str, str]]]:
    """exact, every bit equal; tolerance, only floats differ, each as _close
    takes it with eps, with each one's path and both values' bits; differs, with the
    first other difference's path and both values' text."""

    def diffs(t: Ty, a: Any, b: Any, at: str) -> Iterator[tuple[str, Ty, Any, Any]]:
        k = t[0]
        if a == b:
            return
        if k == "struct":
            for f, u in r.structs[t[1]]:
                yield from diffs(u, a[f], b[f], f"{at}.{f}")
        elif k in ("Vec", "[]") and len(a) == len(b):
            for j, (x, y) in enumerate(zip(a, b)):
                yield from diffs(t[1], x, y, f"{at}[{j}]")
        elif k == "Option" and a is not None and b is not None:
            yield from diffs(t[1], a, b, at)
        else:
            yield at, t, a, b

    near = []
    for f, top in r.fields:
        for at, t, a, b in diffs(top, want[f], got[f], f):
            d = at, _text(r, t, a), _text(r, t, b)
            fmt = _FLOATS.get(t[0])
            if not fmt or not _close(fmt, a, b, top[0] in _FLOATS, eps):
                return "differs", [d]
            near.append(d)
    return ("tolerance" if near else "exact"), near


# a vector's file, its outcome, what differs, and each value within the
# tolerance as its path, the run's bits and the vector's
Row = tuple[str, str, list[str], list[list[str]]]

# a run's exit code, stdout, stderr and whether it timed out
Run = tuple[int, bytes, bytes, bool]

# a vector's outcomes, as printed
_KINDS = {
    "exact": "exact",
    "tolerance": "within tolerance",
    "fails": "failing",
    "has_ub": "has_ub not run",
}

# a driver's helpers, each after those it calls
_HELPERS = {
    "rd_int": """\
static long long rd_int(void) {
    long long x;
    if (scanf("%lld", &x) != 1) exit(2);
    return x;
}
""",
    "rd_uint": """\
static unsigned long long rd_uint(void) {
    unsigned long long x;
    if (scanf("%llu", &x) != 1) exit(2);
    return x;
}
""",
    "rd_hex": """\
static unsigned long long rd_hex(void) {
    unsigned long long x;
    if (scanf("%llx", &x) != 1) exit(2);
    return x;
}
""",
    "rd_f32": """\
static void rd_f32(float *p) {
    unsigned int b = (unsigned int)rd_hex();
    float x;
    memcpy(&x, &b, sizeof x);
    *p = x;
}
""",
    "rd_f64": """\
static void rd_f64(double *p) {
    unsigned long long b = rd_hex();
    double x;
    memcpy(&x, &b, sizeof x);
    *p = x;
}
""",
    "wr_f32": """\
static void wr_f32(const float *p) {
    unsigned int b;
    memcpy(&b, p, sizeof b);
    printf("%08x", b);
}
""",
    "wr_f64": """\
static void wr_f64(const double *p) {
    unsigned long long b;
    memcpy(&b, p, sizeof b);
    printf("%016llx", b);
}
""",
    "new_buf": """\
static void *new_buf(size_t n) {
    void *p = malloc(n);
    if (!p) exit(2);
    return p;
}
""",
    "rd_str": """\
static char *rd_str(size_t *n) {
    *n = rd_uint();
    char *s = new_buf(*n + 1);
    for (size_t i = 0; i < *n; i++) s[i] = (char)rd_hex();
    s[*n] = 0;
    return s;
}
""",
    "wr_str": """\
static void wr_str(const char *s, size_t n) {
    printf("%zu", n);
    for (size_t i = 0; i < n; i++) printf(" %02x", (unsigned char)s[i]);
}
""",
}


def _key(s: str) -> str:
    # ImaInfo and ima_info
    return s.replace("_", "").lower()


def read_structs(r: Runner, main: str, name: str) -> dict[str, CStruct]:
    """The structs the headers of test case name declare, as the front end
    reads them, by _key of the tag, or of the typedef name of one with none;
    none read when r, its runner, has no call or no struct."""
    out: dict[str, CStruct] = {}
    inc = os.path.join(os.path.dirname(main), "..", "..", "test_case", "include")
    for h in sorted(glob.glob(os.path.join(inc, "*.h"))):
        if not (r.call and r.structs):
            break
        p = subprocess.run([sys.executable, _FRONT, h], capture_output=True, text=True)
        if p.returncode != 0:
            _stop(f"{name}: {os.path.basename(h)}: {p.stderr.strip()}")
        structs = json.loads(p.stdout).get("structs", [])
        with open(h, encoding="utf-8") as fh:
            text = " ".join(m[1] for m in _TOK.finditer(fh.read()) if m[1])
        # the front end numbers the tags it makes in order
        anon = [s["name"] for s in structs if s["name"].startswith("__anon")]
        names = re.findall(r"\btypedef struct \{ [^{}]* \} (\w+) ;", text)
        typedef = dict(zip(anon, names)) if len(anon) == len(names) else {}
        for s in structs:
            tag = s["name"]
            # no union, packed struct or bit-field
            plain = s.keys() == {"name", "fields"} and all(
                f.keys() == {"name", "type"} for f in s["fields"]
            )
            if plain and (tag in typedef or tag not in anon):
                fs = [(f["name"], f["type"]) for f in s["fields"]]
                c = typedef.get(tag, f"struct {tag}")
                out[_key(typedef.get(tag, tag))] = CStruct(tag, c, fs)
    return out


def _size(e: dict[str, Any]) -> float:
    """An array length's value; a nan, equal to no count, for an expression
    of anything but +, * and constants."""
    if e["kind"] == "intlit":
        return e["value"]
    if e["kind"] != "binop" or e["op"] not in ("+", "*"):
        return math.nan
    a, b = _size(e["l"]), _size(e["r"])
    return a + b if e["op"] == "+" else a * b


def differs(r: Runner, cs: dict[str, CStruct]) -> str | None:
    """The first of the runner's structs that is not the header's of its
    name: the same fields, by _key, in the same order, each of the same type,
    an array's dimensions taken together."""

    def same(t: Ty, u: Any) -> bool:
        if isinstance(u, str):
            u = {"type": u}
        if t[0] == "*":
            return "ptr" in u and same(t[1], u["ptr"])
        if t[0] == "[]":
            e, n = _flat(t)
            return "array" in u and _size(u["len"]) == n and same(e, u["array"])
        if t[0] == "struct":
            c = cs.get(_key(t[1]))
            return c is not None and u.get("struct") == c.tag
        # unsigned long long is ullong there
        k = _CTYPES.get(t[0], "").replace("long long", "llong")
        return u.get("type") == k.replace("unsigned ", "u").replace("_B", "b")

    for s, fs in r.structs.items():
        c = cs.get(_key(s))
        if (
            c is None
            or [_key(f) for f, _ in fs] != [_key(f) for f, _ in c.fields]
            or not all(same(t, u) for (_, t), (_, u) in zip(fs, c.fields))
        ):
            return s
    return None


def gen_driver(
    r: Runner, runner: str, headers: list[str], cs: dict[str, CStruct] | None = None
) -> str | None:
    """The C driver of the program whose runner r is, runner its path in the
    corpus, headers the test case's own and cs their structs; None when run
    is not one call, a struct is not the header's, or a field is not a
    scalar, a CString, a Vec of scalars, or, when run uses it, a struct or an
    array of scalars or structs."""
    cs = cs or {}
    if r.call is None or differs(r, cs):
        return None
    ret, args, zero, built, back = r.call
    forms = args + (built[2] if built else [])
    used = {f for _, f in forms} | ({"returns"} if ret else set())
    state = dict(r.fields)

    def rd(k: str, x: str) -> str:
        if k in _FLOATS:
            return f"rd_f{8 * struct.calcsize(_FLOATS[k])}(&{x});"
        h = "rd_int" if k in _INTS and _INTS[k][1] else "rd_uint"
        return f"{x} = ({_CTYPES[k]}){h}();"

    def wr(k: str, x: str) -> str:
        if k in _FLOATS:
            return f"wr_f{8 * struct.calcsize(_FLOATS[k])}(&{x});"
        if k in _INTS and _INTS[k][1]:
            return f'printf("%lld", (long long){x});'
        return f'printf("%llu", (unsigned long long){x});'

    def each(t: Ty, x: str, put: bool, i: str = "i") -> list[str]:
        # x's values read or printed in order, i the next counter
        if t[0] == "struct":
            out: list[str] = []
            for (_, u), (f, _) in zip(r.structs[t[1]], cs[_key(t[1])].fields):
                out += ['printf(" ");'] if put and out else []
                out += each(u, f"{x}.{f}", put, i)
            return out
        if t[0] == "[]":
            e, n = _flat(t)
            body = [f'if ({i}) printf(" ");'] if put else []
            body += each(e, f"{x}[{i}]", put, chr(ord(i) + 1))
            loop = f"for (size_t {i} = 0; {i} < {n}; {i}++) {{"
            return [loop, *(f"    {ln}" for ln in body), "}"]
        return [(wr if put else rd)(t[0], x)]

    def val(form: str, f: str) -> str:
        if form == "built":
            return f"&l_{f}"
        if form == "byte":
            return f"s_{f}[0]"
        if form == "addr" and state[f][0] == "struct":
            return f"&s_{f}"
        return f"s_{f}"

    get: list[str] = []
    put: list[str] = []
    free: list[str] = []
    for f, t in r.fields:
        k, x, n = t[0], f"s_{f}", f"n_{f}"
        if k in _CTYPES:
            get += [f"{_CTYPES[k]} {x};", rd(k, x)]
            put += [wr(k, x)]
        elif k == "CString":
            get += [f"size_t {n};", f"char *{x} = rd_str(&{n});"]
            put += [f"wr_str({x}, {n});"]
            free += [f"free({x});"]
        elif k == "Vec" and t[1][0] in _CTYPES:
            e, c = t[1][0], _CTYPES[t[1][0]]
            loop = f"for (size_t i = 0; i < {n}; i++)"
            get += [
                f"size_t {n} = rd_uint();",
                # null when empty, as cando2
                f"{c} *{x} = {n} ? new_buf({n} * sizeof({c})) : NULL;",
                f"{loop} {rd(e, f'{x}[i]')}",
            ]
            put += [
                f'printf("%zu", {n});',
                f"{loop} {{",
                '    printf(" ");',
                f"    {wr(e, f'{x}[i]')}",
                "}",
            ]
            free += [f"free({x});"]
        elif f in used and _flat(t)[0][0] in (*_CTYPES, "struct"):
            # one dimension, as a pointer to its first element sees it
            e, size = _flat(t)
            c = cs[_key(e[1])].ctype if e[0] == "struct" else _CTYPES[e[0]]
            get += [f"{c} {x}[{size}];" if k == "[]" else f"{c} {x};"]
            get += each(t, x, False)
            put += each(t, x, True)
        else:
            return None
        put += ['printf("\\n");']
    # the runner panics on an empty string's first byte
    get += [f"if (!n_{f}) exit(2);" for form, f in forms if form == "byte"]
    if zero:
        f, n = zero
        get += [
            f"free(s_{f});",
            f"n_{f} = {n};",
            f"s_{f} = n_{f} ? calloc(n_{f}, sizeof *s_{f}) : NULL;",
            f"if (n_{f} && !s_{f}) exit(2);",
        ]
    call = [f"{'s_returns = ' * ret}{r.symbol}({', '.join(val(*a) for a in args)});"]
    if built:
        v, made, vals = built
        c = cs[_key(made)]
        names = [f"l_{v}.{m}" for m, _ in c.fields]
        get += [f"{c.ctype} l_{v};"]
        get += [f"{m} = {val(*x)};" for m, x in zip(names, vals)]
        at = dict(zip(dict(r.structs[made]), names))
        call += [f"s_{f} = {at[m]};" for f, m in back]
    call += ['printf("== state\\n");']
    body = "".join(f"    {ln}\n" for ln in get + call + put + free + ["return 0;"])
    out = f"int main(void) {{\n{body}}}\n"
    for h, src in reversed(_HELPERS.items()):
        if re.search(rf"\b{h}\(", out):
            out = f"{src}\n{out}"
    incs = "".join(f'#include "{h}"\n' for h in headers)
    return (
        f"/* mirrors {runner} */\n"
        "#include <stdio.h>\n"
        "#include <stdlib.h>\n"
        "#include <string.h>\n"
        f"\n{incs}\n{out}"
    )


def check_drivers(root: str) -> None:
    """Stops on a committed driver that no test case needs."""
    mains = {n: main for n, main, _ in find_libs(root)}
    for f in sorted(os.listdir(_DRIVERS)):
        n = f.removesuffix(".c")
        if n == f or n not in mains:
            _stop(f"{f}: a driver for no library test case")
        r = read_runner(mains[n], n)
        if gen_driver(r, "", [], read_structs(r, mains[n], n)) is not None:
            _stop(f"{f}: a driver for a run that is a direct call")


def build_lib(root: str, name: str, main: str, td: str) -> str:
    """Test case name's C and its driver, main.c, in td/src, one flat
    directory, built by gcc; returns the program's path."""
    src, exe = os.path.join(td, "src"), os.path.join(td, "gcc", "driver")
    os.makedirs(src)
    os.makedirs(os.path.dirname(exe))
    case = os.path.join(os.path.dirname(main), "..", "..", "test_case")
    seen = {"main.c": "the driver"}
    headers = []
    for d in ("src", "include"):
        at = os.path.join(case, d)
        for f in sorted(os.listdir(at)) if os.path.isdir(at) else []:
            if f in seen:
                _stop(f"{name}: two files named {f}, in {seen[f]} and {d}")
            seen[f] = d
            if not os.path.isfile(os.path.join(at, f)):
                _stop(f"{name}: {d}/{f} is not a file")
            shutil.copyfile(os.path.join(at, f), os.path.join(src, f))
            if d == "include" and f.endswith(".h"):
                headers.append(f)
    own = os.path.join(_DRIVERS, f"{name}.c")
    if os.path.exists(own):
        with open(own, encoding="utf-8") as fh:
            text = fh.read()
    else:
        r = read_runner(main, name)
        cs = read_structs(r, main, name)
        text = gen_driver(r, os.path.relpath(main, root), headers, cs)
        if text is None:
            s = r.call and differs(r, cs)
            why = f"struct {s} is not the header's" if s else "run is not a direct call"
            _stop(f"{name}: no driver, and {why}")
    with open(os.path.join(src, "main.c"), "w", encoding="utf-8") as fh:
        fh.write(text)
    # no -Werror, as battery.py's builds
    flags = [f for f in _BASE_FLAGS if f != "-Werror"] + ["-I", src]
    try:
        _compile_one("gcc", flags, sorted(glob.glob(os.path.join(src, "*.c"))), exe)
    except RuntimeError as e:
        _stop(f"{name}: {e}")
    return exe


def split_state(out: bytes) -> tuple[bytes, str | None]:
    """A driver's stdout as the function's own output and the state's text,
    None when the driver did not reach it."""
    own, sep, state = out.rpartition(b"== state\n")
    return (own, state.decode("ascii", "replace")) if sep else (out, None)


def check_vector(r: Runner, v: dict, name: str, run: Run) -> Row:
    """One vector's run of the driver: exact, tolerance or fails, with what
    differs, the run's value before the vector's."""
    vec = name.rpartition("/")[2]
    want = read_json(r, v["lib_state_out"], name)
    rc, out, err, to = run
    if to:
        return vec, "fails", ["the run times out"], []
    own, state = split_state(out)
    bad = []
    if rc != v["rc"]:
        bad.append(f"rc {rc} not {v['rc']}")
    if not _matches(v["stdout"], own):
        bad.append("stdout")
    if not _matches(v["stderr"], err):
        bad.append("stderr")
    if state is None:
        return vec, "fails", bad + ["no == state line"], []
    try:
        kind, ds = compare(r, want, read_text(r, state, name))
    except SystemExit as e:
        # a zero byte written into a string
        return vec, "fails", bad + [str(e)], []
    diff = [f"{at}: {b} not {a}" for at, a, b in ds]
    if bad or kind == "differs":
        return vec, "fails", bad + diff, []
    return vec, kind, diff, [[at, b, a] for at, a, b in ds]


def sem_diffs(r: Runner, v: dict, name: str, sem: Run, gcc: Run) -> list[str]:
    """What keeps the semantics' run of a vector from passing: what fails
    the native check, then what is not the gcc build's, byte for byte."""
    _, kind, diff, _ = check_vector(r, v, name, sem)
    out = diff if kind == "fails" else []
    if gcc[3]:
        return [*out, "gcc's run times out"]
    if sem[0] != gcc[0]:
        out.append(f"rc {sem[0]} not gcc's {gcc[0]}")
    (own, state), (gown, gstate) = split_state(sem[1]), split_state(gcc[1])
    if own != gown:
        out.append("stdout not gcc's")
    if sem[2] != gcc[2]:
        out.append("stderr not gcc's")
    if state != gstate:
        try:
            a, b = (read_text(r, x or "", name) for x in (gstate, state))
            out += [f"{at}: {y} not gcc's {x}" for at, x, y in compare(r, a, b)[1]]
        except SystemExit:
            out.append("state not gcc's")
    return out


def run_lib(
    root: str, name: str, main: str, vs: list[str], fuel: int | None
) -> tuple[list[Row], list[dict]]:
    """Each vector of a test case natively, a has_ub one not run, then, when
    fuel is given, each one's row under the semantics, as run_battery's."""
    r = read_runner(main, name)
    rows: list[Row] = []
    sem = [] if vs or fuel is None else [_row(name, "", None)]
    rej = None
    with tempfile.TemporaryDirectory() as td:
        exe = build_lib(root, name, main, td)
        for p in vs:
            f = os.path.basename(p)
            at = f"{name}/{f}"
            v = load_lib_vector(p, at)
            v["stdin"] = write_text(r, read_json(r, v["lib_state_in"], at))
            gcc = None if v["ub"] else _run_program(exe, [], v["stdin"])
            rows.append(check_vector(r, v, at, gcc) if gcc else (f, "has_ub", [], []))
            if fuel is None:
                continue

            def diffs(
                rep: dict, v: dict = v, at: str = at, gcc: Run | None = gcc
            ) -> list[str]:
                run = rep["status"] & 255, rep["stdout"], rep["stderr"], False
                return sem_diffs(r, v, at, run, gcc) if gcc else []

            sem.append(_row(name, f, v))
            rej = run_vector(sem[-1], os.path.join(td, "src"), v, fuel, rej, diffs)
    return rows, sem


def explain(rows: list[dict], causes: str, docs: str) -> list[list[str]]:
    """battery.py's explain, for the rows of library vectors: needed by one
    not marked has_ub that fails, traps or runs out, and by one marked that
    does not trap; always a divergence, its paragraph in the library
    vectors' subsection. No entry explains a trap or a rejection in the
    driver, main.c."""
    with open(causes, encoding="utf-8") as f:
        cs = {k: _entry(k, e, causes) for k, e in json.load(f).items()}
    sub = _subsection(docs, _HEAD)
    unx = []
    done = set()
    for r in rows:
        # build_lib refuses a test case's own main.c
        drv = "trap" if r["loc"].startswith("main.c:") else ""
        if r["at"].startswith("main.c:"):
            drv = "rejected"
        need = r["outcome"] in _EXPLAIN or r["outcome"] == "has_ub" and not r["j2"]
        if not (drv or need):
            continue
        k = f"{r['case']}/{r['vec']}"
        done.add(k)
        e = cs.get(k)
        if drv:
            why = f"{drv} in the driver"
        elif e is None:
            why = "no entry"
        elif e["kind"] != "divergence":
            why = f"entry {e['kind']}, not divergence"
        elif not re.search(rf"^\*\*{e['id']}\.\*\*", sub, re.M):
            why = f"no {e['id']} paragraph in docs/semantics.md"
        else:
            r["expl"] = f"divergence {e['id']}: {e['cause']}"
            continue
        r["expl"] = "unexplained"
        unx.append([r["case"], r["vec"], r["outcome"], why])
    return sorted(unx + unneeded(rows, set(cs) - done))


def _count(rows: list[Row]) -> dict[str, int]:
    return {k: sum(r[1] == k for r in rows) for k in _KINDS}


def render(
    cases: list[tuple[str, str, list[Row]]],
    commit: str,
    sem: tuple[int, list[dict], list[list[str]]] | None = None,
) -> str:
    """The results as Markdown, from each test case's name, set and rows,
    and the semantics' fuel, rows and unexplained when it ran."""
    rows = [(n, *r) for n, _, rs in cases for r in rs]
    num = _count([r for _, _, rs in cases for r in rs])
    ran = len(rows) - num["has_ub"]
    lines = [
        "# Battery 01 of the public test corpus: library vectors"
        + ("" if sem else ", natively"),
        "",
        f"commit: {commit}",
        "",
        "## Summary",
        "",
        f"- test cases: {len(cases)}",
        f"- vectors: {len(rows)}",
        f"- has_ub vectors, not run: {num['has_ub']}",
    ]
    kinds = [k for k in _KINDS if k != "has_ub"]
    lines += [f"- {_KINDS[k]}: {_frac(num[k], ran)}" for k in kinds]
    lines += ["", "## Test cases", ""]
    body = []
    for n, b, rs in cases:
        own = os.path.exists(os.path.join(_DRIVERS, f"{n}.c"))
        c = _count(rs)
        body.append([n, b, "hand-written" if own else "generated", str(len(rs))])
        body[-1] += [str(c[k]) for k in ["has_ub", *kinds]]
    head = ["test case", "set", "driver", "vectors", "has_ub"]
    lines += _table(head + [_KINDS[k] for k in kinds], body)
    lines += ["", "## Within tolerance, not exact", ""]
    lines += _table(
        ["test case", "vector", "field", "gcc build's bits", "vector's bits"],
        [[n, f, *x] for n, f, _, _, near in rows for x in near],
    )
    if num["fails"]:
        lines += ["", "## Failing", ""]
        lines += _table(
            ["test case", "vector", "what differs"],
            [[n, f, "; ".join(why)] for n, f, k, why, _ in rows if k == "fails"],
        )
    if not sem:
        return "\n".join([*lines, ""])
    fuel, srows, unx = sem
    marked = sum(r["unmarked"] for r in srows)
    lines += ["", "## Under the semantics", "", f"fuel: {fuel}", ""]
    lines += [f"- unmarked UB: {marked}"]
    # passes that trap in detection mode
    both = sum(r["unmarked"] and r["outcome"] == "pass" for r in srows)
    lines += [f"- pass, unmarked UB in detection mode: {both}"]
    outs = [o for o in _OUTCOMES if o != "unsupported (env)"]
    return "\n".join(lines + sections(srows, unx, outs))


def run_libs(
    root: str, commit: str, names: list[str], check: bool, fuel: int | None
) -> bool:
    """The test cases named, or all of them, their results then written or,
    with check, compared with the committed file; natively, and under the
    semantics too when fuel is given. False when a vector fails natively or
    is unexplained, or the file differs."""
    libs = {n: (main, vs) for n, main, vs in find_libs(root)}
    for n in names:
        if n not in libs:
            _stop(f"{n}: no such library test case")
    check_drivers(root)
    every = not names
    names = names or sorted(libs)
    if fuel is not None:
        # once, before the threads
        _build()
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        res = list(pool.map(lambda n: run_lib(root, n, *libs[n], fuel), names))
    for n, (rows, _) in zip(names, res):
        if not every:
            num = _count(rows)
            print(f"{n}: " + ", ".join(f"{num[k]} {s}" for k, s in _KINDS.items()))
        for f, kind, diff, _ in rows:
            if diff:
                print(f"{n}/{f}: {_KINDS[kind]}: {'; '.join(diff)}", file=sys.stderr)
    drift, unx = False, []
    if every:
        cases = [
            (n, os.path.relpath(libs[n][0], root).split(os.sep)[1], rows)
            for n, (rows, _) in zip(names, res)
        ]
        got = (
            tuple(sum(b == s for _, b, _ in cases) for s in _SETS),
            sum(r[1] == "has_ub" for rows, _ in res for r in rows),
        )
        if got != _EXPECT:
            _stop(f"test cases by set and has_ub vectors {got}, not {_EXPECT}")
        sem = None
        if fuel is not None:
            srows = [r for _, rs in res for r in rs]
            with open(_DOCS, encoding="utf-8") as fh:
                unx = explain(srows, _CAUSES, fh.read())
            sem = fuel, srows, unx
        text = render(cases, commit, sem)
        if check:
            old = ""
            if os.path.exists(_OUT):
                with open(_OUT, encoding="utf-8") as fh:
                    old = fh.read()
            drift = old != text
            rel = os.path.relpath(_OUT, _ROOT)
            sys.stdout.writelines(
                difflib.unified_diff(
                    old.splitlines(True),
                    text.splitlines(True),
                    rel,
                    rel + " (regenerated)",
                )
            )
        else:
            with open(_OUT, "w", encoding="utf-8") as fh:
                fh.write(text)
    if unx:
        print(f"battery: {len(unx)} library vectors unexplained", file=sys.stderr)
    return not (drift or unx or any(r[1] == "fails" for rows, _ in res for r in rows))


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's library vectors")
    ap.add_argument("--root")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("case", nargs="*")
    a = ap.parse_args()
    if a.check and a.case:
        ap.error("--check runs every test case")
    if a.root:
        root, commit = os.path.abspath(a.root), "none (--root)"
    else:
        p = subprocess.run(
            ["bash", "scripts/fetch_battery.sh"],
            cwd=_ROOT,
            stdout=subprocess.PIPE,
            text=True,
        )
        if p.returncode != 0:
            sys.exit(1)
        root = p.stdout.strip()
        commit = subprocess.run(
            ["git", "-C", root, "rev-parse", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
    # a checkout given, or test cases named: natively only
    fuel = None if a.root or a.case else _FUEL
    if not run_libs(root, commit, a.case, a.check, fuel):
        sys.exit(1)


if __name__ == "__main__":
    main()

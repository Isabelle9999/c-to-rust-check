"""Battery 01's library programs: a runner's harness read, a vector's state
turned from JSON into text and back, two states compared, and a C driver a
program, checked natively on its vectors.

    python3 bench/battery_lib.py [--root DIR] <test case>...

Without --root the corpus is fetched by scripts/fetch_battery.sh. Each test
case's C is built by gcc with its driver, bench/battery01/drivers/<test
case>.c or else the one gen_driver writes, and run on each vector not marked
has_ub. Prints a line a test case, then on stderr a line a vector that fails
or is only within the tolerance; exits 1 when one fails.

A library program's runner, runner/src/main.rs, declares the state its
vectors hold and the C function it calls, on the corpus's tool cando2.
read_runner reads that declaration by its fixed forms and stops on any
other; the run function's body only when it is one call with plain
arguments.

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
from decimal import Decimal
from typing import Any, NamedTuple, NoReturn

from battery import _KEYS, _ROOT, _matches, _stop, load_vector
from gen_baselines import _BASE_FLAGS, _compile_one, _run_program

_DRIVERS = os.path.join(_ROOT, "bench", "battery01", "drivers")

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

# a run body that is one call, its tokens joined by spaces
_CALL = re.compile(
    r"(self \. returns = )?unsafe \{ \( \* SYMBOL \) \( (?:(.*) )?\) \}(?: ;)?"
)

# its arguments' forms, each over one field, with the field's types
_ARGS = {
    "value": (r"self \. (\w+)", tuple(_CTYPES)),
    "string": (
        r"self \. (\w+) \. as_ptr \( \)(?: as \* mut c_char)?",
        ("CString",),
    ),
    "byte": (r"self \. (\w+) \. as_bytes \( \) \[ 0 \] as c_char", ("CString",)),
    "vec": (
        r"util : : vec_as_(?:ptr \( &|mut_ptr \( & mut) self \. (\w+) \)",
        ("Vec",),
    ),
}

_TOK = re.compile(r'\s+|//[^\n]*|/\*.*?\*/|(\w+|"[^"\n]*"|->|[^\s\w])', re.S)


class Runner(NamedTuple):
    # the state's
    fields: Fields
    symbol: str
    params: list[Ty]
    ret: Ty | None
    structs: dict[str, Fields]
    # variants in order
    enums: dict[str, list[str]]
    # run's one call: whether returns takes its result, each argument's form
    # and field; none for any other body
    call: tuple[bool, list[tuple[str, str]]] | None


def find_libs(root: str) -> list[tuple[str, str, list[str]]]:
    """The library test cases as (name, main.rs, vector files), the synthetic
    then the organic, each in name order."""
    out = []
    for b in ("B01_synthetic", "B01_organic"):
        base = os.path.join(root, "Public-Tests", b)
        for n in sorted(os.listdir(base)):
            main = os.path.join(base, n, "runner", "src", "main.rs")
            if os.path.exists(main):
                vs = glob.glob(os.path.join(base, n, "test_vectors", "*.json"))
                out.append((n, main, sorted(vs)))
    return out


def _call(body: str, state: dict[str, Ty]) -> tuple[bool, list[tuple[str, str]]] | None:
    """A run body's one call, as Runner.call has it."""
    m = _CALL.fullmatch(body)
    if not m or m[1] and "returns" not in state:
        return None
    args = []
    for a in m[2].removesuffix(" ,").split(" , ") if m[2] else []:
        # at most one, the forms being disjoint
        hit = [
            (form, f[1])
            for form, (pat, heads) in _ARGS.items()
            if (f := re.fullmatch(pat, a)) and state.get(f[1], ("",))[0] in heads
        ]
        if not hit:
            return None
        args += hit
    return bool(m[1]), args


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
        call = _call(" ".join(toks[start : i - 1]), dict(state))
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


def _close(fmt: str, a: int, b: int, top: bool) -> bool:
    """Whether cando2 takes two floats as equal. tools/cando2/src/approx_eq.rs
    compares with Relative::default().epsilon(1e-6), and src/lib.rs's eq
    calls it only on a field whose own type is a float: equal, or neither
    infinite and the difference, rounded to the type, at most 1e-6 itself or
    the type's machine epsilon times the larger. A float inside a Vec, an
    Option, an array or a struct is compared by ==. No nan is equal."""
    x, y = _float(fmt, a), _float(fmt, b)
    if x == y:
        return True
    if not top or math.isinf(x) or math.isinf(y):
        return False

    def rnd(v: float) -> float:
        return ctypes.c_float(v).value if fmt == "f" else v

    d = rnd(abs(x - y))
    ulp = 2.0 ** (-23 if fmt == "f" else -52)
    return d <= rnd(1e-6) or d <= rnd(max(abs(x), abs(y)) * ulp)


def compare(
    r: Runner, want: dict[str, Any], got: dict[str, Any]
) -> tuple[str, list[tuple[str, str, str]]]:
    """exact, every bit equal; tolerance, only floats differ, each as cando2
    takes it, with each one's path and both values' bits; differs, with the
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
            if not fmt or not _close(fmt, a, b, top[0] in _FLOATS):
                return "differs", [d]
            near.append(d)
    return ("tolerance" if near else "exact"), near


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
    memcpy(p, &b, sizeof b);
}
""",
    "rd_f64": """\
static void rd_f64(double *p) {
    unsigned long long b = rd_hex();
    memcpy(p, &b, sizeof b);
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


def gen_driver(r: Runner, runner: str, headers: list[str]) -> str | None:
    """The C driver of the program whose runner r is, runner its path in the
    corpus and headers the test case's own; None when run is not one call or
    a field is neither a scalar, a CString nor a Vec of scalars."""
    if r.call is None:
        return None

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
        else:
            return None
        put += ['printf("\\n");']
    ret, args = r.call
    # the runner panics on an empty string's first byte
    get += [f"if (!n_{f}) exit(2);" for form, f in args if form == "byte"]
    xs = ", ".join(f"s_{f}[0]" if form == "byte" else f"s_{f}" for form, f in args)
    call = [f"{'s_returns = ' * ret}{r.symbol}({xs});", 'printf("== state\\n");']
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
        if gen_driver(read_runner(mains[n], n), "", []) is not None:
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
        text = gen_driver(read_runner(main, name), os.path.relpath(main, root), headers)
        if text is None:
            _stop(f"{name}: no driver, and run is not a direct call")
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


def check_vector(exe: str, r: Runner, v: dict, name: str) -> tuple[str, list[str]]:
    """exact, tolerance or fails for one vector's run of exe, with what
    differs, the run's value before the vector's."""
    text = write_text(r, read_json(r, v["lib_state_in"], name))
    want = read_json(r, v["lib_state_out"], name)
    rc, out, err, to = _run_program(exe, [], text)
    if to:
        return "fails", ["the run times out"]
    own, state = split_state(out)
    bad = []
    if rc != v["rc"]:
        bad.append(f"rc {rc} not {v['rc']}")
    if not _matches(v["stdout"], own):
        bad.append("stdout")
    if not _matches(v["stderr"], err):
        bad.append("stderr")
    if state is None:
        return "fails", bad + ["no == state line"]
    try:
        kind, ds = compare(r, want, read_text(r, state, name))
    except SystemExit as e:
        # a zero byte written into a string
        return "fails", bad + [str(e)]
    diff = [f"{at}: {b} not {a}" for at, a, b in ds]
    if bad or kind == "differs":
        return "fails", bad + diff
    return kind, diff


def run_lib(
    root: str, name: str, main: str, vs: list[str]
) -> list[tuple[str, str, list[str]]]:
    """Each vector of a test case as (file, outcome, what differs), a has_ub
    one not run."""
    r = read_runner(main, name)
    rows: list[tuple[str, str, list[str]]] = []
    with tempfile.TemporaryDirectory() as td:
        exe = build_lib(root, name, main, td)
        for p in vs:
            f = os.path.basename(p)
            v = load_lib_vector(p, f"{name}/{f}")
            if v["ub"]:
                rows.append((f, "has_ub", []))
            else:
                rows.append((f, *check_vector(exe, r, v, f"{name}/{f}")))
    return rows


def main() -> None:
    ap = argparse.ArgumentParser(description="Battery 01's library vectors, natively")
    ap.add_argument("--root")
    ap.add_argument("case", nargs="+")
    a = ap.parse_args()
    if a.root:
        root = os.path.abspath(a.root)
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
    libs = {n: (main, vs) for n, main, vs in find_libs(root)}
    for n in a.case:
        if n not in libs:
            _stop(f"{n}: no such library test case")
    check_drivers(root)
    failed = False
    for n in a.case:
        rows = run_lib(root, n, *libs[n])
        num = {k: sum(kind == k for _, kind, _ in rows) for k in _KINDS}
        print(f"{n}: " + ", ".join(f"{num[k]} {s}" for k, s in _KINDS.items()))
        for f, kind, diff in rows:
            if diff:
                print(f"{n}/{f}: {_KINDS[kind]}: {'; '.join(diff)}", file=sys.stderr)
        failed = failed or num["fails"] > 0
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()

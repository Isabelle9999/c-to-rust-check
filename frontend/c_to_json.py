#!/usr/bin/env python3
"""pycparser -> curated JSON AST exporter for the c-to-rust-check surface language."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from fractions import Fraction
from typing import Any

from pycparser import CParser, c_ast  # type: ignore[import-untyped]

# ── parser ────────────────────────────────────────────────────────────────────


class _Parser(CParser):  # type: ignore[misc]
    """pycparser 3.00 ends a postfix expression at a compound literal and
    reads sizeof (T){...} as sizeof (T); in C11 a compound literal takes
    postfix operators (6.5.2p1) and is sizeof's operand (6.5.3p1)."""

    def _parse_postfix_expression(self) -> c_ast.Node:
        tok = self._peek()
        expr = super()._parse_postfix_expression()
        if not isinstance(expr, c_ast.CompoundLiteral):
            return expr
        # pycparser gives a compound literal no location: its "("
        if tok is not None:
            expr.coord = self._tok_coord(tok)
        while True:
            if self._accept("LBRACKET"):
                sub = self._parse_expression()
                self._expect("RBRACKET")
                expr = c_ast.ArrayRef(expr, sub, expr.coord)
            elif self._peek_type() in {"PERIOD", "ARROW"}:
                op = self._advance()
                name = self._advance()
                if name.type not in {"ID", "TYPEID"}:
                    self._parse_error("Invalid struct reference", self._tok_coord(name))
                field = c_ast.ID(name.value, self._tok_coord(name))
                expr = c_ast.StructRef(expr, op.value, field, expr.coord)
            elif self._peek_type() in {"PLUSPLUS", "MINUSMINUS"}:
                expr = c_ast.UnaryOp("p" + self._advance().value, expr, expr.coord)
            else:
                return expr

    def _parse_unary_expression(self) -> c_ast.Node:
        if self._peek_type() == "SIZEOF":
            mark = self._mark()
            tok = self._advance()
            if (
                self._try_parse_paren_type_name() is not None
                and self._peek_type() == "LBRACE"
            ):
                self._reset(mark)
                self._advance()
                expr = self._parse_unary_expression()
                return c_ast.UnaryOp(tok.value, expr, self._tok_coord(tok))
            self._reset(mark)
        return super()._parse_unary_expression()


# ── rejection ─────────────────────────────────────────────────────────────────


class Reject(Exception):
    pass


def _loc_str(path: str, coord: object | None, col: int | None) -> str:
    """GNU-format location string: file:line:col or file:line, col the
    source's."""
    if coord is None:
        return ""
    line = getattr(coord, "line", None)
    if line is None:
        return ""
    col_part = f":{col}" if col is not None else ""
    # a header's own name
    file_ = getattr(coord, "file", None) or path
    return f"{file_}:{line}{col_part}"


# the repo's standard headers
_INC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "include")


def _cpp(path: str, incs: list[str] | None = None) -> str:
    """The unit as the oracle's gcc preprocesses it, line markers kept, each
    of incs an -I directory; a failure is rejected at gcc's first error."""
    res = subprocess.run(
        ["gcc", "-E", "-std=c11", "-nostdinc"]
        + [a for d in incs or [] for a in ("-I", d)]
        + ["-isystem", _INC, path],
        capture_output=True,
        env={**os.environ, "LC_ALL": "C"},
    )
    if res.returncode != 0:
        err = res.stderr.decode("utf-8", "replace")
        m = re.search(r"^(.*?): (?:fatal )?error: (.*)$", err, re.M)
        loc, msg = (m[1], m[2]) if m else (path, err.strip())
        if not re.fullmatch(r".+:\d+:\d+", loc):
            raise Reject(f"{path}: RejectUnsupported(preprocessor: {msg})")
        name = re.fullmatch(r"(.+): No such file or directory", msg)
        if name:
            file_, line, _ = loc.rsplit(":", 2)
            with open(file_, encoding="utf-8", errors="replace") as f:
                text = f.read().splitlines()[int(line) - 1]
            # a standard header the repo has none of
            if re.match(r"\s*#\s*include\s*<" + re.escape(name[1]) + ">", text):
                raise Reject(f"{loc}: RejectUnsupported(include <{name[1]}>)")
        raise Reject(f"{loc}: RejectUnsupported(preprocessor: {msg})")
    try:
        return res.stdout.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise Reject(f"{path}: RejectUnsupported(source not UTF-8)") from exc


# ── integer type specifier table ─────────────────────────────────────────────
# Maps sorted tuple of specifier keywords to canonical JSON type name.
# Covers all 12 integer types and their C spelling variants, void, float
# and double.

_ITYPE_MAP: dict[tuple[str, ...], str] = {
    # void (C11 6.2.5p19): the Lean side decides where it may appear
    ("void",): "void",
    # bool
    ("_Bool",): "bool",
    # plain char
    ("char",): "char",
    # signed char
    ("char", "signed"): "schar",
    # unsigned char
    ("char", "unsigned"): "uchar",
    # signed short
    ("short",): "short",
    ("short", "signed"): "short",
    ("int", "short"): "short",
    ("int", "short", "signed"): "short",
    # unsigned short
    ("short", "unsigned"): "ushort",
    ("int", "short", "unsigned"): "ushort",
    # signed int
    ("int",): "int",
    ("signed",): "int",
    ("int", "signed"): "int",
    # unsigned int
    ("unsigned",): "uint",
    ("int", "unsigned"): "uint",
    # signed long
    ("long",): "long",
    ("long", "signed"): "long",
    ("int", "long"): "long",
    ("int", "long", "signed"): "long",
    # unsigned long
    ("long", "unsigned"): "ulong",
    ("int", "long", "unsigned"): "ulong",
    # signed long long
    ("long", "long"): "llong",
    ("long", "long", "signed"): "llong",
    ("int", "long", "long"): "llong",
    ("int", "long", "long", "signed"): "llong",
    # unsigned long long
    ("long", "long", "unsigned"): "ullong",
    ("int", "long", "long", "unsigned"): "ullong",
    # the floating types (C11 6.2.5p10), binary32 and binary64
    ("float",): "float",
    ("double",): "double",
}

# the library functions a program may declare at file scope, the repo's
# headers or its own declarations: each with its prototype's result and
# parameter types and its clause, 7.22.3's allocation functions, 7.21.6's
# formatted i/o, whose parameter lists end in "..." for the ellipsis,
# 7.21.7's character i/o, 7.21.8.1's fread, 7.22.4.4's exit, 7.22.1's conversions, 7.22.6's
# abs and div and 7.24's copying, search and compare functions, 7.4's
# character handling and
# 7.11.1.1's setlocale; size_t as unsigned long on x86-64;
# a struct result as the front end writes it.
# the semantics models those not in _LIB_C, and frontend/lib's units
# define the rest in C
_VOIDP: dict[str, object] = {"ptr": "void"}
_FILEP: dict[str, object] = {"ptr": {"struct": "__file"}}
_CSTR: dict[str, object] = {"ptr": {"const": True, "type": "char"}}
_CVOIDP: dict[str, object] = {"ptr": {"const": True, "type": "void"}}
_LIB_PROTOS: dict[str, tuple[object, list[object], str]] = {
    "malloc": (_VOIDP, ["ulong"], "7.22.3"),
    "calloc": (_VOIDP, ["ulong", "ulong"], "7.22.3"),
    "realloc": (_VOIDP, [_VOIDP, "ulong"], "7.22.3"),
    "free": ("void", [_VOIDP], "7.22.3"),
    "fprintf": ("int", [_FILEP, _CSTR, "..."], "7.21.6.1"),
    "fscanf": ("int", [_FILEP, _CSTR, "..."], "7.21.6.2"),
    "printf": ("int", [_CSTR, "..."], "7.21.6.3"),
    "scanf": ("int", [_CSTR, "..."], "7.21.6.4"),
    "snprintf": ("int", [{"ptr": "char"}, "ulong", _CSTR, "..."], "7.21.6.5"),
    "sprintf": ("int", [{"ptr": "char"}, _CSTR, "..."], "7.21.6.6"),
    "sscanf": ("int", [_CSTR, _CSTR, "..."], "7.21.6.7"),
    "fgetc": ("int", [_FILEP], "7.21.7.1"),
    "fgets": ({"ptr": "char"}, [{"ptr": "char"}, "int", _FILEP], "7.21.7.2"),
    "fputc": ("int", ["int", _FILEP], "7.21.7.3"),
    "fputs": ("int", [_CSTR, _FILEP], "7.21.7.4"),
    "fread": ("ulong", [_VOIDP, "ulong", "ulong", _FILEP], "7.21.8.1"),
    "getc": ("int", [_FILEP], "7.21.7.5"),
    "getchar": ("int", [], "7.21.7.6"),
    "putc": ("int", ["int", _FILEP], "7.21.7.7"),
    "putchar": ("int", ["int"], "7.21.7.8"),
    "puts": ("int", [_CSTR], "7.21.7.9"),
    "exit": ("void", ["int"], "7.22.4.4"),
    "abort": ("void", [], "7.22.4.1"),
    "atof": ("double", [_CSTR], "7.22.1.1"),
    "strtod": ("double", [_CSTR, {"ptr": {"ptr": "char"}}], "7.22.1.3"),
    "strtof": ("float", [_CSTR, {"ptr": {"ptr": "char"}}], "7.22.1.3"),
    "atoi": ("int", [_CSTR], "7.22.1.2"),
    "atol": ("long", [_CSTR], "7.22.1.2"),
    "atoll": ("llong", [_CSTR], "7.22.1.2"),
    "strtol": ("long", [_CSTR, {"ptr": {"ptr": "char"}}, "int"], "7.22.1.4"),
    "strtoll": ("llong", [_CSTR, {"ptr": {"ptr": "char"}}, "int"], "7.22.1.4"),
    "strtoul": ("ulong", [_CSTR, {"ptr": {"ptr": "char"}}, "int"], "7.22.1.4"),
    "strtoull": ("ullong", [_CSTR, {"ptr": {"ptr": "char"}}, "int"], "7.22.1.4"),
    "abs": ("int", ["int"], "7.22.6.1"),
    "labs": ("long", ["long"], "7.22.6.1"),
    "llabs": ("llong", ["llong"], "7.22.6.1"),
    "div": ({"struct": "__div"}, ["int", "int"], "7.22.6.2"),
    "ldiv": ({"struct": "__ldiv"}, ["long", "long"], "7.22.6.2"),
    "lldiv": ({"struct": "__lldiv"}, ["llong", "llong"], "7.22.6.2"),
    "memchr": (_VOIDP, [_CVOIDP, "int", "ulong"], "7.24.5.1"),
    "memcmp": ("int", [_CVOIDP, _CVOIDP, "ulong"], "7.24.4.1"),
    "strchr": ({"ptr": "char"}, [_CSTR, "int"], "7.24.5.2"),
    "strcmp": ("int", [_CSTR, _CSTR], "7.24.4.2"),
    "strcspn": ("ulong", [_CSTR, _CSTR], "7.24.5.3"),
    "strlen": ("ulong", [_CSTR], "7.24.6.3"),
    "strncmp": ("int", [_CSTR, _CSTR, "ulong"], "7.24.4.4"),
    "strrchr": ({"ptr": "char"}, [_CSTR, "int"], "7.24.5.5"),
    "strspn": ("ulong", [_CSTR, _CSTR], "7.24.5.6"),
    "strstr": ({"ptr": "char"}, [_CSTR, _CSTR], "7.24.5.7"),
    "memcpy": (_VOIDP, [_VOIDP, _CVOIDP, "ulong"], "7.24.2.1"),
    "memmove": (_VOIDP, [_VOIDP, _CVOIDP, "ulong"], "7.24.2.2"),
    "strcpy": ({"ptr": "char"}, [{"ptr": "char"}, _CSTR], "7.24.2.3"),
    "strncpy": ({"ptr": "char"}, [{"ptr": "char"}, _CSTR, "ulong"], "7.24.2.4"),
    "strcat": ({"ptr": "char"}, [{"ptr": "char"}, _CSTR], "7.24.3.1"),
    "strncat": ({"ptr": "char"}, [{"ptr": "char"}, _CSTR, "ulong"], "7.24.3.2"),
    "memset": (_VOIDP, [_VOIDP, "int", "ulong"], "7.24.6.1"),
    "isalnum": ("int", ["int"], "7.4.1.1"),
    "isalpha": ("int", ["int"], "7.4.1.2"),
    "isblank": ("int", ["int"], "7.4.1.3"),
    "iscntrl": ("int", ["int"], "7.4.1.4"),
    "isdigit": ("int", ["int"], "7.4.1.5"),
    "isgraph": ("int", ["int"], "7.4.1.6"),
    "islower": ("int", ["int"], "7.4.1.7"),
    "isprint": ("int", ["int"], "7.4.1.8"),
    "ispunct": ("int", ["int"], "7.4.1.9"),
    "isspace": ("int", ["int"], "7.4.1.10"),
    "isupper": ("int", ["int"], "7.4.1.11"),
    "isxdigit": ("int", ["int"], "7.4.1.12"),
    "tolower": ("int", ["int"], "7.4.2.1"),
    "toupper": ("int", ["int"], "7.4.2.2"),
    "setlocale": ({"ptr": "char"}, ["int", _CSTR], "7.11.1.1"),
    "fabs": ("double", ["double"], "7.12.7.2"),
    "sqrt": ("double", ["double"], "7.12.7.5"),
    "ceil": ("double", ["double"], "7.12.9.1"),
    "floor": ("double", ["double"], "7.12.9.2"),
    "round": ("double", ["double"], "7.12.9.6"),
    "trunc": ("double", ["double"], "7.12.9.8"),
    "fmod": ("double", ["double", "double"], "7.12.10.1"),
    "fma": ("double", ["double", "double", "double"], "7.12.13.1"),
    "fabsf": ("float", ["float"], "7.12.7.2"),
    "sqrtf": ("float", ["float"], "7.12.7.5"),
    "ceilf": ("float", ["float"], "7.12.9.1"),
    "floorf": ("float", ["float"], "7.12.9.2"),
    "roundf": ("float", ["float"], "7.12.9.6"),
    "truncf": ("float", ["float"], "7.12.9.8"),
    "fmodf": ("float", ["float", "float"], "7.12.10.1"),
    "fmaf": ("float", ["float", "float", "float"], "7.12.13.1"),
    "pow": ("double", ["double", "double"], "7.12.7.4"),
    "expf": ("float", ["float"], "7.12.6.1"),
    # the library's own checks, declared only by a library unit
    "__lib_nonnull": ("void", [_CVOIDP], "7.1.4"),
    "__lib_ctype": ("void", ["int"], "7.4"),
    "__lib_int": ("int", ["long"], "7.22.1"),
}

# the library's own C units (frontend/lib): each name one defines, its
# file; a unit is linked when a unit linked so far names one by an
# identifier, its other names all __lib_ (7.1.3p1)
_LIB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib")
_LIB_C = {
    "abs": "stdlib.c",
    "labs": "stdlib.c",
    "llabs": "stdlib.c",
    "div": "stdlib.c",
    "ldiv": "stdlib.c",
    "lldiv": "stdlib.c",
    "atoi": "stdlib.c",
    "atol": "stdlib.c",
    "atoll": "stdlib.c",
    "strtol": "stdlib.c",
    "strtoll": "stdlib.c",
    "strtoul": "stdlib.c",
    "strtoull": "stdlib.c",
    "errno": "errno.c",
    "memchr": "string.c",
    "memcmp": "string.c",
    "strchr": "string.c",
    "strcmp": "string.c",
    "strcspn": "string.c",
    "strlen": "string.c",
    "strncmp": "string.c",
    "strrchr": "string.c",
    "strspn": "string.c",
    "strstr": "string.c",
    "isalnum": "ctype.c",
    "isalpha": "ctype.c",
    "isblank": "ctype.c",
    "iscntrl": "ctype.c",
    "isdigit": "ctype.c",
    "isgraph": "ctype.c",
    "islower": "ctype.c",
    "isprint": "ctype.c",
    "ispunct": "ctype.c",
    "isspace": "ctype.c",
    "isupper": "ctype.c",
    "isxdigit": "ctype.c",
    "tolower": "ctype.c",
    "toupper": "ctype.c",
    "setlocale": "locale.c",
    "pow": "math.c",
    "expf": "mathf.c",
}

# 7.12's functions, each also with f and l, and its function-like macros
# math.h does not define: those in _LIB_PROTOS are modeled, no other is
_MATH = {
    n + x
    for n in (
        "acos asin atan atan2 cos sin tan acosh asinh atanh cosh sinh tanh "
        "exp exp2 expm1 frexp ilogb ldexp log log10 log1p log2 logb modf scalbn "
        "scalbln cbrt fabs hypot pow sqrt erf erfc lgamma tgamma ceil floor "
        "nearbyint rint lrint llrint round lround llround trunc fmod remainder "
        "remquo copysign nan nextafter nexttoward fdim fmax fmin fma"
    ).split()
    for x in ("", "f", "l")
} | {
    "fpclassify",
    "isnormal",
    "isgreater",
    "isgreaterequal",
    "isless",
    "islessequal",
    "islessgreater",
    "isunordered",
}

# the compilers' builtins math.h's macros expand to, read as they read them,
# with no declaration: a constant's arguments, type and bits, and the
# classifications, each a unary operator
_FLT_CONSTS: dict[str, tuple[list[str], str, int]] = {
    "__builtin_huge_val": ([], "double", 0x7FF0000000000000),
    "__builtin_inff": ([], "float", 0x7F800000),
    "__builtin_nanf": (['""'], "float", 0x7FC00000),
}
_FLT_CLASS = {
    "__builtin_isnan",
    "__builtin_isinf_sign",
    "__builtin_isfinite",
    "__builtin_signbit",
}

# 7.21.1p3: the standard streams, objects the library defines
_STREAMS = {"stdin": 0, "stdout": 1, "stderr": 2}

# #pragma pack, which survives gcc -E as a #pragma line: the forms gcc and
# clang share on x86-64, (N), (), (push), (push, N) and (pop)
_PACK = re.compile(r"pack\s*\(\s*(?:(push)\s*(?:,\s*(\d+)\s*)?|(pop)|(\d+))?\s*\)")

# gcc -E's line marker, # n "file" flags: the next line is line n of file,
# the name read as pycparser reads it
_MARKER = re.compile(r'# (\d+) "((?:[^"\\]|\\.)*)"')

# a token, or white space or a comment, which gcc -E drops: a literal, a
# pp-number, a name, a punctuator, any other character
_TOKEN = re.compile(
    r"\s+|/\*.*?(?:\*/|$)|//.*"
    r"|(?:u8|[uUL])?(?:\"(?:[^\"\\]|\\.)*\"?|'(?:[^'\\]|\\.)*'?)"
    r"|\.?\d(?:[eEpP][+-]|[\w.])*|[A-Za-z_$][\w$]*"
    r"|%:%:|\.\.\.|<<=|>>=|->|\+\+|--|<<|>>|&&|\|\||##|<:|:>|<%|%>|%:"
    r"|[<>=!*/%+\-&^|]=|."
)


def _tokens(text: str, start: int) -> list[tuple[int, str]]:
    """A line's tokens from a column on, each with its column."""
    return [
        (m.start() + 1, m[0])
        for m in _TOKEN.finditer(text, start)
        if not (m[0].isspace() or m[0].startswith(("/*", "//")))
    ]


def _col_map(pp: str, src: str) -> dict[int, int] | None:
    """Each token column of a line gcc -E rewrote, to the source's: tokens
    matched in order, a macro's expansion at its name, the rest of the line
    at its first token when no match is found; none for an unchanged line.
    gcc pads a line to its first token's source column."""
    start = len(pp) - len(pp.lstrip(" "))
    if pp[start:] == src[start:]:
        return None
    p, s = _tokens(pp, start), _tokens(src, start)
    if not s or s[0][0] != start + 1:
        return {c: start + 1 for c, _ in p}
    # tokens alike up to the first macro
    q = 0
    while q < len(p) and q < len(s) and p[q][1] == s[q][1]:
        q += 1
    out = {p[k][0]: s[k][0] for k in range(q)}
    P, S = p[q:], s[q:]
    n, m = len(S), len(P)
    # a name's invocation ends past its parenthesized arguments, or the line
    ends = []
    for i, (_, t) in enumerate(S):
        e = i + 1
        if e < n and S[e][1] == "(":
            depth = 0
            while e < n:
                depth += {"(": 1, ")": -1}.get(S[e][1], 0)
                e += 1
                if depth == 0:
                    break
        ends.append(e if re.match(r"[A-Za-z_$]", t) else -1)
    # ok[i][j]: S[i:] gives P[j:]; any_[i][j]: so does some P[k:], k >= j
    ok = [[j == m for j in range(m + 1)] for _ in range(n + 1)]
    any_ = [[True] * (m + 2) for _ in range(n + 1)]
    any_[n][m + 1] = False
    for i in range(n - 1, -1, -1):
        any_[i][m + 1] = False
        for j in range(m, -1, -1):
            if j < m:
                ok[i][j] = (S[i][1] == P[j][1] and ok[i + 1][j + 1]) or (
                    ends[i] >= 0 and any_[ends[i]][j]
                )
            any_[i][j] = ok[i][j] or any_[i][j + 1]
    if not ok[0][0]:
        return {**out, **{c: start + 1 for c, _ in P}}
    i = j = 0
    while j < m:
        if S[i][1] == P[j][1] and ok[i + 1][j + 1]:
            out[P[j][0]] = S[i][0]
            i, j = i + 1, j + 1
            continue
        e = ends[i]
        k = next(k for k in range(j, m + 1) if ok[e][k])
        for c, _ in P[j:k]:
            out[c] = S[i][0]
        i, j = e, k
    return out


def _piece(lines: list[str], at: list[int], col: int) -> int:
    """Of a line gcc split, the last piece starting at or before a column,
    from 0, _parse having given each columns of its own."""
    starts = [
        i
        for i in at
        if lines[i].strip() and len(lines[i]) - len(lines[i].lstrip()) <= col
    ]
    return max(starts, default=at[0])


def _no_typedef(ty: object) -> object:
    """A type with its use-site typedef names dropped, so a size_t typedef
    reads as the type it names."""
    if isinstance(ty, dict):
        out = {k: _no_typedef(v) for k, v in ty.items() if k != "typedef"}
        return out["type"] if set(out) == {"type"} else out
    return ty


def _no_vars(x: Any) -> Any:
    """x with its sizeofs' vars dropped."""
    if isinstance(x, dict):
        return {k: _no_vars(v) for k, v in x.items() if k != "vars"}
    if isinstance(x, list):
        return [_no_vars(v) for v in x]
    return x


def _retag(v: Any, s: dict[str, str], e: dict[str, str], c: dict[str, str]) -> Any:
    """A unit's JSON with its struct and union tags, enumeration tags and
    enumeration constants renamed."""
    if isinstance(v, list):
        return [_retag(x, s, e, c) for x in v]
    if not isinstance(v, dict):
        return v
    out = {k: _retag(x, s, e, c) for k, x in v.items()}
    if isinstance(out.get("struct"), str):
        out["struct"] = s.get(out["struct"], out["struct"])
    if isinstance(out.get("enum"), str):
        out["enum"] = e.get(out["enum"], out["enum"])
    if out.get("kind") == "enumconst":
        out["name"] = c.get(out["name"], out["name"])
    return out


def _body(v: Any) -> Any:
    """A struct or union definition as two units' are compared (C11
    6.2.7p1): typedef names dropped, a length, width or value that is an
    integer literal by its value; other constant expressions as spelled."""
    if isinstance(v, list):
        return [_body(x) for x in v]
    if not isinstance(v, dict):
        return v
    out = {
        k: x["value"]
        if k in ("len", "bits", "value")
        and isinstance(x, dict)
        and x.get("kind") == "intlit"
        else _body(x)
        for k, x in v.items()
        if k != "typedef"
    }
    return out["type"] if set(out) == {"type"} else out


def _members(ms: list[Any]) -> list[Any]:
    """An enumeration's members as two units' are compared (C11 6.2.7p1):
    names and values, an implicit one the previous plus one (6.7.2.2p3),
    when each given value is an integer literal; as spelled otherwise."""
    out = _body(ms)
    if any(isinstance(m.get("value"), dict) for m in out):
        return out
    n, vals = -1, []
    for m in out:
        n = m.get("value", n + 1)
        vals.append((m["name"], n))
    return vals


# ── integer constant parsing ──────────────────────────────────────────────────

_HEX_DIGITS = "0123456789abcdefABCDEF"
_OCT_DIGITS = "01234567"
_BIN_DIGITS = "01"
_DEC_DIGITS = "0123456789"

# C11 6.4.4.4 single-character escape sequences
_ESCAPE_MAP: dict[str, int] = {
    "a": 7,
    "b": 8,
    "f": 12,
    "n": 10,
    "r": 13,
    "t": 9,
    "v": 11,
    "'": 39,
    '"': 34,
    "\\": 92,
    "?": 63,
    "0": 0,
}


def _parse_char_const(raw: str) -> int:
    """Parse a C character constant (without outer single quotes) to its integer value."""
    if raw.startswith("\\"):
        esc = raw[1:]
        if esc in _ESCAPE_MAP:
            return _ESCAPE_MAP[esc]
        if esc.startswith("x"):
            return int(esc[1:], 16)
        if esc[0].isdigit():
            return int(esc, 8)
        raise Reject(f"RejectUnsupported(char escape '\\{esc}')")
    if len(raw) != 1:
        raise Reject("RejectUnsupported(multi-char constant)")
    return ord(raw)


def _parse_int_literal(node_type: str, value: str) -> dict:  # type: ignore[type-arg]
    """Parse a pycparser Constant to {value, radix, suffix} dict."""
    # Character constant
    if node_type == "char":
        # pycparser delivers value as 'x' or '\n' (with surrounding single quotes)
        inner = value[1:-1]
        ival = _parse_char_const(inner)
        return {"value": ival, "radix": "char", "suffix": ""}

    # Integer literal: determine radix from the prefix, consume exactly the
    # digits valid for that radix, then whatever remains is the suffix. A
    # trailing-strip regex would also eat hex digits 'a'-'f'/'A'-'F' that look
    # like suffix letters; walking the digit run from the front cannot.
    if value[:2] in ("0x", "0X"):
        radix, digit_chars, start = 16, _HEX_DIGITS, 2
    elif value[:2] in ("0b", "0B"):
        radix, digit_chars, start = 2, _BIN_DIGITS, 2
    elif value.startswith("0") and len(value) > 1 and value[1] not in "uUlL":
        radix, digit_chars, start = 8, _OCT_DIGITS, 1
    else:
        radix, digit_chars, start = 10, _DEC_DIGITS, 0

    i = start
    while i < len(value) and value[i] in digit_chars:
        i += 1
    digits = value[:i]
    suffix_raw = value[i:]

    # Normalize suffix: collapse to u/l/ul/ll/ull (lowercase, u before l)
    sl = suffix_raw.lower()
    u_count = sl.count("u")
    l_count = sl.count("l")
    if u_count > 1 or l_count > 2:
        raise Reject(f"RejectUnsupported(integer suffix '{suffix_raw}')")
    if l_count == 0:
        norm = "u" * u_count
    elif l_count == 1:
        norm = ("u" if u_count else "") + "l"
    else:
        norm = ("u" if u_count else "") + "ll"

    ival = int(digits, radix)
    return {"value": ival, "radix": radix, "suffix": norm}


def _parse_float_literal(text: str) -> tuple[bool, int]:
    """A floating constant (C11 6.4.4.2), decimal or hexadecimal, read
    exactly and rounded once, to nearest even, to its own type (F.5): f or F
    float, none double; whether double, and the bits."""
    s = text.lower()
    if s[-1] == "l":
        raise Reject("RejectLongDouble")
    dbl = s[-1] != "f"
    s = s if dbl else s[:-1]
    base, sep = (16, "p") if s.startswith("0x") else (10, "e")
    mant, _, exp = s[2 if base == 16 else 0 :].partition(sep)
    whole, _, frac = mant.partition(".")
    v = Fraction(int(whole + frac, base), base ** len(frac))
    v *= Fraction(2 if base == 16 else 10) ** int(exp or "0")
    if v == 0:
        return dbl, 0
    mb, emax = (52, 1023) if dbl else (23, 127)
    # v in [2^e, 2^(e+1)), e no lower than the least normal's
    e = v.numerator.bit_length() - v.denominator.bit_length()
    e = max(e - (v < Fraction(2) ** e), 1 - emax)
    r = round(v / Fraction(2) ** (e - mb))
    if r >> (mb + 1):
        r, e = r >> 1, e + 1
    if e > emax or r == 0:
        raise Reject("RejectFloatRange")
    return dbl, r if r < 1 << mb else (e + emax) << mb | (r - (1 << mb))


# ── exporter ──────────────────────────────────────────────────────────────────


def _derived(t: Any, ice: bool, sz: set[str]) -> list[Any]:
    """A declarator's derivations, outermost first: "*" a pointer, "f" a
    function, and for an array whether its length names anything but an
    enumeration constant."""
    out: list[Any] = []
    while isinstance(t, (c_ast.PtrDecl, c_ast.ArrayDecl, c_ast.FuncDecl)):
        if isinstance(t, c_ast.ArrayDecl):
            out.append(bool(t.dim and _names(t.dim, ice, sz) - sz))
        else:
            out.append("*" if isinstance(t, c_ast.PtrDecl) else "f")
        t = t.type
    return out


def _etype(e: Any, ice: bool, sz: set[str]) -> list[Any]:
    """The derivations of e's type (_derived), from the type names in it:
    the declared objects of a program the front end accepts have no
    variable length array in their types, so another operand is [].
    Converted (6.3.2.1p3, p4) where the operator converts it."""

    def conv(x: Any) -> list[Any]:
        d = _etype(x, ice, sz)
        if d and d[0] == "f":
            return ["*"] + d
        if d and isinstance(d[0], bool):
            return ["*"] + d[1:]
        return d

    def pointee(*xs: Any) -> list[Any]:
        ds = [d for d in map(conv, xs) if d and d[0] == "*"]
        return ds[0][1:] if len(ds) == 1 else []

    if isinstance(e, c_ast.Cast):
        return _derived(e.to_type.type, ice, sz)
    if isinstance(e, c_ast.CompoundLiteral):
        return _derived(e.type.type, ice, sz)
    if isinstance(e, c_ast.ArrayRef):
        return pointee(e.name, e.subscript)
    if isinstance(e, c_ast.FuncCall):
        d = conv(e.name)
        return d[2:] if d[:2] == ["*", "f"] else []
    if isinstance(e, c_ast.UnaryOp) and e.op == "*":
        return pointee(e.expr)
    if isinstance(e, c_ast.UnaryOp) and e.op == "&":
        d = _etype(e.expr, ice, sz)
        return ["*"] + d if d else []
    if isinstance(e, c_ast.UnaryOp) and e.op in ("++", "--", "p++", "p--"):
        return _etype(e.expr, ice, sz)
    if isinstance(e, c_ast.BinaryOp) and e.op in ("+", "-"):
        d = pointee(e.left, e.right)
        return ["*"] + d if d else []
    if isinstance(e, c_ast.TernaryOp):
        return conv(e.iftrue) or conv(e.iffalse)
    if isinstance(e, c_ast.ExprList):
        return conv(e.exprs[-1])
    if isinstance(e, c_ast.Assignment):
        return _etype(e.lvalue, ice, sz)
    return []


def _vla(e: Any, ice: bool, sz: set[str]) -> bool:
    """e's type is a variable length array type: an array whose length, or
    an array element's to the first pointer, is not constant (6.7.6.2p4)."""
    d = _etype(e, ice, sz)
    i = 0
    while i < len(d) and isinstance(d[i], bool):
        if d[i]:
            return True
        i += 1
    return False


def _names(node: Any, ice: bool = False, sz: set[str] | None = None) -> set[str]:
    """Every identifier declared or referenced under node; with ice, of an
    offsetof only its indexes', its type and members naming no object;
    with sz, the enumeration constants, none of a sizeof e's operand, an
    integer constant expression, unless its own type is a variable length
    array type, whose sizeof is evaluated (6.5.3.4p2). Without ice, tags
    too; with it, none, and no member of a struct or union defined there."""
    out: set[str] = set()
    stack = [node]
    while stack:
        n = stack.pop()
        if (
            sz is not None
            and isinstance(n, c_ast.UnaryOp)
            and n.op == "sizeof"
            and not isinstance(n.expr, c_ast.Typename)
            and not _vla(n.expr, ice, sz)
        ):
            continue
        if (
            ice
            and isinstance(n, c_ast.FuncCall)
            and getattr(n.name, "name", None) == "offsetof"
        ):
            d = n.args.exprs[1]
            while isinstance(d, (c_ast.StructRef, c_ast.ArrayRef)):
                if isinstance(d, c_ast.ArrayRef):
                    stack.append(d.subscript)
                d = d.name
            continue
        if ice and isinstance(n, (c_ast.Struct, c_ast.Union)):
            continue
        if not ice and isinstance(n, (c_ast.Struct, c_ast.Union, c_ast.Enum)):
            out |= {n.name} - {None}
        if (
            isinstance(n, (c_ast.Decl, c_ast.ID, c_ast.Enumerator, c_ast.Typedef))
            and n.name
        ):
            out.add(n.name)
        stack.extend(child for _, child in n.children())
    return out


def _is_object(node: Any) -> bool:
    """A declaration of an object: a name, not a function, not a typedef."""
    return (
        isinstance(node, c_ast.Decl)
        and bool(node.name)
        and not isinstance(node.type, c_ast.FuncDecl)
        and "typedef" not in (node.storage or [])
    )


def _flex(node: Any) -> bool:
    """A member declared as an array of unknown size."""
    return isinstance(node.type, c_ast.ArrayDecl) and node.type.dim is None


class Exporter:
    def __init__(self) -> None:
        self._path = ""
        self._typedefs: dict[str, object] = {}
        self._restrict_count: int = 0
        self._enums: dict[str, list] = {}  # tag → [{name, value?}, ...]
        self._enum_consts: set[str] = set()  # enumerator names
        self._structs: dict[str, dict] = {}  # tag → definition, in order
        self._asserts: list[dict[str, object]] = []  # _Static_assert conditions
        self._scopes: list[dict[str, str]] = []  # source name → emitted name
        self._used: set[str] = set()  # emitted declaration names, this function
        self._taken: set[str] = set()  # every name this function mentions
        self._statics: list[dict] = []  # objects with static storage, in order
        self._gname: dict[str, str] = {}  # file-scope object → its name, whole file
        self._file: dict[str, dict] = {}  # file-scope object → entry, so far
        self._hoist: dict[int, str] = {}  # block-scope static → its name
        self._externs: list[tuple] = []  # block-scope extern: name, type, coord
        self._early: set[str] = set()  # block-scope extern before the file's
        self._xbind: set[tuple] = set()  # (scope, name) bound by an extern
        self._uses: set[str] = set()  # file-scope objects evaluated
        self._seen: set[str] = set()  # file-scope objects mentioned
        self._sizeof = 0  # depth of sizeof operands, not evaluated
        self._ice = 0  # depth of integer constant expressions
        self._objs: dict[str, dict[str, object]] = {}  # emitted name → type, open init
        self._ftys: dict[str, dict[str, object]] = {}  # function → its type, program
        self._plist = 0  # depth of parameter lists being read
        self._tscopes: list[dict[str, dict[str, Any]]] = []  # tags, file's first
        self._ntags: dict[int, str] = {}  # struct or union node → its emitted tag
        self._nenums: dict[int, str] = {}  # enum node → its tag
        self._btags: dict[tuple, str] = {}  # block tag's place → its name, program
        self._nth: dict[tuple, int] = {}  # tags declared at a place, this unit
        self._places: dict[str, set] = {}  # anonymous tag → its places, program
        self._func_name = ""  # the function being read
        self._register: set[str] = set()  # register objects, this function
        self._lines: list[str] = []  # the preprocessed text, for designators
        self._at: dict[tuple[str, int], list[int]] = {}  # (file, line) → its pieces
        self._cols: dict[str, tuple] = {}  # unit → its lines, rewritten columns
        self._libs: list[str] = []  # library functions declared, in order
        self._unseen: set[str] = set()  # library functions called undeclared
        self._fnames: set[str] = set()  # functions declared, and library ones
        self._fdecls: dict[str, dict] = {}  # function → linkage, redecls, coord
        self._bproto: set[tuple] = set()  # (scope, name) declared with a prototype
        self._main = ""  # the first unit
        self._ren: dict[str, str] = {}  # internal function → its name, this unit
        self._ufn: set[str] = set()  # functions this unit declares
        self._undef: set[str] = set()  # internal functions it does not define
        self._defs: set[str] = set()  # functions defined, as this unit sees them
        self._own: set[str] = set()  # its own functions with a library one's name
        self._xobj: dict[str, str] = {}  # external object → its name, program
        self._xdefs: dict[str, str] = {}  # external function → its defining unit
        self._snames: set[str] = set()  # every static's name, program
        self._anon0 = 0  # anonymous struct tags before this unit
        self._enum0 = 0  # enumerations before this unit
        self._lib = False  # this unit is the library's, from frontend/lib
        self._src: set[str] = set()  # every name any unit mentions
        self._names: dict[str, str] = {}  # emitted name → source name

    def _loc_dict(self, coord: object) -> dict:  # type: ignore[type-arg]
        """Return a loc dict from a pycparser Coord, or empty dict if absent."""
        if coord is None:
            return {}
        line = getattr(coord, "line", None)
        col = getattr(coord, "column", None)
        file_ = getattr(coord, "file", None)
        if line is None:
            return {}
        result: dict = {"line": line}  # type: ignore[type-arg]
        if file_:
            basename = os.path.basename(file_)
            if basename != os.path.basename(self._main):
                result["file"] = basename
        if col:
            result["col"] = self._col(coord)
        return result

    def _col(self, coord: Any) -> int:
        """A coord's source column: the current unit's line, else the first
        unit's that reads it; of a split line, its piece's."""
        key = (coord.file, coord.line)
        here = self._cols.get(self._path, ([], {}, {}))
        for lines, at, cols in [here, *self._cols.values()]:
            if key in at:
                p = at[key]
                m = cols.get(_piece(lines, p, coord.column - 1), {}) if p else {}
                c = max((c for c in m if c <= coord.column), default=None)
                return coord.column if c is None else m[c]
        return int(coord.column)

    def _reject(self, coord: object, msg: str) -> None:
        """Raise Reject with GNU-format location prefix when coord is available,
        the bare reason its last argument."""
        col = self._col(coord) if getattr(coord, "column", None) else None
        loc = _loc_str(self._path, coord, col)
        raise Reject(f"{loc}: {msg}" if loc else msg, msg)

    def _enter(self) -> None:
        """A block begins (C11 6.2.1p4), its names and its tags."""
        self._scopes.append({})
        self._tscopes.append({})

    def _leave(self) -> None:
        self._scopes.pop()
        self._tscopes.pop()

    def _fresh(self, name: str, used: set[str] | None = None) -> str:
        """A name nothing in used has, by default the program's names,
        recorded in names under the source's."""
        used = self._src if used is None else used
        name = self._names.get(name, name)
        k = 1
        while f"{name}_{k}" in used:
            k += 1
        used.add(f"{name}_{k}")
        self._names[f"{name}_{k}"] = name
        return f"{name}_{k}"

    def _declare(self, name: str, param: bool = False) -> str:
        """Bind name in the innermost scope; a name another scope of this
        function already declared gets a fresh one (C11 6.2.1p4), so names
        stay unique per function; so does a local named like a function or
        a standard stream, which it hides only to its block's end. A fresh
        name is no name any unit has, and is recorded in names."""
        scope = self._scopes[-1]
        if name in scope:
            return scope[name]  # same scope twice: validation rejects it
        new, k = name, 0
        while (
            new in self._used
            or new in _STREAMS
            or (new in self._fnames and not (param and k == 0))
            or (k > 0 and new in self._taken)
        ):
            k += 1
            new = f"{name}_{k}"
        self._used.add(new)
        scope[name] = new
        if k:
            self._names[new] = name
        return new

    def _obj(self, name: str, ty: object, init: object = None) -> None:
        """Record an object's type for a sizeof in a constant expression;
        an open array's with its initializer; its sizeofs without vars."""
        rec: dict[str, object] = {"type": _no_vars(ty)}
        if init is not None and isinstance(ty, dict) and ty.get("open"):
            rec["init"] = _no_vars(init)
        self._objs[name] = rec

    def _fty(self, name: str, ty: object) -> None:
        """Record a function's type, as _obj an object's."""
        self._ftys[name] = {"type": _no_vars(ty)}

    def _const(self, node: object) -> dict[str, Any]:
        """An integer constant expression (6.6p6), whose sizeof e's are."""
        self._ice += 1
        e = self._expr(node)
        self._ice -= 1
        return e

    def _resolve(self, name: str) -> str | None:
        return self._lookup(name)[0]

    def _lookup(self, name: str) -> tuple[str | None, bool]:
        """The emitted name, and whether it names a file-scope object: one
        declared so far, or one a block-scope extern names; none for a
        function a block declares, bound as ""."""
        for scope in reversed(self._scopes):
            if name in scope:
                return scope[name] or None, (id(scope), name) in self._xbind
        if name in self._file:
            return self._file[name]["name"], True
        return None, False

    def _register_enum(self, node: c_ast.Enum, coord: object) -> str:
        """Process an enum definition; register members; return tag name.
        An explicit value is emitted as its expression, which the importer
        evaluates as an integer constant expression. A node is read once, as
        a struct's. Tags and constants are the whole file's, so a second
        definition, or a constant that hides a name, is rejected."""
        if id(node) in self._nenums:
            return self._nenums[id(node)]
        tag = node.name or f"__anon{self._enum0 + len(self._enums)}"
        if tag in self._enums:
            self._reject(
                node.coord or coord,
                f"RejectUnsupported(enumeration {tag} defined twice)",
            )
        self._nenums[id(node)] = tag
        members: list = []
        for e in node.values.enumerators if node.values else []:
            if (
                e.name in self._libs
                or e.name in self._enum_consts
                or self._resolve(e.name) is not None
                or e.name in self._ufn
                and (e.name in self._own or e.name not in _LIB_PROTOS)
            ):
                # 6.7p3, or hiding another's declaration (6.2.1p4)
                self._reject(
                    getattr(e, "coord", coord),
                    f"RejectUnsupported({e.name} declared as an enumeration constant)",
                )
            member: dict = {"name": e.name}  # type: ignore[type-arg]
            if e.value is not None:
                member["value"] = self._const(e.value)
            members.append(member)
            self._enum_consts.add(e.name)
        self._enums[tag] = members
        return tag

    def _tag(self, node: Any, coord: object, lone: bool) -> dict[str, Any]:
        """The tag a specifier names (6.7.2.3): a definition's, and a lone
        struct T;'s, is the innermost scope's, new there or completed; any
        other is the visible one, or new and incomplete without one (p8).
        One a block declares has a fresh name, so that no other type has
        it; the nth at one place of a file the same in every unit."""
        name, is_union = node.name, isinstance(node, c_ast.Union)
        own = lone or node.decls is not None
        scopes = self._tscopes[-1:] if own else reversed(self._tscopes)
        t = next((s[name] for s in scopes if name in s), None)
        # 6.2.1p4: a tag first declared in a parameter list has prototype or
        # block scope, its type no other type is compatible with
        if self._plist and (own or t is None):
            self._reject(
                coord,
                f"RejectUnsupported(struct or union {name} first declared in a parameter list)",
            )
        if t is None:
            tag = name
            if self._scopes:
                at: Any = coord
                key = (name, os.path.realpath(at.file), at.line, at.column)
                self._nth[key] = n = self._nth.get(key, 0) + 1
                tag = self._btags.get((*key, n)) or self._fresh(name)
                self._btags[(*key, n)] = tag
            t = {"tag": tag, "union": is_union, "defined": False}
            self._tscopes[-1][name] = t
        elif t["union"] != is_union:
            # p3
            self._reject(coord, f"RejectUnsupported({name} both a struct and a union)")
        return t

    def _register_struct(self, node: Any, coord: object, lone: bool = False) -> str:
        """Process a struct or union; record its definition, if it has one,
        after the definitions its members need; return its tag. A node is
        read once: a declaration's declarators share it, and its type."""
        if id(node) in self._ntags:
            return self._ntags[id(node)]
        coord = node.coord or coord
        is_union = isinstance(node, c_ast.Union)
        if node.name:
            t = self._tag(node, coord, lone)
        else:
            # an anonymous tag is fixed before the members are read, so a
            # nested anonymous struct gets its own
            tag = f"__anon_s{self._anon0 + len(self._anon_tags)}"
            if self._plist:
                self._reject(
                    coord,
                    f"RejectUnsupported(struct or union {tag} first declared in a parameter list)",
                )
            self._anon_tags.add(tag)
            at: Any = coord
            key = (None, os.path.realpath(at.file), at.line, at.column)
            self._nth[key] = n = self._nth.get(key, 0) + 1
            self._places[tag] = {(*key, n)}
            t = {"tag": tag, "defined": False}
        tag = t["tag"]
        self._ntags[id(node)] = tag
        if node.decls is None:
            return tag
        named = [d for d in node.decls if not isinstance(d, c_ast.Pragma) and d.name]
        for i, d in enumerate(node.decls):
            dcoord = getattr(d, "coord", coord)
            if isinstance(d, c_ast.Pragma):
                self._reject(dcoord, "RejectUnsupported(pragma here)")
                continue
            # C11 6.7.2.1p3, p18: the last member of a struct with another
            # named member
            if _flex(d):
                if is_union:
                    self._reject(
                        dcoord, "RejectUnsupported(flexible array member in a union)"
                    )
                if i + 1 < len(node.decls):
                    self._reject(
                        dcoord, "RejectUnsupported(flexible array member not last)"
                    )
                if len(named) < 2:
                    self._reject(
                        dcoord, "RejectUnsupported(flexible array member alone)"
                    )
            if not d.name and d.bitsize is None:
                self._reject(dcoord, "RejectUnsupported(anonymous member)")
        if t["defined"]:
            self._reject(
                coord, f"RejectUnsupported(struct or union {node.name} defined twice)"
            )
        t["defined"] = True
        fields = []
        for d in node.decls:
            if _flex(d):
                fields.append(
                    {
                        "flex": True,
                        "name": d.name,
                        "type": self._local_type(d.type.type),
                    }
                )
                continue
            ty = self._local_type(d.type)
            if d.bitsize is None:
                fields.append({"name": d.name, "type": ty})
                continue
            # an integer, _Bool or enum type, through a typedef too
            if not isinstance(ty, str) and not (
                isinstance(ty, dict) and ("type" in ty or "enum" in ty)
            ):
                self._reject(getattr(d, "coord", coord), "RejectBitfield")
            fields.append(
                {"name": d.name or "", "type": ty, "bits": self._const(d.bitsize)}
            )
        result: dict = {"fields": fields, "name": tag}  # type: ignore[type-arg]
        if is_union:
            result["union"] = True
        if self._pack is not None:
            result["pack"] = self._pack
        self._structs[tag] = result
        return tag

    def _storage(self, node: c_ast.Decl) -> str:
        """The declaration's storage class: "", "static", "extern",
        "register" or "auto"; at most one (6.7.1p2)."""
        st = node.storage or []
        if len(st) > 1 or (
            st and st[0] not in ("static", "extern", "register", "auto")
        ):
            self._reject(
                getattr(node, "coord", None),
                f"RejectUnsupported(storage {' '.join(st)})",
            )
        return st[0] if st else ""

    def _entry(self, name: str, node: c_ast.Decl) -> dict:  # type: ignore[type-arg]
        """A static object's entry: name, type, initializer, location, and
        the types of its other declarations."""
        entry: dict = {"name": name, "type": self._obj_type(node), "redecls": []}  # type: ignore[type-arg]
        self._obj(name, entry["type"])
        if node.init is not None:
            entry["init"] = self._expr(node.init)
            self._obj(name, entry["type"], entry["init"])
        loc = self._loc_dict(getattr(node, "coord", None))
        if loc:
            entry["loc"] = loc
        if self._lib:
            entry["lib"] = True
        return entry

    def _file_object(self, node: c_ast.Decl) -> None:
        """A file-scope object (C11 6.9.2): its declarations are one object,
        defined by one of them; static gives it internal linkage, the only
        difference in one file, and a later extern keeps the earlier
        linkage (6.2.2p4)."""
        coord = getattr(node, "coord", None)
        st = self._storage(node)
        if st in ("register", "auto"):
            # 6.9p2
            self._reject(coord, f"RejectUnsupported({st} at file scope)")
        prev = self._file.get(node.name)
        if node.name in _STREAMS:
            # the library's object, as the header declares it (7.21.1p3)
            if (
                st != "extern"
                or node.init is not None
                or node.name in self._fdecls
                or _no_typedef(self._obj_type(node)) != _FILEP
            ):
                self._reject(
                    coord, f"RejectUnsupported({node.name} declared as an object)"
                )
            entry = self._entry(node.name, node)
            if prev is not None:
                prev["redecls"].append(entry["type"])
                return
            entry["stream"] = _STREAMS[node.name]
            entry["internal"] = False
            entry["defined"] = True
            entry["coord"] = coord
            self._file[node.name] = entry
            self._statics.append(entry)
            return
        if (
            node.name == "errno"
            and not self._lib
            and (st != "extern" or node.init is not None)
        ):
            # the library's (7.5p2)
            self._reject(coord, "RejectUnsupported(definition of errno)")
        if node.name in _LIB_PROTOS and (
            node.name in self._libs
            or not (prev["internal"] if prev else st == "static")
        ):
            # reserved with external linkage (7.1.3), and one name for an
            # object and a declared function (6.7p3)
            self._reject(coord, f"RejectUnsupported({node.name} declared as an object)")
        if st != "extern" or node.init is not None:
            self._math_def(
                coord, node.name, prev["internal"] if prev else st == "static"
            )
        # 6.2.2p7: internal and external linkage for one name; an extern in
        # a block before any file-scope declaration gives external linkage
        if (
            st == "static"
            and (
                prev is None
                and node.name in self._early
                or prev
                and not prev["internal"]
            )
            or st == ""
            and prev
            and prev["internal"]
        ):
            self._reject(coord, f"RejectUnsupported(linkage of {node.name} changes)")
        if node.name in self._fdecls:
            # 6.7p3
            self._reject(coord, f"RejectUnsupported({node.name} declared as an object)")
        if prev is None:
            # in scope from its declarator on, its initializer too (6.2.1p7)
            self._file[node.name] = {"name": self._gname[node.name]}
        entry = self._entry(self._gname[node.name], node)
        if prev is None:
            entry["internal"] = st == "static"
            entry["defined"] = st != "extern" or node.init is not None
            entry["coord"] = coord
            self._file[node.name] = entry
            self._statics.append(entry)
            return
        # the validator checks the types are compatible (6.7p4)
        prev["redecls"].append(entry["type"])
        if "init" in entry:
            # 6.9p3: one external definition
            if "init" in prev:
                self._reject(coord, f"RejectUnsupported({node.name} defined twice)")
            prev["init"] = entry["init"]
            if "loc" in entry:
                prev["loc"] = entry["loc"]
        prev["defined"] = prev["defined"] or st != "extern" or node.init is not None

    def _block_static(self, node: c_ast.Decl) -> None:
        """A block-scope static (6.2.4p3) is an object for the whole run, under
        a name no other declaration in the file has; a block-scope extern
        names the file-scope object (6.2.2p4)."""
        if node.name in _LIB_PROTOS and (
            self._storage(node) == "extern" or node.name in self._libs
        ):
            # an extern one is reserved (7.1.3), a static one hides the
            # declared function (6.2.1p4)
            what = (
                "declared as an object"
                if self._storage(node) == "extern"
                else "hides the library function"
            )
            self._reject(
                getattr(node, "coord", None), f"RejectUnsupported({node.name} {what})"
            )
        if self._storage(node) == "extern":
            if node.name in _STREAMS:
                self._reject(
                    getattr(node, "coord", None),
                    f"RejectUnsupported(extern {node.name} in a block)",
                )
            if node.init is not None:
                # 6.7.9p5
                self._reject(
                    getattr(node, "coord", None),
                    "RejectUnsupported(extern with initializer in a block)",
                )
            if node.name not in self._file:
                self._early.add(node.name)
            ty = self._local_type(node.type)
            self._externs.append((node.name, ty, getattr(node, "coord", None)))
            scope = self._scopes[-1]
            scope[node.name] = self._gname.get(node.name) or self._xobj.get(
                node.name, node.name
            )
            self._xbind.add((id(scope), node.name))
            self._obj(scope[node.name], ty)
            return
        name = self._hoist[id(node)]
        self._scopes[-1][node.name] = name
        entry = self._entry(name, node)
        # its initializer's sizeof may name the function's own objects
        entry["func"] = self._func_name
        self._statics.append(entry)

    def _static_assert(self, node: c_ast.StaticAssert) -> None:
        """Record a _Static_assert (C11 6.7.10); the type checker checks its
        condition, wherever in the file it appears."""
        # the message is required before C23
        if node.message is None:
            self._reject(
                getattr(node, "coord", None), "RejectUnsupported(StaticAssert)"
            )
        result: dict[str, object] = {"cond": self._const(node.cond)}
        loc = self._loc_dict(getattr(node, "coord", None))
        if loc:
            result["loc"] = loc
        self._asserts.append(result)

    def _pragma(self, node: c_ast.Pragma) -> None:
        """#pragma pack at file scope: N caps the alignment of each member of
        a struct or union defined after it, () clears it, push saves it, pop
        restores it."""
        coord = getattr(node, "coord", None)
        # the _Pragma operator's is a string literal
        m = isinstance(node.string, str) and _PACK.fullmatch(node.string.strip())
        if not m:
            self._reject(coord, "RejectUnsupported(Pragma)")
            return
        push, pushed, pop, n = m.groups()
        if pop:
            if not self._packs:
                # gcc and clang warn
                self._reject(coord, "RejectUnsupported(pragma pack pop without push)")
            self._pack = self._packs.pop()
            return
        if push:
            self._packs.append(self._pack)
        n = pushed or n
        if n is not None:
            if int(n) not in (1, 2, 4, 8, 16):
                self._reject(coord, f"RejectUnsupported(pragma pack {n})")
            self._pack = int(n)
        elif not push:
            self._pack = None

    def _parse(self, path: str, incs: list[str] | None = None) -> tuple[Any, ...]:
        """A unit as gcc -E gives it: its lines, each source line's indices
        in them, and its tree."""
        src = _cpp(path, incs)
        lines = src.split("\n")
        # each line as pycparser numbers it; a marker or a #pragma is no
        # source line
        at: dict[tuple[str, int], list[int]] = {}
        file_, n = path, 1
        for i, text in enumerate(lines):
            m = _MARKER.match(text)
            if m:
                file_, n = m[2], int(m[1])
                continue
            if not text.startswith("#"):
                key = (file_, n)
                prev = at.get(key)
                if prev is None:
                    at[key] = [i]
                elif prev and prev[-1] == i - 2 and _MARKER.match(lines[i - 1]):
                    # a piece: gcc splits a line around a system header's
                    # macro, and after the last #include
                    prev.append(i)
                elif prev and not any(lines[j].strip() for j in prev):
                    at[key] = [i]
                else:
                    at[key] = []
            n += 1
        # a piece after an outer macro's, which gcc pads to that macro's
        # column, moved past the piece before
        pads: dict[int, int] = {}
        for pieces in at.values():
            end = 0
            for i in pieces if len(pieces) > 1 else []:
                text = lines[i]
                if not text.strip():
                    continue
                pads[i] = max(end - (len(text) - len(text.lstrip())), 0)
                lines[i] = " " * pads[i] + text
                end = len(lines[i])
        # each rewritten piece's columns, to the source's
        srcs: dict[str, list[str]] = {}
        cols: dict[int, dict[int, int]] = {}
        self._cols[path] = (lines, at, cols)
        for (file_, n), pieces in at.items():
            if file_ not in srcs:
                try:
                    with open(file_, encoding="utf-8", errors="replace") as f:
                        srcs[file_] = f.read().split("\n")
                except OSError:
                    srcs[file_] = []
            for i in pieces:
                pad = pads.get(i, 0)
                text = lines[i][pad:]
                m = None
                if n <= len(srcs[file_]):
                    m = _col_map(text, srcs[file_][n - 1])
                if m is None and pad:
                    m = {c: c for c, _ in _tokens(text, 0)}
                if m is not None:
                    cols[i] = {c + pad: k for c, k in m.items()}
        try:
            tree = _Parser().parse("\n".join(lines), filename=path)
        except Exception as exc:
            raise Reject("RejectUnsupported(ParseError)") from exc
        return path, lines, at, tree

    def _own_fns(self, tree: Any) -> set[str]:
        """The static functions the unit defines under a library function's
        name, which is reserved only where a header declaring it is included
        (C11 7.1.3p1); a __lib_ name is always reserved."""
        static: dict[str, bool] = {}
        defs: set[str] = set()
        for node in tree.ext:
            d = node.decl if isinstance(node, c_ast.FuncDef) else node
            if not isinstance(d, c_ast.Decl) or d.name not in _LIB_PROTOS:
                continue
            # the first declaration's linkage (6.2.2p4, p5), a function's
            fn = isinstance(d.type, c_ast.FuncDecl)
            static.setdefault(d.name, fn and "static" in (d.storage or []))
            hdr = os.path.dirname(getattr(d.coord, "file", "")) == _INC
            if hdr or d.name.startswith("__"):
                static[d.name] = False
            if node is not d:
                defs.add(d.name)
        return {n for n in defs if static[n]}

    def export(self, paths: list[str], incs: list[str] | None = None) -> dict[str, Any]:
        """The program its units make (C11 5.1.1.1), linked by name
        (6.2.2): each internal name its own, each external name one
        function or object; incs the program's -I directories, not the
        library's."""
        self._main = paths[0]
        units = [self._parse(p, incs) for p in paths]
        # the library's units each unit linked so far names, in the order
        # first named, each once
        for unit in units:
            own = self._own_fns(unit[3])
            stack = [unit[3]]
            while stack:
                n = stack.pop()
                # 6.7.5, which no layout here follows
                if getattr(n, "align", None):
                    self._path = unit[0]
                    self._reject(n.coord, "RejectUnsupported(_Alignas)")
                if isinstance(n, c_ast.ID) and n.name in _LIB_C and n.name not in own:
                    p = os.path.join(_LIB, _LIB_C[n.name])
                    if all(u[0] != p for u in units):
                        units.append(self._parse(p))
                stack.extend(reversed([c for _, c in n.children()]))
        # one name means one static object in every function: a file-scope
        # object named like a declaration inside a function, and every
        # block-scope static, get a name nothing else in the program has
        taken = set().union(*(_names(u[3]) for u in units))
        self._src = taken
        fresh = self._fresh
        inner: set[str] = set()
        info = []
        for path, _, _, tree in units:
            self._path = path
            # name → a function?, internal?, coord: by its first file-scope
            # declaration, external with none (6.2.2p4, p5)
            link: dict[str, tuple[Any, ...]] = {}
            fns: set[str] = set()
            blocks: list[Any] = []
            for node in tree.ext:
                d = node.decl if isinstance(node, c_ast.FuncDef) else node
                fn = isinstance(d, c_ast.Decl) and isinstance(d.type, c_ast.FuncDecl)
                if fn or _is_object(d):
                    if fn:
                        fns.add(d.name)
                    st = "static" in (d.storage or [])
                    link.setdefault(d.name, (fn, st, d.coord))
            for node in tree.ext:
                if isinstance(node, c_ast.FuncDef):
                    stack: list[Any] = [node.body] + [
                        c for _, c in node.decl.type.children()
                    ]
                    while stack:
                        n = stack.pop()
                        if isinstance(n, c_ast.Pragma):
                            self._reject(n.coord, "RejectUnsupported(pragma here)")
                        if isinstance(n, (c_ast.Struct, c_ast.Union)):
                            # its members are no declarations of the block
                            continue
                        if isinstance(n, c_ast.Decl) and n.name:
                            inner.add(n.name)
                            fn = isinstance(n.type, c_ast.FuncDecl)
                            if fn:
                                fns.add(n.name)
                            if _is_object(n) and "static" in (n.storage or []):
                                blocks.append(n)
                            if fn or _is_object(n) and "extern" in (n.storage or []):
                                link.setdefault(n.name, (fn, False, n.coord))
                        stack.extend(reversed([c for _, c in n.children()]))
            info.append((link, fns, blocks))
        # an external name is one entity: a function or an object (6.2.2p2)
        ext: dict[str, bool] = {}
        for link, _, _ in info:
            for name, (fn, internal, coord) in link.items():
                if internal:
                    continue
                if ext.get(name, fn) != fn:
                    self._reject(
                        coord, f"RejectUnsupported({name} declared as an object)"
                    )
                ext[name] = fn
        # an internal name an earlier unit has, or any unit's external one,
        # is renamed, and so is its own function named as a library one is
        self._fnames = set(_LIB_PROTOS)
        self._hoist, self._xobj, self._xdefs = {}, {}, {}
        prior: set[str] = set()
        maps = []
        # every unit's external functions
        xdefs = {
            n.decl.name
            for (_, _, _, tree), (link, _, _) in zip(units, info)
            for n in tree.ext
            if isinstance(n, c_ast.FuncDef) and not link[n.decl.name][1]
        }
        for (_, _, _, tree), (link, fns, blocks) in zip(units, info):
            gname: dict[str, str] = {}
            for node in tree.ext:
                if _is_object(node) and node.name not in gname:
                    n = node.name
                    if n in _STREAMS:
                        # the library's name, a local renamed instead
                        gname[n] = n
                    elif link[n][1]:
                        clash = n in inner or n in prior or n in ext
                        gname[n] = fresh(n) if clash else n
                    else:
                        gname[n] = self._xobj.setdefault(
                            n, fresh(n) if n in inner else n
                        )
            own = self._own_fns(tree)
            ren = {
                n: fresh(n)
                for n, (fn, internal, _) in link.items()
                if fn and internal and (n in prior or n in ext or n in own)
            }
            self._fnames |= {ren.get(n, n) for n in fns}
            for n in blocks:
                self._hoist[id(n)] = fresh(n.name)
            prior |= {n for n, v in link.items() if v[1]}
            # internal functions the unit does not define (6.9p3)
            defs = {n.decl.name for n in tree.ext if isinstance(n, c_ast.FuncDef)}
            undef = {n for n, v in link.items() if v[0] and v[1] and n not in defs}
            maps.append((gname, ren, fns, undef, defs | xdefs, own))
        self._snames = set(self._hoist.values()).union(*(m[0].values() for m in maps))
        self._anon0 = self._enum0 = 0
        parts = [self._unit(u, m) for u, m in zip(units, maps)]
        # tags and enumerations per unit: a later unit's defined alike, its
        # members' types after the renames so far, is the same type
        # (6.2.7p1), any other renamed apart, until none changes
        ps, pe = dict(parts[0]["structs"]), dict(parts[0]["enums"])
        consts = {m["name"] for ms in pe.values() for m in ms}
        tags = taken.union(*(set(p["structs"]) | set(p["enums"]) for p in parts))
        # a tag some unit has incomplete keeps its name, which links the two
        half = set().union(*(p["tags"] - set(p["structs"]) for p in parts))
        for part in parts[1:]:
            s: dict[str, str] = {}
            e: dict[str, str] = {}
            c: dict[str, str] = {}
            # a struct and an enumeration may share a tag in two scopes
            apart: set[str] = set()
            eapart: set[str] = set()
            while True:
                state = (dict(s), dict(e), dict(c), set(apart), set(eapart))
                # first, as a struct's member may be one
                for tag, ms in part["enums"].items():
                    if tag in eapart:
                        continue
                    body = _members(_retag(ms, s, e, c))
                    if tag.startswith("__anon"):
                        hit = e.get(tag) or next(
                            (
                                t
                                for t, x in pe.items()
                                if t.startswith("__anon") and _members(x) == body
                            ),
                            None,
                        )
                        if hit is not None and _members(pe[hit]) == body:
                            e[tag] = hit
                            continue
                        e.pop(tag, None)
                    elif tag in pe:
                        if _members(pe[tag]) == body:
                            continue
                        e[tag] = fresh(tag, tags)
                    eapart.add(tag)
                    for m in ms:
                        if m["name"] in consts:
                            c[m["name"]] = fresh(m["name"])
                for tag, d in part["structs"].items():
                    if tag in apart:
                        continue
                    body = _body(_retag({**d, "name": ""}, s, e, c))
                    if tag.startswith("__anon_s"):
                        # an identical earlier anonymous one that no other
                        # type of this unit is, the one at its place first,
                        # never one at the place of another alike
                        at = self._places
                        rest = part["tags"] - {tag}
                        own = {s.get(t, t) for t in rest}
                        theirs = {
                            p
                            for t in rest & set(at)
                            if body
                            == _body(
                                _retag({**part["structs"][t], "name": ""}, s, e, c)
                            )
                            for p in at[t]
                        }
                        hit = s.get(tag) or min(
                            (
                                t
                                for t, x in ps.items()
                                if t.startswith("__anon_s")
                                and t not in own
                                and not at[t] & theirs
                                and _body({**x, "name": ""}) == body
                            ),
                            key=lambda t: not at[t] & at[tag],
                            default=None,
                        )
                        if hit is not None and _body({**ps[hit], "name": ""}) == body:
                            s[tag] = hit
                            continue
                        s.pop(tag, None)
                    elif (
                        tag in ps
                        and tag not in s
                        and _body({**ps[tag], "name": ""}) == body
                    ):
                        continue
                    else:
                        # an earlier one of its source tag that no other type
                        # of this unit is, a pointer to itself read as to it
                        src = self._names.get(tag, tag)
                        own = {s.get(t, t) for t in part["tags"] - {tag}}
                        hit = next(
                            (
                                t
                                for t in ([s[tag]] if tag in s else ps)
                                if (tag in ps or tag not in half)
                                and self._names.get(t, t) == src
                                and t not in own
                                and _body({**ps[t], "name": ""})
                                == _body(_retag({**d, "name": ""}, {**s, tag: t}, e, c))
                            ),
                            None,
                        )
                        if hit is not None:
                            s[tag] = hit
                            continue
                        s.pop(tag, None)
                        if tag in ps:
                            s[tag] = fresh(tag, tags)
                    apart.add(tag)
                if (s, e, c, apart, eapart) == state:
                    break
            for tag in set(s) & set(self._places):
                self._places[s[tag]] |= self._places[tag]
            for k in ("funcs", "statics", "asserts", "fdecls"):
                part[k] = _retag(part[k], s, e, c)
            for tag, d in part["structs"].items():
                if tag in apart:
                    ps[s.get(tag, tag)] = {
                        **_retag(d, s, e, c),
                        "name": s.get(tag, tag),
                    }
            for tag, ms in part["enums"].items():
                if tag in eapart:
                    pe[e.get(tag, tag)] = [
                        {**_retag(m, s, e, c), "name": c.get(m["name"], m["name"])}
                        for m in ms
                    ]
                    consts |= {m["name"] for m in pe[e.get(tag, tag)]}
        # functions in unit order, each with every unit's declarations of it
        funcs: list[dict[str, Any]] = []
        decls: dict[str, dict[str, Any]] = {}
        for part in parts:
            funcs += part["funcs"]
            for name, d in part["fdecls"].items():
                x = decls.setdefault(name, {"redecls": [], "np_rets": []})
                x["redecls"] += d["redecls"]
                x["np_rets"] += d["np_rets"]
        for fn in funcs:
            # the validator checks the types are compatible (6.7p4)
            if decls[fn["name"]]["redecls"]:
                fn["redecls"] = decls[fn["name"]]["redecls"]
            # 6.7.6.3p15
            if decls[fn["name"]]["np_rets"]:
                fn["np_rets"] = decls[fn["name"]]["np_rets"]
        # an external object's declarations in every unit are one object
        back = {v: k for k, v in self._xobj.items()}
        statics: list[dict[str, Any]] = []
        xs: dict[str, dict[str, Any]] = {}
        for part in parts:
            for ent in part["statics"]:
                base = ent
                if not ent.get("internal", True):
                    base = xs.setdefault(ent["name"], ent)
                if base is ent:
                    statics.append(ent)
                    continue
                if ent["defined"] and base["defined"] and "stream" not in ent:
                    # 6.9p5, a tentative definition one too (6.9.2p2)
                    name = back.get(ent["name"], ent["name"])
                    self._reject(
                        ent["coord"], f"RejectUnsupported({name} defined twice)"
                    )
                base["redecls"] += [ent["type"]] + ent["redecls"]
                if ent.get("lib"):
                    base["lib"] = True
                if "init" in ent:
                    base["init"] = ent["init"]
                    if "loc" in ent:
                        base["loc"] = ent["loc"]
                if ent["used"] and not base["used"]:
                    base["coord"] = ent["coord"]
                for k in ("defined", "used", "seen"):
                    base[k] = base[k] or ent[k]
        for ent in list(statics):
            if not ent.get("defined", True):
                # an object only declared: some unit defines it, needed
                # unless only sizeof reads it (6.9p5)
                if ent["used"]:
                    name = back.get(ent["name"], ent["name"])
                    self._reject(
                        ent["coord"],
                        f"RejectUnsupported(extern {name} not defined here)",
                    )
                if not ent["seen"]:
                    statics.remove(ent)
        result: dict = {
            "file": os.path.basename(paths[0]),
            "functions": funcs,
            "schema_version": 30,
        }
        # one called before its declaration is left out, so validate rejects
        # the call as undeclared (UnknownFunction); one in C is a function
        unseen = set().union(*(p["unseen"] for p in parts))
        libs: list[str] = []
        for p in parts:
            libs += [
                n
                for n in p["libs"]
                if n not in libs and n not in unseen and n not in _LIB_C
            ]
        if libs:
            result["libs"] = libs
        if statics:
            result["statics"] = [
                {
                    k: v
                    for k, v in e.items()
                    if k not in ("internal", "defined", "coord", "used", "seen")
                    and not (k == "redecls" and not v)
                }
                for e in statics
            ]
        if pe:
            result["enums"] = [{"members": v, "name": k} for k, v in pe.items()]
        if ps:
            result["structs"] = list(ps.values())
        asserts = [a for p in parts for a in p["asserts"]]
        if asserts:
            result["asserts"] = asserts
        # the names emitted in place of the source's, for messages
        text = json.dumps(result)
        names = {k: v for k, v in self._names.items() if f'"{k}"' in text}
        if names:
            result["names"] = names
        return result

    def _unit(self, unit: tuple[Any, ...], maps: tuple[Any, ...]) -> dict[str, Any]:
        """One unit's functions, statics, tags and declarations, under the
        program's names for it."""
        self._path, self._lines, self._at, tree = unit
        self._lib = os.path.dirname(os.path.abspath(self._path)) == _LIB
        self._gname, self._ren, self._ufn, self._undef, self._defs, self._own = maps
        self._typedefs = {}
        self._restrict_count = 0
        self._enums = {}
        self._enum_consts = set()
        self._structs = {}
        self._tscopes, self._ntags, self._nth = [{}], {}, {}
        self._nenums = {}
        self._anon_tags: set[str] = set()
        self._asserts = []
        # the pack value in effect, and those push saved
        self._pack: int | None = None
        self._packs: list[int | None] = []
        funcs = []
        self._libs, self._unseen = [], set()
        self._statics, self._file, self._externs = [], {}, []
        self._early, self._xbind = set(), set()
        self._uses, self._seen = set(), set()
        self._fdecls, self._bproto = {}, set()
        for node in tree.ext:
            if _is_object(node):
                self._file_object(node)
            elif isinstance(node, c_ast.FuncDef):
                funcs.append(self._func(node))
            elif isinstance(node, c_ast.Decl) and isinstance(node.type, c_ast.FuncDecl):
                if node.name in _LIB_PROTOS and node.name not in self._own:
                    self._lib_decl(node)
                else:
                    self._fn_decl(node, False)
            elif isinstance(node, c_ast.Decl) and isinstance(node.type, c_ast.TypeDecl):
                # typedef or bare enum definition at file scope
                if "typedef" in (node.quals or []) or (
                    node.storage and "typedef" in node.storage
                ):
                    self._register_typedef(node)
                elif (
                    isinstance(node.type.type, c_ast.Enum)
                    and node.type.type.values is not None
                    and not node.name
                ):
                    # bare enum definition: enum E { A, B };
                    coord = getattr(node, "coord", None)
                    self._register_enum(node.type.type, coord)
                else:
                    coord = getattr(node, "coord", None)
                    self._reject(coord, f"RejectUnsupported({type(node).__name__})")
            elif (
                isinstance(node, c_ast.Decl)
                and isinstance(node.type, (c_ast.Struct, c_ast.Union))
                and not node.name
            ):
                # bare struct or union definition at file scope, or a tag
                # declared incomplete (6.7.2.3p7)
                self._register_struct(node.type, getattr(node, "coord", None))
            elif isinstance(node, c_ast.Decl) and isinstance(node.type, c_ast.Enum):
                # bare enum definition at file scope: enum E { A, B };
                # current pycparser gives Decl.type = Enum directly (no TypeDecl wrapper)
                if node.type.values is not None and not node.name:
                    coord = getattr(node, "coord", None)
                    self._register_enum(node.type, coord)
                else:
                    coord = getattr(node, "coord", None)
                    self._reject(coord, f"RejectUnsupported({type(node).__name__})")
            elif isinstance(node, c_ast.Typedef):
                self._register_typedef_node(node)
            elif isinstance(node, c_ast.StaticAssert):
                self._static_assert(node)
            elif isinstance(node, c_ast.Pragma):
                self._pragma(node)
            else:
                coord = getattr(node, "coord", None)
                self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        for name, ty, coord in self._externs:
            if name in self._fdecls:
                # 6.7p3: one name, an object and a function
                self._reject(coord, f"RejectUnsupported({name} declared as an object)")
            if name in self._file:
                self._file[name]["redecls"].append(ty)
                continue
            entry: dict[str, Any] = {
                "name": self._xobj.get(name, name),
                "type": ty,
                "redecls": [],
                "internal": False,
                "defined": False,
                "coord": coord,
            }
            self._file[name] = entry
            self._statics.append(entry)
        # evaluated, or only mentioned, here
        for entry in self._statics:
            entry["used"] = entry["name"] in self._uses
            entry["seen"] = entry["name"] in self._seen
        self._anon0 += len(self._anon_tags)
        self._enum0 += len(self._enums)
        return {
            "funcs": funcs,
            "statics": self._statics,
            "libs": self._libs,
            "unseen": self._unseen,
            "fdecls": {self._ren.get(n, n): d for n, d in self._fdecls.items()},
            "enums": self._enums,
            "structs": self._structs,
            "tags": set(self._ntags.values()),
            "asserts": self._asserts,
        }

    def _register_typedef(self, node: c_ast.Decl) -> None:
        """Register a typedef from a Decl node with storage=["typedef"]."""
        name = node.name
        coord = getattr(node, "coord", None)
        ty_node = node.type
        if isinstance(ty_node, c_ast.TypeDecl):
            try:
                ty_json = self._ident_type_json(ty_node.type, coord, typedef_name=None)
            except Reject as e:
                # the cause kept
                self._reject(
                    coord,
                    f"RejectUnsupported(typedef to non-scalar: {name}: {e.args[-1]})",
                )
                raise
            self._typedefs[name] = ty_json
        elif isinstance(ty_node, c_ast.PtrDecl):
            self._typedefs[name] = self._ptr_type(ty_node)
        else:
            self._reject(coord, f"RejectUnsupported(typedef to non-scalar: {name})")

    def _register_typedef_node(self, node: c_ast.Typedef) -> None:
        """Register a typedef from a Typedef AST node."""
        name = node.name
        coord = getattr(node, "coord", None)
        ty_node = node.type
        if isinstance(ty_node, c_ast.TypeDecl):
            try:
                ty_json = self._ident_type_json(ty_node.type, coord, typedef_name=None)
            except Reject as e:
                # the cause kept
                self._reject(
                    coord,
                    f"RejectUnsupported(typedef to non-scalar: {name}: {e.args[-1]})",
                )
                raise
            self._typedefs[name] = ty_json
        elif isinstance(ty_node, c_ast.PtrDecl):
            self._typedefs[name] = self._ptr_type(ty_node)
        else:
            self._reject(coord, f"RejectUnsupported(typedef to non-scalar: {name})")

    # ── types ─────────────────────────────────────────────────────────────────

    def _quals_extract(self, quals: list | None, coord: object) -> bool:
        """Process qualifier list; return True if const, drop restrict (counting), reject volatile."""
        is_const = False
        for q in quals or []:
            if q == "const":
                is_const = True
            elif q == "restrict":
                self._restrict_count += 1
            elif q == "volatile":
                self._reject(coord, "RejectVolatile")
        return is_const

    def _ident_type_json(
        self, node: object, coord: object, typedef_name: str | None
    ) -> object:
        """Return the JSON type value (string or dict) for an identifier type node.

        typedef_name: when not None, record it as "typedef" metadata in the result.
        """
        if isinstance(node, c_ast.IdentifierType):
            names = node.names
            # Check if this is a typedef reference
            if len(names) == 1 and names[0] in self._typedefs:
                tname = names[0]
                resolved = self._typedefs[tname]
                # Record typedef name at use site
                if isinstance(resolved, str):
                    return {"type": resolved, "typedef": tname}
                elif isinstance(resolved, dict):
                    result = dict(resolved)
                    result["typedef"] = tname
                    return result
                return resolved
            ns = tuple(sorted(names))
            if ns in _ITYPE_MAP:
                type_str = _ITYPE_MAP[ns]
                if typedef_name is not None:
                    return {"type": type_str, "typedef": typedef_name}
                return type_str
            if "_Complex" in names:
                self._reject(coord, "RejectComplex")
            if ns == ("double", "long"):
                self._reject(coord, "RejectLongDouble")
            if isinstance(node.coord, object):
                coord = node.coord
            self._reject(coord, f"RejectUnsupported(IdentifierType({names}))")
        if isinstance(node, c_ast.Enum):
            if node.values is not None:
                tag = self._register_enum(node, coord)
            else:
                tag = node.name or ""
            if not tag:
                self._reject(
                    coord, "RejectUnsupported(anonymous enum without definition)"
                )
            if typedef_name is not None:
                return {"enum": tag, "typedef": typedef_name}
            return {"enum": tag}
        if isinstance(node, (c_ast.Struct, c_ast.Union)):
            tag = self._register_struct(node, coord)
            if typedef_name is not None:
                return {"struct": tag, "typedef": typedef_name}
            return {"struct": tag}
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    def _type_with_const(self, ty_json: object, is_const: bool) -> object:
        """Add const:true to a type JSON value if needed."""
        if not is_const:
            return ty_json
        if isinstance(ty_json, str):
            return {"const": True, "type": ty_json}
        elif isinstance(ty_json, dict):
            result = dict(ty_json)
            result["const"] = True
            return result
        return ty_json

    def _scalar_type(self, node: c_ast.TypeDecl) -> object:
        """Return JSON type for a scalar TypeDecl (return type, non-array param)."""
        coord = getattr(node, "coord", None)
        is_const = self._quals_extract(node.quals, coord)
        ty_json = self._ident_type_json(node.type, coord, typedef_name=None)
        return self._type_with_const(ty_json, is_const)

    def _fn_type(self, node: c_ast.FuncDecl, coord: object) -> dict[str, object]:
        """Return {"fn": result, "params": [type, ...]} for a FuncDecl.

        A function type names its result and its parameters' types (C11
        6.2.5p20) and takes no qualifier (6.7.3p9); a prototype need name no
        parameter (6.7.6.3p1), and (void) and () are no parameters.
        """
        if self._quals_extract(getattr(node, "quals", None), coord):
            self._reject(coord, "RejectUnsupported(qualified function type)")
        ret_decl = node.type
        # 6.7.6.3p1
        if isinstance(ret_decl, (c_ast.FuncDecl, c_ast.ArrayDecl)):
            self._reject(
                coord, "RejectUnsupported(function returning a function or an array)"
            )
            raise Reject("unreachable")
        ret = (
            self._ptr_type(ret_decl)
            if isinstance(ret_decl, c_ast.PtrDecl)
            else self._scalar_type(ret_decl)
        )
        given = node.args.params if node.args else []
        if any(isinstance(p, c_ast.ID) for p in given):
            # 6.7.6.3p3: only in a definition, and not supported there
            self._reject(coord, "RejectUnsupported(identifier list)")
        params: list[object] = []
        self._plist += 1
        for p in [] if self._void_params(given) else given:
            if isinstance(p, c_ast.EllipsisParam):
                self._reject(coord, "RejectUnsupported(variadic function type)")
                raise Reject("unreachable")
            params.append(self._param_type(p.type))
        self._plist -= 1
        return {"fn": ret, "params": params}

    def _ptr_type(self, node: c_ast.PtrDecl) -> object:
        """Return {"ptr": pointee, "const": true?} for a PtrDecl.

        The pointee is an integer type, an enum, a typedef'd integer type,
        another pointer (recurses), an array, or a function (FuncDecl under
        this PtrDecl, C11 6.7.6.1).
        """
        coord = getattr(node, "coord", None)
        is_const = self._quals_extract(node.quals, coord)
        inner = node.type
        if isinstance(inner, c_ast.PtrDecl):
            pointee = self._ptr_type(inner)
        elif isinstance(inner, c_ast.TypeDecl):
            inner_coord = getattr(inner, "coord", coord)
            inner_const = self._quals_extract(inner.quals, inner_coord)
            ty_json = self._ident_type_json(inner.type, inner_coord, typedef_name=None)
            pointee = self._type_with_const(ty_json, inner_const)
        elif isinstance(inner, c_ast.ArrayDecl):
            pointee = self._local_type(inner)
        elif isinstance(inner, c_ast.FuncDecl):
            pointee = self._fn_type(inner, coord)
        else:
            self._reject(coord, "RejectPointer")
            raise Reject("unreachable")
        result: dict = {"ptr": pointee}
        if is_const:
            result["const"] = True
        return result

    def _param_type(self, node: object) -> object:
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.TypeDecl):
            is_const = self._quals_extract(node.quals, coord)
            ty_json = self._ident_type_json(node.type, coord, typedef_name=None)
            return self._type_with_const(ty_json, is_const)
        if isinstance(node, c_ast.ArrayDecl):
            # read as the pointer it is adjusted to (C11 6.7.6.3p7), after
            # its length's check; a const in the brackets is the pointer's
            ty: dict = {"array": self._local_type(node.type)}  # type: ignore[type-arg]
            if node.dim is not None:
                self._check_dim(node.dim, coord)
                ty["len"] = self._const(node.dim)
            if self._quals_extract(node.dim_quals, coord):
                ty["const"] = True
            return ty
        if isinstance(node, c_ast.PtrDecl):
            return self._ptr_type(node)
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    def _obj_type(self, node: c_ast.Decl) -> object:
        """A declared object's type; an array of unknown size with an
        initializer list or a string literal is open, its length the
        initializer's (C11 6.7.9p14, p22)."""
        t = node.type
        init = node.init
        if (
            isinstance(t, c_ast.ArrayDecl)
            and t.dim is None
            and (
                isinstance(init, c_ast.InitList)
                or (isinstance(init, c_ast.Constant) and init.type == "string")
            )
        ):
            return {"array": self._local_type(t.type), "open": True}
        return self._local_type(t)

    def _check_dim(self, dim: object, coord: object) -> None:
        """An array length naming anything but an enumeration constant or
        an offsetof's type and members makes a variable length array, which
        is not supported; one naming an object only in a sizeof e is an
        integer constant expression (6.6p6), unless its operand has a
        variable length array type (6.5.3.4p2)."""
        if any(
            n not in self._enum_consts for n in _names(dim, True, self._enum_consts)
        ):
            self._reject(coord, "RejectVLA")

    def _local_type(self, node: object) -> object:
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.TypeDecl):
            is_const = self._quals_extract(node.quals, coord)
            ty_json = self._ident_type_json(node.type, coord, typedef_name=None)
            return self._type_with_const(ty_json, is_const)
        if isinstance(node, c_ast.ArrayDecl):
            if node.dim is None:
                self._reject(coord, "RejectUnsupported(ArrayDecl without length)")
            self._check_dim(node.dim, coord)
            # in the text's order, since a length may declare a tag: the
            # specifier, this length, the element's own
            spec = node.type
            while not isinstance(spec, c_ast.TypeDecl):
                spec = spec.type
            if isinstance(spec.type, (c_ast.Struct, c_ast.Union)):
                self._register_struct(spec.type, coord)
            n = self._const(node.dim)
            return {"array": self._local_type(node.type), "len": n}
        if isinstance(node, c_ast.PtrDecl):
            return self._ptr_type(node)
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    # ── params ────────────────────────────────────────────────────────────────

    def _void_params(self, params: list[Any]) -> bool:
        """C11 6.7.6.3p10: (void) means no parameters."""
        if len(params) != 1:
            return False
        p = params[0]
        return (
            not isinstance(p, c_ast.EllipsisParam)
            and p.name is None
            and isinstance(p.type, c_ast.TypeDecl)
            and isinstance(p.type.type, c_ast.IdentifierType)
            and p.type.type.names == ["void"]
        )

    def _params(self, param_list: Any) -> list:  # type: ignore[type-arg]
        # () in a definition: no parameters, and no prototype (6.9.1p7)
        if param_list is None:
            return []
        params = param_list.params
        if self._void_params(params):
            return []
        result = []
        self._plist += 1
        for p in params:
            if isinstance(p, c_ast.EllipsisParam):
                raise Reject("RejectUnsupported(EllipsisParam)")
            # C11 6.9.1p5: a definition names every parameter
            if p.name is None:
                self._reject(
                    getattr(p, "coord", None),
                    "RejectUnsupported(parameter without a name)",
                )
            if p.name in _LIB_PROTOS and p.name in self._libs:
                # it hides the declared function (6.2.1p4)
                self._reject(
                    getattr(p, "coord", None),
                    f"RejectUnsupported({p.name} hides the library function)",
                )
            ty = self._param_type(p.type)
            name = self._declare(p.name, param=True)
            # 6.7.6.3p2: register is a parameter's only storage class
            st = self._storage(p) if isinstance(p, c_ast.Decl) else ""
            if st not in ("", "register"):
                self._reject(
                    getattr(p, "coord", None), f"RejectUnsupported({st} parameter)"
                )
            if st == "register" and name is not None:
                self._register.add(name)
            result.append({"name": name, "type": ty})
            # an array at the pointer it is adjusted to (6.7.6.3p7)
            if isinstance(ty, dict) and "array" in ty:
                adj: dict[str, object] = {"ptr": ty["array"]}
                if ty.get("const"):
                    adj["const"] = True
                self._obj(name, adj)
            else:
                self._obj(name, ty)
        self._plist -= 1
        return result

    # ── function ──────────────────────────────────────────────────────────────

    def _lib_decl(self, node: c_ast.Decl) -> None:
        """A file-scope function declaration: one of the library's, with
        its own prototype; a repeated identical one is one declaration
        (6.7p3)."""
        coord = getattr(node, "coord", None)
        name = node.name
        if name in ("__lib_nonnull", "__lib_ctype", "__lib_int") and not self._lib:
            self._reject(coord, f"RejectUnsupported({name} is the library's own)")
        ret0, params0, clause = _LIB_PROTOS[name]
        if "..." not in params0:
            self._fty(name, {"fn": ret0, "params": params0})
        bad = f"RejectUnsupported({name} not its {clause} prototype)"
        st = self._storage(node)
        if st not in ("", "extern"):
            self._reject(coord, f"RejectUnsupported(storage {st} on {name})")
        # one name, a function and an object or constant before it (6.7p3)
        if name in self._file:
            self._reject(coord, f"RejectUnsupported({name} declared as an object)")
        if name in self._enum_consts:
            self._reject(
                coord, f"RejectUnsupported({name} declared as an enumeration constant)"
            )
        func_decl = node.type
        ret_decl = func_decl.type
        ret = (
            self._ptr_type(ret_decl)
            if isinstance(ret_decl, c_ast.PtrDecl)
            else self._scalar_type(ret_decl)
        )
        # () gives no parameter types, compatible with the prototype when
        # the result is its (6.7.6.3p15); calls still take the prototype.
        # one with parameters too, but clang's -Werror build rejects it
        if func_decl.args is None:
            if _no_typedef(ret) != ret0 or params0:
                self._reject(coord, bad)
            if name not in self._libs:
                self._libs.append(name)
            return
        args = func_decl.args.params
        params: list[object] = []
        self._plist += 1
        for p in [] if self._void_params(args) else args:
            if isinstance(p, c_ast.EllipsisParam):
                # last, after a parameter (6.7.6.3p1), as pycparser parses it
                params.append("...")
                continue
            ty = _no_typedef(self._param_type(p.type))
            # a parameter's own qualifier is not its type's (6.7.6.3p15)
            if isinstance(ty, dict) and ty.pop("const", False) and set(ty) == {"type"}:
                ty = ty["type"]
            params.append(ty)
        self._plist -= 1
        if (_no_typedef(ret), params) != (ret0, params0):
            self._reject(coord, bad)
        if name not in self._libs:
            self._libs.append(name)

    def _link(self, node: c_ast.Decl, block: bool) -> dict:
        """A function declaration's entry in the unit's table, with its
        linkage (C11 6.2.2): static gives internal (p3); none or extern
        keeps a visible earlier declaration's, external without one (p4,
        p5); in a block only extern is allowed (6.7.1p7)."""
        coord = getattr(node, "coord", None)
        name = node.name
        st = self._storage(node)
        if st not in ("", "extern") and (block or st != "static"):
            self._reject(coord, f"RejectUnsupported(storage {st} on {name})")
        prev = self._fdecls.get(name)
        # an object it hides in a block is the visible declaration, of no
        # linkage
        hid = next((s[name] for s in reversed(self._scopes) if name in s), None)
        if prev is None:
            # file, proto: a file-scope declaration so far, and one with a
            # prototype (6.2.7p3)
            prev = {
                "internal": st == "static",
                "redecls": [],
                "np_rets": [],
                "coord": coord,
                "file": False,
                "proto": False,
            }
            self._fdecls[name] = prev
        elif st == "static" and not prev["internal"] or hid and prev["internal"]:
            # p7
            self._reject(coord, f"RejectUnsupported(linkage of {name} changes)")
        if "inline" in (node.funcspec or []) and not prev["internal"]:
            # 6.7.4p7's inline definitions
            self._reject(coord, "RejectUnsupported(inline function)")
        return prev

    def _fn_decl(self, node: c_ast.Decl, block: bool) -> None:
        """A function declaration that is not a definition (C11 6.7.6.3): its
        type, which the validator checks against the definition's (6.7p4);
        in a block it hides an outer object to the block's end (6.2.1p4)."""
        coord = getattr(node, "coord", None)
        name = node.name
        if block and self._scopes[-1].get(name):
            # 6.7p3
            self._reject(coord, f"RejectUnsupported({name} declared as an object)")
        entry = self._link(node, block)
        # one name, a function and an object or constant before it (6.7p3)
        if name in self._file:
            self._reject(coord, f"RejectUnsupported({name} declared as an object)")
        if name in self._enum_consts:
            self._reject(
                coord, f"RejectUnsupported({name} declared as an enumeration constant)"
            )
        proto = node.type.args is not None
        ty = self._fn_type(node.type, coord)
        params = ty["params"]
        assert isinstance(params, list)
        # a parameter's own qualifier is not its type's (6.7.6.3p15)
        for i, p in enumerate(params):
            if isinstance(p, dict) and p.pop("const", False) and set(p) == {"type"}:
                params[i] = p["type"]
        fname = self._ren.get(name, name)
        if proto:
            entry["redecls"].append(ty)
            self._fty(fname, ty)
        else:
            # 6.7.6.3p14: its result only
            entry["np_rets"].append(ty["fn"])
            if fname not in self._ftys:
                # as a definition with () is typed
                self._fty(fname, {"fn": ty["fn"], "params": []})
        if block:
            # a function, so a call by the name stays direct
            key = (id(self._scopes[-1]), name)
            if self._scopes[-1].get(name) != "":
                # first in the block: the composite with the visible prior
                # declaration's (6.2.7p4), none past a hiding object
                sc = next((s for s in reversed(self._scopes[:-1]) if name in s), None)
                if sc is None:
                    proto = proto or entry["file"] and entry["proto"]
                elif sc[name] == "":
                    proto = proto or (id(sc), name) in self._bproto
                # a reused scope id's entry dropped
                self._bproto.discard(key)
            if proto:
                # a later one keeps the composite's prototype
                self._bproto.add(key)
            self._scopes[-1][name] = ""
        else:
            entry["file"] = True
            entry["proto"] = entry["proto"] or proto

    def _func(self, node: c_ast.FuncDef) -> dict:  # type: ignore[type-arg]
        decl = node.decl
        if decl.name in _LIB_PROTOS and self._lib:
            # the library's own, with its prototype
            self._lib_decl(decl)
        elif decl.name in _LIB_PROTOS and decl.name not in self._own:
            # C11 7.1.3: the name is reserved
            self._reject(
                getattr(decl, "coord", None),
                f"RejectUnsupported(definition of {decl.name})",
            )
        entry = self._link(decl, False)
        if not self._lib:
            self._math_def(getattr(decl, "coord", None), decl.name, entry["internal"])
        if not entry["internal"] and (
            self._xdefs.setdefault(decl.name, self._path) != self._path
        ):
            # 6.9p5: one external definition in the program
            self._reject(
                getattr(decl, "coord", None),
                f"RejectUnsupported({decl.name} defined twice)",
            )
        func_decl = decl.type  # FuncDecl
        # visible from here; () gives no prototype (6.9.1p7)
        entry["file"] = True
        entry["proto"] = entry["proto"] or func_decl.args is not None
        if node.param_decls or any(
            isinstance(p, c_ast.ID)
            for p in (func_decl.args.params if func_decl.args else [])
        ):
            # 6.9.1p13, an obsolescent form (6.11.7)
            self._reject(
                getattr(decl, "coord", None), "RejectUnsupported(identifier list)"
            )
        ret_decl = func_decl.type  # TypeDecl or PtrDecl
        ret = (
            self._ptr_type(ret_decl)
            if isinstance(ret_decl, c_ast.PtrDecl)
            else self._scalar_type(ret_decl)
        )
        self._enter()
        self._used = set()
        self._taken = (
            _names(node)
            | set(self._enum_consts)
            | set(self._typedefs)
            | self._snames
            | self._src
        )
        self._register = set()
        self._func_name = decl.name
        # the last function's objects out of scope
        self._objs = {k: v for k, v in self._objs.items() if k in self._snames}
        params = self._params(func_decl.args)
        fname = self._ren.get(decl.name, decl.name)
        self._fty(fname, {"fn": ret, "params": [p["type"] for p in params]})
        body = self._block(node.body)
        self._leave()
        result: dict = {  # type: ignore[type-arg]
            "kind": "func",
            "name": fname,
            "ret": ret,
            "params": params,
            "body": body,
        }
        loc = self._loc_dict(getattr(decl, "coord", None))
        if loc:
            result["loc"] = loc
        if self._lib:
            result["lib"] = True
        return result

    # ── statements ────────────────────────────────────────────────────────────

    def _block(self, node: c_ast.Compound) -> list:  # type: ignore[type-arg]
        return self._items(node.block_items or [])

    def _items(self, items: list) -> list:  # type: ignore[type-arg]
        result = []
        for i, item in enumerate(items):
            fn = isinstance(item, c_ast.Decl) and isinstance(item.type, c_ast.FuncDecl)
            scope = self._scopes[-1]
            if isinstance(item, c_ast.Decl) and not fn and scope.get(item.name) == "":
                # 6.7p3: a function declared in this block
                self._reject(
                    getattr(item, "coord", None),
                    f"RejectUnsupported({item.name} declared as an object)",
                )
            if isinstance(item, c_ast.StaticAssert):
                self._static_assert(item)
            elif fn and (item.name in self._own or item.name not in _LIB_PROTOS):
                self._fn_decl(item, True)
            elif _is_object(item) and set(item.storage or []) & {"static", "extern"}:
                self._block_static(item)
            elif (
                isinstance(item, c_ast.Decl)
                and isinstance(item.type, (c_ast.Struct, c_ast.Union))
                and not (item.quals or item.storage)
            ):
                # a tag alone, no object (6.7.2.3p7); with a qualifier or a
                # storage class gcc and clang differ on what it declares
                self._register_struct(item.type, item.coord, lone=True)
            else:
                nxt = items[i + 1] if i + 1 < len(items) else None
                result.extend(self._stmts(item, nxt))
        return result

    def _block_or_single(self, node: object) -> list:  # type: ignore[type-arg]
        # a loop or if substatement is a block (C11 6.8.4p3, 6.8.5p5)
        self._enter()
        if isinstance(node, c_ast.Compound):
            body = self._block(node)
        else:
            body = self._stmts(node)
        self._leave()
        return body

    def _stmts(self, node: object, nxt: object = None) -> list[dict[str, Any]]:
        # a labeled statement is its marker, then its statement; a null
        # statement is nothing (6.8.3)
        if isinstance(node, c_ast.Label):
            coord = getattr(node, "coord", None)
            self._labeled(coord, node.stmt, nxt)
            mark: dict[str, Any] = {"kind": "label", "name": node.name}
            loc = self._loc_dict(coord)
            if loc:
                mark["loc"] = loc
            return [mark] + self._stmts(node.stmt, nxt)
        if isinstance(node, c_ast.EmptyStatement):
            return []
        return [self._stmt(node)]

    def _labeled(self, coord: object, stmt: object, nxt: object) -> None:
        # a label labels a statement (6.8.1); with none after it pycparser
        # makes an empty one at the label's own place
        if isinstance(stmt, c_ast.EmptyStatement) and str(stmt.coord) == str(coord):
            if isinstance(nxt, c_ast.Decl):
                self._reject(coord, "RejectUnsupported(label on a declaration)")
            self._reject(coord, "RejectUnsupported(label at the end of a block)")

    def _stmt(self, node: object) -> dict:  # type: ignore[type-arg]
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.Decl):
            result = self._decl_stmt(node)
        elif isinstance(node, c_ast.Assignment):
            result = self._assign_stmt(node)
        elif isinstance(node, c_ast.If):
            result = self._if_stmt(node)
        elif isinstance(node, c_ast.While):
            result = self._while_stmt(node)
        elif isinstance(node, c_ast.DoWhile):
            result = self._dowhile_stmt(node)
        elif isinstance(node, c_ast.For):
            result = self._for_stmt(node)
        elif isinstance(node, c_ast.Switch):
            result = self._switch_stmt(node)
        elif isinstance(node, c_ast.Compound):
            self._enter()
            result = {"body": self._block(node), "kind": "block"}
            self._leave()
        elif isinstance(node, c_ast.Break):
            result = {"kind": "break"}
        elif isinstance(node, c_ast.Return):
            result = self._return_stmt(node)
        elif isinstance(node, c_ast.Goto):
            result = {"kind": "goto", "label": node.name}
        elif isinstance(node, c_ast.Continue):
            result = {"kind": "continue"}
        else:
            # expression-as-statement
            result = {"kind": "exprstmt", "expr": self._expr(node)}
        loc = self._loc_dict(coord)
        if loc:
            result["loc"] = loc  # type: ignore[assignment]
        return result

    def _decl_stmt(self, node: c_ast.Decl) -> dict:  # type: ignore[type-arg]
        if node.bitsize is not None:
            raise Reject("RejectBitfield")
        coord = getattr(node, "coord", None)
        st = self._storage(node)
        if st in ("static", "extern"):
            # a for declaration (6.8.5p3), or not an object in a block
            self._reject(coord, f"RejectUnsupported({st} declaration here)")
        ty = self._obj_type(node)
        if node.name in _LIB_PROTOS and node.name in self._libs:
            # it hides the declared function (6.2.1p4)
            self._reject(
                coord, f"RejectUnsupported({node.name} hides the library function)"
            )
        name = self._declare(node.name)
        if st == "register":
            # 6.3.2.1p3: a register array has no address to decay to
            if isinstance(ty, dict) and "array" in ty:
                self._reject(coord, "RejectUnsupported(register array)")
            self._register.add(name)
        result: dict = {"kind": "decl", "name": name, "type": ty}  # type: ignore[type-arg]
        # in scope in its own initializer (6.2.1p7)
        self._obj(name, ty)
        if node.init is not None:
            result["init"] = self._expr(node.init)
            self._obj(name, ty, result["init"])
        return result

    def _assign_stmt(self, node: c_ast.Assignment) -> dict:  # type: ignore[type-arg]
        return {
            "kind": "assign",
            "lhs": self._lv(node.lvalue),
            "op": node.op,
            "rhs": self._expr(node.rvalue),
        }

    # a selection or iteration statement is a block of its own, and so is
    # its substatement (C11 6.8.4p3, 6.8.5p5)
    def _if_stmt(self, node: c_ast.If) -> dict:  # type: ignore[type-arg]
        self._enter()
        result: dict = {  # type: ignore[type-arg]
            "cond": self._expr(node.cond),
            "kind": "if",
            "then": self._block_or_single(node.iftrue),
        }
        if node.iffalse is not None:
            result["else"] = self._block_or_single(node.iffalse)
        self._leave()
        return result

    def _while_stmt(self, node: c_ast.While) -> dict:  # type: ignore[type-arg]
        self._enter()
        # first, since the body sees a tag it declares
        cond = self._expr(node.cond)
        body = self._block_or_single(node.stmt)
        self._leave()
        return {"body": body, "cond": cond, "kind": "while"}

    def _dowhile_stmt(self, node: c_ast.DoWhile) -> dict:  # type: ignore[type-arg]
        self._enter()
        body = self._block_or_single(node.stmt)
        cond = self._expr(node.cond)
        self._leave()
        return {"body": body, "cond": cond, "kind": "dowhile"}

    def _for_stmt(self, node: c_ast.For) -> dict:  # type: ignore[type-arg]
        # init declarations scope the loop (C11 6.8.5p5): a block holds them,
        # then the loop
        self._enter()
        decls = []
        result: dict = {"kind": "for"}  # type: ignore[type-arg]
        if isinstance(node.init, c_ast.DeclList):
            decls = [self._stmt(d) for d in node.init.decls]
        elif node.init is not None:
            result["init"] = self._expr_as_stmt(node.init)
        if node.cond is not None:
            result["cond"] = self._expr(node.cond)
        if node.next is not None:
            result["step"] = self._expr_as_stmt(node.next)
        result["body"] = self._block_or_single(node.stmt)
        self._leave()
        if not decls:
            return result
        loc = self._loc_dict(getattr(node, "coord", None))
        if loc:
            result["loc"] = loc
        return {"body": decls + [result], "kind": "block"}

    def _expr_as_stmt(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.Assignment):
            result = self._assign_stmt(node)
        elif isinstance(node, c_ast.Decl):
            result = self._decl_stmt(node)
        else:
            result = {"kind": "exprstmt", "expr": self._expr(node)}
        coord = getattr(node, "coord", None)
        loc = self._loc_dict(coord)
        if loc:
            result["loc"] = loc
        return result

    def _switch_stmt(self, node: c_ast.Switch) -> dict:  # type: ignore[type-arg]
        if not isinstance(node.stmt, c_ast.Compound):
            raise Reject(f"RejectUnsupported(Switch.stmt={type(node.stmt).__name__})")
        self._enter()
        scrut = self._expr(node.cond)
        self._enter()
        cases = self._switch_cases(node.stmt.block_items or [])
        self._leave()
        self._leave()
        return {"cases": cases, "kind": "switch", "scrut": scrut}

    def _switch_cases(self, items: list) -> list:  # type: ignore[type-arg]
        result = []
        i = 0
        # items before the first label: never entered (6.8.4.2p7)
        leading = []
        while i < len(items) and not isinstance(items[i], (c_ast.Case, c_ast.Default)):
            leading.append(items[i])
            i += 1
        if leading:
            result.append({"body": self._items(leading), "vals": []})
        for item in items[i:]:
            ss = getattr(item, "stmts", None) or []
            if ss:
                self._labeled(item.coord, ss[0], ss[1] if len(ss) > 1 else None)
            if isinstance(item, c_ast.Case):
                # the label before its body's declarations
                vals = [self._const(item.expr)]
                result.append({"body": self._items(item.stmts or []), "vals": vals})
            elif isinstance(item, c_ast.Default):
                result.append(
                    {
                        "body": self._items(item.stmts or []),
                        "vals": "default",
                    }
                )
            else:
                raise Reject(f"RejectUnsupported({type(item).__name__})")
        return result

    def _return_stmt(self, node: c_ast.Return) -> dict:  # type: ignore[type-arg]
        result: dict = {"kind": "return"}  # type: ignore[type-arg]
        if node.expr is not None:
            result["value"] = self._expr(node.expr)
        return result

    # ── lvalues ───────────────────────────────────────────────────────────────

    def _no_stream_store(self, node: c_ast.ID) -> None:
        """A store to a standard stream, or its address taken: the library
        writes to the stream it names, not to the object's value."""
        if self._resolve(node.name) in _STREAMS:
            self._reject(node.coord, "RejectUnsupported(store to a standard stream)")

    def _lv(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.ID):
            self._no_stream_store(node)
            return self._expr(node)
        if isinstance(node, c_ast.ArrayRef):
            return {
                "base": self._expr(node.name),
                "idx": self._expr(node.subscript),
                "kind": "index",
            }
        if isinstance(node, c_ast.UnaryOp) and node.op == "*":
            return {"e": self._expr(node.expr), "kind": "deref"}
        if isinstance(node, c_ast.StructRef):
            return self._member(node)
        if isinstance(node, c_ast.CompoundLiteral):
            return self._expr(node)
        raise Reject(f"RejectUnsupported(lvalue:{type(node).__name__})")

    def _member(self, node: c_ast.StructRef) -> dict:  # type: ignore[type-arg]
        result: dict = {  # type: ignore[type-arg]
            "e": self._expr(node.name),
            "field": node.field.name,
            "kind": "member",
        }
        if node.type == "->":
            result["arrow"] = True
        return result

    # ── expressions ───────────────────────────────────────────────────────────

    def _expr(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.Constant):
            ntype = node.type
            if ntype in ("float", "double", "long double"):
                try:
                    dbl, bits = _parse_float_literal(node.value)
                except Reject as e:
                    self._reject(node.coord, e.args[-1])
                    raise
                return {
                    "bits": bits,
                    "kind": "fltlit",
                    "type": "double" if dbl else "float",
                }
            if ntype == "string":
                return {"bytes": self._string(node), "kind": "strlit"}
            try:
                lit = _parse_int_literal(ntype, node.value)
            except ValueError:
                raise Reject(f"RejectUnsupported(Constant.{ntype})")
            return {
                "kind": "intlit",
                "radix": lit["radix"],
                "suffix": lit["suffix"],
                "value": lit["value"],
            }

        if isinstance(node, c_ast.ID):
            local, glob = self._lookup(node.name)
            if local is None and node.name in self._enum_consts:
                return {"kind": "enumconst", "name": node.name}
            # 6.2.1p7: a file-scope name is in scope after its declarator
            if local is None and node.name in self._gname:
                self._reject(
                    getattr(node, "coord", None),
                    f"RejectUnsupported({node.name} used before its declaration)",
                )
            if local is None:
                self._no_math(node)
            # a designator with no declaration visible (6.5.1p2); a
            # variadic one's type, which no pointer here has
            if (
                local is None
                and node.name in _LIB_PROTOS
                and node.name not in self._own
            ):
                if node.name not in self._libs:
                    self._reject(
                        node.coord, f"RejectUnsupported({node.name} undeclared)"
                    )
                if "..." in _LIB_PROTOS[node.name][1]:
                    self._reject(
                        node.coord, f"RejectUnsupported(address of {node.name})"
                    )
            elif (
                local is None
                and node.name in self._fnames
                and (node.name in self._own or node.name not in _LIB_PROTOS)
            ):
                e = self._fdecls.get(node.name)
                inner = [sc for sc in self._scopes if sc.get(node.name) == ""]
                if e is None or not (e["file"] or inner):
                    self._reject(
                        node.coord, f"RejectUnsupported({node.name} undeclared)"
                    )
            if local is None and node.name in self._undef:
                # 6.9p3
                self._reject(
                    node.coord, f"RejectUnsupported({node.name} not defined here)"
                )
            if glob and local is not None:
                self._seen.add(local)
                if not self._sizeof:
                    self._uses.add(local)
            return {"kind": "var", "name": local or self._ren.get(node.name, node.name)}

        if isinstance(node, c_ast.BinaryOp):
            valid = {
                "+",
                "-",
                "*",
                "/",
                "%",
                "<",
                "<=",
                ">",
                ">=",
                "==",
                "!=",
                "&&",
                "||",
                "&",
                "|",
                "^",
                "<<",
                ">>",
            }
            if node.op not in valid:
                raise Reject(f"RejectUnsupported(BinaryOp.op={node.op})")
            return {
                "kind": "binop",
                "l": self._expr(node.left),
                "op": node.op,
                "r": self._expr(node.right),
            }

        if isinstance(node, c_ast.UnaryOp):
            return self._unary_expr(node)

        if isinstance(node, c_ast.TernaryOp):
            return {
                "cond": self._expr(node.cond),
                "t": self._expr(node.iftrue),
                "f": self._expr(node.iffalse),
                "kind": "ternary",
            }

        if isinstance(node, c_ast.ExprList):
            # comma operator: left fold
            exprs = node.exprs
            result = self._expr(exprs[0])
            for e in exprs[1:]:
                result = {"first": result, "kind": "comma", "second": self._expr(e)}
            return result

        if isinstance(node, c_ast.ArrayRef):
            return {
                "base": self._expr(node.name),
                "idx": self._expr(node.subscript),
                "kind": "index",
            }

        if isinstance(node, c_ast.StructRef):
            return self._member(node)

        # pycparser reads offsetof itself, a keyword
        if (
            isinstance(node, c_ast.FuncCall)
            and getattr(node.name, "name", None) == "offsetof"
        ):
            return self._offsetof(node)

        if isinstance(node, c_ast.FuncCall):
            # a name no object has is a function's, called by name; any
            # other callee is a pointer to a function (6.5.2.2p1)
            direct = (
                isinstance(node.name, c_ast.ID)
                and self._lookup(node.name.name)[0] is None
            )
            if direct and (
                node.name.name in _FLT_CLASS or node.name.name in _FLT_CONSTS
            ):
                return self._flt_builtin(node)
            fn = None if direct else self._expr(node.name)
            args = [self._expr(a) for a in (node.args.exprs if node.args else [])]
            if fn is not None:
                return {"args": args, "fn": fn, "kind": "callptr"}
            name = node.name.name
            self._no_math(node.name)
            # called before its declaration: undeclared (6.5.1p2)
            own = name in self._own
            if name in _LIB_C and name not in self._libs and not own:
                self._reject(node.coord, f"RejectUnsupported({name} undeclared)")
            if name in _LIB_PROTOS and name not in self._libs and not own:
                self._unseen.add(name)
            call = {"args": args, "kind": "call", "name": self._ren.get(name, name)}
            e = self._fdecls.get(name)
            inner = [sc for sc in self._scopes if sc.get(name) == ""]
            if (own or name not in _LIB_PROTOS) and (
                e is None or not (e["file"] or inner)
            ):
                # no declaration visible (6.5.1p2)
                self._reject(node.coord, f"RejectUnsupported({name} undeclared)")
            if name in self._undef:
                # internal, its unit defines it nowhere (6.9p3)
                self._reject(node.coord, f"RejectUnsupported({name} not defined here)")
            # the visible declaration has no prototype (6.5.2.2p6): the
            # innermost block's, its composite's, or the file's
            proto = (
                (id(inner[-1]), name) in self._bproto
                if inner
                else e is not None and e["proto"]
            )
            if e is not None and (e["file"] or inner) and not proto:
                call["noproto"] = True
            return call

        # assignment expression (e.g. inside comma in min3)
        if isinstance(node, c_ast.Assignment):
            return {
                "kind": "assign",
                "lhs": self._lv(node.lvalue),
                "op": node.op,
                "rhs": self._expr(node.rvalue),
            }

        if isinstance(node, c_ast.Cast):
            coord = getattr(node, "coord", None)
            # Resolve the target type
            type_node = node.to_type
            if not isinstance(type_node, c_ast.Typename):
                self._reject(coord, "RejectUnsupported(Cast.to_type)")
            decl_node = type_node.type
            if isinstance(decl_node, c_ast.PtrDecl):
                ty_final = self._ptr_type(decl_node)
            elif isinstance(decl_node, c_ast.TypeDecl):
                is_const = self._quals_extract(decl_node.quals, coord)
                ty_json = self._ident_type_json(
                    decl_node.type, coord, typedef_name=None
                )
                ty_final = self._type_with_const(ty_json, is_const)
            else:
                self._reject(coord, "RejectUnsupported(Cast to non-scalar)")
                raise Reject("unreachable")
            return {
                "e": self._expr(node.expr),
                "kind": "cast",
                "type": ty_final,
            }

        if isinstance(node, c_ast.InitList):
            items = []
            for x in node.exprs:
                item: dict = {}  # type: ignore[type-arg]
                if isinstance(x, c_ast.NamedInitializer):
                    item["desig"] = [
                        {"field": d.name}
                        if self._is_field(d)
                        else {"index": self._const(d)}
                        for d in x.name
                    ]
                    x = x.expr
                item["init"] = self._expr(x)
                items.append(item)
            return {"items": items, "kind": "initlist"}

        if isinstance(node, c_ast.CompoundLiteral):
            # (T){ list } (C11 6.5.2.5): T as a declared object's, an array
            # of unknown size open, its length the list's
            t = node.type.type
            if isinstance(t, c_ast.ArrayDecl) and t.dim is None:
                ty = {"array": self._local_type(t.type), "open": True}
            else:
                ty = self._local_type(t)
            init = self._expr(node.init)
            return {"items": init["items"], "kind": "compound", "type": ty}

        self._reject(
            getattr(node, "coord", None), f"RejectUnsupported({type(node).__name__})"
        )
        raise Reject("unreachable")

    def _offsetof(self, node: c_ast.FuncCall) -> dict[str, Any]:
        """offsetof(type, member-designator) (C11 7.19p3), the repo's
        stddef.h's macro: the type and the designator's steps, written as
        an initializer's designators are, which the importer folds to the
        offset; without stddef.h, undeclared."""
        if not self._included("stddef.h"):
            self._reject(node.coord, "RejectUnsupported(offsetof undeclared)")
        ty, d = node.args.exprs
        # before an index, which may name its tag
        typ = self._local_type(ty.type)
        path: list[dict[str, Any]] = []
        while isinstance(d, (c_ast.StructRef, c_ast.ArrayRef)):
            if isinstance(d, c_ast.StructRef):
                path.append({"field": d.field.name})
            else:
                path.append({"index": self._const(d.subscript)})
            d = d.name
        path.append({"field": d.name})
        return {
            "kind": "offsetof",
            "path": path[::-1],
            "type": typ,
        }

    def _included(self, name: str) -> bool:
        """The repo's header of that name, anywhere in the unit."""
        hdr = os.path.join(_INC, name)
        return any((m := _MARKER.match(t)) and m[2] == hdr for t in self._lines)

    def _math_def(self, coord: Any, name: str, internal: bool) -> None:
        """A file-scope definition of a 7.12 name: reserved with external
        linkage, and with any where math.h is included (C11 7.1.3p1)."""
        if name in _MATH and (not internal or self._included("math.h")):
            self._reject(coord, f"RejectUnsupported(definition of {name})")

    def _no_math(self, node: c_ast.ID) -> None:
        """A function of 7.12 neither modeled nor defined by the program,
        declared or not."""
        if (
            node.name in _MATH
            and node.name not in _LIB_PROTOS
            and node.name not in self._defs
        ):
            self._reject(node.coord, f"RejectUnsupported(math.h's {node.name})")

    def _flt_builtin(self, node: c_ast.FuncCall) -> dict[str, Any]:
        """A builtin of math.h's macros: a constant, with its one argument
        list, or a classification of one operand."""
        name = node.name.name
        args = node.args.exprs if node.args else []
        if name in _FLT_CLASS and len(args) == 1:
            return {"e": self._expr(args[0]), "kind": "unop", "op": name}
        if name in _FLT_CONSTS:
            want, ty, bits = _FLT_CONSTS[name]
            if [getattr(a, "value", None) for a in args] == want:
                return {"bits": bits, "kind": "fltlit", "type": ty}
        self._reject(node.coord, f"RejectUnsupported(arguments of {name})")
        raise Reject("unreachable")

    def _string(self, node: c_ast.Constant) -> list[int]:
        """A string literal's bytes, without the null (C11 6.4.5). pycparser
        joins adjacent literals as text, which can run an escape across the
        join ("\\x1" "2"), so each piece is read from the text parsed."""
        coord = getattr(node, "coord", None)
        if coord is None:
            raise Reject("RejectUnsupported(string literal without a location)")
        line, col = self._index(coord), coord.column - 1
        out: list[int] = []
        first = True
        while True:
            # the next piece: past spaces, line ends and markers, a literal
            # or the end
            while line < len(self._lines) and (
                col >= len(self._lines[line]) or self._lines[line][col].isspace()
            ):
                col += 1
                if col >= len(self._lines[line]):
                    line, col = line + 1, 0
                    while line < len(self._lines) and _MARKER.match(self._lines[line]):
                        line += 1
            if line >= len(self._lines):
                break
            text = self._lines[line]
            if text[col] in "LuU":
                self._reject(coord, "RejectUnsupported(wide or UTF string literal)")
            if text[col] != '"':
                if first:
                    self._reject(coord, "RejectUnsupported(string literal not found)")
                break
            first = False
            col += 1
            while text[col] != '"':
                if text[col] != "\\":
                    out.extend(text[col].encode("utf-8"))
                    col += 1
                    continue
                esc = text[col + 1]
                if esc in _ESCAPE_MAP and esc != "0":
                    out.append(_ESCAPE_MAP[esc])
                    col += 2
                elif esc in _OCT_DIGITS:
                    j = col + 1
                    while j < col + 4 and text[j] in _OCT_DIGITS:
                        j += 1
                    out.append(int(text[col + 1 : j], 8))
                    col = j
                elif esc == "x":
                    j = col + 2
                    while text[j] in _HEX_DIGITS:
                        j += 1
                    if j == col + 2:
                        self._reject(coord, "RejectUnsupported(\\x without digits)")
                    out.append(int(text[col + 2 : j], 16))
                    col = j
                elif esc in "uU":
                    # 6.4.3: a universal character name, as UTF-8 like a
                    # source character; none below A0 but $ @ `, no surrogate
                    k = 4 if esc == "u" else 8
                    digits = text[col + 2 : col + 2 + k]
                    v = (
                        int(digits, 16)
                        if len(digits) == k and all(c in _HEX_DIGITS for c in digits)
                        else -1
                    )
                    if (
                        v < 0
                        or (v < 0xA0 and v not in (0x24, 0x40, 0x60))
                        or 0xD800 <= v <= 0xDFFF
                        or v > 0x10FFFF
                    ):
                        self._reject(
                            coord, "RejectUnsupported(bad universal character name)"
                        )
                    out.extend(chr(v).encode("utf-8"))
                    col += 2 + k
                else:
                    self._reject(coord, f"RejectUnsupported(string escape '\\{esc}')")
                if out[-1] > 255:
                    self._reject(coord, "RejectUnsupported(escape past a char)")
            col += 1
        return out

    def _is_field(self, d: object) -> bool:
        """A designator .f, not [e]: pycparser gives an ID for both, so the
        text parsed before it tells."""
        coord = getattr(d, "coord", None)
        if not isinstance(d, c_ast.ID) or coord is None:
            return False
        line, col = self._index(coord), coord.column - 2
        while line >= 0:
            text = self._lines[line]
            while col >= 0 and text[col].isspace():
                col -= 1
            if col >= 0:
                return text[col] == "."
            line -= 1
            # a marker holds no source
            prev = self._lines[line] if line >= 0 else ""
            col = -1 if _MARKER.match(prev) else len(prev) - 1
        return False

    def _index(self, coord: Any) -> int:
        """The preprocessed line coord names: of a line gcc split, the last
        piece starting at or before its column."""
        at = self._at.get((coord.file, coord.line))
        if not at:
            # []: a header included twice, without a guard
            why = "not found" if at is None else "read twice"
            self._reject(coord, f"RejectUnsupported(source line {why})")
            raise Reject("unreachable")
        return _piece(self._lines, at, coord.column - 1)

    def _unary_expr(self, node: c_ast.UnaryOp) -> dict:  # type: ignore[type-arg]
        op = node.op
        if op == "-":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "-"}
        if op == "+":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "+"}
        if op == "!":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "!"}
        if op == "~":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "~"}
        if op == "p++":
            return {
                "kind": "incdec",
                "op": "++",
                "pos": "post",
                "target": self._lv(node.expr),
            }
        if op == "p--":
            return {
                "kind": "incdec",
                "op": "--",
                "pos": "post",
                "target": self._lv(node.expr),
            }
        if op == "++":
            return {
                "kind": "incdec",
                "op": "++",
                "pos": "pre",
                "target": self._lv(node.expr),
            }
        if op == "--":
            return {
                "kind": "incdec",
                "op": "--",
                "pos": "pre",
                "target": self._lv(node.expr),
            }
        coord = getattr(node, "coord", None)
        if op == "&":
            # 6.5.3.2p1: a register object has no address
            base = node.expr
            while isinstance(base, c_ast.StructRef) and base.type == ".":
                base = base.name
            if (
                isinstance(base, c_ast.ID)
                and self._resolve(base.name) in self._register
            ):
                self._reject(coord, "RejectUnsupported(address of register object)")
            if isinstance(node.expr, c_ast.ID):
                self._no_stream_store(node.expr)
            return {"e": self._expr(node.expr), "kind": "addrof"}
        if op == "*":
            return {"e": self._expr(node.expr), "kind": "deref"}
        # C11 6.5.3.4: a type name, or an expression; _Alignof takes only a type
        if op == "sizeof" and not isinstance(node.expr, c_ast.Typename):
            # 6.5.3.4p2: not evaluated
            self._sizeof += 1
            e = self._expr(node.expr)
            self._sizeof -= 1
            if not self._ice:
                return {"e": e, "kind": "sizeof"}
            # in a constant expression: every object or function it depends
            # on, through their types and lists too, each once, typed as
            # declared here, for the importer to fold it
            e = _no_vars(e)
            vs: dict[str, object] = {}
            stack: list[tuple[Any, bool]] = [(e, True)]
            while stack:
                n, top = stack.pop()
                if isinstance(n, list):
                    stack.extend((v, top) for v in n)
                    continue
                if not isinstance(n, dict):
                    continue
                if top and n.get("kind") in ("call", "callptr"):
                    self._reject(
                        coord,
                        "RejectUnsupported(sizeof of a call in a constant expression)",
                    )
                v = n["name"] if n.get("kind") == "var" else ""
                rec = self._objs.get(v) or self._ftys.get(v)
                if rec is not None and v not in vs:
                    vs[v] = rec
                    stack.append((rec, False))
                stack.extend((x, top) for x in n.values())
            return {"e": e, "kind": "sizeof", "vars": vs}
        if op in ("sizeof", "_Alignof"):
            kind = "sizeof" if op == "sizeof" else "alignof"
            return {"kind": kind, "type": self._local_type(node.expr.type)}
        self._reject(coord, f"RejectUnsupported(UnaryOp.op={op})")
        raise Reject("unreachable")


# ── main ──────────────────────────────────────────────────────────────────────


def main() -> None:
    args, incs = sys.argv[1:], []
    # -I <dir> pairs, then the units
    while args[:1] == ["-I"] and len(args) > 2:
        incs.append(args[1])
        args = args[2:]
    if not args or args[0] == "-I":
        print(
            "usage: c_to_json.py [-I <dir>]... <file.c> [<file.c> ...]", file=sys.stderr
        )
        sys.exit(1)
    try:
        result = Exporter().export(args, incs)
        print(json.dumps(result, indent=2, sort_keys=True))
    except Reject as exc:
        print(exc.args[0], file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()

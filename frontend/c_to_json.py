#!/usr/bin/env python3
"""pycparser -> curated JSON AST exporter for the lean-c-semantics surface language."""

from __future__ import annotations

import json
import os
import re
import sys
from typing import Any

from pycparser import CParser, c_ast  # type: ignore[import-untyped]

# ── comment stripper ──────────────────────────────────────────────────────────

_COMMENT_RE = re.compile(
    r'"(?:[^"\\]|\\.)*"'  # string literal – keep
    r"|'(?:[^'\\]|\\.)*'"  # char literal – keep
    r"|//[^\n]*"  # line comment – drop
    r"|/\*.*?\*/",  # block comment – drop
    re.DOTALL,
)


def _strip_comments(src: str) -> str:
    def _rep(m: re.Match[str]) -> str:
        s = m.group(0)
        if s.startswith("/*"):
            # blanks that keep every line and column
            return re.sub(r"[^\n]", " ", s)
        if s.startswith("//"):
            return ""
        return s

    return _COMMENT_RE.sub(_rep, src)


# ── rejection ─────────────────────────────────────────────────────────────────


class Reject(Exception):
    pass


def _loc_str(path: str, coord: object | None) -> str:
    """GNU-format location string: file:line:col or file:line."""
    if coord is None:
        return ""
    line = getattr(coord, "line", None)
    col = getattr(coord, "column", None)
    if line is None:
        return ""
    col_part = f":{col}" if col is not None else ""
    return f"{path}:{line}{col_part}"


# ── integer type specifier table ─────────────────────────────────────────────
# Maps sorted tuple of specifier keywords to canonical JSON type name.
# Covers all 12 integer types and their C spelling variants.

_ITYPE_MAP: dict[tuple[str, ...], str] = {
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
}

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


# ── exporter ──────────────────────────────────────────────────────────────────


def _names(node: Any) -> set[str]:
    """Every identifier declared or referenced under node."""
    out: set[str] = set()
    stack = [node]
    while stack:
        n = stack.pop()
        if isinstance(n, (c_ast.Decl, c_ast.ID)) and n.name:
            out.add(n.name)
        stack.extend(child for _, child in n.children())
    return out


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
            if basename != os.path.basename(self._path):
                result["file"] = basename
        if col:
            result["col"] = col
        return result

    def _reject(self, coord: object, msg: str) -> None:
        """Raise Reject with GNU-format location prefix when coord is available."""
        loc = _loc_str(self._path, coord)
        raise Reject(f"{loc}: {msg}" if loc else msg)

    def _declare(self, name: str) -> str:
        """Bind name in the innermost scope; a name another scope of this
        function already declared gets a fresh one (C11 6.2.1p4), so names
        stay unique per function."""
        scope = self._scopes[-1]
        if name in scope:
            return scope[name]  # same scope twice: validation rejects it
        new, k = name, 0
        while new in self._used or (k > 0 and new in self._taken):
            k += 1
            new = f"{name}_{k}"
        self._used.add(new)
        scope[name] = new
        return new

    def _resolve(self, name: str) -> str | None:
        for scope in reversed(self._scopes):
            if name in scope:
                return scope[name]
        return None

    def _register_enum(self, node: c_ast.Enum, coord: object) -> str:
        """Process an enum definition; register members; return tag name.
        An explicit value is emitted as its expression, which the importer
        evaluates as an integer constant expression."""
        tag = node.name or f"__anon{len(self._enums)}"
        if tag in self._enums:
            return tag
        members: list = []
        for e in node.values.enumerators if node.values else []:
            member: dict = {"name": e.name}  # type: ignore[type-arg]
            if e.value is not None:
                member["value"] = self._expr(e.value)
            members.append(member)
            self._enum_consts.add(e.name)
        self._enums[tag] = members
        return tag

    def _register_struct(self, node: Any, coord: object) -> str:
        """Process a struct or union; record its definition, if it has one,
        after the definitions its members need; return its tag. Defined at
        file scope only, each tag once."""
        is_union = isinstance(node, c_ast.Union)
        # an anonymous tag is fixed before the members are read, so a nested
        # anonymous struct gets its own
        tag = node.name or self._anon_tags.setdefault(
            id(node), f"__anon_s{len(self._anon_tags)}"
        )
        if node.decls is None:
            return tag
        for d in node.decls:
            dcoord = getattr(d, "coord", coord)
            if d.bitsize is not None:
                self._reject(dcoord, "RejectBitfield")
            if isinstance(d.type, c_ast.ArrayDecl) and d.type.dim is None:
                self._reject(dcoord, "RejectUnsupported(flexible array member)")
            if not d.name:
                self._reject(dcoord, "RejectUnsupported(anonymous member)")
        if self._scopes:
            self._reject(coord, "RejectUnsupported(struct or union defined in a block)")
        if tag in self._structs:
            self._reject(
                coord, f"RejectUnsupported(struct or union {tag} defined twice)"
            )
        fields = [
            {"name": d.name, "type": self._local_type(d.type)} for d in node.decls
        ]
        result: dict = {"fields": fields, "name": tag}  # type: ignore[type-arg]
        if is_union:
            result["union"] = True
        self._structs[tag] = result
        return tag

    def _static_assert(self, node: c_ast.StaticAssert) -> None:
        """Record a _Static_assert (C11 6.7.10); the type checker checks its
        condition, wherever in the file it appears."""
        # the message is required before C23
        if node.message is None:
            self._reject(
                getattr(node, "coord", None), "RejectUnsupported(StaticAssert)"
            )
        result: dict = {"cond": self._expr(node.cond)}  # type: ignore[type-arg]
        loc = self._loc_dict(getattr(node, "coord", None))
        if loc:
            result["loc"] = loc
        self._asserts.append(result)

    def export(self, path: str) -> dict:  # type: ignore[type-arg]
        self._path = path
        self._typedefs = {}
        self._restrict_count = 0
        self._enums = {}
        self._enum_consts = set()
        self._structs = {}
        self._anon_tags: dict[int, str] = {}
        self._asserts = []
        src = open(path).read()
        # reject preprocessor directives before stripping comments
        for i, line in enumerate(src.splitlines(), 1):
            if line.lstrip().startswith("#"):
                raise Reject(f"{path}:{i}: RejectPreprocessor")
        stripped = _strip_comments(src)
        parser = CParser()
        try:
            tree = parser.parse(stripped, filename=path)
        except Exception as exc:
            raise Reject("RejectUnsupported(ParseError)") from exc
        funcs = []
        for node in tree.ext:
            if isinstance(node, c_ast.FuncDef):
                funcs.append(self._func(node))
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
                and node.type.decls is not None
            ):
                # bare struct or union definition at file scope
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
            else:
                coord = getattr(node, "coord", None)
                self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        result: dict = {
            "file": os.path.basename(path),
            "functions": funcs,
            "schema_version": 8,
        }
        if self._enums:
            result["enums"] = [
                {"members": v, "name": k} for k, v in self._enums.items()
            ]
        if self._structs:
            result["structs"] = list(self._structs.values())
        if self._asserts:
            result["asserts"] = self._asserts
        return result

    def _register_typedef(self, node: c_ast.Decl) -> None:
        """Register a typedef from a Decl node with storage=["typedef"]."""
        name = node.name
        coord = getattr(node, "coord", None)
        ty_node = node.type
        if isinstance(ty_node, c_ast.TypeDecl):
            try:
                ty_json = self._ident_type_json(ty_node.type, coord, typedef_name=None)
            except Reject:
                self._reject(coord, f"RejectUnsupported(typedef to non-scalar: {name})")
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
            except Reject:
                self._reject(coord, f"RejectUnsupported(typedef to non-scalar: {name})")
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
            if any(x in names for x in ("float", "double")):
                self._reject(coord, "RejectFloat")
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

    def _ptr_type(self, node: c_ast.PtrDecl) -> object:
        """Return {"ptr": pointee, "const": true?} for a PtrDecl.

        The pointee is an integer type, an enum, a typedef'd integer type,
        another pointer (recurses), or an array; a pointer to a function
        (FuncDecl under this PtrDecl) still gives RejectPointer.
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
                ty["len"] = self._expr(node.dim)
            if self._quals_extract(node.dim_quals, coord):
                ty["const"] = True
            return ty
        if isinstance(node, c_ast.PtrDecl):
            return self._ptr_type(node)
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    def _check_dim(self, dim: object, coord: object) -> None:
        """An array length naming anything but an enumeration constant makes
        a variable length array, which is not supported."""
        if any(n not in self._enum_consts for n in _names(dim)):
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
            return {"array": self._local_type(node.type), "len": self._expr(node.dim)}
        if isinstance(node, c_ast.PtrDecl):
            return self._ptr_type(node)
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    # ── params ────────────────────────────────────────────────────────────────

    def _params(self, param_list: Any) -> list:  # type: ignore[type-arg]
        # () is unspecified in standard C; in a single-translation-unit setting
        # there are no external callers to satisfy, so treat it as no parameters.
        if param_list is None:
            return []
        params = param_list.params
        # C11 6.7.6.3p10: (void) means no parameters.
        if len(params) == 1:
            p = params[0]
            if (
                not isinstance(p, c_ast.EllipsisParam)
                and p.name is None
                and isinstance(p.type, c_ast.TypeDecl)
                and isinstance(p.type.type, c_ast.IdentifierType)
                and p.type.type.names == ["void"]
            ):
                return []
        result = []
        for p in params:
            if isinstance(p, c_ast.EllipsisParam):
                raise Reject("RejectUnsupported(EllipsisParam)")
            ty = self._param_type(p.type)
            name = self._declare(p.name) if p.name is not None else None
            result.append({"name": name, "type": ty})
        return result

    # ── function ──────────────────────────────────────────────────────────────

    def _func(self, node: c_ast.FuncDef) -> dict:  # type: ignore[type-arg]
        decl = node.decl
        func_decl = decl.type  # FuncDecl
        ret_decl = func_decl.type  # TypeDecl or PtrDecl
        ret = (
            self._ptr_type(ret_decl)
            if isinstance(ret_decl, c_ast.PtrDecl)
            else self._scalar_type(ret_decl)
        )
        self._scopes = [{}]
        self._used = set()
        self._taken = _names(node) | set(self._enum_consts) | set(self._typedefs)
        params = self._params(func_decl.args)
        body = self._block(node.body)
        self._scopes = []
        result: dict = {  # type: ignore[type-arg]
            "kind": "func",
            "name": decl.name,
            "ret": ret,
            "params": params,
            "body": body,
        }
        loc = self._loc_dict(getattr(decl, "coord", None))
        if loc:
            result["loc"] = loc
        return result

    # ── statements ────────────────────────────────────────────────────────────

    def _block(self, node: c_ast.Compound) -> list:  # type: ignore[type-arg]
        return self._items(node.block_items or [])

    def _items(self, items: list) -> list:  # type: ignore[type-arg]
        result = []
        for i, item in enumerate(items):
            if isinstance(item, c_ast.StaticAssert):
                self._static_assert(item)
            # pycparser leaves a block-scope _Static_assert's ';' as an
            # empty statement after it
            elif not (
                isinstance(item, c_ast.EmptyStatement)
                and i > 0
                and isinstance(items[i - 1], c_ast.StaticAssert)
            ):
                result.append(self._stmt(item))
        return result

    def _block_or_single(self, node: object) -> list:  # type: ignore[type-arg]
        # a loop or if substatement is a block (C11 6.8.4p3, 6.8.5p5)
        self._scopes.append({})
        if isinstance(node, c_ast.Compound):
            body = self._block(node)
        else:
            body = [self._stmt(node)]
        self._scopes.pop()
        return body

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
            self._scopes.append({})
            result = {"body": self._block(node), "kind": "block"}
            self._scopes.pop()
        elif isinstance(node, c_ast.Break):
            result = {"kind": "break"}
        elif isinstance(node, c_ast.Return):
            result = self._return_stmt(node)
        elif isinstance(node, c_ast.Goto):
            self._reject(coord, "RejectGoto")
            raise Reject("unreachable")
        elif isinstance(node, c_ast.Continue):
            self._reject(coord, "RejectContinue")
            raise Reject("unreachable")
        elif isinstance(node, c_ast.EmptyStatement):
            self._reject(coord, "RejectUnsupported(EmptyStatement)")
            raise Reject("unreachable")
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
        ty = self._local_type(node.type)
        name = self._declare(node.name)
        result: dict = {"kind": "decl", "name": name, "type": ty}  # type: ignore[type-arg]
        if node.init is not None:
            result["init"] = self._expr(node.init)
        return result

    def _assign_stmt(self, node: c_ast.Assignment) -> dict:  # type: ignore[type-arg]
        valid = {"=", "+=", "-=", "*=", "/=", "%="}
        if node.op not in valid:
            raise Reject(f"RejectUnsupported(Assignment.op={node.op})")
        return {
            "kind": "assign",
            "lhs": self._lv(node.lvalue),
            "op": node.op,
            "rhs": self._expr(node.rvalue),
        }

    def _if_stmt(self, node: c_ast.If) -> dict:  # type: ignore[type-arg]
        result: dict = {  # type: ignore[type-arg]
            "cond": self._expr(node.cond),
            "kind": "if",
            "then": self._block_or_single(node.iftrue),
        }
        if node.iffalse is not None:
            result["else"] = self._block_or_single(node.iffalse)
        return result

    def _while_stmt(self, node: c_ast.While) -> dict:  # type: ignore[type-arg]
        return {
            "body": self._block_or_single(node.stmt),
            "cond": self._expr(node.cond),
            "kind": "while",
        }

    def _dowhile_stmt(self, node: c_ast.DoWhile) -> dict:  # type: ignore[type-arg]
        return {
            "body": self._block_or_single(node.stmt),
            "cond": self._expr(node.cond),
            "kind": "dowhile",
        }

    def _for_stmt(self, node: c_ast.For) -> dict:  # type: ignore[type-arg]
        # init declarations scope the loop (C11 6.8.5p5): a block holds them,
        # then the loop
        self._scopes.append({})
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
        self._scopes.pop()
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
        scrut = self._expr(node.cond)
        self._scopes.append({})
        cases = self._switch_cases(node.stmt.block_items or [])
        self._scopes.pop()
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
            if isinstance(item, c_ast.Case):
                result.append(
                    {
                        "body": self._items(item.stmts or []),
                        "vals": [self._expr(item.expr)],
                    }
                )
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

    def _lv(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.ID):
            return {"kind": "var", "name": self._resolve(node.name) or node.name}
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
            if any(x in ntype for x in ("float", "double")):
                raise Reject("RejectFloat")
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
            local = self._resolve(node.name)
            if local is None and node.name in self._enum_consts:
                return {"kind": "enumconst", "name": node.name}
            return {"kind": "var", "name": local or node.name}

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
                "f": self._expr(node.iffalse),
                "kind": "ternary",
                "t": self._expr(node.iftrue),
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

        if isinstance(node, c_ast.FuncCall):
            if not isinstance(node.name, c_ast.ID):
                raise Reject(
                    f"RejectUnsupported(FuncCall.name={type(node.name).__name__})"
                )
            args = [self._expr(a) for a in (node.args.exprs if node.args else [])]
            return {"args": args, "kind": "call", "name": node.name.name}

        # assignment expression (e.g. inside comma in min3)
        if isinstance(node, c_ast.Assignment):
            valid = {"=", "+=", "-=", "*=", "/=", "%="}
            if node.op not in valid:
                raise Reject(f"RejectUnsupported(Assignment.op={node.op})")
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

        self._reject(
            getattr(node, "coord", None), f"RejectUnsupported({type(node).__name__})"
        )
        raise Reject("unreachable")

    def _unary_expr(self, node: c_ast.UnaryOp) -> dict:  # type: ignore[type-arg]
        op = node.op
        if op == "-":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "-"}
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
            return {"e": self._expr(node.expr), "kind": "addrof"}
        if op == "*":
            return {"e": self._expr(node.expr), "kind": "deref"}
        # C11 6.5.3.4: a type name, or an expression; _Alignof takes only a type
        if op == "sizeof" and not isinstance(node.expr, c_ast.Typename):
            return {"e": self._expr(node.expr), "kind": "sizeof"}
        if op in ("sizeof", "_Alignof"):
            kind = "sizeof" if op == "sizeof" else "alignof"
            return {"kind": kind, "type": self._local_type(node.expr.type)}
        self._reject(coord, f"RejectUnsupported(UnaryOp.op={op})")
        raise Reject("unreachable")


# ── main ──────────────────────────────────────────────────────────────────────


def main() -> None:
    if len(sys.argv) != 2:
        print("usage: c_to_json.py <file.c>", file=sys.stderr)
        sys.exit(1)
    path = sys.argv[1]
    try:
        result = Exporter().export(path)
        print(json.dumps(result, indent=2, sort_keys=True))
    except Reject as exc:
        print(exc.args[0], file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()

"""golden and rejection tests for frontend/c_to_json.py."""

from __future__ import annotations

import json
import os
import subprocess
import sys
from typing import Any

import pytest

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_FRONTEND = os.path.join(_ROOT, "frontend", "c_to_json.py")
_CORPUS = os.path.join(_ROOT, "bench", "corpus")
_GOLDENS = os.path.join(_ROOT, "tests", "golden")
_REJECTS = os.path.join(_ROOT, "tests", "reject")
_LOCATIONS = os.path.join(_ROOT, "tests", "locations")
_TYPES = os.path.join(_ROOT, "tests", "types")

sys.path.insert(0, os.path.join(_ROOT, "frontend"))

from c_to_json import _parse_int_literal  # noqa: E402

_PROGRAMS = sorted(
    name
    for name in os.listdir(_CORPUS)
    if os.path.isfile(os.path.join(_CORPUS, name, "prog.c"))
    or os.path.isfile(os.path.join(_CORPUS, name, "main.c"))
)

_REJECTIONS = [
    ("goto", "RejectUnsupported(ParseError)"),
    ("preprocessor", "RejectUnsupported(include <setjmp.h>)"),
    ("float", "RejectLongDouble"),
    ("flexible", "RejectUnsupported(flexible array member not last)"),
    (
        "struct",
        "RejectUnsupported(struct or union point first declared in a parameter list)",
    ),
    ("vla", "RejectVLA"),
    ("vla_sizeof", "RejectVLA"),
    (
        "typedef_float",
        "RejectUnsupported(typedef to non-scalar: house_t: RejectLongDouble)",
    ),
    ("bitfield", "RejectBitfield"),
    ("label_decl", "RejectUnsupported(label on a declaration)"),
    ("unsupported", "RejectUnsupported(inline function)"),
    ("volatile", "RejectVolatile"),
]

_LOCATION_FIXTURES = [
    "div_zero",
    "loop_retest",
    "no_return",
    "temp_trap",
    "unbound",
    "fallthrough",
    "for_step_trap",
    "switch_prelabel",
    "ptr_traps",
    "indet",
    "arrays",
]

# statement kind strings emitted by the frontend
_STMT_KINDS = {
    "decl",
    "assign",
    "if",
    "while",
    "return",
    "break",
    "exprstmt",
    "switch",
    "dowhile",
    "for",
    "block",
    "label",
    "goto",
    "continue",
}


@pytest.mark.parametrize("name", _PROGRAMS)
def test_golden(name: str) -> None:
    # the program's units: prog.c, or a program's main.c, then its other .c
    # files, in name order
    d = os.path.join(_CORPUS, name)
    first = "main.c" if os.path.isfile(os.path.join(d, "main.c")) else "prog.c"
    other = sorted(f for f in os.listdir(d) if f.endswith(".c") and f != first)
    srcs = [os.path.join(d, f) for f in [first] + other]
    golden = os.path.join(_GOLDENS, f"{name}.json")
    result = subprocess.run(
        ["python3", _FRONTEND] + srcs,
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
    stderr = result.stderr.strip()
    # Accept GNU-format prefix (file:line:col: Error) or bare error name
    assert stderr == error or stderr.endswith(
        f": {error}"
    ), f"expected {error!r} (possibly with location prefix), got {stderr!r}"


def test_golden_schema_version() -> None:
    """Every golden JSON must carry schema_version: 30."""
    for name in _PROGRAMS:
        golden = os.path.join(_GOLDENS, f"{name}.json")
        with open(golden) as f:
            data = json.load(f)
        assert (
            data.get("schema_version") == 30
        ), f"{name}.json missing schema_version: 30"


def test_reject_label_decl_full_message() -> None:
    """a label on a declaration is rejected at the label's file:line:col."""
    result = subprocess.run(
        ["python3", _FRONTEND, "tests/reject/label_decl.c"],
        capture_output=True,
        text=True,
        cwd=_ROOT,
    )
    assert result.returncode == 2
    stderr = result.stderr.strip()
    assert (
        stderr
        == "tests/reject/label_decl.c:3:5: RejectUnsupported(label on a declaration)"
    ), f"unexpected full message: {stderr!r}"


_JUMP_SRC = (
    "int f(int k) {\n"
    "  L1: L2: k++;\n"
    "  out: ;\n"
    "  for (;;) ;\n"
    "  if (k) ; else k++;\n"
    "  { ;; }\n"
    "  switch (k) { case 1: M: k++; break; }\n"
    "  while (k) { continue; }\n"
    "  goto out;\n"
    "}\n"
)


def _at(line: int, col: int) -> dict[str, int]:
    return {"col": col, "line": line}


def test_labels_and_jumps(tmp_path: Any) -> None:
    """a label is its marker before its statement, a null statement is
    nothing, and goto and continue are statements of their own."""
    path = tmp_path / "t.c"
    path.write_text(_JUMP_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    body = json.loads(result.stdout)["functions"][0]["body"]
    assert [s["kind"] for s in body] == [
        "label",
        "label",
        "exprstmt",
        "label",
        "for",
        "if",
        "block",
        "switch",
        "while",
        "goto",
    ]
    assert body[0] == {"kind": "label", "loc": _at(2, 3), "name": "L1"}
    assert body[1] == {"kind": "label", "loc": _at(2, 7), "name": "L2"}
    assert body[3] == {"kind": "label", "loc": _at(3, 3), "name": "out"}
    assert body[4]["body"] == []
    assert body[5]["then"] == [] and len(body[5]["else"]) == 1
    assert body[6]["body"] == []
    case = body[7]["cases"][0]["body"]
    assert [s["kind"] for s in case] == ["label", "exprstmt", "break"]
    assert case[0] == {"kind": "label", "loc": _at(7, 24), "name": "M"}
    assert body[8]["body"] == [{"kind": "continue", "loc": _at(8, 15)}]
    assert body[9] == {"kind": "goto", "label": "out", "loc": _at(9, 3)}


_JUMP_REJECTS = [
    (
        "int f(void) { void *p = &&out; out: return p != 0; }",
        "RejectUnsupported(ParseError)",
    ),
    (
        "int f(void *p) { goto *p; out: return 0; }",
        "RejectUnsupported(ParseError)",
    ),
    (
        "int f(void) { L: int x = 1; goto L; return x; }",
        "t2.c:1:15: RejectUnsupported(label on a declaration)",
    ),
    (
        "int f(int k) { if (k) goto L; return 0; L: }",
        "t3.c:1:41: RejectUnsupported(label at the end of a block)",
    ),
    (
        "int f(int k) { switch (k) { case 1: int x = 1; return x; } return 0; }",
        "t4.c:1:29: RejectUnsupported(label on a declaration)",
    ),
]


def test_jump_rejects(tmp_path: Any) -> None:
    """a label's address, a computed goto, a label on a declaration or on
    no statement at all."""
    for i, (src, error) in enumerate(_JUMP_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(error), f"{src}: {result.stderr}"


def _collect_stmts(obj: Any) -> list[dict]:  # type: ignore[type-arg]
    """Collect body-position statements from a parsed JSON program.

    Recurses into statement-container fields only: body/then/else/cases, plus
    for-header init and step (which are statements, not expressions).
    Never descends into expression sub-fields like rhs/lhs/cond/first/second.
    """
    stmts: list[dict] = []  # type: ignore[type-arg]
    if isinstance(obj, dict):
        if obj.get("kind") in _STMT_KINDS:
            stmts.append(obj)
            # recurse into nested statement-list fields
            for key in ("body", "then", "else"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
            for case in obj.get("cases", []):
                if isinstance(case, dict) and "body" in case:
                    stmts.extend(_collect_stmts(case["body"]))
            # for-header statements (init/step are statements, not expressions)
            for key in ("init", "step"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
        else:
            # top-level program or function: walk into functions/body
            for key in ("functions", "body"):
                if key in obj:
                    stmts.extend(_collect_stmts(obj[key]))
    elif isinstance(obj, list):
        for item in obj:
            stmts.extend(_collect_stmts(item))
    return stmts


@pytest.mark.parametrize("name", _PROGRAMS)
def test_golden_all_stmts_have_loc(name: str) -> None:
    """Every statement object in every corpus golden must have a 'loc' field."""
    with open(os.path.join(_GOLDENS, f"{name}.json")) as f:
        data = json.load(f)
    stmts = _collect_stmts(data)
    for s in stmts:
        assert (
            "loc" in s
        ), f"{name}.json: statement kind={s.get('kind')!r} has no loc: {s}"
    assert len(stmts) > 0, f"{name}.json: no statements found"


def test_div_zero_loc_line_col() -> None:
    """div_zero.c: three statements have exactly the expected line and column."""
    golden = os.path.join(_LOCATIONS, "div_zero.json")
    with open(golden) as f:
        data = json.load(f)
    body = data["functions"][0]["body"]
    assert len(body) == 3, f"expected 3 statements, got {len(body)}"
    # decl r at line 2
    assert body[0]["kind"] == "decl"
    assert body[0]["loc"]["line"] == 2
    assert body[0]["loc"]["col"] == 9
    # assign r = 1/x at line 3
    assert body[1]["kind"] == "assign"
    assert body[1]["loc"]["line"] == 3
    assert body[1]["loc"]["col"] == 5
    # return r at line 4
    assert body[2]["kind"] == "return"
    assert body[2]["loc"]["line"] == 4
    assert body[2]["loc"]["col"] == 5


@pytest.mark.parametrize("name", _LOCATION_FIXTURES)
def test_location_fixture_golden(name: str) -> None:
    """Each location fixture regenerates byte-identically from its .c source."""
    src = os.path.join(_LOCATIONS, f"{name}.c")
    golden = os.path.join(_LOCATIONS, f"{name}.json")
    result = subprocess.run(
        ["python3", _FRONTEND, src],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, f"exporter failed for {name}: {result.stderr}"
    with open(golden) as f:
        expected = f.read()
    assert result.stdout == expected, f"output mismatch for {name}"


# ── type fixture helpers ──────────────────────────────────────────────────────

_TYPE_FIXTURES = [
    "all_types",
    "type_spellings",
    "typedef_basic",
    "typedef_chain",
    "const_param",
    "restrict_drop",
    "cast_expr",
    "lit_radix",
    "enum",
    "void_params",
    "pointer_types",
    "fn_pointers",
]


@pytest.mark.parametrize("name", _TYPE_FIXTURES)
def test_type_fixture_golden(name: str) -> None:
    """Each type fixture regenerates byte-identically from its .c source."""
    src = os.path.join(_TYPES, f"{name}.c")
    golden = os.path.join(_TYPES, f"{name}.json")
    result = subprocess.run(
        ["python3", _FRONTEND, src],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, f"exporter failed for {name}: {result.stderr}"
    with open(golden) as f:
        expected = f.read()
    assert result.stdout == expected, f"output mismatch for {name}"


def test_all_types_canonical() -> None:
    """all_types.c: each function's param and return type matches the 12 canonical names."""
    expected = {
        "f_bool": "bool",
        "f_char": "char",
        "f_schar": "schar",
        "f_uchar": "uchar",
        "f_short": "short",
        "f_ushort": "ushort",
        "f_int": "int",
        "f_uint": "uint",
        "f_long": "long",
        "f_ulong": "ulong",
        "f_llong": "llong",
        "f_ullong": "ullong",
    }
    with open(os.path.join(_TYPES, "all_types.json")) as f:
        data = json.load(f)
    for func in data["functions"]:
        name = func["name"]
        ty = expected[name]
        assert func["ret"] == ty, f"{name}: ret={func['ret']!r}, want {ty!r}"
        assert (
            func["params"][0]["type"] == ty
        ), f"{name}: param type={func['params'][0]['type']!r}, want {ty!r}"


def test_type_spellings_canonical() -> None:
    """type_spellings.c: alternate C spellings all map to the same canonical type."""
    # short variants → "short"
    short_fns = {"f_short_int", "f_signed_short", "f_ssi"}
    # unsigned short → "ushort"
    ushort_fns = {"f_usi"}
    # int variants → "int"
    int_fns = {"f_signed_int", "f_signed"}
    # unsigned int → "uint"
    uint_fns = {"f_unsigned_int", "f_unsigned"}
    # long → "long"
    long_fns = {"f_long_int", "f_signed_long", "f_sli"}
    # ulong → "ulong"
    ulong_fns = {"f_uli"}
    # llong → "llong"
    llong_fns = {"f_lli", "f_sll", "f_slli"}
    # ullong → "ullong"
    ullong_fns = {"f_ulli"}
    mapping = (
        list((n, "short") for n in short_fns)
        + list((n, "ushort") for n in ushort_fns)
        + list((n, "int") for n in int_fns)
        + list((n, "uint") for n in uint_fns)
        + list((n, "long") for n in long_fns)
        + list((n, "ulong") for n in ulong_fns)
        + list((n, "llong") for n in llong_fns)
        + list((n, "ullong") for n in ullong_fns)
    )
    with open(os.path.join(_TYPES, "type_spellings.json")) as f:
        data = json.load(f)
    funcs = {func["name"]: func for func in data["functions"]}
    for fname, expected_ty in mapping:
        assert fname in funcs, f"function {fname!r} not found"
        param_ty = funcs[fname]["params"][0]["type"]
        assert (
            param_ty == expected_ty
        ), f"{fname}: param={param_ty!r}, want {expected_ty!r}"


def test_typedef_name_recorded() -> None:
    """typedef_basic.c: use sites carry 'typedef' field naming the alias."""
    with open(os.path.join(_TYPES, "typedef_basic.json")) as f:
        data = json.load(f)
    funcs = {func["name"]: func for func in data["functions"]}
    p_myint = funcs["f_myint"]["params"][0]["type"]
    assert isinstance(p_myint, dict), f"expected dict, got {p_myint!r}"
    assert p_myint.get("type") == "int", f"resolved type wrong: {p_myint}"
    assert p_myint.get("typedef") == "myint", f"typedef name wrong: {p_myint}"
    p_myulong = funcs["f_myulong"]["params"][0]["type"]
    assert p_myulong.get("type") == "ulong", f"resolved type wrong: {p_myulong}"
    assert p_myulong.get("typedef") == "myulong", f"typedef name wrong: {p_myulong}"


def test_const_type_field() -> None:
    """const_param.c: const parameter emits {'const': true, 'type': 'int'}."""
    with open(os.path.join(_TYPES, "const_param.json")) as f:
        data = json.load(f)
    func = data["functions"][0]
    param_ty = func["params"][0]["type"]
    assert isinstance(param_ty, dict), f"expected dict for const type, got {param_ty!r}"
    assert param_ty.get("const") is True, f"const field wrong: {param_ty}"
    assert param_ty.get("type") == "int", f"base type wrong: {param_ty}"


def test_cast_kind_and_type() -> None:
    """cast_expr.c: cast node has kind='cast', type, and e sub-expression."""
    with open(os.path.join(_TYPES, "cast_expr.json")) as f:
        data = json.load(f)
    func = data["functions"][0]  # f_cast: return (long)x
    ret_val = func["body"][0]["value"]
    assert ret_val["kind"] == "cast", f"expected cast kind, got {ret_val['kind']!r}"
    assert ret_val["type"] == "long", f"expected type='long', got {ret_val['type']!r}"
    assert ret_val["e"]["kind"] == "var", "expected var sub-expr"
    assert ret_val["e"]["name"] == "x"


def test_lit_radix_fields() -> None:
    """lit_radix.c: intlit nodes carry correct radix and suffix fields."""
    with open(os.path.join(_TYPES, "lit_radix.json")) as f:
        data = json.load(f)
    funcs = {func["name"]: func for func in data["functions"]}

    def ret_lit(name: str) -> dict:  # type: ignore[type-arg]
        # body[0] is "return x + <literal>"; the literal is binop.r
        ret = funcs[name]["body"][0]["value"]
        assert ret["kind"] == "binop" and ret["op"] == "+", f"unexpected shape: {ret}"
        return ret["r"]

    assert ret_lit("f_dec")["radix"] == 10
    assert ret_lit("f_hex")["radix"] == 16
    assert ret_lit("f_oct")["radix"] == 8
    assert ret_lit("f_char")["radix"] == "char"
    assert ret_lit("f_char_escape")["radix"] == "char"
    assert ret_lit("f_char_escape")["value"] == 10  # '\n'
    assert ret_lit("f_suffix_u")["suffix"] == "u"
    assert ret_lit("f_suffix_l")["suffix"] == "l"
    assert ret_lit("f_suffix_ul")["suffix"] == "ul"
    assert ret_lit("f_suffix_ll")["suffix"] == "ll"
    assert ret_lit("f_suffix_ull")["suffix"] == "ull"
    # every intlit has value 42 (or 10 for '\n')
    assert ret_lit("f_dec")["value"] == 42
    assert ret_lit("f_hex")["value"] == 42
    assert ret_lit("f_char")["value"] == 42  # ord('*')


# (text, expected value, expected radix, expected suffix)
_INT_LITERAL_CASES = [
    ("0xFF", 0xFF, 16, ""),  # final hex digit F, no suffix: must not be eaten
    ("0xFFFFFFFF", 0xFFFFFFFF, 16, ""),
    ("0xDEADBEEF", 0xDEADBEEF, 16, ""),
    ("0xabcdef", 0xABCDEF, 16, ""),
    ("0x1F", 0x1F, 16, ""),
    ("0x10U", 0x10, 16, "u"),
    ("0x20ul", 0x20, 16, "ul"),
    ("0xFFull", 0xFF, 16, "ull"),
    ("0b1010", 10, 2, ""),
    ("42u", 42, 10, "u"),
    ("42ULL", 42, 10, "ull"),
    ("0", 0, 10, ""),
    ("0xFFu", 0xFF, 16, "u"),  # real suffix after an F digit
]


@pytest.mark.parametrize("text,value,radix,suffix", _INT_LITERAL_CASES)
def test_parse_int_literal_boundary(
    text: str, value: int, radix: int, suffix: str
) -> None:
    """_parse_int_literal: hex digit runs ending in u/U/l/L must not be misread as a suffix."""
    got = _parse_int_literal("int", text)
    assert got == {"value": value, "radix": radix, "suffix": suffix}, f"{text}: {got}"


def test_enum_table_present() -> None:
    """enum.c: top-level 'enums' key is present and contains the direction enum."""
    with open(os.path.join(_TYPES, "enum.json")) as f:
        data = json.load(f)
    assert "enums" in data, "expected 'enums' key in output"
    enums_by_name = {e["name"]: e for e in data["enums"]}
    assert "direction" in enums_by_name, "expected enum 'direction'"
    members = {
        m["name"]: m["value"]["value"] for m in enums_by_name["direction"]["members"]
    }
    assert members == {"NORTH": 0, "SOUTH": 1, "EAST": 2, "WEST": 3}


def _collect_exprs(obj: Any) -> list[dict]:  # type: ignore[type-arg]
    """Recursively collect all expression-shaped dicts with a 'kind' field."""
    exprs: list[dict] = []  # type: ignore[type-arg]
    if isinstance(obj, dict):
        if "kind" in obj and obj["kind"] not in _STMT_KINDS:
            exprs.append(obj)
        for v in obj.values():
            exprs.extend(_collect_exprs(v))
    elif isinstance(obj, list):
        for item in obj:
            exprs.extend(_collect_exprs(item))
    return exprs


def test_enum_enumconst_nodes() -> None:
    """enum.c: expression tree contains enumconst nodes for NORTH/SOUTH/EAST/WEST."""
    with open(os.path.join(_TYPES, "enum.json")) as f:
        data = json.load(f)
    exprs = _collect_exprs(data)
    enumconst_names = {e["name"] for e in exprs if e.get("kind") == "enumconst"}
    assert "NORTH" in enumconst_names, "expected enumconst NORTH"
    assert "SOUTH" in enumconst_names, "expected enumconst SOUTH"
    assert "EAST" in enumconst_names, "expected enumconst EAST"
    assert "WEST" in enumconst_names, "expected enumconst WEST"


def test_enum_type_in_param() -> None:
    """enum.c: f_dir's parameter d has type {"enum": "direction", "typedef": "direction_t"}."""
    with open(os.path.join(_TYPES, "enum.json")) as f:
        data = json.load(f)
    funcs = {func["name"]: func for func in data["functions"]}
    param_ty = funcs["f_dir"]["params"][0]["type"]
    assert isinstance(param_ty, dict), f"expected dict type, got {param_ty!r}"
    assert param_ty.get("enum") == "direction", f"wrong enum field: {param_ty}"
    assert param_ty.get("typedef") == "direction_t", f"wrong typedef field: {param_ty}"


def test_void_params_empty() -> None:
    """void_params.c: f_void(void) and g_empty() both parse to empty params arrays."""
    with open(os.path.join(_TYPES, "void_params.json")) as f:
        data = json.load(f)
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert "f_void" in funcs, "f_void not found in void_params.json"
    assert "g_empty" in funcs, "g_empty not found in void_params.json"
    assert (
        funcs["f_void"]["params"] == []
    ), f"f_void params not empty: {funcs['f_void']['params']}"
    assert (
        funcs["g_empty"]["params"] == []
    ), f"g_empty params not empty: {funcs['g_empty']['params']}"


def test_void_types() -> None:
    """void_params.c: void as a result, a pointee, a const pointee and a cast."""
    with open(os.path.join(_TYPES, "void_params.json")) as f:
        data = json.load(f)
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert funcs["g_void"]["ret"] == "void"
    assert funcs["g_vptr"]["ret"] == {"ptr": "void"}
    cv = {"ptr": {"const": True, "type": "void"}}
    assert funcs["g_cvptr"]["params"][0]["type"] == cv
    assert funcs["g_cvptr"]["body"][0]["expr"]["type"] == "void"


_FLOAT_SRC = (
    "typedef double real;\n"
    "struct pt { float x; double y[2]; };\n"
    "static double sd;\n"
    "real g(float a, const double *p, real r, float *q) {\n"
    "  float b[4];\n"
    "  const double k = *p;\n"
    "  const float c = a;\n"
    "  return r;\n"
    "}\n"
)


def test_float_types(tmp_path: Any) -> None:
    """float and double objects, const ones, pointers to them, arrays and
    struct members of them, a typedef of one, parameters and a result."""
    path = tmp_path / "t.c"
    path.write_text(_FLOAT_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["structs"][0]["fields"] == [
        {"name": "x", "type": "float"},
        {"name": "y", "type": {"array": "double", "len": _lit(2)}},
    ]
    assert data["statics"][0]["type"] == "double"
    g = data["functions"][0]
    real = {"type": "double", "typedef": "real"}
    assert g["ret"] == real
    assert [p["type"] for p in g["params"]] == [
        "float",
        {"ptr": {"const": True, "type": "double"}},
        real,
        {"ptr": "float"},
    ]
    assert [s["type"] for s in g["body"][:3]] == [
        {"array": "float", "len": _lit(4)},
        {"const": True, "type": "double"},
        {"const": True, "type": "float"},
    ]


_FLOAT_REJECTS = [
    ("long double f(void);", "1:13: RejectLongDouble"),
    (
        "typedef long double ld;",
        "1:21: RejectUnsupported(typedef to non-scalar: ld: RejectLongDouble)",
    ),
    ("int f(void) { double _Complex z; return 0; }", "1:31: RejectComplex"),
    ("float _Complex z;", "1:16: RejectComplex"),
    ("int f(_Complex double z);", "1:23: RejectComplex"),
]


def test_float_type_rejects(tmp_path: Any) -> None:
    """long double, a typedef of it, and each _Complex spelling, each with
    its own reason at its declaration."""
    for i, (src, error) in enumerate(_FLOAT_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        want = f"t{i}.c:{error}"
        assert result.stderr.strip().endswith(want), f"{src}: {result.stderr}"


# (text, double, bits): gcc's and clang's bits for each constant
_FLOAT_CONSTANTS = [
    ("1.5", True, 0x3FF8000000000000),
    ("0x1.8p1", True, 0x4008000000000000),
    (".5e-3", True, 0x3F40624DD2F1A9FC),
    ("0.1", True, 0x3FB999999999999A),
    ("0.1f", False, 0x3DCCCCCD),
    ("1e23", True, 0x44B52D02C7E14AF6),
    ("4.9406564584124654e-324", True, 1),
    ("0x1p-1074", True, 1),
    ("2.2250738585072014e-308", True, 0x0010000000000000),
    ("1.17549435e-38f", False, 0x00800000),
    ("0x1p-149f", False, 1),
    ("3.40282347e38f", False, 0x7F7FFFFF),
    # through double it would round to 1.0f, 0x3f800000
    ("1.00000005960464477550f", False, 0x3F800001),
]


def test_float_constants() -> None:
    """_parse_float_literal: decimal and hexadecimal constants read exactly
    and rounded once, to nearest even, to their own type, subnormals
    included."""
    from c_to_json import _parse_float_literal

    for text, dbl, bits in _FLOAT_CONSTANTS:
        got = _parse_float_literal(text)
        assert got == (dbl, bits), f"{text}: {got[0]}, {got[1]:#x}"


_FLOAT_CONST_REJECTS = [
    ("double f(void) { return 1e309; }", "1:25: RejectFloatRange"),
    ("double f(void) { return 1e-400; }", "1:25: RejectFloatRange"),
    ("float f(void) { return 3.5e38f; }", "1:24: RejectFloatRange"),
    ("float f(void) { return 1e-50f; }", "1:24: RejectFloatRange"),
    ("int f(void) { double x = 1.0L; return 0; }", "1:26: RejectLongDouble"),
    (
        "int f(void) {\n  double x;\n  x = 1.0l;\n  return 0;\n}",
        "3:7: RejectLongDouble",
    ),
]


def test_float_constant_rejects(tmp_path: Any) -> None:
    """a constant that rounds to an infinity, a nonzero one that rounds to
    0, and a long double one, each with its reason at the constant."""
    for i, (src, error) in enumerate(_FLOAT_CONST_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        want = f"t{i}.c:{error}"
        assert result.stderr.strip().endswith(want), f"{src}: {result.stderr}"


def test_unary_plus(tmp_path: Any) -> None:
    """unary + on an int and on a double, each a unop of its operand
    (6.5.3.3p1, p2)."""
    path = tmp_path / "t.c"
    path.write_text("int f(int x) { return +x; }\ndouble g(double y) { return +y; }\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    fns = json.loads(result.stdout)["functions"]
    assert [fn["body"][0]["value"] for fn in fns] == [
        {"e": {"kind": "var", "name": "x"}, "kind": "unop", "op": "+"},
        {"e": {"kind": "var", "name": "y"}, "kind": "unop", "op": "+"},
    ]


def test_volatile_rejected() -> None:
    """volatile qualifier is always rejected with RejectVolatile."""
    result = subprocess.run(
        ["python3", _FRONTEND, os.path.join(_ROOT, "tests", "reject", "volatile.c")],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "RejectVolatile" in result.stderr


def test_statics_named() -> None:
    """statics.c: a file-scope object named like a declaration inside a
    function, and every block-scope static, get a name nothing else in the
    file has; a local keeps its name; a block-scope extern names the
    file-scope object."""
    result = subprocess.run(
        ["python3", _FRONTEND, os.path.join(_LOCATIONS, "statics.c")],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    names = [s["name"] for s in data["statics"]]
    assert names == ["zp", "k", "a", "p", "s", "sy", "g_1", "n_1", "c_1"]
    f = next(fn for fn in data["functions"] if fn["name"] == "f")
    text = json.dumps(f)
    assert '"kind": "decl", "loc": {"col": 9, "line": 55}, "name": "g"' in text
    assert '"lhs": {"kind": "var", "name": "g_1"}' in text


def test_param_keeps_name(tmp_path: Any) -> None:
    """A parameter named like a file-scope object keeps its name, which the
    oracle harness checks against the program's header."""
    path = tmp_path / "t.c"
    path.write_text("int n = 4;\nint f(int n) { return n * 2; }\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["functions"][0]["params"][0]["name"] == "n"
    assert [s["name"] for s in data["statics"]] == ["n_1"]


@pytest.mark.parametrize(
    "src,error",
    [
        ("extern int g; int f(void){ return g; }", "extern g not defined here"),
        ("int g = 1; int g = 2; int f(void){ return g; }", "g defined twice"),
        ("static int g; int g; int f(void){ return g; }", "linkage of g changes"),
        (
            "int f(void){ extern int g; g = 3; return 0; } static int g;",
            "linkage of g changes",
        ),
        ("auto int x = 3; int f(void){ return x; }", "auto at file scope"),
        (
            "int f(int x){ register int r = x; return *&r; }",
            "address of register object",
        ),
        ("int f(register int x){ return *&x; }", "address of register object"),
        ("_Thread_local int t; int f(void){ return t; }", "storage _Thread_local"),
        (
            "int f(void){ for (static int i = 0; i < 1; i++) {} return 0; }",
            "static declaration here",
        ),
        ("int f(void){ static int g(void); return 0; }", "storage static on g"),
        ("int f(void){ return g; } int g;", "g used before its declaration"),
        (
            "int g(void){ return 1; } int f(void){ extern int g; return 0; }",
            "g declared as an object",
        ),
        ("int f(int k, void){ return k; }", "parameter without a name"),
        ("int f(int){ return 0; }", "parameter without a name"),
    ],
)
def test_static_rejects(tmp_path: Any, src: str, error: str) -> None:
    """Declarations C does not allow, or another file would complete."""
    path = tmp_path / "t.c"
    path.write_text(src + "\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 2
    assert result.stderr.strip().endswith(f"RejectUnsupported({error})")


def _init(tmp_path: Any, src: str) -> dict:  # type: ignore[type-arg]
    path = tmp_path / "t.c"
    path.write_text(src)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)["functions"][0]["body"][0]


def test_designators(tmp_path: Any) -> None:
    """pycparser gives .f and [f] one node: the source before the name
    tells them apart, across spaces, comments and lines."""
    decl = _init(
        tmp_path,
        "enum { A = 1 };\nstruct s { int A; int b[2]; };\n"
        "int f(void) { struct s x[2] = { [A] . A = 1, [ A ].b[ (A) ] = 2,\n"
        "  [0]. /* c */\n  A = 3 }; return x[0].A; }\n",
    )
    desig = [it["desig"] for it in decl["init"]["items"]]
    a = {"index": {"kind": "enumconst", "name": "A"}}
    assert desig == [
        [a, {"field": "A"}],
        [a, {"field": "b"}, a],
        [
            {"index": {"kind": "intlit", "radix": 10, "suffix": "", "value": 0}},
            {"field": "A"},
        ],
    ]


def test_open_array(tmp_path: Any) -> None:
    """An array of unknown size with a list is open; the list nests."""
    decl = _init(tmp_path, "int f(void) { int a[][2] = { {1}, 2 }; return a[0][0]; }\n")
    assert decl["type"] == {"array": {"array": "int", "len": _lit(2)}, "open": True}
    items = decl["init"]["items"]
    assert items[0]["init"]["kind"] == "initlist"
    assert items[1] == {"init": _lit(2)}


def _lit(v: int) -> dict:  # type: ignore[type-arg]
    return {"kind": "intlit", "radix": 10, "suffix": "", "value": v}


@pytest.mark.parametrize(
    "src,error",
    [
        ("int f(void){ int a[]; return 0; }", "ArrayDecl without length"),
        ("int f(void){ int a[] = 1; return 0; }", "ArrayDecl without length"),
        ("extern int a[]; int f(void){ return 0; }", "ArrayDecl without length"),
    ],
)
def test_open_rejects(tmp_path: Any, src: str, error: str) -> None:
    """An array of unknown size needs a list."""
    path = tmp_path / "t.c"
    path.write_text(src + "\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 2
    assert result.stderr.strip().endswith(f"RejectUnsupported({error})")


def test_self_in_own_initializer(tmp_path: Any) -> None:
    """A file-scope object is in scope in its own initializer (6.2.1p7)."""
    path = tmp_path / "t.c"
    path.write_text("int *p = (int *)&p;\nint f(void) { return p != 0; }\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr


def test_string_bytes(tmp_path: Any) -> None:
    """Each piece of a joined literal is read on its own, so an escape stops
    at its piece's end; comments and lines between pieces are skipped."""
    decl = _init(
        tmp_path,
        'int f(void) { char *p = "\\x1" "2\\1234" /* c */\n  "\\0" "é\\?"; return 0; }\n',
    )
    assert decl["init"] == {"bytes": [1, 50, 83, 52, 0, 195, 169, 63], "kind": "strlit"}


def test_string_open_array(tmp_path: Any) -> None:
    """A character array of unknown size from a string literal is open."""
    decl = _init(tmp_path, 'int f(void) { char s[] = "ab"; return s[0]; }\n')
    assert decl["type"] == {"array": "char", "open": True}
    assert decl["init"] == {"bytes": [97, 98], "kind": "strlit"}


def test_string_ucn(tmp_path: Any) -> None:
    """A universal character name is its character's UTF-8 bytes (6.4.3)."""
    decl = _init(
        tmp_path, 'int f(void) { char *p = "\\u00e9\\U0001F600$"; return 0; }\n'
    )
    assert decl["init"]["bytes"] == [195, 169, 240, 159, 152, 128, 36]


def test_trigraphs_as_gcc(tmp_path: Any) -> None:
    """Trigraphs are replaced first (5.2.1.1), as gcc -E -std=c11 does: ??=
    is #, ??( and ??) brackets, ??! in a literal |, and ??/ ending a comment
    joins the next line to it; ??! in a block comment is nothing."""
    path = tmp_path / "t.c"
    path.write_text(
        "??=define N 2\n"
        "int f(void) { int a??(N??) = { 1, 2 }; /* what??! */ // a ??/\n"
        "  return 9;\n"
        '  char *p = "a??!"; return a??(1??) + p[1]; }\n'
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    body = json.loads(result.stdout)["functions"][0]["body"]
    assert [s["kind"] for s in body] == ["decl", "decl", "return"]
    assert body[0]["type"] == {"array": "int", "len": _lit(2)}
    assert body[1]["init"] == {"bytes": [97, 124], "kind": "strlit"}
    assert body[2]["value"]["kind"] == "binop"


def test_source_not_utf8(tmp_path: Any) -> None:
    """A source that is not UTF-8 is rejected, not a crash."""
    path = tmp_path / "t.c"
    path.write_bytes(b'int f(void) { char *p = "a\xe9b"; return p != 0; }\n')
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 2
    assert result.stderr.strip().endswith("RejectUnsupported(source not UTF-8)")


def test_compound_literal(tmp_path: Any) -> None:
    """A compound literal is its type, as a declared object's (an array of
    unknown size open), and its list's items."""
    decl = _init(
        tmp_path, "int f(void) { int *p = (int[]){1, [2] = 3}; return p[0]; }\n"
    )
    assert decl["init"]["kind"] == "compound"
    assert decl["init"]["type"] == {"array": "int", "open": True}
    assert [it.get("desig") for it in decl["init"]["items"]] == [
        None,
        [{"index": {"kind": "intlit", "radix": 10, "suffix": "", "value": 2}}],
    ]


def test_compound_postfix(tmp_path: Any) -> None:
    """A compound literal takes postfix operators (6.5.2p1) and is sizeof's
    operand (6.5.3p1); pycparser 3.00 parses neither."""
    decl = _init(
        tmp_path,
        "struct P { int x; }; int f(void) { int n = (int[]){1}[0] + (struct P){2}.x +"
        " (&(struct P){3})->x + (int)sizeof (int[]){4, 5} + (int){6}++; return n; }\n",
    )
    kinds = [e["kind"] for e in _collect_exprs(decl["init"])]
    assert kinds.count("compound") == 5
    assert (
        "index" in kinds
        and "member" in kinds
        and "sizeof" in kinds
        and "incdec" in kinds
    )


_HEAP_SRC = (
    "typedef unsigned long size_t;\n"
    "void *malloc(size_t);\n"
    "void *calloc(size_t n, size_t s);\n"
    "extern void *realloc(void *, size_t);\n"
    "void free(void *p);\n"
    "void *malloc(unsigned long);\n"
    "int f(void) { int *p = malloc(sizeof(int)); p = realloc(p, 8);\n"
    "  char *c = calloc(4, 1); p[0] = 3; int r = p[0] + c[0];\n"
    "  free(p); free(c); return r; }\n"
)


def test_heap_decls(tmp_path: Any) -> None:
    """The four allocation functions declared at file scope, one through a
    size_t typedef, are "libs" in declaration order; a repeated identical
    declaration is one (6.7p3), and each call is a plain call node."""
    path = tmp_path / "t.c"
    path.write_text(_HEAP_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["libs"] == ["malloc", "calloc", "realloc", "free"]
    assert data["schema_version"] == 30
    calls = [
        e
        for e in _collect_exprs(data["functions"][0])
        if isinstance(e, dict) and e.get("kind") == "call"
    ]
    assert [c["name"] for c in calls] == [
        "malloc",
        "realloc",
        "calloc",
        "free",
        "free",
    ]
    assert [len(c["args"]) for c in calls] == [1, 2, 2, 1, 1]


_HEAP_REJECTS = [
    ("int malloc(unsigned long);", "malloc not its 7.22.3 prototype"),
    ("void *malloc(int);", "malloc not its 7.22.3 prototype"),
    ("void *malloc(unsigned long, int);", "malloc not its 7.22.3 prototype"),
    ("void *malloc();", "malloc not its 7.22.3 prototype"),
    ("void *realloc(void *, unsigned long, ...);", "realloc not its 7.22.3 prototype"),
    ("static void free(void *);", "storage static on free"),
    # a declaration in a block: no type of its own to read
    ("int g(void){ void *malloc(unsigned long); return 0; }", "FuncDecl"),
    # 7.1.3: the name is reserved
    ("void free(void *p){ (void)p; }", "definition of free"),
    # a designator with no declaration visible (6.5.1p2)
    ("int g(void){ return free != 0; }", "free undeclared"),
]


def test_heap_decl_qualified_params(tmp_path: Any) -> None:
    """A parameter's own qualifier is not part of the prototype's type
    (6.7.6.3p15), so these are malloc's and free's prototypes."""
    path = tmp_path / "t.c"
    path.write_text(
        "typedef unsigned long size_t;\n"
        "void *malloc(const size_t n);\n"
        "void free(void *const p);\n"
        "int f(void) { int *p = malloc(4); free(p); return 0; }\n"
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout)["libs"] == ["malloc", "free"]


def test_heap_call_before_decl(tmp_path: Any) -> None:
    """A library function called before its declaration is undeclared at
    the call (6.5.1p2): it is left out of "libs", so validate rejects the
    call as UnknownFunction; the one declared first stays."""
    path = tmp_path / "t.c"
    path.write_text(
        "void free(void *);\n"
        "void *g(void) { return malloc(4); }\n"
        "void *malloc(unsigned long);\n"
        "int f(void) { void *p = malloc(4); free(p); free(g()); return 0; }\n"
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    assert json.loads(result.stdout)["libs"] == ["free"]


def test_heap_decl_rejects(tmp_path: Any) -> None:
    """A function declaration or definition C or 7.22.3 does not allow."""
    for i, (src, error) in enumerate(_HEAP_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_STD_SRC = (
    "#include <stdio.h>\n"
    "#include <stdlib.h>\n"
    "#include <stddef.h>\n"
    "#include <limits.h>\n"
    "#include <stdbool.h>\n"
    "#include <stdint.h>\n"
    "#include <stdio.h>\n"
    "static int k = INT_MAX;\n"
    "int f(int n) {\n"
    "  FILE *fp = stderr;\n"
    "  size_t a = 1; int64_t b = 2; uint8_t c = 3; int_fast16_t d = 4;\n"
    "  int e = EOF; bool t = true;\n"
    "  int stdout = n;\n"
    "  return (fp == stdin) + (int)a + (int)b + c + (int)d + e + t + stdout + k; }\n"
)


def test_std_headers(tmp_path: Any) -> None:
    """The repo's six headers, one included twice: their library functions
    in header order, the three streams under their own names, the types
    and macros as glibc gives them on x86-64."""
    path = tmp_path / "t.c"
    path.write_text(_STD_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["libs"] == [
        "fgetc",
        "fgets",
        "fprintf",
        "fputc",
        "fputs",
        "fread",
        "fscanf",
        "getc",
        "getchar",
        "printf",
        "putc",
        "putchar",
        "puts",
        "scanf",
        "snprintf",
        "sprintf",
        "sscanf",
        "malloc",
        "calloc",
        "realloc",
        "free",
        "exit",
        "abort",
        "atof",
        "strtod",
        "strtof",
    ]
    statics = {s["name"]: s for s in data["statics"]}
    assert [(n, s.get("stream")) for n, s in statics.items()] == [
        ("stdin", 0),
        ("stdout", 1),
        ("stderr", 2),
        ("k", None),
    ]
    assert statics["k"]["init"]["value"] == 2147483647
    body = data["functions"][0]["body"]
    decls = {s["name"]: s for s in body if s["kind"] == "decl"}
    assert decls["fp"]["type"] == {"ptr": {"struct": "__file", "typedef": "FILE"}}
    assert [decls[n]["type"]["type"] for n in "abcd"] == [
        "ulong",
        "long",
        "uchar",
        "long",
    ]
    lit = {"kind": "intlit", "radix": 10, "suffix": "", "value": 1}
    assert decls["e"]["init"] == {"e": lit, "kind": "unop", "op": "-"}
    assert decls["t"]["init"] == lit
    # the local renamed, the stream keeping its name
    assert "stdout" not in decls and decls["stdout_1"]["type"] == "int"
    refs = {e["name"] for e in _collect_exprs(body[-1]) if e.get("kind") == "var"}
    assert {"stdin", "stdout_1", "k"} <= refs


_STD_REJECTS = [
    ("#include <stdio.h>\nint putchar(char);", "putchar not its 7.21.7.8 prototype"),
    ("#include <stdio.h>\nint puts(const char *s){ return *s; }", "definition of puts"),
    ("#include <stdio.h>\nFILE *stdout;", "stdout declared as an object"),
    (
        "#include <stdio.h>\nint g(void){ extern FILE *stderr; return 0; }",
        "extern stderr in a block",
    ),
    (
        '#include <stdio.h>\nint g(void){ stdout = stderr; return puts("x"); }',
        "store to a standard stream",
    ),
    (
        "#include <stdio.h>\n"
        "int g(void){ FILE **p = &stdout; *p = stderr; return putchar('y'); }",
        "store to a standard stream",
    ),
    (
        "#include <stdio.h>\nsize_t fread(char *, size_t, size_t, FILE *);",
        "fread not its 7.21.8.1 prototype",
    ),
    ("#include <setjmp.h>", "include <setjmp.h>"),
]


def test_std_header_rejects(tmp_path: Any) -> None:
    """A declaration the repo's headers' library does not allow, and a
    header the repo has none of."""
    for i, (src, error) in enumerate(_STD_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_ISO646 = (
    "int f(int a, int b) {\n"
    "  int r = (a and b) bitor (a or b);\n"
    "  if (not (a not_eq b))\n"
    "    r = r xor compl a;\n"
    "  r and_eq 7;\n"
    "  r or_eq b;\n"
    "  r xor_eq a;\n"
    "  return r bitand 7;\n"
    "}\n"
)


def test_iso646(tmp_path: Any) -> None:
    """iso646.h's macros the operators they spell (7.9p2): a unit using
    all eleven exports what the unit with the operators does; digraphs
    (6.4.6p3) not read; bench/corpus/iso646_ops's code uses all eleven."""
    # those containing another first
    ops = {
        "xor_eq": "^=",
        "and_eq": "&=",
        "or_eq": "|=",
        "bitand": "&",
        "bitor": "|",
        "xor": "^",
        "not_eq": "!=",
        "and": "&&",
        "or": "||",
        "not": "!",
        "compl": "~",
    }
    plain = _ISO646
    for k, v in ops.items():
        plain = plain.replace(f"{k} ", f"{v} ")
    cases = [
        ("#include <iso646.h>\n" + _ISO646, "\n" + plain),
        ("%:include <iso646.h>\nint g(int a) <% return a; %>\n", None),
    ]
    for i, (src, want) in enumerate(cases):
        path = tmp_path / f"t{i}.c"
        path.write_text(src)
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        if want is not None:
            assert result.returncode == 0, result.stderr
            ref = tmp_path / f"r{i}.c"
            ref.write_text(want)
            assert "and" not in want and "~" in want and "^=" in want, want
            got = json.loads(result.stdout)["functions"]
            assert got == _export(ref)["functions"], src
            continue
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            "RejectUnsupported(ParseError)"
        ), f"{src}: {result.stderr.strip()}"
    with open(os.path.join(_CORPUS, "iso646_ops", "main.c")) as fh:
        code = "".join(p.split("*/")[-1] for p in fh.read().split("/*"))
    words = set("".join(c if c.isalnum() or c == "_" else " " for c in code).split())
    assert set(ops) <= words, set(ops) - words


def test_lib_noproto_decl(tmp_path: Any) -> None:
    """A library function of no parameters declared with () and its
    prototype's result, with stdio.h and without it (6.7.6.3p15): declared,
    its call the prototype's; another result rejected, and () for one with
    parameters, which clang's -Werror build rejects."""
    bads = [
        ("long getchar();", "getchar not its 7.21.7.6 prototype"),
        ("int putchar();", "putchar not its 7.21.7.8 prototype"),
    ]
    for i, inc in enumerate(["#include <stdio.h>\n", ""]):
        path = tmp_path / f"t{i}.c"
        path.write_text(inc + "int getchar();\nint f(void){ return getchar() + 2; }\n")
        data = _export(path)
        assert "getchar" in data["libs"], inc
        calls = [
            e
            for e in _collect_exprs(data["functions"][0])
            if isinstance(e, dict) and e.get("kind") == "call"
        ]
        assert [c["name"] for c in calls] == ["getchar"], inc
        assert "noproto" not in calls[0], inc
        for j, (src, error) in enumerate(bads):
            bad = tmp_path / f"b{i}_{j}.c"
            bad.write_text(inc + src + "\nint f(void){ return 0; }\n")
            result = subprocess.run(
                ["python3", _FRONTEND, str(bad)], capture_output=True, text=True
            )
            assert result.returncode == 2, src
            assert result.stderr.strip().endswith(
                f"RejectUnsupported({error})"
            ), result.stderr


def test_headers_name_no_parameters(tmp_path: Any) -> None:
    """No function the repo's headers declare names a parameter, so no
    macro of a program's can break one; a program's status macro before
    stdlib.h."""
    from c_to_json import _Parser, _cpp

    inc = os.path.join(_ROOT, "frontend", "include")
    hdrs = sorted(f for f in os.listdir(inc) if f.endswith(".h"))
    src = tmp_path / "all.c"
    src.write_text("".join(f"#include <{h}>\n" for h in hdrs))
    stack: list[Any] = [_Parser().parse(_cpp(str(src)), filename=str(src))]
    named = []
    while stack:
        n = stack.pop()
        if type(n).__name__ == "FuncDecl" and n.args is not None:
            named += [p.name for p in n.args.params if getattr(p, "name", None)]
        stack.extend(c for _, c in n.children())
    assert named == []
    path = tmp_path / "t.c"
    path.write_text(
        "#define status 3\n#include <stdlib.h>\nint f(void){ exit(status); return 0; }\n"
    )
    assert "exit" in _export(path)["libs"]


_FORMAT_SRC = (
    "#include <stdio.h>\n"
    "int f(int k) {\n"
    "  char b[8]; int n = 0;\n"
    '  printf("%d\\n", k); fprintf(stderr, "%s", "x");\n'
    '  sprintf(b, "%c", 65); snprintf(b, sizeof b, "%u", 1u);\n'
    '  scanf("%d", &n); fscanf(stdin, "%d", &n); sscanf("7", "%d", &n);\n'
    "  return n; }\n"
)

_FORMAT_REJECTS = [
    ("int printf(const char *);", "printf not its 7.21.6.3 prototype"),
    ("int printf(char *, ...);", "printf not its 7.21.6.3 prototype"),
    ("int sprintf(char *, const char *);", "sprintf not its 7.21.6.6 prototype"),
    # 6.7.6.3p1: no parameter before the ellipsis, which pycparser rejects
    ("int printf(...);", "ParseError"),
    ("int printf(const char *s, ...) { return *s; }", "definition of printf"),
    # a program's own variadic function (va_list)
    ("int g(int k, ...) { return k; }", "EllipsisParam"),
    # its address: no pointer type here has an ellipsis
    (
        "int printf(const char *, ...);\nint g(void){ return printf != 0; }",
        "address of printf",
    ),
]


def test_format_decls(tmp_path: Any) -> None:
    """7.21.6's seven declared by stdio.h with their prototypes, each
    ellipsis read; any other declaration of them, a definition of one, and
    a variadic function a program defines rejected."""
    path = tmp_path / "t.c"
    path.write_text(_FORMAT_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert [n for n in data["libs"] if "printf" in n or "scanf" in n] == [
        "fprintf",
        "fscanf",
        "printf",
        "scanf",
        "snprintf",
        "sprintf",
        "sscanf",
    ]
    calls = [
        e
        for e in _collect_exprs(data["functions"][0])
        if isinstance(e, dict) and e.get("kind") == "call"
    ]
    assert [(c["name"], len(c["args"])) for c in calls] == [
        ("printf", 2),
        ("fprintf", 3),
        ("sprintf", 3),
        ("snprintf", 4),
        ("scanf", 2),
        ("fscanf", 3),
        ("sscanf", 3),
    ]
    for i, (src, error) in enumerate(_FORMAT_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


def test_exit_decl(tmp_path: Any) -> None:
    """exit (C11 7.22.4.4): declared by stdlib.h with its own prototype,
    any other declaration of it and a definition rejected."""
    path = tmp_path / "t.c"
    path.write_text("#include <stdlib.h>\nint f(int k) { if (k) exit(k); return 0; }\n")
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    assert "exit" in json.loads(result.stdout)["libs"]
    for i, (src, error) in enumerate(
        [
            ("int exit(int);", "exit not its 7.22.4.4 prototype"),
            ("void exit(int status) { (void)status; }", "definition of exit"),
        ]
    ):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


def test_abort_decl(tmp_path: Any) -> None:
    """abort (C11 7.22.4.1): declared by stdlib.h or by the program with its own
    prototype, any other declaration, a definition, a call with an argument and
    one with no declaration rejected."""
    path = tmp_path / "t.c"
    call = "int f(int k) { if (k) abort(); return 0; }\n"
    for head in ("#include <stdlib.h>", "void abort(void);", "void abort();"):
        path.write_text(f"{head}\n{call}")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 0, result.stderr
        assert "abort" in json.loads(result.stdout)["libs"], head
    for i, (src, error) in enumerate(
        [
            ("int abort(void);", "abort not its 7.22.4.1 prototype"),
            ("void abort(int);", "abort not its 7.22.4.1 prototype"),
            ("void abort(void) { }", "definition of abort"),
        ]
    ):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint g(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"
    # validate's, as exit's: the count of a call's arguments, and no declaration
    for src, error in [
        (
            "#include <stdlib.h>\nint f(int k) { abort(k); return 0; }\n",
            "ArityMismatch",
        ),
        (call, "UnknownFunction"),
    ]:
        path.write_text(src)
        result = subprocess.run(
            ["lake", "exe", "crun", str(path), "f", "1"],
            cwd=_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode == 3, result
        assert f'ValidationError.{error} "abort"' in result.stderr, result.stderr


_FN_DECLS_SRC = (
    "int g(int);\n"
    "int h(int, const int b);\n"
    "int h(int x, int y);\n"
    "static int s(void);\n"
    "static inline int si(int x) { return x + 1; }\n"
    "int puts(const char *);\n"
    "int f(int k) {\n"
    "  int t = k;\n"
    "  { int t(int q); k = t(k); }\n"
    "  return g(k) + h(k, t) + s() + si(k); }\n"
    "int g(int x) { return x * 2; }\n"
    "int h(int a, int b) { return a - b; }\n"
    "static int s(void) { return 7; }\n"
    "extern int g(int y);\n"
    "int t(int z) { return z; }\n"
)


def test_fn_decls(tmp_path: Any) -> None:
    """Function declarations (C11 6.7.6.3): each definition carries its other
    declarations' types, parameters unnamed or named apart and unqualified
    (6.7.6.3p15); a block-scope one hides an outer local and the call by
    its name stays a call; a declaration alone emits nothing."""
    path = tmp_path / "t.c"
    path.write_text(_FN_DECLS_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert list(funcs) == ["si", "f", "g", "h", "s", "t"]
    # 7.21.7.9's prototype, a library declaration
    assert data["libs"] == ["puts"]
    # a prototype before the call, and an extern after the definition
    assert funcs["g"]["redecls"] == [_FN1, _FN1]
    assert funcs["h"]["redecls"] == [_FN2, _FN2]
    # a static function and a static inline one
    assert funcs["s"]["redecls"] == [{"fn": "int", "params": []}]
    assert "redecls" not in funcs["si"]
    # the block-scope prototype
    assert funcs["t"]["redecls"] == [_FN1]
    body = funcs["f"]["body"]
    assert body[0]["name"] == "t_1"
    assert body[1]["body"] == [
        {
            "kind": "assign",
            "lhs": {"kind": "var", "name": "k"},
            "op": "=",
            "rhs": {
                "args": [{"kind": "var", "name": "k"}],
                "kind": "call",
                "name": "t",
            },
            "loc": {"line": 9, "col": 19},
        }
    ]
    assert body[2]["value"]["l"]["l"]["r"]["args"][1] == {
        "kind": "var",
        "name": "t_1",
    }


_FN_DECL_REJECTS = [
    ("inline int g(void){ return 1; }", "inline function"),
    ("extern inline int g(void){ return 1; }", "inline function"),
    ("int g(a) int a; { return a; }", "identifier list"),
    ("int g(a, b);", "identifier list"),
    ("int g(void);\nstatic int g(void){ return 1; }", "linkage of g changes"),
    ("int h(void){ static int g(void); return 0; }", "storage static on g"),
    ("register int g(void);", "storage register on g"),
    # 6.7p3, in either order
    ("int g(void);\nint g;", "g declared as an object"),
    ("int g;\nint g(void);", "g declared as an object"),
]


def test_fn_decl_rejects(tmp_path: Any) -> None:
    """A function declaration C does not allow, or that is not supported."""
    for i, (src, error) in enumerate(_FN_DECL_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_NOPROTO_SRC = (
    "int g();\n"
    "int h() { return 1; }\n"
    "int p();\n"
    "int f(int k) {\n"
    "    int a = g(k) + h() + p(k);\n"
    "    { int m(); a += m(k); }\n"
    "    return a;\n"
    "}\n"
    "int p(int x);\n"
    "int q(void) { return p(1); }\n"
    "int g(int x) { return x; }\n"
    "int m(int x) { return x; }\n"
    "int p(int x) { return x; }\n"
)


def test_noproto_decls(tmp_path: Any) -> None:
    """Declarations without a prototype (C11 6.7.6.3p14), at file and block
    scope, give the definition their results; a call is marked noproto
    while no visible declaration has a prototype (6.5.2.2p6, 6.2.7p3), a
    () definition's included (6.9.1p7); a call with none visible, before
    the definition or after a block's declaration, is rejected (6.5.1p2)."""
    path = tmp_path / "t.c"
    path.write_text(_NOPROTO_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    funcs = {fn["name"]: fn for fn in json.loads(result.stdout)["functions"]}
    assert funcs["g"]["np_rets"] == ["int"]
    assert "redecls" not in funcs["g"]
    assert funcs["m"]["np_rets"] == ["int"]
    assert funcs["p"]["np_rets"] == ["int"]
    assert funcs["p"]["redecls"] == [_FN1]
    assert "np_rets" not in funcs["h"]
    body = funcs["f"]["body"]
    init = body[0]["init"]
    calls = [init["l"]["l"], init["l"]["r"], init["r"]]
    assert [c["name"] for c in calls] == ["g", "h", "p"]
    assert [c.get("noproto") for c in calls] == [True, True, True]
    assert body[1]["body"][0]["rhs"]["noproto"] is True
    # after the prototype
    after = funcs["q"]["body"][0]["value"]
    assert after["name"] == "p" and "noproto" not in after
    # a later () in the block keeps the composite's prototype (6.2.7p4)
    path = tmp_path / "b.c"
    path.write_text(
        "int f(int k) { int g(int); int g(); return g(2L) + k; }\n"
        "int g(int x) { return x * 10; }\n"
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    ret = json.loads(result.stdout)["functions"][0]["body"][-1]["value"]
    assert ret["l"]["name"] == "g" and "noproto" not in ret["l"]
    # a block's () takes the prototype visible where it is made (6.2.7p4)
    for i, src in enumerate(
        [
            "int g(int);\nint f(void) { { int g(); return g(2L); } }\n",
            "int g();\nint f(void) { { int g(int); { int g(); return g(2L); } } }\n",
        ]
    ):
        path = tmp_path / f"c{i}.c"
        path.write_text(src + "int g(int x) { return x * 10; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 0, result.stderr
        assert "noproto" not in result.stdout, src
    for i, src in enumerate(
        [
            "int f(int k) { return u(k); }\nint u(int x) { return x; }\n",
            "int f(int k) { { int u(int); } return u(k); }\n"
            "int u(int x) { return x; }\n",
            "int f(int k) { return (*u)(k); }\nint u(int x) { return x; }\n",
            "int f(int k) { int (*p)(int) = u; return p(k); }\n"
            "int u(int x) { return x; }\n",
        ]
    ):
        path = tmp_path / f"u{i}.c"
        path.write_text(src)
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith("RejectUnsupported(u undeclared)"), src


_FN_SRC = (
    "typedef int (*binop_t)(int, int);\n"
    "struct ops { int (*unary)(int); binop_t binary; };\n"
    "int apply(int (*p)(int, int)) { return p == 0; }\n"
    "int (*pick(int (*p)(int, int)))(int, int) { return p; }\n"
    "int f(void) { int (*fp)(int) = 0; int (*const cfp)(int) = fp;\n"
    "  int (*tab[2])(int) = {0, 0}; binop_t t = 0;\n"
    "  int (*q)(int) = (int (*)(int))fp;\n"
    "  return (fp == 0) + (cfp == 0) + (tab[0] == 0) + (t == 0) + (q == 0); }\n"
)

_FN1: dict[str, object] = {"fn": "int", "params": ["int"]}
_FN2: dict[str, object] = {"fn": "int", "params": ["int", "int"]}


def test_fn_pointer_types(tmp_path: Any) -> None:
    """A function type is {"fn": result, "params": [...]}, reached through a
    pointer in a local, a parameter, a member, an array, a typedef, a cast,
    and a function's own result."""
    path = tmp_path / "t.c"
    path.write_text(_FN_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["schema_version"] == 30
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert funcs["apply"]["params"][0]["type"] == {"ptr": _FN2}
    assert funcs["pick"]["ret"] == {"ptr": _FN2}
    members = {m["name"]: m["type"] for m in data["structs"][0]["fields"]}
    assert members["unary"] == {"ptr": _FN1}
    assert members["binary"] == {"ptr": _FN2, "typedef": "binop_t"}
    decls = {s["name"]: s["type"] for s in funcs["f"]["body"] if s["kind"] == "decl"}
    assert decls["fp"] == {"ptr": _FN1}
    assert decls["cfp"] == {"const": True, "ptr": _FN1}
    assert decls["t"] == {"ptr": _FN2, "typedef": "binop_t"}
    assert decls["tab"]["array"] == {"ptr": _FN1}
    casts = [
        e
        for e in _collect_exprs(funcs["f"])
        if isinstance(e, dict) and e.get("kind") == "cast"
    ]
    assert [c["type"] for c in casts] == [{"ptr": _FN1}]


_CALL_SRC = (
    "void *malloc(unsigned long);\n"
    "int g(int x) { return x; }\n"
    "struct op { int (*fn)(int); };\n"
    "int f(int k) {\n"
    "  int (*fp)(int) = g; int (*tab[2])(int) = {g, g}; struct op o = {g};\n"
    "  void *m = malloc(1); (void)m;\n"
    "  return fp(k) + (*fp)(k) + tab[1](k) + (k ? g : g)(k) + o.fn(k) + g(k); }\n"
)


def test_fn_calls(tmp_path: Any) -> None:
    """A call through a variable, through *fp, through a table element,
    through a ?: and through a member is a callptr node holding its callee;
    a call of a defined or a library function stays a call by
    name (6.5.2.2p1)."""
    path = tmp_path / "t.c"
    path.write_text(_CALL_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    f = [fn for fn in data["functions"] if fn["name"] == "f"][0]
    exprs = [e for e in _collect_exprs(f) if isinstance(e, dict)]
    ptrs = [e for e in exprs if e.get("kind") == "callptr"]
    assert [p["fn"]["kind"] for p in ptrs] == [
        "var",
        "deref",
        "index",
        "ternary",
        "member",
    ]
    assert ptrs[0]["fn"] == {"kind": "var", "name": "fp"}
    assert ptrs[1]["fn"]["e"] == {"kind": "var", "name": "fp"}
    assert ptrs[2]["fn"]["base"] == {"kind": "var", "name": "tab"}
    assert all(len(p["args"]) == 1 for p in ptrs)
    calls = [e["name"] for e in exprs if e.get("kind") == "call"]
    assert sorted(calls) == ["g", "malloc"]


def test_fn_hidden(tmp_path: Any) -> None:
    """A local named like a function hides it to its block's end only
    (6.2.1p4), so it gets a fresh name and the function's name stays the
    function's; a parameter, in scope for the whole body, keeps its
    name."""
    path = tmp_path / "t.c"
    path.write_text(
        "int g(int x) { return x; }\n"
        "int g_1(int x) { return x; }\n"
        "int ap(int (*g)(int), int x) { return g(x); }\n"
        "int f(int k) {\n"
        "  { int (*g)(int) = g_1; k += g(k); }\n"
        "  int (*q)(int) = g; return q(k); }\n"
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert funcs["ap"]["params"][0]["name"] == "g"
    block, q, _ = funcs["f"]["body"]
    decl, call = block["body"]
    assert (decl["name"], decl["init"]) == ("g_2", {"kind": "var", "name": "g_1"})
    assert call["rhs"]["fn"] == {"kind": "var", "name": "g_2"}
    assert (q["name"], q["init"]) == ("q", {"kind": "var", "name": "g"})


_FN_REJECTS = [
    # 6.7.6.3: an ellipsis parameter has no type to read
    ("int f(int (*p)(int, ...)) { return p == 0; }", "variadic function type"),
    # 6.7.3p9: a function type takes no qualifier, so a typedef naming one
    # has no type of its own to qualify
    (
        "typedef int F(int);\nconst F g;\nint f(void){ return 0; }",
        "typedef to non-scalar: F",
    ),
    # 6.7.6.3p8 adjusts a function-typed parameter; not supported
    ("int ap(int fn(int), int x) { return fn(x); }", "FuncDecl"),
    # 6.3.2.3p8 converts to a pointer to a function, never to one
    (
        "int f(void){ int (*p)(int) = 0; return (int (int))p == 0; }",
        "Cast to non-scalar",
    ),
    # 6.2.1p4: a tag first declared in a prototype has prototype scope, so
    # visit's struct node is not the one defined after it
    (
        "typedef int (*visit)(struct node *);\nstruct node { int v; };\n"
        "int val(struct node *n) { return n->v; }\n"
        "int f(int k) { visit fp = val; struct node n = {k}; return fp(&n); }",
        "struct or union node first declared in a parameter list",
    ),
    # and in a definition's parameter list, the function's block scope
    (
        "int val(struct node *n) { return n == 0; }",
        "struct or union node first declared in a parameter list",
    ),
    (
        "int f(int (*p)(struct s { int a; } *)) { return p == 0; }",
        "struct or union s first declared in a parameter list",
    ),
    # 6.7.6.3p1: no function returns a function or an array
    (
        "int f(void){ int (*p)(int)(int) = 0; return p == 0; }",
        "function returning a function or an array",
    ),
    (
        "int f(int (*p)(int)(int)){ return p == 0; }",
        "function returning a function or an array",
    ),
    (
        "typedef int (*T)(int)(int);\nint f(void){ return 0; }",
        "function returning a function or an array",
    ),
    (
        "int (*tab[2])(int)[3];\nint f(void){ return 0; }",
        "function returning a function or an array",
    ),
    # 6.2.1p4: a block's constant hides the function to the block's end
    # only; the front end keeps constants for the file
    (
        "int g(int x) { return x + 1; }\nint f(int k) {\n  int r;\n"
        "  { enum e { g = 0 } x = g; r = x; }\n  int (*p)(int) = g;\n"
        "  return r + (p ? p(k) : 99);\n}",
        "g declared as an enumeration constant",
    ),
    (
        "int f1(void) { enum e { g = 0 } x = g; return x; }\n"
        "int g(int x) { return x + 1; }\nint f(void){ return 0; }",
        "g declared as an enumeration constant",
    ),
    # 6.7p3: one name, a constant and a function at file scope
    (
        "enum e { g = 0 };\nint g(int x) { return x + 1; }\n"
        "int f(void){ return 0; }",
        "g declared as an enumeration constant",
    ),
]


def test_fn_tag_declared_first(tmp_path: Any) -> None:
    """A tag declared at file scope before a parameter list, or in the
    definition whose member names it, is the file-scope tag there."""
    path = tmp_path / "t.c"
    path.write_text(
        "struct node { struct node *next; int (*visit)(struct node *); };\n"
        "typedef int (*visit_t)(struct node *);\n"
        "int val(struct node *n) { return n->next == 0; }\n"
        "int f(int k) { visit_t fp = val; struct node n = {0, val};"
        " return fp(&n) + n.visit(&n) + k; }\n"
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    fields = json.loads(result.stdout)["structs"][0]["fields"]
    assert fields[1]["type"] == {
        "ptr": {"fn": "int", "params": [{"ptr": {"struct": "node"}}]}
    }


def test_fn_pointer_rejects(tmp_path: Any) -> None:
    """A function type C does not allow, or one no object may have."""
    for i, (src, error) in enumerate(_FN_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_BF_SRC = (
    "typedef unsigned u_t;\n"
    "enum e { E0, E1 };\n"
    "struct s { unsigned a : 3; int : 5; int : 0; enum e k : 1;\n"
    "  u_t t : 2 * 3; _Bool b : 1; int y; };\n"
    "int f(struct s *p) { return p != 0; }\n"
)


def _lit(v: int) -> dict[str, object]:
    return {"kind": "intlit", "radix": 10, "suffix": "", "value": v}


def test_bitfields(tmp_path: Any) -> None:
    """A bit-field carries its width as an expression in "bits", an
    unnamed one is the member named "", and other members have no "bits"."""
    path = tmp_path / "t.c"
    path.write_text(_BF_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    fields = data["structs"][0]["fields"]
    assert [(m["name"], m.get("bits")) for m in fields] == [
        ("a", _lit(3)),
        ("", _lit(5)),
        ("", _lit(0)),
        ("k", _lit(1)),
        ("t", {"kind": "binop", "l": _lit(2), "op": "*", "r": _lit(3)}),
        ("b", _lit(1)),
        ("y", None),
    ]
    assert fields[3]["type"] == {"enum": "e"}
    assert fields[4]["type"] == {"type": "uint", "typedef": "u_t"}


_BF_REJECTS = ["int *p : 3;", "int a[2] : 3;", "struct t { int x; } m : 3;"]


def test_bitfield_rejects(tmp_path: Any) -> None:
    """A bit-field whose type is no integer type (6.7.2.1p5): a pointer, an
    array, a struct."""
    for i, member in enumerate(_BF_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(
            f"struct s {{ int x; {member} }};\nint f(void) {{ return 0; }}\n"
        )
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, member
        assert result.stderr.strip().endswith(": RejectBitfield"), result.stderr


_PACK_SRC = (
    "struct a { char c; int i; };\n"
    "#pragma pack(1)\n"
    "struct b { char c; int i; };\n"
    "#pragma pack(push, 2)\n"
    "struct c { char c; int i; };\n"
    "#pragma pack(push)\n"
    "union d { char c; int i; };\n"
    "#pragma pack(push, 4)\n"
    "struct e { char c; long i; };\n"
    "#pragma pack(pop)\n"
    "struct f { char c; int i; };\n"
    "#pragma pack(pop)\n"
    "#pragma pack(pop)\n"
    "struct g { char c; int i; };\n"
    "  #  pragma  pack ( 16 )\n"
    "typedef struct { char c; int i; } h;\n"
    "#pragma pack(8)\n"
    "#pragma pack()\n"
    "struct i { char c; int i; };\n"
    "int f(struct b *p) { return p != 0; }\n"
)


def test_pragma_pack(tmp_path: Any) -> None:
    """Each definition carries the pack value in effect at it: pack(N)
    sets it, push saves it (and sets N if given), pop restores it, and
    pack() clears it."""
    path = tmp_path / "t.c"
    path.write_text(_PACK_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["schema_version"] == 30
    assert [(s["name"], s.get("pack")) for s in data["structs"]] == [
        ("a", None),
        ("b", 1),
        ("c", 2),
        ("d", 2),
        ("e", 4),
        ("f", 2),
        ("g", 1),
        ("__anon_s0", 16),
        ("i", None),
    ]


_PACK_REJECTS = [
    ("#pragma pack(3)\n", "RejectUnsupported(pragma pack 3)"),
    ("#pragma pack(push, 32)\n", "RejectUnsupported(pragma pack 32)"),
    ("#pragma pack(pop)\n", "RejectUnsupported(pragma pack pop without push)"),
    (
        "#pragma pack(push, 1)\n#pragma pack(pop)\n#pragma pack(pop)\n",
        "RejectUnsupported(pragma pack pop without push)",
    ),
    (
        "int g(void) {\n#pragma pack(1)\n  return 0;\n}\n",
        "RejectUnsupported(pragma here)",
    ),
    (
        "struct s { char c;\n#pragma pack(1)\n  int i; };\n",
        "RejectUnsupported(pragma here)",
    ),
    (
        "struct s { char c; int i; } __attribute__((packed));\n",
        "RejectUnsupported(ParseError)",
    ),
]


def test_pragma_pack_rejects(tmp_path: Any) -> None:
    """A pack value gcc and clang do not share, another pragma, a pop with
    nothing pushed, a pragma in a function or a member list, and the
    packed attribute, each for its reason."""
    for i, (src, error) in enumerate(_PACK_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "int f(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(error), f"{src}: {result.stderr}"


_PP_HEADER = (
    "#ifndef H_H\n"
    "#define H_H\n"
    "#define N 3\n"
    "#define SQ(x) ((x) * (x))\n"
    '#define MSG "ab\\x1" \\\n'
    '  "2"\n'
    "#define F .f\n"
    "#if N > 2\n"
    "#define PICK 1\n"
    "#else\n"
    "#define PICK 0\n"
    "#endif\n"
    "struct s { int f; int g; };\n"
    "int hf(int a) { return a + N; }\n"
    "#endif\n"
)

_PP_UNIT = (
    '#include "h.h"\n'
    '#include "h.h"\n'
    "#pragma pack(1)\n"
    "struct p1 { char c; int i; };\n"
    '_Pragma("pack(2)")\n'
    "struct p2 { char c; int i; };\n"
    "??=define T 1\n"
    "int g(int x) {\n"
    "  struct s v = { F = SQ(x), .g = PICK };\n"
    "  char *m = MSG;\n"
    "  return v.f + N + T + m[0];\n"
    "}\n"
)

# the unit with every directive and macro expanded by hand
_PP_EXPANDED = (
    "struct s { int f; int g; };\n"
    "int hf(int a) { return a + 3; }\n"
    "#pragma pack(1)\n"
    "struct p1 { char c; int i; };\n"
    "#pragma pack(2)\n"
    "struct p2 { char c; int i; };\n"
    "int g(int x) {\n"
    "  struct s v = { .f = ((x) * (x)), .g = 1 };\n"
    '  char *m = "ab\\x1" "2";\n'
    "  return v.f + 3 + 1 + m[0];\n"
    "}\n"
)


def _no_loc(v: Any) -> Any:
    if isinstance(v, dict):
        return {k: _no_loc(x) for k, x in v.items() if k != "loc"}
    if isinstance(v, list):
        return [_no_loc(x) for x in v]
    return v


def test_preprocess(tmp_path: Any) -> None:
    """The unit is read as gcc -E -std=c11 gives it: a guarded header
    included twice, object-like and function-like macros, #if, a literal and
    a designator from macros, both pragma forms and a trigraph directive,
    with a header's locations naming the header."""
    (tmp_path / "h.h").write_text(_PP_HEADER)
    (tmp_path / "u.c").write_text(_PP_UNIT)
    (tmp_path / "e.c").write_text(_PP_EXPANDED)
    out = {}
    for name in ("u", "e"):
        result = subprocess.run(
            ["python3", _FRONTEND, str(tmp_path / f"{name}.c")],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 0, result.stderr
        out[name] = json.loads(result.stdout)
    assert _no_loc(out["u"]) == {**_no_loc(out["e"]), "file": "u.c"}
    hf, g = out["u"]["functions"]
    assert hf["loc"]["file"] == "h.h" and hf["loc"]["line"] == 14
    assert "file" not in g["loc"] and g["loc"]["line"] == 8
    v, m, _ = g["body"]
    assert m["init"] == {"bytes": [97, 98, 1, 50], "kind": "strlit"}
    assert [it["desig"] for it in v["init"]["items"]] == [
        [{"field": "f"}],
        [{"field": "g"}],
    ]
    assert [(s["name"], s.get("pack")) for s in out["u"]["structs"]] == [
        ("s", None),
        ("p1", 1),
        ("p2", 2),
    ]


def test_col_map() -> None:
    """A line gcc -E rewrote, its columns to the source's: tokens in order
    past tabs, runs of spaces and a comment, a macro's expansion at its
    name, the tokens after it matched again, the rest of an invocation an
    earlier line began skipped; an unchanged line has no map."""
    from c_to_json import _col_map

    pp, src = "  int r = a; int z = 1;", "\t\tint r = a;  /* note */  int z = 1;"
    m = _col_map(pp, src)
    assert m is not None
    assert m[pp.index("z") + 1] == src.index("z") + 1 == 31
    assert m[pp.index("1") + 1] == src.index("1") + 1
    pp, src = " int s = ((x) / (a))", "\tint s = DIV(x,"
    m = _col_map(pp, src)
    assert m is not None
    assert {m[c] for c in range(pp.index("(") + 1, len(pp) + 1) if c in m} == {
        src.index("DIV") + 1
    }
    pp, src = (
        "               ; int t = (1+2) + 3;",
        "\t            a);\tint t = E   +  3;",
    )
    m = _col_map(pp, src)
    assert m is not None
    assert m[pp.index(";") + 1] == src.index(";") + 1
    assert m[pp.index("(") + 1] == m[pp.index("2") + 1] == src.index("E") + 1
    assert m[pp.rindex("+") + 1] == src.rindex("+") + 1
    assert m[pp.index("3") + 1] == src.index("3") + 1
    assert _col_map(" int x = 1;", "\tint x = 1;") is None


def test_preprocess_rejects(tmp_path: Any) -> None:
    """A standard header the repo has none of, a missing header and
    #error, each at gcc's location, and a rejection in a header at the
    header's; on a line gcc rewrites, at the source's column; a nested
    header's quote include not found from its own directory, as the
    native builds find none."""
    (tmp_path / "std.h").write_text("int a;\n#include <setjmp.h>\n")
    (tmp_path / "plus.h").write_text('int h(void) { return L"a"[0]; }\n')
    (tmp_path / "tab.h").write_text('int h(void) {\treturn  L"a"[0]; }\n')
    (tmp_path / "sub").mkdir()
    (tmp_path / "sub" / "a.h").write_text('#include "t.h"\n')
    (tmp_path / "t.h").write_text("int t;\n")
    cases = [
        ("#include <setjmp.h>\n", "t0.c:1:10", "include <setjmp.h>"),
        (
            'int a;\n#include "nope.h"\n',
            "t1.c:2:10",
            "preprocessor: nope.h: No such file or directory",
        ),
        ("#error stop here\n", "t2.c:1:2", "preprocessor: #error stop here"),
        ('#include "std.h"\n', "std.h:2:10", "include <setjmp.h>"),
        ('#include "plus.h"\n', "plus.h:1:22", "wide or UTF string literal"),
        ('#include "tab.h"\n', "tab.h:1:23", "wide or UTF string literal"),
        (
            'int g(void) {\n\t\treturn  1  +  L"a"[0];\n}\n',
            "t6.c:2:17",
            "wide or UTF string literal",
        ),
        (
            '#include "sub/a.h"\n',
            "sub/a.h:1:10",
            "preprocessor: t.h: No such file or directory",
        ),
    ]
    for i, (src, loc, error) in enumerate(cases):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "int f(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        expected = f"{tmp_path}/{loc}: RejectUnsupported({error})"
        assert result.stderr.strip() == expected, src


def test_include_dirs(tmp_path: Any) -> None:
    """An -I directory before the units: a <name> include of a header in
    the unit's directory is found with it, rejected without it; -I with no
    unit is a usage error."""
    (tmp_path / "local.h").write_text("#define K 3\n")
    path = tmp_path / "m.c"
    path.write_text("#include <local.h>\nint f(void) { return K; }\n")
    cases = [
        ([], 2, f"{path}:1:10: RejectUnsupported(include <local.h>)"),
        (["-I", str(tmp_path)], 0, ""),
        (["-I", str(tmp_path), "-I", str(tmp_path / "none")], 0, ""),
    ]
    for args, code, err in cases:
        result = subprocess.run(
            ["python3", _FRONTEND] + args + [str(path)], capture_output=True, text=True
        )
        assert (result.returncode, result.stderr.strip()) == (code, err), args
        if code == 0:
            ret = json.loads(result.stdout)["functions"][0]["body"][0]
            assert ret["value"]["value"] == 3, ret
    for args in (["-I"], ["-I", str(tmp_path)]):
        result = subprocess.run(
            ["python3", _FRONTEND] + args, capture_output=True, text=True
        )
        assert result.returncode == 1 and "usage" in result.stderr, args


_SIZEOF_VLA = [
    # a pointer to a variable length array: its sizeof is evaluated
    ("char b[sizeof(*(int (*)[n])p)];", "3:8: RejectVLA"),
    ("char b[sizeof((long)k)];", None),
    ("char b[sizeof(*(int (*)[E])p)];", None),
    # a variable length array type in the operand, not the operand's own:
    # the type name, not the array
    ("char b[sizeof((int (*)[n])p)];", "3:23: RejectVLA"),
    ("char b[sizeof(k + sizeof(int[n]))];", "3:31: RejectVLA"),
    ("char b[sizeof(*(int (**)[n])p)];", "3:25: RejectVLA"),
    # the operand's own: an element, an array of them, a call's pointee
    ("char b[sizeof(((int (*)[n])p)[0])];", "3:8: RejectVLA"),
    ("char b[sizeof(*(int (*)[E][n])p)];", "3:8: RejectVLA"),
    ("char b[sizeof(*((int (*(*)(void))[n])p)())];", "3:8: RejectVLA"),
]


def test_sizeof_vla_lengths(tmp_path: Any) -> None:
    """A sizeof e in an array length whose operand has a variable length
    array type makes the array one (6.5.3.4p2); a type name with no array,
    or one whose length is an enumeration constant, is an integer constant
    expression (6.6p6), and exports; a variable length array type that is
    not the operand's own is rejected at its type name, not the array."""
    for i, (decl, why) in enumerate(_SIZEOF_VLA):
        path = tmp_path / f"t{i}.c"
        path.write_text(
            "enum { E = 3 };\n"
            "int f(int n, void *p, long k) {\n"
            f"  {decl}\n"
            "  (void)n; (void)p; (void)k;\n"
            "  return (int)sizeof b;\n"
            "}\n"
        )
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        if why is None:
            assert result.returncode == 0, (decl, result.stderr)
            continue
        assert result.returncode == 2, decl
        assert result.stderr.strip() == f"{path}:{why}", (decl, result.stderr)


_SIZEOF_CONST_SRC = (
    "#include <stddef.h>\n"
    "static long g;\n"
    "static int t[] = {1, 2, 3};\n"
    "struct S { int a[4]; unsigned w : sizeof g; };\n"
    "enum { E = sizeof t };\n"
    '_Static_assert(sizeof g == 8, "g");\n'
    "int f(int p, char q[3]) {\n"
    "  int x = 0;\n"
    "  static char h[2];\n"
    "  char b[sizeof x] = {0};\n"
    "  {\n"
    "    long x = 1;\n"
    "    int d[4] = {[sizeof h] = 1};\n"
    '    _Static_assert(sizeof p == 4, "p");\n'
    "    switch (p) {\n"
    "    case sizeof x:\n"
    "      return (int)offsetof(struct S, a[sizeof q - 5]) + d[2] + b[0];\n"
    "    }\n"
    "  }\n"
    "  return (int)sizeof x;\n"
    "}\n"
)


def test_sizeof_constant_exprs(tmp_path: Any) -> None:
    """A sizeof e in an array length, an enumerator's value, a bit-field's
    width, a case label, a _Static_assert, a designator and an offsetof
    index exports with vars, the objects its operand names by their
    emitted names, typed as declared there, an open array with its
    initializer (6.6p6); one elsewhere has none; a call in its operand is
    rejected."""
    path = tmp_path / "c.c"
    path.write_text(_SIZEOF_CONST_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    doc = json.loads(result.stdout)
    st = {s["name"]: s for s in doc["statics"]}
    h = next(n for n in st if n.startswith("h"))
    g, ptr = {"type": "long"}, {"type": {"ptr": "char"}}
    want = [
        {"g": g},
        {"t": {"type": st["t"]["type"], "init": st["t"]["init"]}},
        {"g": g},
        {"x": {"type": "int"}},
        {h: {"type": st[h]["type"]}},
        {"p": {"type": "int"}},
        {"x_1": {"type": "long"}},
        {"q": ptr},
        None,
    ]
    assert st["t"]["type"].get("open"), st["t"]
    got = []
    stack = [doc]
    while stack:
        n = stack.pop()
        if isinstance(n, list):
            stack.extend(n)
        elif isinstance(n, dict):
            if n.get("kind") == "sizeof" and "e" in n:
                got.append(n.get("vars"))
            stack.extend(n.values())
    assert sorted(json.dumps(v, sort_keys=True) for v in got) == sorted(
        json.dumps(v, sort_keys=True) for v in want
    ), got
    for i, (src, why) in enumerate(
        [
            (
                "int g(void); int f(void) { char b[sizeof g()]; return sizeof b; }",
                "RejectUnsupported(sizeof of a call in a constant expression)",
            ),
            # tests/reject/sizeof_len.c's, which this replaces
            (
                "int foo(int x) {\n"
                "    char raw[sizeof(x)];\n"
                "    raw[0] = 0;\n"
                "    return raw[0];\n"
                "}\n",
                None,
            ),
        ]
    ):
        path = tmp_path / f"r{i}.c"
        path.write_text(src)
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        if why is None:
            assert result.returncode == 0, result.stderr
            continue
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(f": {why}"), result.stderr


_SPLIT_SRC = (
    "#include <stdio.h>\n"
    "#include <stdlib.h>\n"
    'struct s { int x; int y; }; static const char *m = "m";\n'
    "int main(int argc, char **argv) {\n"
    "    (void)argv; (void)m;\n"
    '    if (argc < 2) { fputs("usage: driver FILE\\n", stderr); exit(EXIT_FAILURE); }\n'
    '    char *p = NULL; struct s v = { EOF, .y = 2 }; fputs("y", p == NULL ? stdout : stderr);\n'
    "    return v.x + v.y;\n"
    "}\n"
)

# a header's macro an argument of another macro, whose later pieces gcc pads
# to the outer macro's column, before the end of the piece before
_SPLIT_ROWS = (
    "#include <limits.h>\n"
    "#include <math.h>\n"
    "#define ROW(n, v, u) {n, v, u}\n"
    "struct row { const char *n; double v; const char *u; };\n"
    "static const struct row rows[] = {\n"
    '    ROW("low", 1.0, "m"),\n'
    '    ROW("top", INFINITY, "kg"),\n'
    '    ROW("none", NAN, "s"),\n'
    '    ROW("top", INT_MAX, "kg"), ROW("two", INT_MIN, "g"),\n'
    "};\n"
    "double f(int i) { return rows[i].v; }\n"
)

_SPLIT_ARGS = (
    "#include <errno.h>\n"
    "#include <math.h>\n"
    "#include <stdio.h>\n"
    '#define P(x) printf("%a\\n", x)\n'
    '#define Q(x) printf("%d\\n", x)\n'
    "struct s { int x; int y; };\n"
    "#define S(a, b) {a, b}\n"
    "int main(void) {\n"
    "    P(NAN);\n"
    "    Q(isnan(1.0));\n"
    "    Q(EDOM); Q(INFINITY > 1); P(HUGE_VAL);\n"
    "    struct s v = S(.x = EDOM, .y = ERANGE);\n"
    "    Q(v.x);\n"
    "    return 0;\n"
    "}\n"
)


def test_split_lines(tmp_path: Any) -> None:
    """A line gcc splits under -isystem, after the last #include and
    around a header's macro, another macro's argument too: its literals and
    designators read, each statement at its source column; a header with a
    literal included twice without a guard is still rejected."""
    path = tmp_path / "t.c"
    path.write_text(_SPLIT_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["statics"][-1]["init"] == {"bytes": [109], "kind": "strlit"}
    body = data["functions"][0]["body"]
    usage = body[2]["then"]
    assert usage[0]["expr"]["args"][0]["bytes"] == list(b"usage: driver FILE\n")
    assert [s["loc"]["col"] for s in usage] == [21, 60]
    v = body[4]
    assert [it.get("desig") for it in v["init"]["items"]] == [None, [{"field": "y"}]]
    assert body[5]["expr"]["args"][0]["bytes"] == [121]
    # v and fputs in later pieces, at the source's columns
    assert [s["loc"]["col"] for s in body[3:6]] == [10, 30, 51]
    path.write_text(_SPLIT_ROWS)
    rows = _export(path)["statics"][-1]["init"]["items"]
    got = [[it["init"].get("bytes") for it in r["init"]["items"]] for r in rows]
    assert got == [
        [list(b"low"), None, list(b"m")],
        [list(b"top"), None, list(b"kg")],
        [list(b"none"), None, list(b"s")],
        [list(b"top"), None, list(b"kg")],
        [list(b"two"), None, list(b"g")],
    ]
    path.write_text(_SPLIT_ARGS)
    body = _export(path)["functions"][0]["body"]
    calls = [s["expr"]["args"] for s in body if s["kind"] == "exprstmt"]
    want = [b"%a\n", b"%d\n", b"%d\n", b"%d\n", b"%a\n", b"%d\n"]
    assert [a[0]["bytes"] for a in calls] == [list(w) for w in want]
    assert [s["loc"]["line"] for s in body] == [9, 10, 11, 11, 11, 12, 13, 14]
    # at the outer macro's name
    assert [s["loc"]["col"] for s in body[:3]] == [5, 5, 5]
    v = next(s for s in body if s["kind"] == "decl")
    assert [it.get("desig") for it in v["init"]["items"]] == [
        [{"field": "x"}],
        [{"field": "y"}],
    ]
    (tmp_path / "h.h").write_text('"twice"\n')
    path.write_text(
        'const char *f(void) { return\n#include "h.h"\n; }\n'
        'const char *g(void) { return\n#include "h.h"\n; }\n'
    )
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 2
    want = f"{tmp_path}/h.h:1:1: RejectUnsupported(source line read twice)"
    assert result.stderr.strip() == want


_FLEX_SRC = (
    "struct s { long n; char c; int : 3; unsigned a[]; };\n"
    "struct t { int n; int m[2][3]; int a[][3]; };\n"
    "int f(struct s *p) { return p != 0; }\n"
)


def test_flexible_member(tmp_path: Any) -> None:
    """A flexible array member is the last member, "flex" set and its type
    the element's; the other members have no "flex"."""
    path = tmp_path / "t.c"
    path.write_text(_FLEX_SRC)
    result = subprocess.run(
        ["python3", _FRONTEND, str(path)], capture_output=True, text=True
    )
    assert result.returncode == 0, result.stderr
    data = json.loads(result.stdout)
    assert data["schema_version"] == 30
    s, t = data["structs"]
    assert [(m["name"], m.get("flex")) for m in s["fields"]] == [
        ("n", None),
        ("c", None),
        ("", None),
        ("a", True),
    ]
    assert s["fields"][3] == {"flex": True, "name": "a", "type": "uint"}
    assert t["fields"][2] == {
        "flex": True,
        "name": "a",
        "type": {"array": "int", "len": _lit(3)},
    }


_FLEX_REJECTS = [
    ("union u { int n; int a[]; };\n", "flexible array member in a union"),
    ("struct s { int a[]; };\n", "flexible array member alone"),
    ("struct s { int : 3; int a[]; };\n", "flexible array member alone"),
    ("struct s { int n; int a[]; int b[]; };\n", "flexible array member not last"),
]


def test_flexible_rejects(tmp_path: Any) -> None:
    """A flexible array member in a union, with no other named member, or
    not last (C11 6.7.2.1p3, p18), each for its reason."""
    for i, (src, why) in enumerate(_FLEX_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "int f(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({why})"
        ), f"{src}: {result.stderr}"


_LINK_HEADER = (
    "#ifndef H_H\n"
    "#define H_H\n"
    "struct pt { int x; int y; };\n"
    "typedef struct { int lo; int hi; } range;\n"
    "int scale(int v);\n"
    "extern int total;\n"
    "#endif\n"
)

_LINK_PROG = (
    '#include "h.h"\n'
    "static int clamp(int v) { return v < 0 ? 0 : v; }\n"
    "static int count = 1;\n"
    "int total = 5;\n"
    "int f(int k) {\n"
    "    struct pt p = {k, 2};\n"
    "    range r = {0, 9};\n"
    "    return clamp(scale(p.x)) + count + total + r.hi;\n"
    "}\n"
)

_LINK_B = (
    '#include "h.h"\n'
    "static int clamp(int v) { return v > 100 ? 100 : v; }\n"
    "static int count = 2;\n"
    "int scale(int v) {\n"
    "    struct pt p = {v, 0};\n"
    "    range q = {1, 2};\n"
    "    count++;\n"
    "    total += 1;\n"
    "    return clamp(p.x * 2) + q.lo;\n"
    "}\n"
)


def _export(*paths: Any) -> Any:
    result = subprocess.run(
        ["python3", _FRONTEND] + [str(p) for p in paths],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def test_link_units(tmp_path: Any) -> None:
    """Two units sharing a header are one program (C11 6.2.2): the header's
    struct and typedef'd anonymous struct one type each, internal functions
    and objects of one name apart, each unit calling its own, an external
    object one static, a function's declarations in both units in its
    redecls, a location in the second unit naming its file; the first unit
    alone exports as before."""
    (tmp_path / "h.h").write_text(_LINK_HEADER)
    (tmp_path / "prog.c").write_text(_LINK_PROG)
    (tmp_path / "b.c").write_text(_LINK_B)
    data = _export(tmp_path / "prog.c", tmp_path / "b.c")
    assert data["file"] == "prog.c"
    # one definition each
    assert [s["name"] for s in data["structs"]] == ["pt", "__anon_s0"]
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert list(funcs) == ["clamp", "f", "clamp_1", "scale"]
    decls = {d["name"]: d["type"] for d in funcs["scale"]["body"] if "type" in d}
    assert decls == {
        "p": {"struct": "pt"},
        "q": {"struct": "__anon_s0", "typedef": "range"},
    }

    def calls(fn: str) -> list[str]:
        exprs = _collect_exprs(funcs[fn]["body"])
        return [e["name"] for e in exprs if e["kind"] == "call"]

    def reads(fn: str) -> set[str]:
        return {
            e["name"] for e in _collect_exprs(funcs[fn]["body"]) if e["kind"] == "var"
        }

    assert calls("f") == ["clamp", "scale"]
    assert calls("scale") == ["clamp_1"]
    # a static object in each unit
    statics = {s["name"]: s for s in data["statics"]}
    assert list(statics) == ["total", "count", "count_1"]
    assert statics["count"]["init"]["value"] == 1
    assert statics["count_1"]["init"]["value"] == 2
    assert {"count", "total"} <= reads("f") and "count_1" not in reads("f")
    assert {"count_1", "total"} <= reads("scale") and "count" not in reads("scale")
    # the header's extern in each unit, and prog.c's definition
    assert statics["total"]["init"]["value"] == 5
    assert statics["total"]["redecls"] == ["int", "int"]
    # the header's prototype, read in each unit
    assert funcs["scale"]["redecls"] == [_FN1, _FN1]
    assert funcs["scale"]["loc"] == {"file": "b.c", "line": 4, "col": 5}
    assert funcs["clamp_1"]["loc"]["file"] == "b.c"
    assert "file" not in funcs["f"]["loc"]
    # prog.c alone, scale only declared
    alone = _export(tmp_path / "prog.c")
    assert alone["file"] == "prog.c"
    assert alone["structs"] == data["structs"]
    assert alone["functions"] == [funcs["clamp"], funcs["f"]]
    assert [s["name"] for s in alone["statics"]] == ["total", "count"]
    assert alone["statics"][0]["redecls"] == ["int"]


_LINK_REJECTS = [
    (
        "int g(void) { return 1; }\n",
        "int g(void) { return 2; }\n",
        "b.c:1:5",
        "g defined twice",
    ),
    ("int g;\n", "int g;\n", "b.c:1:5", "g defined twice"),
    ("int g(void);\n", "int g = 3;\n", "b.c:1:5", "g declared as an object"),
    (
        "extern int g;\n",
        "extern int g;\nint h(void) { return g; }\n",
        "b.c:1:12",
        "extern g not defined here",
    ),
    (
        "int h(int k) { return g(k) + 1; }\n",
        "long g(long x) { return x * 2; }\n",
        "a.c:1:23",
        "g undeclared",
    ),
    (
        "int h(int k) { int (*p)(int) = g; return p(k); }\n",
        "int g(int x) { return x * 3; }\n",
        "a.c:1:32",
        "g undeclared",
    ),
    (
        "static int h(void);\nint g(void) { return h(); }\n",
        "int h(void) { return 2; }\n",
        "a.c:2:22",
        "h not defined here",
    ),
    # in sizeof's operand, which 6.9p3 allows: not supported
    (
        "static int h(void);\nint g(void) {\treturn  sizeof  h(); }\n",
        "int h(void) { return 2; }\n",
        "a.c:2:31",
        "h not defined here",
    ),
]


def test_link_rejects(tmp_path: Any) -> None:
    """Across units: two external definitions of a function, a tentative
    definition in each unit (6.9p5, 6.9.2p2), a function in one unit and an
    object in the other (6.2.2p2), an extern object evaluated and defined
    nowhere, a call or a designator with only the other unit's declaration
    (6.5.1p2), a call of an internal function its unit does not define
    while the other unit defines an external one (6.9p3), or a use in
    sizeof's operand, which 6.9p3 allows but is not supported, by its
    source name; each at its source place."""
    for i, (a, b, loc, error) in enumerate(_LINK_REJECTS):
        d = tmp_path / f"t{i}"
        d.mkdir()
        (d / "a.c").write_text(a + "int f(void) { return 0; }\n")
        (d / "b.c").write_text(b)
        result = subprocess.run(
            ["python3", _FRONTEND, str(d / "a.c"), str(d / "b.c")],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 2, a + b
        assert result.stderr.strip() == f"{d}/{loc}: RejectUnsupported({error})", a + b


_HIDE = "int f(int k) { int x = k; { int x = 2; k += x; } return x + k; }\n"

_SRC_NAMES: list[tuple[dict[str, str], dict[str, str] | None]] = [
    # another unit's internal h
    (
        {
            "prog.c": "static int h = 2;\nint g(void) { return h; }\n",
            "b.c": "static int h();\nint f(int k) { return h(1L) + k; }\n"
            "static int h(int x) { return x; }\n",
        },
        {"h_1": "h"},
    ),
    ({"prog.c": _HIDE}, {"x_1": "x"}),
    ({"prog.c": "int f(int k) { return k; }\n"}, None),
    # another function's x_1
    ({"prog.c": _HIDE + "int g(void) { int x_1 = 3; return x_1; }\n"}, {"x_2": "x"}),
]


def test_link_source_names(tmp_path: Any) -> None:
    """Each name emitted in place of a source name maps to it in names, absent
    when nothing is renamed; a renamed local is no name any function's
    source has."""
    for i, (units, names) in enumerate(_SRC_NAMES):
        d = tmp_path / f"t{i}"
        d.mkdir()
        for f, src in units.items():
            (d / f).write_text(src)
        data = _export(*[d / f for f in units])
        assert data.get("names") == names, units


_LIB_PROG = (
    "#include <stdlib.h>\n"
    "#include <errno.h>\n"
    "int f(int k) {\n"
    "  div_t d = div(k, 3);\n"
    "  return abs(k) + d.quot + errno;\n"
    "}\n"
)

_LIB_OWN = (
    "#include <stdlib.h>\n"
    "static int n = 2;\n"
    "int g(int n, int quot) { int rem = n % quot; return rem; }\n"
    "int f(int k) {\n"
    "  int d = k + n, r = g(d, 3);\n"
    "  return r + CALL;\n"
    "}\n"
)

_LIB_REJECTS = [
    ("int abs(long);", "abs not its 7.22.6.1 prototype"),
    ("int abs(int x) { return x; }", "definition of abs"),
    ("int errno;", "definition of errno"),
    ("int g(int k) { return abs(k); }\n#include <stdlib.h>", "abs undeclared"),
]


def test_lib_units(tmp_path: Any) -> None:
    """The library's C units (frontend/lib), linked when a unit names what
    they define: their functions and errno marked lib and kept out of libs;
    nothing linked when nothing is named; the program's names unchanged by
    a link; each unit's own names reserved (7.1.3p1), each definition one
    with its prototype or a reserved one; each use C or the library rejects
    rejected."""
    from c_to_json import _LIB, _LIB_C, _LIB_PROTOS, _Parser, _cpp

    (tmp_path / "t.c").write_text(_LIB_PROG)
    data = _export(tmp_path / "t.c")
    funcs = {fn["name"]: fn for fn in data["functions"]}
    # stdlib.c's, then ctype.c's, which its isspace links
    std = ["abs", "labs", "llabs", "div", "ldiv", "lldiv", "__lib_strto"]
    std += ["strtol", "strtoll", "strtoul", "strtoull", "atoi", "atol", "atoll"]
    ctype = ["isalnum", "isalpha", "isblank", "iscntrl", "isdigit", "isgraph"]
    ctype += ["islower", "isprint", "ispunct", "isspace", "isupper", "isxdigit"]
    ctype += ["tolower", "toupper"]
    lib = std + ctype
    assert list(funcs) == ["f"] + lib
    assert [funcs[n].get("lib") for n in funcs] == [None] + [True] * len(lib)
    assert all(funcs[n]["loc"]["file"] == "stdlib.c" for n in std)
    assert all(funcs[n]["loc"]["file"] == "ctype.c" for n in ctype)
    statics = {s["name"]: s for s in data["statics"]}
    assert list(statics) == ["errno"]
    assert statics["errno"]["lib"] is True and "init" not in statics["errno"]
    assert not set(data["libs"]) & set(_LIB_C)
    # both headers, nothing named
    (tmp_path / "none.c").write_text(
        "#include <stdlib.h>\n#include <errno.h>\nint f(int k) { return k; }\n"
    )
    data = _export(tmp_path / "none.c")
    assert [fn["name"] for fn in data["functions"]] == ["f"]
    assert "statics" not in data
    assert not set(data["libs"]) & set(_LIB_C)

    # the program's own, with the call and without
    def own(call: str) -> Any:
        path = tmp_path / "own.c"
        path.write_text(_LIB_OWN.replace("CALL", call))
        return _export(path)

    def drop(v: Any) -> Any:
        if isinstance(v, list):
            return [drop(x) for x in v]
        if not isinstance(v, dict):
            return v
        if v.get("kind") == "call" and v.get("name") == "abs":
            return drop(v["args"][0])
        return {k: drop(x) for k, x in v.items()}

    def names(v: Any) -> set[str]:
        if isinstance(v, list):
            return set().union(*(names(x) for x in v))
        if not isinstance(v, dict):
            return set()
        out = {v["name"]} if isinstance(v.get("name"), str) else set()
        return out.union(*(names(x) for x in v.values()))

    with_call, without = own("abs(k)"), own("k")
    mine = [fn for fn in with_call["functions"] if not fn.get("lib")]
    assert drop(mine) == without["functions"]
    assert names(drop(mine)) == names(without["functions"])
    assert [s for s in with_call["statics"] if not s.get("lib")] == without["statics"]
    assert [fn["name"] for fn in with_call["functions"] if fn.get("lib")] == lib
    # each unit's own declarations: the standard names it defines, the rest
    # reserved; each standard function it defines one with its prototype
    units = sorted(f for f in os.listdir(_LIB) if f.endswith(".c"))
    assert sorted(set(_LIB_C.values())) == units
    for unit in units:
        path = os.path.join(_LIB, unit)
        stack: list[Any] = [_Parser().parse(_cpp(path), filename=path)]
        declared: set[str] = set()
        defs: set[str] = set()
        while stack:
            n = stack.pop()
            name = getattr(n, "name", None)
            coord = getattr(n, "coord", None)
            if (
                isinstance(name, str)
                and type(n).__name__ in ("Decl", "Typedef", "Enumerator", "Struct")
                and coord is not None
                and coord.file == path
            ):
                declared.add(name)
            if type(n).__name__ == "FuncDef":
                defs.add(n.decl.name)
            stack.extend(c for _, c in n.children())
        for name in declared - set(_LIB_C) - set(_LIB_PROTOS):
            assert name.startswith("__lib_"), f"{unit}: {name}"
        defined = {n for n, f in _LIB_C.items() if f == unit}
        assert defined <= declared, unit
        std_defs = {n for n in defs if not n.startswith("__lib_")}
        assert std_defs == {n for n in defined if n in _LIB_PROTOS}, unit
    for i, (src, error) in enumerate(_LIB_REJECTS):
        path = tmp_path / f"r{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_FLOAT_LIB = (
    "#include <stdlib.h>\n"
    "double f(const char *s) {\n"
    "  char *e;\n"
    "  double a = strtod(s, &e);\n"
    "  float b = strtof(s, 0);\n"
    "  return a + b + atof(s);\n"
    "}\n"
)

_FLOAT_LIB_REJECTS = [
    ("double atof(char *);", "atof not its 7.22.1.1 prototype"),
    ("float strtod(const char *, char **);", "strtod not its 7.22.1.3 prototype"),
    ("double strtof(const char *, char **);", "strtof not its 7.22.1.3 prototype"),
    ("double strtod(const char *);", "strtod not its 7.22.1.3 prototype"),
    ("double atof(const char *s) { return *s; }", "definition of atof"),
    (
        "float strtof(const char *s, char **e) { return *s + !e; }",
        "definition of strtof",
    ),
]


def test_float_lib_decls(tmp_path: Any) -> None:
    """strtod, strtof and atof (7.22.1.3, 7.22.1.1), which the semantics
    models: each in libs, no unit linked for them, its calls with their
    arguments; another prototype or a definition rejected, the header's
    repeated allowed (6.7p3)."""
    from c_to_json import _LIB_C

    again = "double strtod(const char *restrict s, char **restrict e);\n"
    for i, src in enumerate([_FLOAT_LIB, _FLOAT_LIB + again]):
        path = tmp_path / f"t{i}.c"
        path.write_text(src)
        data = _export(path)
        assert {"strtod", "strtof", "atof"} <= set(data["libs"])
        assert not {"strtod", "strtof", "atof"} & set(_LIB_C)
        assert [fn["name"] for fn in data["functions"]] == ["f"]
        calls: dict[str, list[Any]] = {}
        stack: list[Any] = [data["functions"][0]["body"]]
        while stack:
            n = stack.pop()
            if isinstance(n, dict) and n.get("kind") == "call":
                calls[n["name"]] = n["args"]
            stack.extend(n.values() if isinstance(n, dict) else [])
            stack.extend(n if isinstance(n, list) else [])
        var = {"kind": "var", "name": "s"}
        end = {"kind": "addrof", "e": {"kind": "var", "name": "e"}}
        zero = {"kind": "intlit", "radix": 10, "suffix": "", "value": 0}
        assert calls == {"strtod": [var, end], "strtof": [var, zero], "atof": [var]}
    for i, (src, error) in enumerate(_FLOAT_LIB_REJECTS):
        path = tmp_path / f"r{i}.c"
        path.write_text(src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


# the functions math.h declares, in its order
_MATH_LIB = [
    n + x
    for n in ("fabs", "sqrt", "ceil", "floor", "round", "trunc", "fmod", "fma")
    for x in ("", "f")
]

_MATH_LIB_USE = (
    "#include <math.h>\n"
    "double f(double x, double y, double z) {\n"
    "  double r = fabs(x) + sqrt(x) + ceil(x) + floor(x) + round(x) + trunc(x);\n"
    "  return r + fmod(x, y) + fma(x, y, z);\n"
    "}\n"
    "float ff(float x, float y, float z) {\n"
    "  float r = fabsf(x) + sqrtf(x) + ceilf(x) + floorf(x) + roundf(x);\n"
    "  return r + truncf(x) + fmodf(x, y) + fmaf(x, y, z);\n"
    "}\n"
)

_MATH_LIB_REJECTS = [
    ("float fabs(double);", "fabs not its 7.12.7.2 prototype"),
    ("double fma(double, double);", "fma not its 7.12.13.1 prototype"),
    ("double fmod(double, float);", "fmod not its 7.12.10.1 prototype"),
    ("double floor(double x) { return x; }", "definition of floor"),
    ("#include <math.h>\nint round;", "round declared as an object"),
    ("double (*g(void))(double) { return ceil; }", "ceil undeclared"),
    ("#include <math.h>\nfloat g(float x) { return sinf(x); }", "math.h's sinf"),
    (
        "#include <math.h>\ndouble g(double x) { return floorl(x); }",
        "math.h's floorl",
    ),
]


def test_math_lib_decls(tmp_path: Any) -> None:
    """7.12's functions the semantics models: each in libs, no unit linked
    for them, its calls with their arguments, its name a designator; another
    prototype or a definition rejected, the header's repeated allowed
    (6.7p3); the float forms are modeled too, on float arguments, and the
    long double forms are not and keep math.h's reason."""
    from c_to_json import _LIB_C

    again = "double floor(double x);\ndouble fma(double x, double y, double z);\n"
    ptr = "double (*g(void))(double) { return &ceil; }\n"
    for i, src in enumerate(
        [_MATH_LIB_USE, _MATH_LIB_USE + again, _MATH_LIB_USE + ptr]
    ):
        path = tmp_path / f"t{i}.c"
        path.write_text(src)
        data = _export(path)
        assert data["libs"] == _MATH_LIB
        assert not set(_MATH_LIB) & set(_LIB_C)
        fns = data["functions"]
        assert [fn["name"] for fn in fns] == ["f", "ff", "g"][: i // 2 + 2]
        assert [p["type"] for p in fns[1]["params"]] == ["float"] * 3
        calls: dict[str, list[Any]] = {}
        stack: list[Any] = [fn["body"] for fn in fns[:2]]
        while stack:
            n = stack.pop()
            if isinstance(n, dict) and n.get("kind") == "call":
                calls[n["name"]] = n["args"]
            stack.extend(n.values() if isinstance(n, dict) else [])
            stack.extend(n if isinstance(n, list) else [])
        var = [{"kind": "var", "name": v} for v in "xyz"]
        count = {"fmod": 2, "fmodf": 2, "fma": 3, "fmaf": 3}
        assert calls == {name: var[: count.get(name, 1)] for name in _MATH_LIB}
    for i, (src, error) in enumerate(_MATH_LIB_REJECTS):
        path = tmp_path / f"r{i}.c"
        path.write_text(src + "\nint h(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


# the float forms, each with its clause and the number of its parameters
_FLOAT_MATH = {
    "fabsf": ("7.12.7.2", 1),
    "sqrtf": ("7.12.7.5", 1),
    "ceilf": ("7.12.9.1", 1),
    "floorf": ("7.12.9.2", 1),
    "roundf": ("7.12.9.6", 1),
    "truncf": ("7.12.9.8", 1),
    "fmodf": ("7.12.10.1", 2),
    "fmaf": ("7.12.13.1", 3),
}


def test_float_math_decls(tmp_path: Any) -> None:
    """7.12's exact functions in float: each its own prototype, alone or beside
    the header's; another one, the double function's among them, a definition
    and an undeclared designator rejected, each for its reason; a static one
    without the header the program's own (7.1.3p1)."""
    path = tmp_path / "t.c"
    for name, (clause, n) in _FLOAT_MATH.items():
        params = ", ".join(["float"] * n)
        named = ", ".join(f"float {v}" for v in "xyz"[:n])
        call = f"{name}({', '.join('xyz'[:n])})"
        use = f"float g({named}) {{ return {call}; }}\n"
        decl = f"float {name}({params});\n"
        for src, libs in (
            (decl + use, [name]),
            ("#include <math.h>\n" + decl + use, _MATH_LIB),
        ):
            path.write_text(src)
            data = _export(path)
            assert data["libs"] == libs, src
            assert "names" not in data, src
        proto = f"{name} not its {clause} prototype"
        body = f"({named}) {{ return x; }}\n"
        for src, error in (
            (f"double {name}({params});\n", proto),
            (decl.replace("(float", "(double"), proto),
            (f"float {name}({params}, float);\n", proto),
            (decl.replace("float", "double"), proto),
            (f"float {name}{body}", f"definition of {name}"),
            (f"#include <math.h>\nstatic float {name}{body}", f"definition of {name}"),
            (
                f"float (*g(void))({params}) {{ return {name}; }}\n",
                f"{name} undeclared",
            ),
        ):
            path.write_text(src + "int h(void) { return 0; }\n")
            result = subprocess.run(
                ["python3", _FRONTEND, str(path)], capture_output=True, text=True
            )
            assert result.returncode == 2, src
            assert result.stderr.strip().endswith(
                f"RejectUnsupported({error})"
            ), f"{src}: {result.stderr.strip()}"
        # a call of an undeclared one is validate's to reject (UnknownFunction)
        path.write_text(use)
        assert "libs" not in _export(path), name
        path.write_text(f"static float {name}{body}" + use)
        data = _export(path)
        assert [fn["name"] for fn in data["functions"]] == [f"{name}_1", "g"]
        assert data["names"] == {f"{name}_1": name}
        assert "libs" not in data, name


_EXPF_REJECTS = [
    ("float expf(double);", "expf not its 7.12.6.1 prototype"),
    ("double expf(float);", "expf not its 7.12.6.1 prototype"),
    ("float expf(float x) { return x; }", "definition of expf"),
    (
        "#include <math.h>\nstatic float expf(float x) { return x; }",
        "definition of expf",
    ),
    ("float (*g(void))(float) { return expf; }", "expf undeclared"),
    ("#include <math.h>\nfloat g(float expf) { return expf; }", "expf hides the"),
    ("#include <math.h>\ndouble g(double x) { return exp(x); }", "math.h's exp"),
    ("#include <math.h>\nfloat g(float x) { return exp2f(x); }", "math.h's exp2f"),
    ("#include <math.h>\ndouble g(double x) { return expl(x); }", "math.h's expl"),
]


def test_expf_unit(tmp_path: Any) -> None:
    """expf (7.12.6.1), a C unit of the library in a file of its own: a use
    links it and errno.c, each function and object marked lib, and nothing of
    pow's; one of pow links nothing of it; the header alone links neither;
    another prototype, a definition and its neighbours in 7.12 rejected; a
    static one without the header the program's own (7.1.3p1)."""
    path = tmp_path / "t.c"

    def linked(use: str) -> tuple[set[str], set[str], dict[str, Any]]:
        path.write_text(f"#include <math.h>\ndouble f(double x) {{ return {use}; }}\n")
        data = _export(path)
        fns = [fn for fn in data["functions"] if fn.get("lib")]
        objs = {s["name"] for s in data.get("statics", []) if s.get("lib")}
        assert data["functions"][0]["name"] == "f"
        assert len(fns) == len(data["functions"]) - 1
        assert all(fn["name"].startswith("__lib_") for fn in fns[:-1])
        return {fn["loc"]["file"] for fn in fns}, objs, data

    files, tables, data = linked("expf(x)")
    assert files == {"mathf.c"}
    assert data["functions"][-1]["name"] == "expf"
    assert "names" not in data and "expf" not in data["libs"]
    # the table, three constants, errno
    assert len(tables) == 5 and "errno" in tables
    files, others, _ = linked("pow(x, 2)")
    assert files == {"math.c"} and others & tables == {"errno"}
    assert linked("x")[:2] == (set(), set())
    # both, no name of one the other's
    path.write_text(
        "#include <math.h>\ndouble f(double x) { return pow(expf(x), 2); }\n"
    )
    data = _export(path)
    assert "names" not in data
    assert {s["name"] for s in data["statics"]} == tables | others
    for src, error in _EXPF_REJECTS:
        path.write_text(src + "\nint h(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert f"RejectUnsupported({error}" in result.stderr, src
    path.write_text(
        "static float expf(float x) { return x; }\nfloat f(void) { return expf(1); }\n"
    )
    data = _export(path)
    assert [fn["name"] for fn in data["functions"]] == ["expf_1", "f"]
    assert "libs" not in data


_OWN_ROUND = "static double round(double x) { return x + 1; }\n"
_OWN_POW = "static double pow(double x, double y) { return x * y; }\n"

# each with the names its functions are emitted by
_OWN_FNS = [
    (
        _OWN_ROUND + _OWN_POW + "double f(void) { return pow(round(1), 2); }\n",
        ["round_1", "pow_1", "f"],
    ),
    # an earlier declaration's linkage (6.2.2p4, p5)
    (
        "static double round(double);\ndouble f(void) { return round(1); }\n"
        "double round(double x) { return x + 1; }\n",
        ["f", "round_1"],
    ),
    # a designator, and a declaration in a block
    (
        _OWN_ROUND + "double f(void) {\n  double round(double);\n"
        "  double (*p)(double) = round;\n  return p(1) + round(2);\n}\n",
        ["round_1", "f"],
    ),
    # a header that does not declare it
    (
        "#include <stdio.h>\nstatic int strlen(const char *s) { return *s; }\n"
        'int f(void) { return strlen("a"); }\n',
        ["strlen_1", "f"],
    ),
]

_OWN_REJECTS = [
    # 7.1.3p1: reserved once the header is included, anywhere in the unit
    ("#include <math.h>\n" + _OWN_ROUND, "2:15", "definition of round"),
    (_OWN_ROUND + "#include <math.h>\n", "1:15", "definition of round"),
    # external linkage, its own or an earlier declaration's
    (_OWN_ROUND[len("static ") :], "1:8", "definition of round"),
    ("double round(double);\n" + _OWN_ROUND, "2:15", "definition of round"),
    ("static double round(double);\n", "1:15", "storage static on round"),
    (
        "static void __lib_nonnull(const void *p) { (void)p; }\n",
        "1:13",
        "definition of __lib_nonnull",
    ),
    # 6.5.1p2
    (
        "double g(void) { return round(1); }\n" + _OWN_ROUND,
        "1:25",
        "round undeclared",
    ),
    ("double g(void) { return pow(1, 2); }\n" + _OWN_POW, "1:25", "pow undeclared"),
    (
        "double (*g(void))(double) { return round; }\n" + _OWN_ROUND,
        "1:36",
        "round undeclared",
    ),
    # 6.7p3
    ("static int round;\n" + _OWN_ROUND, "2:15", "definition of round"),
    (_OWN_ROUND + "static int round;\n", "2:12", "round declared as an object"),
    (
        _OWN_ROUND + "enum { round = 2 };\n",
        "2:8",
        "round declared as an enumeration constant",
    ),
]


def test_own_lib_names(tmp_path: Any) -> None:
    """A static function a program defines under a library function's name,
    no header declaring it included (7.1.3p1), is the program's own: renamed,
    each use naming it, nothing linked or put in libs for it, another unit's
    use of the name the library's; any other definition of one rejected, and
    each use or redeclaration C rejects."""
    path = tmp_path / "t.c"
    for src, fns in _OWN_FNS:
        path.write_text(src)
        data = _export(path)
        assert [fn["name"] for fn in data["functions"]] == fns, src
        own = {n: n[:-2] for n in fns if n != "f"}
        assert data["names"] == own, src
        assert not set(own.values()) & set(data.get("libs", [])), src
        used = {
            e["name"]
            for fn in data["functions"]
            for e in _collect_exprs(fn["body"])
            if e.get("kind") in ("call", "var")
        }
        assert used - {"p", "s", "x", "y"} == set(own), src
    # another unit's round is the library's
    path.write_text(_OWN_FNS[0][0])
    (tmp_path / "b.c").write_text(
        "#include <math.h>\ndouble g(double x) { return round(x); }\n"
    )
    data = _export(path, tmp_path / "b.c")
    g = next(fn for fn in data["functions"] if fn["name"] == "g")
    calls = [e["name"] for e in _collect_exprs(g["body"]) if e.get("kind") == "call"]
    assert calls == ["round"]
    assert data["libs"] == _MATH_LIB
    for src, loc, error in _OWN_REJECTS:
        path.write_text(src + "int h(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        want = f"{path}:{loc}: RejectUnsupported({error})"
        assert result.stderr.strip() == want, src


_MATH_REJECTS = [
    ("#include <math.h>\ndouble f(double x) { return sin(x); }", "math.h's sin"),
    ("#include <math.h>\nfloat f(float x) { return cosf(x); }", "math.h's cosf"),
    ("#include <math.h>\ndouble f(double x) { return logl(x); }", "math.h's logl"),
    ("#include <math.h>\nfloat f(float x) { return sinf(x); }", "math.h's sinf"),
    (
        "#include <math.h>\nint f(double x) { return isless(x, 1.0); }",
        "math.h's isless",
    ),
    (
        "double sin(double);\ndouble f(double x) { return sin(x); }",
        "math.h's sin",
    ),
    (
        "double sin(double);\ndouble (*f(void))(double) { return &sin; }",
        "math.h's sin",
    ),
    (
        "static double cbrt(double);\ndouble f(double x) { return cbrt(x); }",
        "math.h's cbrt",
    ),
    # 7.1.3p1: an external one reserved always, with the header or without
    (
        "double fmax(double x, double y) { return x * y; }\n"
        "double f(void) { return fmax(2, 5); }",
        "definition of fmax",
    ),
    (
        "#include <math.h>\n"
        "double copysign(double x, double y) { return x + y; }\n"
        "double f(void) { return copysign(2, 3); }",
        "definition of copysign",
    ),
    ("double cbrt(double x) { return x / 3; }", "definition of cbrt"),
    ("float sinf(float x) { return x; }", "definition of sinf"),
    ("int log;", "definition of log"),
    ("extern int log;\nint log = 1;", "definition of log"),
    # any at file scope once the header is included, anywhere in the unit
    (
        "#include <math.h>\nstatic double cbrt(double x) { return x / 3; }",
        "definition of cbrt",
    ),
    (
        "static double cbrt(double x) { return x / 3; }\n#include <math.h>",
        "definition of cbrt",
    ),
    ("#include <math.h>\nstatic int log = 1;", "definition of log"),
    ("int f(double x) { return isnan(x); }", "isnan undeclared"),
    ("double f(void) { return HUGE_VAL(); }", "HUGE_VAL undeclared"),
    (
        'float f(void) { return __builtin_nanf("1"); }',
        "arguments of __builtin_nanf",
    ),
    ("float f(void) { return __builtin_inff(1); }", "arguments of __builtin_inff"),
    (
        "double f(void) { return __builtin_huge_val(0); }",
        "arguments of __builtin_huge_val",
    ),
    (
        "int f(double x) { return __builtin_isnan(x, x); }",
        "arguments of __builtin_isnan",
    ),
    (
        "int f(void) { return __builtin_signbit(); }",
        "arguments of __builtin_signbit",
    ),
    ("#include <fenv.h>", "include <fenv.h>"),
]


def test_math_header(tmp_path: Any) -> None:
    """math.h (7.12): its constants are fltlit nodes and its classification
    macros unop nodes, as their builtins are without the header; a function
    of 7.12 neither modeled nor defined by the program is rejected by its
    name, declared or not; one it defines, or an object of such a name at file
    scope, is its own when static and math.h is not included, and is rejected
    otherwise (7.1.3p1); a local object is its own."""
    from c_to_json import _MATH

    x = {"kind": "var", "name": "x"}
    consts = {
        "HUGE_VAL": ("__builtin_huge_val()", "double", 0x7FF0000000000000),
        "INFINITY": ("__builtin_inff()", "float", 0x7F800000),
        "NAN": ('__builtin_nanf("")', "float", 0x7FC00000),
    }
    cases = [
        (name, text, {"bits": bits, "kind": "fltlit", "type": ty})
        for name, (text, ty, bits) in consts.items()
    ]
    for name, op in (
        ("isnan", "__builtin_isnan"),
        ("isinf", "__builtin_isinf_sign"),
        ("isfinite", "__builtin_isfinite"),
        ("signbit", "__builtin_signbit"),
    ):
        node = {"e": x, "kind": "unop", "op": op}
        cases.append((f"{name}(x)", f"{op}(x)", node))
    path = tmp_path / "t.c"
    for macro, text, node in cases:
        for src in (f"#include <math.h>\n%s{macro}; }}", f"%s{text}; }}"):
            path.write_text(src % "double f(double x) { return " + "\n")
            data = _export(path)
            assert data["functions"][0]["body"][0]["value"] == node, macro
            assert data.get("libs") == (_MATH_LIB if "#include" in src else None)
    for i, (src, error) in enumerate(_MATH_REJECTS):
        path = tmp_path / f"r{i}.c"
        path.write_text(src + "\nint g(void) { return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"
    # 57 functions in three types, 8 macros
    assert len(_MATH) == 179
    for src in (
        "static double cbrt(double x) { return x; }\n"
        "double f(double x) { return cbrt(x); }\n",
        "int f(int log) { int exp = log; return exp + log; }\n",
        "#include <math.h>\nint f(int log) { int exp = log; return exp + log; }\n",
        "static int log = 1;\nint f(void) { return log; }\n",
        "static int round = 1;\nint f(void) { return round; }\n",
        "int f(int (*__builtin_isnan)(int)) { return __builtin_isnan(1); }\n",
    ):
        path.write_text(src)
        data = _export(path)
        assert "unop" not in json.dumps(data), src
    # an external definition is rejected in any unit, an internal one its own's
    (tmp_path / "a.c").write_text(
        "double fdim(double, double);\ndouble f(double x) { return fdim(x, 1); }\n"
    )
    for st, error in (("", "definition of fdim"), ("static ", "math.h's fdim")):
        (tmp_path / "b.c").write_text(
            st + "double fdim(double x, double y) { return x - y; }\n"
            "double g(void) { return fdim(2, 1); }\n"
        )
        result = subprocess.run(
            ["python3", _FRONTEND, str(tmp_path / "a.c"), str(tmp_path / "b.c")],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 2, st
        assert result.stderr.strip().endswith(f"RejectUnsupported({error})"), st


_STRING_TEN = [
    "memchr",
    "memcmp",
    "strchr",
    "strcmp",
    "strcspn",
    "strlen",
    "strncmp",
    "strrchr",
    "strspn",
    "strstr",
]

# 7.24's copying functions, which the semantics models
_STRING_SEVEN = [
    "memcpy",
    "memmove",
    "memset",
    "strcat",
    "strcpy",
    "strncat",
    "strncpy",
]

_STRING_PROG = (
    "#include <string.h>\n"
    "int f(int k) {\n"
    '  const char *s = "abc";\n'
    "  return (int)strlen(s) + strcmp(s, s) + strncmp(s, s, 1) + (strchr(s, k) != 0)\n"
    '    + (strrchr(s, k) != 0) + (strstr(s, "b") != 0) + (int)strspn(s, "a")\n'
    '    + (int)strcspn(s, "c") + memcmp(s, s, 2) + (memchr(s, k, 3) != 0);\n'
    "}\n"
)

_STRING_REJECTS = [
    ("size_t strlen(char *);", "strlen not its 7.24.6.3 prototype"),
    ("size_t strlen(const char *s) { return *s; }", "definition of strlen"),
    (
        'int g(void) { return (int)strlen("x"); }\n#include <string.h>',
        "strlen undeclared",
    ),
    ("void __lib_nonnull(const void *);", "__lib_nonnull is the library's own"),
    ("void *memcpy(void *, void *, size_t);", "memcpy not its 7.24.2.1 prototype"),
]


def test_string_decls(tmp_path: Any) -> None:
    """string.h's ten search and compare functions: string.c's, marked lib,
    linked when a program calls one, with the library's own null check in
    libs and no string.h name; another declaration of one, a definition, a
    call before the header, and a program's declaration of the check
    rejected; the seven copying functions in libs, and a declaration of
    memcpy not its prototype rejected."""
    (tmp_path / "t.c").write_text(_STRING_PROG)
    data = _export(tmp_path / "t.c")
    funcs = {fn["name"]: fn for fn in data["functions"]}
    assert sorted(funcs) == sorted(["f"] + _STRING_TEN)
    for n in _STRING_TEN:
        assert funcs[n].get("lib") is True, n
        assert funcs[n]["loc"]["file"] == "string.c", n
    assert funcs["f"].get("lib") is None
    assert "__lib_nonnull" in data["libs"]
    assert not set(data["libs"]) & set(_STRING_TEN)
    assert set(_STRING_SEVEN) <= set(data["libs"])
    for i, (src, error) in enumerate(_STRING_REJECTS):
        path = tmp_path / f"r{i}.c"
        path.write_text("#include <stddef.h>\n" + src + "\nint f(void){ return 0; }\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip().endswith(
            f"RejectUnsupported({error})"
        ), f"{src}: {result.stderr.strip()}"


_BLOCK_TAGS = (
    "struct T { char c; };\n"
    "int f(int k) {\n"
    "    struct T *o = 0;\n"
    "    struct T { struct T *next; int v; } a = {0, k}, b;\n"
    "    union { int i; unsigned u; } w = {k};\n"
    "    { struct T { long v; } a = {1}; b.v = (int)a.v; }\n"
    "    { struct T *in = &a; b = *in; }\n"
    "    return b.v + w.i + (o == 0);\n"
    "}\n"
    "struct T last;\n"
)

_BLOCK_TAG_HEADER = (
    "static int hf(int k) { struct T { int v; } t = {k}; return t.v; }\n"
    "static int hg(int k) { struct T { WIDE w; } t = {k}; return (int)t.w; }\n"
)


def test_block_tags(tmp_path: Any) -> None:
    """A tag declared in a block is emitted under a fresh name (C11 6.2.1p4),
    recorded in names; one of the file's, and an anonymous one, as before."""

    def export(src: str) -> Any:
        (tmp_path / "t.c").write_text(src)
        return _export(tmp_path / "t.c")

    def decls(x: Any) -> dict[str, object]:
        # each local's type
        out: dict[str, object] = {}
        stack = [x]
        while stack:
            n = stack.pop()
            if isinstance(n, dict):
                if n.get("kind") == "decl":
                    out[n["name"]] = n["type"]
                stack.extend(n.values())
            elif isinstance(n, list):
                stack.extend(n)
        return out

    data = export(_BLOCK_TAGS)
    tags = [d["name"] for d in data["structs"]]
    assert tags == ["T", "T_1", "__anon_s0", "T_2"]
    assert {k: v for k, v in data["names"].items() if k in tags} == {
        "T_1": "T",
        "T_2": "T",
    }
    # its own members see it
    assert data["structs"][1]["fields"][0]["type"] == {"ptr": {"struct": "T_1"}}
    assert decls(data["functions"]) == {
        "o": {"ptr": {"struct": "T"}},
        "a": {"struct": "T_1"},
        "b": {"struct": "T_1"},
        "w": {"struct": "__anon_s0"},
        "a_1": {"struct": "T_2"},
        "in": {"ptr": {"struct": "T_1"}},
    }
    assert data["statics"][0]["type"] == {"struct": "T"}

    # no block tag: the source's tags, nothing renamed
    data = export(
        "struct T { int x; } a, b;\nint f(void) { struct T c = a; return c.x; }\n"
    )
    assert [d["name"] for d in data["structs"]] == ["T"] and "names" not in data
    assert [e["type"] for e in data["statics"]] == [{"struct": "T"}] * 2

    # a T_1 of the program's own, a tag or another name
    for own in ("union T_1 { int i; };", "enum T_1 { A };", "int T_1;"):
        data = export(
            own + " int f(void) { struct T { int x; } a = {1}; return a.x; }\n"
        )
        assert data["names"] == {"T_2": "T"}, own

    # a member named like a file-scope object renames nothing
    data = export(
        "int x; int f(void) { struct T { int x; } a = {1}; return a.x + x; }\n"
    )
    assert data["names"] == {"T_1": "T"}

    # a T only a later file-scope definition completes is not that one (p8)
    data = export(
        "int f(void) { struct T *p = 0; return p == 0; }\nstruct T { int x; };\n"
    )
    assert decls(data["functions"]) == {"p": {"ptr": {"struct": "T_1"}}}
    assert [d["name"] for d in data["structs"]] == ["T"]

    # #pragma pack as at file scope
    data = export(
        "#pragma pack(1)\nint f(void) { struct T { char c; int x; } a = {1, 2}; return a.x; }\n"
    )
    assert data["structs"][0]["pack"] == 1

    # a header's function in two units has one type, unless its members
    # differ, renamed again and still the source's T; b.c's own block's apart
    (tmp_path / "h.h").write_text(_BLOCK_TAG_HEADER)
    (tmp_path / "a.c").write_text(
        '#define WIDE int\n#include "h.h"\nint f(int k) { return hf(k) + hg(k); }\n'
    )
    (tmp_path / "b.c").write_text(
        "int o(void) { struct T { char c; } t = {1}; return t.c; }\n"
        '#define WIDE long\n#include "h.h"\nint g(int k) { return hf(k) + hg(k); }\n'
    )
    data = _export(tmp_path / "a.c", tmp_path / "b.c")
    types = {d["name"]: d["fields"][0]["type"] for d in data["structs"]}
    assert types == {"T_1": "int", "T_2": "int", "T_3": "char", "T_4": "long"}
    assert {data["names"][t] for t in types} == {"T"}
    used = {fn["name"]: decls(fn["body"]) for fn in data["functions"]}
    assert used["hf"] == used["hf_1"] == {"t": {"struct": "T_1"}}
    assert used["hg"] == {"t": {"struct": "T_2"}}
    assert used["hg_1"] == {"t": {"struct": "T_4"}}
    assert used["o"] == {"t": {"struct": "T_3"}}


# two units' types of one source tag, and the emitted name of each T
_TWO_INTS = "struct T { int v; int w; }"
_TWO_ANON = "struct { int v; int w; }"
_ALIKE_HEADER = "typedef struct { W v; int w; } A;\ntypedef struct { W v; int w; } B;\n"
_ALIKE_INC = '#include "h.h"\n'
_ENUM_MEMBER = "typedef enum { P, Q } E; typedef struct { int v; E e; } A;"
_ALIKE_TAGS = [
    # 6.2.7p1: alike at two places, in two blocks or one at file scope
    (
        f"void f(void) {{ {_TWO_INTS} a; }}",
        f"void g(void) {{ {_TWO_INTS} b; }}",
        {"a": "T_1", "b": "T_1"},
    ),
    (
        f"{_TWO_INTS}; void f(void) {{ struct T a; }}",
        f"void g(void) {{ {_TWO_INTS} b; }}",
        {"a": "T", "b": "T"},
    ),
    (
        f"void f(void) {{ {_TWO_INTS} a; }}",
        f"{_TWO_INTS}; void g(void) {{ struct T b; }}",
        {"a": "T_1", "b": "T_1"},
    ),
    # the first's file-scope T another type
    (
        f"struct T {{ char c; }}; void f(void) {{ struct T z; {{ {_TWO_INTS} a; }} }}",
        f"{_TWO_INTS}; void g(void) {{ struct T b; }}",
        {"z": "T", "a": "T_1", "b": "T_1"},
    ),
    # through its own pointer, and a member's type
    (
        "void f(void) { struct T { struct T *n; } a; }",
        "void g(void) { struct T { struct T *n; } b; }",
        {"a": "T_1", "b": "T_1"},
    ),
    (
        "void f(void) { struct T { struct U { int v; } u; } a; }",
        "void g(void) { struct T { struct U { int v; } u; } b; }",
        {"a": "T_1", "b": "T_1"},
    ),
    # two types of one unit are two, and so are those that differ
    (
        f"void f(void) {{ {_TWO_INTS} a; }}",
        f"void g(void) {{ {{ {_TWO_INTS} b; }} {{ {_TWO_INTS} c; }} }}",
        {"a": "T_1", "b": "T_1", "c": "T_3"},
    ),
    (
        f"{_TWO_INTS}; void f(void) {{ struct T a; }}",
        f"struct T; void g(void) {{ struct T *o; {{ {_TWO_INTS} b; }} }}",
        {"a": "T", "o": "T", "b": "T_1"},
    ),
    # an enumeration T in another block beside them
    (
        f"{_TWO_INTS}; void f(void) {{ struct T a; }}",
        f"{_TWO_INTS}; void g(void) {{ struct T b; {{ {_TWO_INTS} c; }} }}\n"
        "int h(void) { return sizeof(enum T { A }); }",
        {"a": "T", "b": "T", "c": "T_1"},
    ),
    (
        f"void f(void) {{ {_TWO_INTS} a; }}",
        "void g(void) { struct T { int v; int x; } b; }",
        {"a": "T_1", "b": "T_2"},
    ),
    (
        "void f(void) { struct T { int v; } a; }",
        "void g(void) { union T { int v; } b; }",
        {"a": "T_1", "b": "T_2"},
    ),
    # a T the first has only incomplete is the second's
    (
        f"struct T; void f(void) {{ struct T *o; {{ {_TWO_INTS} a; }} }}",
        f"{_TWO_INTS}; void g(void) {{ struct T b; }}",
        {"o": "T", "a": "T_1", "b": "T"},
    ),
    # untagged: each of the header's two its own in both units, one more
    # alike before the include in either
    (
        f"#define W int\n{_ALIKE_INC} void f(void) {{ A a; B b; }}",
        f"#define W int\n{_ALIKE_INC} void g(void) {{ B c; A d; }}",
        {"a": "__anon_s0", "b": "__anon_s1", "c": "__anon_s1", "d": "__anon_s0"},
    ),
    (
        f"#define W int\ntypedef {_TWO_ANON} E;\n{_ALIKE_INC} void f(void) {{ E a; B b; }}",
        f"#define W int\n{_ALIKE_INC} void g(void) {{ A c; B d; }}",
        {"a": "__anon_s0", "b": "__anon_s2", "c": "__anon_s1", "d": "__anon_s2"},
    ),
    (
        f"#define W int\n{_ALIKE_INC} void f(void) {{ A a; B b; }}",
        f"#define W int\ntypedef {_TWO_ANON} E;\n{_ALIKE_INC} void g(void) {{ E c; A d; }}",
        {"a": "__anon_s0", "b": "__anon_s1", "c": "__anon_s2", "d": "__anon_s0"},
    ),
    # the header's of other members in the second, whose own are the first's
    (
        f"#define W int\n{_ALIKE_INC} void f(void) {{ A a; }}",
        f"#define W long\n{_ALIKE_INC} void g(void) {{ A b; {_TWO_ANON} c; {_TWO_ANON} d; }}",
        {"a": "__anon_s0", "b": "__anon_s2", "c": "__anon_s0", "d": "__anon_s1"},
    ),
    # a member of an untagged enumeration, alike in both or not
    (
        f"{_ENUM_MEMBER} void f(void) {{ A a; }}",
        f"{_ENUM_MEMBER} void g(void) {{ A b; }}",
        {"a": "__anon_s0", "b": "__anon_s0"},
    ),
    (
        f"{_ENUM_MEMBER} void f(void) {{ A a; }}",
        f"{_ENUM_MEMBER.replace('Q', 'R')} void g(void) {{ A b; }}",
        {"a": "__anon_s0", "b": "__anon_s1"},
    ),
    # two of a block are two
    (
        f"void f(void) {{ {_TWO_ANON} a; }}",
        f"void g(void) {{ {_TWO_ANON} b; {_TWO_ANON} c; }}",
        {"a": "__anon_s0", "b": "__anon_s0", "c": "__anon_s2"},
    ),
]


def test_block_tags_alike(tmp_path: Any) -> None:
    """Two units' types of one tag, defined alike, are one type (C11
    6.2.7p1) wherever each is declared; two of one unit stay two."""
    (tmp_path / "h.h").write_text(_ALIKE_HEADER)
    for a, b, want in _ALIKE_TAGS:
        (tmp_path / "a.c").write_text(a + "\n")
        (tmp_path / "b.c").write_text(b + "\n")
        got = {}
        stack = [_export(tmp_path / "a.c", tmp_path / "b.c")["functions"]]
        while stack:
            n = stack.pop()
            if isinstance(n, dict):
                if n.get("kind") == "decl":
                    ty = n["type"]
                    got[n["name"]] = ty.get("ptr", ty)["struct"]
                stack.extend(n.values())
            elif isinstance(n, list):
                stack.extend(n)
        assert got == want, (a, b)


_BLOCK_ENUMS = (
    "int g(void) { struct S { enum K { X = 3, Y } e, h; } s = {X, Y}; return s.e; }\n"
    "int f(int k) { enum { A = 1, B } x = A, y = B; int X = k; return X + x + y; }\n"
    "int Y;\n"
    "int h(void) { return Y; }\n"
)


def test_block_enums(tmp_path: Any) -> None:
    """An enumeration defined in a block is one type to all its declarators;
    a later local or file-scope object hides its constants."""
    (tmp_path / "t.c").write_text(_BLOCK_ENUMS)
    data = _export(tmp_path / "t.c")
    assert [e["name"] for e in data["enums"]] == ["K", "__anon1"]
    types = [f["type"] for f in data["structs"][0]["fields"]]
    assert types == [{"enum": "K"}] * 2
    f, h = (next(x for x in data["functions"] if x["name"] == n) for n in "fh")
    decls = [json.dumps(s["type"]) for s in f["body"] if s.get("kind") == "decl"]
    assert decls == ['{"enum": "__anon1"}'] * 2 + ['"int"']
    assert '"enumconst", "name": "X"' not in json.dumps(f)
    assert h["body"][0]["value"] == {"kind": "var", "name": "Y"}


_BLOCK_TAG_REJECTS = [
    # an enumeration's tag and constants are the whole file's: another
    # definition, or a constant that hides a name, C has as another
    (
        "int f(int r) { { struct S { enum K { X = 3 } e; } s = {X}; r = s.e; }\n"
        "  { struct S { enum K { X = 9 } e; } s = {X}; r += 100 * s.e; } return r; }",
        "2:16: RejectUnsupported(enumeration K defined twice)",
    ),
    (
        "int f(int r) { { struct S { enum { X = 3 } e; } s = {X}; r = s.e; }\n"
        "  { struct S { enum { X = 9 } e; } s = {X}; r += 100 * s.e; } return r; }",
        "2:23: RejectUnsupported(X declared as an enumeration constant)",
    ),
    (
        "int g(void) { struct S { enum K { X = 3 } e; } s = {X}; return s.e; }\n"
        "int f(void) { struct S { enum K { X = 9 } e; } s = {X}; return s.e; }",
        "2:26: RejectUnsupported(enumeration K defined twice)",
    ),
    (
        "int f(int r) { { enum K { X = 3 } e = X; r = e; }\n"
        "  { enum K { X = 9 } e = X; r += 100 * e; } return r; }",
        "2:5: RejectUnsupported(enumeration K defined twice)",
    ),
    (
        "int f(int r) { { struct S { enum { X = 3 } e; int a[X]; } s = {X, {0}}; r = s.e; }\n"
        "  { struct S { enum { X = 9 } e; int a[X]; } s = {X, {0}}; s.a[8] = 1; r += s.a[8]; }\n"
        "  return r; }",
        "2:23: RejectUnsupported(X declared as an enumeration constant)",
    ),
    (
        "int X = 7;\n"
        "int f(void) { struct S { enum { X = 3 } e; } s = {X}; return X * 10 + s.e; }",
        "2:33: RejectUnsupported(X declared as an enumeration constant)",
    ),
    (
        "int f(int X) { { struct S { enum { X = 3 } e; } s = {X}; return s.e; } }",
        "1:36: RejectUnsupported(X declared as an enumeration constant)",
    ),
    (
        "enum E { X = 7 };\n"
        "int f(void) { struct S { enum { X = 3 } e; } s = {X}; return s.e; }",
        "2:33: RejectUnsupported(X declared as an enumeration constant)",
    ),
    (
        "int g(void) { struct S { enum { X = 3 } e; } s = {X}; return s.e; }\n"
        "enum E { X = 7 };",
        "2:10: RejectUnsupported(X declared as an enumeration constant)",
    ),
    # 6.7.2.3p1: defined once in a scope, a member's definition in it too
    (
        "int f(void) { struct T { int x; }; struct T { int x; }; return 0; }",
        "1:43: RejectUnsupported(struct or union T defined twice)",
    ),
    (
        "int f(void) { struct T { struct T { int x; } y; }; return 0; }",
        "1:33: RejectUnsupported(struct or union T defined twice)",
    ),
    (
        "struct T { int x; } a;\nstruct T { int x; } b;\nint f(void) { return 0; }",
        "2:8: RejectUnsupported(struct or union T defined twice)",
    ),
    # p3: a struct or a union, not both
    (
        "int f(void) { struct T { int x; } a = {1}; union T; return a.x; }",
        "1:50: RejectUnsupported(T both a struct and a union)",
    ),
    (
        "int f(void) { struct T *p = 0; { union T *q = 0; return p || q; } }",
        "1:40: RejectUnsupported(T both a struct and a union)",
    ),
    # 6.2.1p4: prototype scope, a visible T or none
    (
        "int f(void) { int (*p)(struct T *) = 0; return p == 0; }",
        "1:31: RejectUnsupported(struct or union T first declared in a parameter list)",
    ),
    (
        "struct T { int x; };\nint f(struct T { int x; } p) { return p.x; }",
        "2:14: RejectUnsupported(struct or union T first declared in a parameter list)",
    ),
    # 6.8.5p3
    (
        "int f(void) { for (struct T { int x; }; ; ) return 0; }",
        "1:27: RejectUnsupported(Struct)",
    ),
    # gcc and clang differ on what it declares
    (
        "struct T { int x; };\nint f(void) { const struct T; return 0; }",
        "2:28: RejectUnsupported(Struct)",
    ),
    (
        "int f(void) { static struct T { int x; }; return 0; }",
        "1:29: RejectUnsupported(static declaration here)",
    ),
    (
        "int f(void) { typedef struct { int x; } T; T a = {1}; return a.x; }",
        "1:41: RejectUnsupported(Typedef)",
    ),
    (
        "int f(void) {\n#pragma pack(1)\n  struct T { int x; } a = {1}; return a.x; }",
        "2:9: RejectUnsupported(pragma here)",
    ),
    # 6.7.5: a member's or an object's own alignment
    (
        "struct T { char c; _Alignas(8) int x; };",
        "1:36: RejectUnsupported(_Alignas)",
    ),
    (
        "int f(void) { struct T { char c; _Alignas(8) int x; } t; return (int)sizeof t; }",
        "1:50: RejectUnsupported(_Alignas)",
    ),
    (
        "int f(void) { union { _Alignas(8) char b[3]; int i; } u = {{5}}; return u.b[0]; }",
        "1:40: RejectUnsupported(_Alignas)",
    ),
    (
        "int f(void) { _Alignas(8) char b[8]; b[0] = 1; return b[0]; }",
        "1:32: RejectUnsupported(_Alignas)",
    ),
    (
        "int f(void) { return 0; }\nstatic _Alignas(double) int g;",
        "2:29: RejectUnsupported(_Alignas)",
    ),
]


def test_block_tag_rejects(tmp_path: Any) -> None:
    """Tags C does not allow, or that are not supported, each at its place."""
    for i, (src, error) in enumerate(_BLOCK_TAG_REJECTS):
        path = tmp_path / f"t{i}.c"
        path.write_text(src + "\n")
        result = subprocess.run(
            ["python3", _FRONTEND, str(path)], capture_output=True, text=True
        )
        assert result.returncode == 2, src
        assert result.stderr.strip() == f"{path}:{error}", src

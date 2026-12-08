# 0040 Battery coverage

Status: accepted, 2026-12-08; makes `sizeof e` an integer constant
expression (changes 0013's "Not yet"), adds a `sizeof`'s `vars` (schema
26), and reruns Battery 01

## Context

Battery 01 of the public test corpus rejects 14 of its vectors for three
small gaps: `iso646.h` (8), `sizeof e` in an array length (4) and `fread`
(2). The decision record of this milestone settles each, and this ADR
gains a section for each as it lands.

The second gap is ADR 0013's "Not yet". C makes `sizeof e` an integer
constant expression when `e`'s type is complete and not a variable
length array type (6.6p6, 6.5.3.4p2), but the importer evaluates array
lengths, enumerator values and bit-field widths while reading the
document, before any object's type is known, and checks assertions
outside their blocks. So `char raw[sizeof(x)]`, in
`037_cast_to_char_ptr_int_no_strict_aliasing`, was
`RejectUnsupported(sizeof e in an array length)` from the front end, and
`case sizeof x:` and an assertion on `sizeof x` were `NotConstant`.

## Decision

- **`sizeof e` in an integer constant expression.** The record's item 2,
  as written: when `e`'s type is complete and not a variable length array
  type, `sizeof e` is an integer constant, accepted in array lengths,
  case labels, enum values, bit-field widths and `_Static_assert`, folded
  as static initializers already fold it; a VLA type keeps its VLA
  rejection; `037_cast_to_char_ptr_int_no_strict_aliasing` must run.
  - The front end records each object's emitted name with its type's
    JSON, as declared, and an open array's initializer: a local, a
    parameter, a file-scope or block static, and a block-scope extern's
    binding. A parameter declared as an array is recorded at the pointer
    it is adjusted to (6.7.6.3p7).
  - While it exports an integer constant expression, an array
    declarator's length, an enumerator's value, a bit-field's width, a
    case label, a `_Static_assert`'s condition, a designator's index or
    an `offsetof` index, each `sizeof e` gets `vars`: each recorded
    object its exported operand names by a `var` node, mapped to
    `{"type": T}` or, open, `{"type": T, "init": E}`. A call in the
    operand there is `RejectUnsupported(sizeof of a call in a constant
    expression)`. `_check_dim` keeps only its `RejectVLA` test.
  - The importer reads such a `sizeof` in `fromJsonCExpr?`, the one
    reader of all seven positions: a `TyCtx` of `vars`' names at their
    types, each read as a declared object's, an open one completed by
    `openLen` on its list, and the operand's string literals under their
    marks at `char[n + 1]` with their bytes; `foldSizeof` gives the value
    once `typeOf` accepts the `sizeof`, so an incomplete operand, a
    bit-field or a flexible array member keeps `.sizeofExpr e` and its
    position fails as any other expression that is not constant.

## Grounds

C11 6.2.1p7, 6.5.3.4p1, p2, 6.6p6, 6.7.6.2p4, 6.7.6.3p7.

`runSizeofConsts` (`tests/GoldenTests.lean`) runs one source whose
`f(k)` takes `sizeof e` of a local, a parameter, a member, a string
literal and an open static array (`sizeof t / sizeof t[0]`) in each of
the seven positions, `offsetof` through `stddef.h`, with no `sizeof` of
a type: each of six inputs gives in both modes the value gcc and clang
give at `-O0` and `-O2`. A block assertion on `sizeof` of a local that is
false is `StaticAssert`, `case sizeof x:` beside `case 4:` is
`DuplicateCase 4`, and `struct T *p; char b[sizeof *p];` is rejected
when read. `tests/test_frontend.py::test_sizeof_constant_exprs` checks
each position's `vars`, by emitted names, a renamed local's included,
none on a `sizeof` elsewhere, and the call rejection;
`test_sizeof_vla_lengths` keeps `RejectVLA` for a pointer to a variable
length array and exports the two constant cases. With `_check_dim`'s
second test restored the front-end test fails; with `vars` ignored by
the importer the corpus program and the test's source are rejected when
read. `bench/corpus/sizeof_consts` covers the positions but `offsetof`
end to end against the five builds.

## Consequences

The JSON AST schema is 26: a `sizeof` in an integer constant expression
may carry `vars`, and the importer rejects 25. A program with a
`sizeof e` of a complete, non-VLA operand in one of the seven positions,
rejected before, runs; every golden document changes only in its
schema version. In `bench/battery01/results.md`,
`037_cast_to_char_ptr_int_no_strict_aliasing`'s four vectors pass,
where they were rejected, the only rows that change: 143/208 (68.8%) of
the vectors not marked `has_ub` pass, 143/143 (100.0%) of those of
accepted test cases, and 28/28 accepted test cases pass every such
vector. A `sizeof` of a struct or union object in an enumerator's value
stays rejected when read, the importer reading enumerations before
structs; a call in the operand is rejected by the front end.

## Alternatives considered

Threading a scope through the importer's readers: each reader of a
statement, a type and a declaration would carry the objects declared so
far, which the front end already tracks for renaming, and the readers
of the seven positions are one, `fromJsonCExpr?`. A type checker in the
front end: a second typing of C beside the Lean one, which would have
to agree with it on every type; `vars` gives the Lean side the declared
types and keeps the typing there.

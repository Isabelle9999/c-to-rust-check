# 0013 sizeof and _Alignof

Status: accepted, 2026-10-15

## Context

With arrays in memory (ADR 0011), C's way to count an array's elements,
`sizeof a / sizeof a[0]`, and to size a buffer, `char b[sizeof(long)]`,
stopped at the front end, as did `_Alignof`. Sizes and alignments
already exist once, in `typeSize` and `typeAlign` (x86-64 System V ABI
3.1.2), which allocation uses.

## Decision

**Of a type.** `sizeof(T)` and `_Alignof(T)` are `typeSize T` and
`typeAlign T` (C11 6.5.3.4p2, p3), an `unsigned long` literal, x86-64's
`size_t` (6.5.3.4p5), from the moment the document is read (schema 7).
So they serve in every integer constant expression (6.6p6): array
lengths and enumerator values, which are evaluated when the document is
read, and case labels and assertions. `T` must be complete (6.5.3.4p1):
an enumeration it names is defined before it, and one is incomplete in
its own list of constants (6.7.2.2p4), else the document is rejected. An
array type of 2^63 bytes or more is rejected when read, as gcc and clang
do, so every size fits.

**Of an expression.** `sizeof e` is the new `CExpr.sizeofExpr e`. The
type checker types `e`, so its constraints hold (an assignment to a
`const` inside it is still `AssignToConst`), without evaluating it and
without the array-to-pointer conversion (6.3.2.1p3's exception), and
gives an `unsigned long`. The elaborator replaces it with `typeSize` of
that type before elaborating `e`, so nothing in `e` runs (6.5.3.4p2): no
increment, no call, no trap. It is not in the core.

**Not yet.** `sizeof e` is not an integer constant expression here,
though C makes it one: the importer, which evaluates array lengths and
enumerator values, does not know variables' types, and assertions are
checked outside the blocks that declare them. So `case sizeof x:` and an
assertion on `sizeof x` are `NotConstant`, an enumerator valued `sizeof
x` is rejected when read, and an array length naming a variable inside
`sizeof` is rejected by the front end as `RejectVLA`. ADR
`0040-battery-coverage.md` makes `sizeof e` an integer constant
expression: the front end gives each one in those positions the types
of the objects its operand names, and the importer folds it.

## Grounds

C11 6.3.2.1p3, 6.5.3.4p1, p2, p3, p5, 6.6p6; the x86-64 System V ABI
3.1.2 (sizes and alignments); `size_t` is `unsigned long`, as gcc's and
clang's `__SIZE_TYPE__` is. Eight accept/reject oracle cases agree with
gcc and clang, among them `sizeof` and `_Alignof` of types in an
enumerator, an array length, a case label and an assertion, and
`sizeof(void)`, `sizeof(int[0])`, an assignment to a `const` inside
`sizeof`, an enumeration not yet defined or still incomplete, and an
array type of 2^64 bytes, each rejected.

## Consequences

One `CExpr` constructor, matched where every constructor is (the
type checker, elaborator, validator, renderer, importer and the
`step?`/`Step` enumerations of non-call forms, whose proofs gain the
case); no step rule changes. Every JSON document moves to schema 7.

## Alternatives considered

A constructor for each type form too: their value is fixed by the type,
as an array length is, and the importer already evaluates those.
Evaluating `sizeof e` in the importer: it would need each variable's
type in scope, which only the type checker tracks.

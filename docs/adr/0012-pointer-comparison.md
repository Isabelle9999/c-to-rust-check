# 0012 Pointer comparison and subtraction

Status: accepted, 2026-10-15

## Context

Pointers ran with `==`, `!=` and arithmetic within an array (ADR 0011),
but `<`, `<=`, `>`, `>=` and `p - q` on two pointers were rejected
(`NotScalar`), and a dangling pointer compared or tested ran on its old
address, a recorded deviation. ADR 0002's D8 names the two traps:
`crossObjectPtrOp` for relational comparison and subtraction across
objects, or relational comparison with null, and `deadPtrUse` for any
use of a dangling pointer but a copy. This ADR extends the null case to
subtraction (6.5.6p9: both operands point into one array).

## Decision

**Types.** `<`, `<=`, `>`, `>=` and `-` take two pointers whose pointees
are `compatible` up to their own top-level `const` (6.5.8p2, 6.5.6p3),
as `==` does; any other pair is `BadOperands`, and a pointer against an
integer, a null pointer constant included, stays `NotScalar`. A
comparison is an `int`; `p - q` is a `ptrdiff_t` (6.5.6p9), `long` on
x86-64, as gcc's and clang's `__PTRDIFF_TYPE__` is.

**Values.** With both operands in one live block, `<`, `<=`, `>` and `>=`
compare addresses, and `p - q` is the address difference divided by the
pointee's size, exact since both point at elements of one array or one
past it. Two blocks, or a null operand, trap `crossObjectPtrOp` (6.5.8p5,
6.5.6p9). The check is against the block, as for arithmetic (ADR 0011),
so `a[1] - a[0]` in `int a[4][5]` gives 5.

**Dangling pointers.** A pointer into a freed block may be copied (by
assignment, as an argument, as a returned value); every other use traps
`deadPtrUse` (6.2.4p2): arithmetic, as before, and now `==`, `!=`, `<`,
`<=`, `>`, `>=`, `-`, and each truth test, which C defines as a
comparison with 0: a condition (6.8.4.1p2, 6.8.5p4; `evalCond` in the
`if`, `while` and loop-retest rules), `!` (6.5.3.3p5), `&&` and `||`
(6.5.13p3, 6.5.14p3) and a conversion to `_Bool` (6.3.1.2). Liveness is
checked first: before provenance, so a dangling pointer compared with a
pointer into another object traps `deadPtrUse`, and before
indeterminacy (D5), so it traps beside an indeterminate operand too.

**Oracle.** The address sanitizer builds of gcc and clang gain
`pointer-compare` and `pointer-subtract`, run with
`ASAN_OPTIONS=detect_invalid_pointer_pairs=2`, which reports a pair of
pointers into different objects under `<`, `<=`, `>`, `>=` or `-`, a null
one against a non-null one, and a dangling one against a live one.

## Grounds

C11 6.2.4p2, 6.3.1.2, 6.5.3.3p5, 6.5.6p3, p9, 6.5.8p2, p5, 6.5.9p6,
6.5.13p3, 6.5.14p3, 6.8.4.1p2, 6.8.5p4, and Annex J.2's entries for
pointers subtracted or compared outside one array or aggregate and for a
pointer to an object whose lifetime has ended. `tests/oracle/arrays.c`:
the sanitizer builds report each cross-object and null pair it compares
or subtracts and a dangling pointer compared with a live one, and nothing
reports two null pointers or a dangling pointer's equality or truth
test, which trap here all the same; `tests/locations/arrays.c` runs the
same function through the semantics, each trap at its line.

## Consequences

No new transition: `evalExpr` checks pointer pairs, and the three
condition rules call `evalCond`, `evalDet` with the liveness check, in
`Step` and `step?` alike, so `step_iff` keeps its proof. The deviation
row for a dangling pointer's comparison and truth test goes; a row
records that copying one is not trapped. Every baseline was regenerated
with the new sanitizer flags, unchanged.

## Alternatives considered

Leaving truth tests out of `deadPtrUse`: C defines them as comparisons,
and the deviation would stay. Trapping a copy of a dangling pointer too,
as J.2's wording allows: D8 keeps copies, which a program can make and
never use, as when it saves a pointer and reassigns it before reading.
Checking `ptrdiff_t` overflow: no object here exceeds 16 MiB, so no
difference leaves `long`.

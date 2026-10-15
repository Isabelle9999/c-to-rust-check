# 0009 Indeterminate values at run time

Status: accepted, 2026-10-14

## Context

ADR 0002 D5 decided indeterminate values: per byte in memory and per
scalar in a value, copied and computed with freely, trapping `indetUse`
only at the uses clang's memory sanitizer reports. Pointers at run time
(ADR 0008) read never-written bytes as an immediate `indetUse` at the
load, an interim rule: a program that only copies such a value (a cache
read before its flag is checked) trapped, though every oracle build runs
it to a defined result.

## Decision

**Value.** `Value.indet ty` is an indeterminate value of type `ty`. A load
of bytes that include a never-written one gives it; storing it writes
never-written bytes (D1).

**Propagation.** Assignment, initialization, a store, a cast, unary and
binary arithmetic, comparisons and shifts give an indeterminate value of
the result's type when an operand is one; a shift by an indeterminate
count does too, and a known count is still checked.

**Uses** (D5). `indetUse` traps when an indeterminate value decides a
condition (`if`, `while`, the lowered `do`, `for`, `?:` and `switch`, and
the left operand of `&&` and `||`); computes the address of a load or
store (`*p`, an array index); is a divisor; is a call argument; or is
returned. The right operand of `&&` and `||` only gives the value, so it
propagates. Statement-level uses evaluate through `evalDet`, which traps
on an indeterminate result: conditions, returned values, call arguments
and an assigned array index; `*p`, an index, `&&`, `||` and a divisor
check inside `evalExpr`.

**Temporaries.** A temporary declared and never assigned still traps
`uninitRead` when read (6.3.2.1p2); one assigned an indeterminate value
holds it, like a memory object.

## Grounds

C11 6.2.4p6 and 6.7.9p10 (an automatic object without an initializer is
indeterminate); 6.2.6.1p5 (these types have no trap representation on
x86-64, so holding the value is not itself undefined); Annex J.2, "the
value of an object with automatic storage duration is used while it is
indeterminate", a use and not a load; 6.5.13p4, 6.5.14p4 and 6.5.15p4
(the first operand of `&&`, `||` and `?:` decides what is evaluated
next). `tests/oracle/indet.c` pins the list: clang's memory sanitizer
reports its 16 uses and none of its 8 copies and computations, and
`tests/locations/indet.c` runs the same function through the semantics.

## Consequences

No transition is added or removed: the condition, return, call-argument
and array-index premises of `Step` and `step?` evaluate through `evalDet`
instead of `evalExpr`, so `step_iff`, `step_det` and `run_not_stuck` keep
their proofs. `promoteType` moves from `Types.lean` to `Runtime.lean`,
beside `usualArithType`, so the evaluator promotes an indeterminate
value's type by the same rule as the type checker. A run never ends with
an indeterminate result, since returning one traps.

Indeterminacy is per value, where clang's memory sanitizer tracks single
bits: an operation whose result no indeterminate bit decides, such as
`x & 0`, `x * 0` or `x | -1`, gives an indeterminate value here, which
traps where it is used, while the sanitizer reports nothing. Such a
program uses an indeterminate value, undefined in C (J.2), yet runs to a
defined result in every oracle build.

## Alternatives considered

Trapping at the load, the interim rule: stricter than every oracle build,
so a program that copies a stale value diverges from its defined
baseline. A flag on `Value.int` instead of a constructor: every
arithmetic case would carry and combine it, and pointers would need their
own. New `Step` trap rules for each condition form: more rules and proof
cases for what one function does.

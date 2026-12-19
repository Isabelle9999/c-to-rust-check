# 0043 math.h

Status: accepted, 2026-12-19

## Context

Floating values are computed, read and printed (ADR 0041, ADR 0042), but
a program including `math.h` was rejected whole,
`RejectUnsupported(include <math.h>)`, whether it called `pow` or only
tested a result with `isnan`. The rejection named the header, not what the
program needs from it. The first step adds the header with its constants
and classification macros, and gives each function not modeled a reason of
its own.

## Decision

- `frontend/include/math.h` is the repo's own header, as `float.h` is. It
  defines `HUGE_VAL`, `INFINITY` and `NAN` (7.12p3 to p5) and `isnan`,
  `isinf`, `isfinite` and `signbit` (7.12.3), and declares no function,
  since a header declares only what the semantics provides.
- Each macro expands to the builtin gcc and clang have for it:
  `__builtin_huge_val()`, `__builtin_inff()`, `__builtin_nanf("")`,
  `__builtin_isnan`, `__builtin_isinf_sign`, `__builtin_isfinite` and
  `__builtin_signbit`. The front end reads those seven names with or
  without the header, as the compilers do, unless an object of the program
  has the name; any other argument list is
  `RejectUnsupported(arguments of <builtin>)`.
- A constant is a `fltlit` node with its bits, the kind a floating
  constant already has, so nothing after the front end is new but the
  render, which prints these three values as their builtins: an infinity
  or a NaN has no constant of its own in C (6.4.4.2).
- A classification is a unary operator, a `unop` node whose `op` is the
  builtin's name, not a library function. 7.12.3 gives it no prototype: it
  takes a `float` or a `double` in the operand's own type, and a function
  would convert one to the other, which quiets a signaling NaN and makes a
  subnormal `float` a normal `double`. As an operator it is pure, so it is
  core form as it stands, `Step`, `step?` and `step_iff` gain no case, and
  a static's initializer may use it, as gcc and clang allow.
- The operand is not promoted, and an operand that is not floating is
  `BadOperands`, as both compilers reject it.
- The value is computed from the bits. Where C says only nonzero, a true
  `isnan`, `isfinite` or `signbit` is 1, and `isinf` is 1 or -1 by the
  infinity's sign. An indeterminate operand gives an indeterminate result,
  as under every other operator.
- A classification is not an integer constant expression (6.6p6, whose
  operands do not include a floating constant that is not a cast's), so a
  `case` label, an array length or a `_Static_assert` with one is
  rejected, though gcc and clang fold it; the array is a variable length
  one by 6.7.6.2p4, so its reason is `RejectVLA`.
- Every other name of 7.12, 57 functions in their `double`, `float` and
  `long double` forms and 8 function-like macros, is in one table of the
  front end. A call or a designator of one the program does not define is
  `RejectUnsupported(math.h's <name>)`, declared or not: a declaration
  without a definition can only mean the library's. A program that defines
  one itself keeps its own, as before.

## What is not modeled

The exact functions (`fabs`, `fma`, `sqrt`, `floor`, `ceil`, `trunc`,
`round`, `fmod`) and `pow` are later steps, and leave the table as they
land. The other functions have no exact result C or the native library
promises: their last bits are the library's choice, so a value computed
any other way would be a divergence on some input. A `long double` form
has no type here (`RejectLongDouble`). `fpclassify` and `isnormal`, and
the comparison macros `isless` and its like, are exact and left out only
because no program needs them yet.

## Grounds

C11 7.12p3 to p5, 7.12.3, 6.6p6 and p8. gcc's and clang's builds at `-O0`
and `-O2`, each with the native `math.h`, give every one of
`runFltClass`'s 164 rows the value the semantics gives, a classification
compared as a truth value and `isinf`'s sign as it is: 16 values of each
type under each macro, the constants' bits at run time and in statics,
each macro in a static `int`'s initializer, and operands with side
effects. One value differs where C leaves it free: gcc's `signbit` of a
negative `float` is the sign bit itself, -2147483648, and clang's is 1.

## Consequences

Schema 29, since a `unop` may carry the four names, and semantics version
26. No corpus baseline changes. Battery 01's two programs that include
`math.h` are still rejected, now for `pow` (12 vectors) and `fabs` (4).

## Alternatives considered

Library functions `__isnan` and `__isnanf`, as a C library's header
declares: two names per macro, a choice by `sizeof` in the header, a call
where C has an operator, and no use in a static's initializer. Macros in
plain C, `((x) != (x))` for `isnan`: they evaluate the operand twice, and
no such form tells a zero's sign. `1e999` for `HUGE_VAL`: the front end
rejects a constant out of range, as gcc's warnings do. `0.0 / 0.0` for
`NAN`: computed at run time on x86-64 it is the default NaN, negative,
where the macro's is positive. Declaring every function in the header and rejecting the call
later: the reason would still need the table, and the header would promise
what the semantics lacks.

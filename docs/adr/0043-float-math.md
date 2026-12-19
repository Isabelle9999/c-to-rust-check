# 0043 math.h

Status: accepted, 2026-12-19

## Context

Floating values are computed, read and printed (ADR 0041, ADR 0042), but
a program including `math.h` was rejected whole,
`RejectUnsupported(include <math.h>)`, whether it called `pow` or only
tested a result with `isnan`. The rejection named the header, not what the
program needs from it. The first step adds the header with its constants
and classification macros, and gives each function not modeled a reason of
its own; the second adds the functions whose results C fixes exactly;
the third adds `pow`, whose result C leaves to the library.

## Decision

- `frontend/include/math.h` is the repo's own header, as `float.h` is. It
  defines `HUGE_VAL`, `INFINITY` and `NAN` (7.12p3 to p5) and `isnan`,
  `isinf`, `isfinite` and `signbit` (7.12.3), and declares `fabs`, `pow`,
  `sqrt`, `ceil`, `floor`, `round`, `trunc`, `fmod` and `fma` alone, since
  a header declares only what the semantics provides.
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
- The other names of 7.12, 57 functions in their `double`, `float` and
  `long double` forms and 8 function-like macros, are in one table of the
  front end. A call or a designator of one that is neither modeled, so in
  the table of library prototypes, nor defined by the program is
  `RejectUnsupported(math.h's <name>)`, declared or not: a declaration
  without a definition can only mean the library's.
- A name of 7.12, modeled or not, is reserved with external linkage
  always, and at file scope only where `math.h` is included (7.1.3p1), and
  a program that defines a reserved name is undefined (7.1.3p2). So a
  `static` `round`, `pow` or `cbrt` that a program without the header
  defines is its own function, and a definition is rejected, as
  `strtod`'s is, only with external linkage or with the header anywhere in
  the unit. For a name not modeled the reason is
  `RejectUnsupported(definition of <name>)`, for a file-scope object's
  definition too. Running it as an ordinary function gave values the
  compilers do not: gcc and clang, at `-O0` too, compute `fmax(2, 5)` of
  a program's own external `fmax` as the library's. The eight macros' names
  are rejected alike, though C reserves them only with the header: one rule
  for the table, and no program needs one. For the modeled names the rule
  is every library function's, not the nine's alone. Since a call of `round`
  is the library's step, the program's function is emitted as `round_1`,
  the renaming ADR 0034 has for an internal function whose name another
  unit uses, and `names` gives messages the source's name.
- The eight functions are arms of `ioCall`, as `strtod` is, so a call of
  one is the step an I/O call is: `Step`, `step?` and `step_iff` gain no
  case, and it may be called through a pointer. One function, `mathVal`,
  gives the result and whether `errno` is set, and the step and the
  order notes' footprint (`ioFoot`) both read it.
- Each is computed from the operands' bits on integers, not by the
  runtime's floating operations: an exact function is then its definition
  (`fmod` a remainder, `floor` a quotient), `fma` and `sqrt` are rounded
  by `fltRound`, the one rounding the string conversions use, and a NaN's
  sign and payload, which the runtime's operations lose, are kept.
  `sqrt`'s root has 55 or more bits and one more that tells an inexact
  one, so the rounding sees every case right.
- NaNs and `errno` are read from the builds. gcc's `-O0` and clang's
  `-O0` and `-O2` agree on every row: a NaN operand is quieted, but by
  `fabs`; `fmod` keeps `x`'s of two, and `fma` `y`'s before `x`'s before
  `z`'s; an invalid operation gives `0xfff8000000000000`, and `errno`
  `EDOM` from `sqrt` and `fmod`, never from `fma`.
- The oracle's builds link with `-lm`, after the sources, since glibc
  keeps these functions in a library of their own. It is not one of the
  base flags, so `oracle-env.json` and every baseline are unchanged.
- `pow` is a port, not a step. Its value is the native library's
  algorithm's, within some 0.54 units in the last place and not always the
  correctly rounded one, so a step computing it exactly would differ from
  the builds on some inputs. The same algorithm exists under the MIT
  license; `frontend/lib/math.c` is adapted from that source, its tables
  and polynomials bit for bit, and runs as `strtol` does: `Step`, `step?`
  and `step_iff` gain no case, and `pow` is not in `libs`.
- The port takes the source's branches for a fast fused multiply-add, each
  a call of `fma`, the exact step, as the native library selects its build
  for processors that have one. Those two branches are not enough: that
  build's compiler also fuses each product that is only a term of a sum.
  The port writes these as calls of `fma` too, so its bits depend on no
  compiler. With the two branches alone about 6 results in 10,000 of
  ordinary operands differ in the last bit; with all of them none of five
  million did, the port built natively with contraction off.
- Left out of the port: the branches for a processor without a fused
  multiply-add, and those that round to an integer by an instruction of
  its own rather than by adding and subtracting the shift constant; the
  barriers and forced evaluations, which exist for the exception flags the
  semantics does not have; the branch hints; `double_t`,
  `FLT_EVAL_METHOD` being 0; and the table fields `pow` does not read. The
  bit casts are two functions over one named union.
- `errno` is the port's own addition, read from the builds: `ERANGE` for
  an overflow, for a result that rounds to 0 and for a zero to a finite
  negative power, `EDOM` for a negative finite base to a finite power that
  is no integer. A nonzero subnormal result leaves it. The test for a
  signaling NaN is added too: `pow(x, 0)` and `pow(1, y)` give it back
  quieted, where a quiet one gives 1.
- The unit has a type of its own, the union, so the render leaves out the
  structures and unions whose names begin with `__lib_`, as it leaves out
  the library's functions and objects.

## What is not modeled

The other functions have no exact result C or the native library promises:
their last bits are the library's choice, so a value computed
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

C11 7.12.1p2, 7.12.7.2, 7.12.7.5, 7.12.9, 7.12.10.1, 7.12.13.1 and
F.10. `runFltMath` compares the eight functions' bits and `errno` with the
same four builds on 22056 rows. Three builds give every row; gcc's `-O2`
gives every row but 48, where it returns another NaN, in three cases:
`floor`, `ceil` and `trunc`, expanded in line, give a signaling NaN back
unquieted; `fmod` of two NaNs keeps the one of greater significand, the
positive one of equals, as the x87 remainder instruction does; and `fma`
with both `x` and `y` a NaN keeps `x`'s. The suite lists those rows with
their bits, for that build alone. C leaves which NaN an operation gives
open, and no row differs in a value that is not a NaN, or in `errno`.

C11 7.12.7.4, 7.12.1 and F.10.4.4. `runPow` compares `pow`'s bits and
`errno` with the four builds on 2009 rows in both modes, and
`test_pow_agrees` with gcc's and clang's builds on 101,024 inputs, random
and special: no divergence in either. Both take their operands at run
time, since gcc, at `-O0` too, computes `pow` of two constants, or with a
constant exponent -1, 0 or 1 or a constant base 1, at translation time: other
last bits on some inputs, no `ERANGE`, another result for a signaling
NaN and another sign for a negative one. There the semantics keeps the library's value and `errno`, as clang's
`-O0` does, a row of the deviation table that `test_pow_constant_operands`
pins. `-fno-builtin-pow` would hide the difference, not settle it, and
change the base flags every baseline was made with. clang computes `fma` of
three constants so, with another NaN in some cases, where the semantics
keeps gcc's `-O0`'s: a row too, which `test_fma_constant_operands` pins.

## Consequences

Schema 29, since a `unop` may carry the four names, and semantics version
26; `libs` may name the eight functions. No corpus baseline changes. Of
Battery 01's two programs that include `math.h`,
`016_divide_by_zero_float` runs, its three defined vectors passing and the
one marked `has_ub` trapping `floatRange`, and `007_errno_pow`'s 12
vectors pass.

Three program-level corpus programs, ten vectors each, run the header end
to end at zero divergence against the five builds and in both modes:
`float_roots` on `fma`, `sqrt` and `fabs`, `float_round` on `floor`,
`ceil`, `trunc`, `round`, `fmod` and the four macros, and `float_powers`
on `pow` and `HUGE_VAL`, with `errno`'s `EDOM` and `ERANGE` read in each
case that sets it. None prints a NaN an operation gave, whose sign the
compilers may choose differently, nor a classification's value, which C
leaves open when true.

Battery 01 passes 190 of its 208 vectors not marked `has_ub`, and none
fails. Ten of its programs, 51 vectors, use floating types: 45 pass, one
is the `floatRange` above, and 5 are rejected, all of them
`042_float_union`'s, for a reason that is not floating: `%llx` is given a
`uint64_t`, an `unsigned long` on x86-64 (`BadFormat`, 7.21.6.1p9). No
other floating rejection is left. The other 13 rejected vectors are of
three programs without floating types: a variable length array, `alloca.h`
and digraphs.

Of `math.h`, a program still cannot use the functions the header does not
declare (`sin`, `exp`, `log`, `hypot` and the rest of 7.12, and the
`float` and `long double` forms, `sqrtf` among them), nor `fpclassify`,
`isnormal` and the comparison macros: each is
`RejectUnsupported(math.h's <name>)`, so the next program that needs one
names it. The header leaves out `HUGE_VALF`, `math_errhandling` and the
`FP_` macros too. Nor can a unit that includes the header give a parameter
or a local object one of the nine names it declares, `round` or `floor`:
`RejectUnsupported(round hides the library function)`, the rule of every
library function declared, though C allows it and the compilers run it.

A call of `pow` takes some 190 steps, fewer in most special cases, and
creates about eight memory objects, and a step that stores copies the table of every object the run
has created, so a program's time grows with the square of its calls: 1600
took 2 seconds and 12,800 took 64. The differential runs in 40 shards for
that reason. The native library selects its build by the processor, so on
one with no fused multiply-add the builds would differ from the semantics
on some inputs, and the tests would say so.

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

The eight functions as C library units, as `strtol` is: `fma` and `sqrt`
need more bits than any C integer here has. Lean's `Float.sqrt`,
`Float.fma`, `Float.floor`, `Float.ceil` and `Float.round`: at run time
they are the C library's own functions, so the differential test would
compare that library with itself; the last three have no definition a
proof can unfold, NaNs are canonicalized, and there is no `trunc` or
`fmod`. `pow` correctly rounded, as a step: one rounding rule for every
function, but not the native library's value on every input, which the
oracle would report as divergences. A choice of NaN by build: the
semantics gives one value, the one three of the four builds give, and the test names the rest.

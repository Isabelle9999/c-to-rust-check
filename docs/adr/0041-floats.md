# 0041 Floating types

Status: accepted, 2026-12-17

## Context

The front end rejected every floating type and constant as `RejectFloat`,
so no program could declare a `float` or a `double`, and a struct with a
`double` member, or a typedef of one, was rejected whole. Battery 01's
floating-point test cases, and many library programs, need these types.
Floating arithmetic, conversions and constants are later steps; their
objects come first, since every later step stores, loads, passes and
returns them.

## Decision

- `CType.float (dbl isConst : Bool)`: `float` (dbl false) is binary32,
  `double` (dbl true) binary64, as on x86-64 (ABI 3.1.2, Annex F). The
  schema gives them as `"float"` and `"double"`, a const one as
  `{"type": "float", "const": true}`, as an integer type's.
- `Value.flt (dbl : Bool) (bits : Nat)`: a floating value is its bit
  pattern, below 2^32 or 2^64, a NaN's payload included, so a copy keeps
  every bit and no host floating value is involved in storing one.
- Memory adds no chunk: a `float` object moves as the `unsigned int`
  chunk, a `double` one as the `unsigned long` chunk, with the value's
  bits. So size and alignment are 4 and 8, the bytes little-endian, and
  the memory model and its theorems are unchanged. A never-written object
  reads as an indeterminate value; a floating read of a stored pointer's
  bytes exposes it, as an integer read does.
- Effective types (6.5p7): `float`, `double` and each integer type are
  distinct, so in detection mode a `float` object read through an
  `unsigned int` or a `double` lvalue traps `aliasViolation`; a character
  type still reads every byte.
- A floating value is zero when its bits but the sign are 0 (6.3.1.2),
  so either zero is false as a condition and a NaN true.
- Operators: the usual arithmetic conversions with a floating operand
  give `double` when either operand is, else `float` (`usualFltType`,
  shared by the type checker and the run as `usualArithType` is). `+ - *
  /` compute through Lean's `Float32` or `Float`, correctly rounded,
  then apply x86-64 SSE's NaN rules on the bits, since Lean canonicalizes
  NaNs: a NaN operand propagates, quieted, of two NaNs the left
  operand's, SSE's first source; an invalid operation on no NaN gives the
  default NaN, `0xffc00000` or `0xfff8000000000000`, but in a static's
  initializer (below). Division by zero
  gives an infinity or a NaN, never `divByZero`, in either mode. Unary
  `-` flips the sign bit only, a NaN's payload kept unquieted; unary `+`
  is the promoted operand, and the front end now emits it. Comparisons
  are on values: -0 equals +0, and with a NaN each is false but `!=`.
  `!`, `&&`, `||`, `?:` and every condition compare with 0. `++`, `--`
  and compound assignment keep their lowering through the usual
  conversions and a conversion back, but that `x += y` and `x *= y`, `x`
  already of the operation's floating type, are lowered to `y + x` and
  `y * x` (`compBin`), so of two NaNs `y`'s is kept, as clang keeps it.
- `%`, the bitwise operators, the shifts and `~` with a floating
  operand, their compound assignments, a floating `switch` and a
  floating integer side of pointer arithmetic or a subscript are
  `BadOperands`.
- Conversions between every integer type and both floating types, and
  between `float` and `double`, implicit (assignment, initialization, a
  prototyped argument, a return) and by cast; the elaborator makes each
  implicit one a cast. A cast between a pointer and a floating type is
  `BadCast` (6.5.4p4). An integer is rounded once, to nearest even,
  straight to its floating type (`Int64` or `UInt64` to `Float32` or
  `Float`); `float` to `double` is exact; `double` to `float` rounds, an
  infinity out of range (Annex F). A NaN is converted on its bits, as
  `cvtss2sd` and `cvtsd2ss` give it: quieted, the sign kept, the payload
  shifted 29 bits. To `_Bool` a floating value is 0 only when it is a
  zero, a NaN 1.
- A floating value converted to an integer type gives its integer part,
  toward zero, read exactly from the bits. One the type cannot represent,
  an infinity or a NaN is undefined (6.3.1.4p1, J.2 17): detection mode
  traps with the new `Trap.floatRange` at the conversion; defined mode
  gives plain gcc's `-O0` value, measured natively for every integer
  type: the least value of 32 bits for `int` and narrower, reduced to
  the type, of 64 bits for `unsigned int`, `long` and `long long`,
  reduced, and for `unsigned long` and `unsigned long long` a value from
  2^63 up, +inf included, converted less 2^63 with 2^63 added back.
  Plain clang's `-O0` agrees except for `unsigned long` and `unsigned long
  long` from 2^64 up and +inf, 2^63 where gcc gives 0; the test lists
  those rows by name.
- `long double` is rejected as `RejectLongDouble` and any `_Complex` type
  as `RejectComplex`, each in place of `RejectFloat`, which now names only
  a floating constant. A translation has no 80-bit floating type to map
  `long double` to, and complex types are optional (6.10.8.3).
- A run's floating result prints as `FLOAT 0x` and its bits in 8 or 16
  lowercase hexadecimal digits, alone or as a member.
- A floating constant (6.4.4.2), decimal or hexadecimal, is read exactly
  by the front end, as a rational, and rounded once, to nearest, ties to
  even, straight to its own type: `double` with no suffix, `float` with
  `f` or `F`, never through `double`, subnormals kept. The schema's
  `fltlit` carries the bit pattern as an integer, `CExpr.fltlit dbl
  bits`, so no floating value is read or printed as decimal text between
  the front end and the semantics.
- A constant that rounds to an infinity, or a nonzero one that rounds to
  0, is `RejectFloatRange` at its location: no constant overflows or
  underflows silently, and gcc's `-Woverflow` under the oracle's
  `-Werror` rejects the same constants. One with `l` or `L` is
  `RejectLongDouble`, so `RejectFloat` is gone.
- Render prints a constant as a hexadecimal constant of the same bits
  (`0x1.8p+0`, `f` for a `float`, a subnormal `0x0.` and its digits at
  `p-1022` or `p-126`), which reads back exactly.
- Calls: the default argument promotions make a `float` a `double`
  (`argPromote`), so an argument past a prototype's parameters, as in
  `printf`'s `...`, is cast to `double`, and a call through a
  declaration without a prototype is a call through the definition's
  prototype only when each promoted argument's type is its parameter's;
  otherwise it traps `argType`, as for integers. A definition with a
  `float` parameter and a declaration of it without a prototype are
  `ConflictingTypes` (6.7.6.3p15).
- `float.h` is the repo's own header with gcc's x86-64 values, the
  floating macros hexadecimal constants of their own type, no `LDBL_`
  macro; `tests/oracle/std_headers.c` checks it against gcc's and clang's.
- A static of arithmetic type takes an arithmetic constant expression
  (6.6p8, `arithConst`): integer constant expressions and floating
  constants under the operators a floating operand takes, `?:` among
  them, and casts between arithmetic types. The elaborator keeps it as its
  elaborated expression, each `?:` its chosen arm cast to the arms'
  common type (`foldICE`), cast to the static's type, and `initStatics`
  evaluates it with `evalExpr`, so its value is the run's, but that an
  invalid operation there gives the positive default NaN, `0x7fc00000`
  or `0x7ff8000000000000` (`Env.fold`, which `initStatics` sets), as gcc
  and clang fold it at translation time. One that
  traps, overflows in integer arithmetic or converts a floating value
  out of an integer type's range is `NotConstantInit` (6.6p4).
- In an integer constant expression a floating constant may be only a
  cast's immediate operand (6.6p6, `iceType`), its value out of the
  cast's integer type not constant (`fltFits`, in `overflows`).
- The operator and conversion matrix (`runFltMatrix`, in every `lake
  test`): every operator and conversion above on 23 special values of
  each floating type and on each integer type's boundary values, 13546
  cases evaluated by `evalExpr`, compared as bits with gcc's and clang's
  `-O0` builds, each operand read from a volatile object set by `memcpy`;
  the rows where the two compilers differ from each other are named
  tables, never a tolerance. A third build, clang's
  `-fsanitize=float-cast-overflow`, must report exactly the rows
  detection mode traps `floatRange` on. Result types are checked against
  `_Generic` as the integer ones are. It found no divergence from both
  compilers, so the semantics is unchanged.

## Grounds

C11 6.2.5p10, 6.2.6.1p4, 6.3.1.2, 6.5p6 and p7, 6.7.2p2, Annex F (F.2:
`float` binary32, `double` binary64); the x86-64 System V ABI 3.1.2
(sizes and alignments: 4 and 4, 8 and 8; a struct `{char; double; float}`
of 24 bytes, alignment 8, its members at 8 and 16). gcc and clang at
`-O0` copy a floating object, pass it and return it with its bits kept, a
signaling NaN's included, and give its bytes in the same order through a
character type, a union member and `memcpy`. C11 6.4.4.2p3 and p5 and
F.5 (a constant converted as at translation time, correctly rounded);
gcc and clang give each constant of `tests/locations/fltconsts.c` the
bits the front end gives it. C11 6.3.1.2, 6.3.1.4, 6.3.1.5, 6.5.4p4,
6.5.16.1p1, F.4 and F.6; gcc and clang at `-O0` give every conversion of
`tests/locations/fltconv.c` the result the semantics gives it, but for
clang's listed rows. C11 6.3.1.8, 6.5.3.3, 6.5.5 to 6.5.16, F.3 and
F.9; clang at `-O0` gives every case of `tests/locations/fltops.c`, the
operators on every pair of 14 special values of each type, two NaNs in
both orders among them, and compound assignment on two NaNs, the result
the semantics gives it, and gcc at `-O0` too but for the rows `gccVals`
lists: of two NaNs under `+` or `*`, gcc keeps the one its operand order
puts first, and that order depends on the operands' form, a variable, a
call or a conversion, not on which is left; with two variables it is the
left one's, in `x += y` too. `a + b * b` of variables agrees with
neither compiler: both keep the product's NaN, the semantics `a`'s; in
`a - b * b` and `a -= b * b` clang alone keeps the product's. C11
6.5.2.2p6 and p7, 6.6p6 and p8,
6.7.6.3p15, F.8.5; gcc and clang at `-O0` give every case of
`tests/locations/fltcalls.c` the result the semantics gives it, each
with its own `float.h`, an invalid operation in a static's initializer
among them, which both fold at translation time to the positive default
NaN, under negation, a NaN operand, a conversion to `float` and at block
scope too. The
matrix: gcc and clang at `-O0` give each of its 13546 cases the result
the semantics gives it, but clang for the eight conversions to `unsigned
long` and `unsigned long long` of +inf and the greatest finite value
(2^63, gcc's 0), and gcc for the 16 sums of a `double` NaN and a `float`
NaN, where it keeps the `float`'s, widened; both keep the left NaN of two
volatile operands of one type under each of `+ - * /`, and of a `float`
plus a `double`. clang's float-cast-overflow check reports the 266
out-of-range conversions detection mode traps, and no other row; it does
not check a conversion to `_Bool` or between `float` and `double`.

## Consequences

Schema 27 and semantics version 24. Every corpus program runs in the same
steps. A program that declares, copies, passes, converts, computes with
or compares floating values runs. Detection mode has one more trap,
`floatRange`. A NaN result's sign and payload are SSE's, a row of the
deviation table, since C leaves them unspecified; in a static's
initializer an invalid operation gives the positive default NaN, as gcc
and clang fold it, and the same row says so. The corpus gains three floating
programs, `float_sums`, `float_convert` and `float_bytes`, each at zero
divergence from the five builds on every defined input; `float_convert`'s
inputs that convert a `double` out of `int`'s range are
`float-cast-overflow` under clang's sanitizer build, and the detect
oracle requires each to trap `floatRange`.

## Alternatives considered

A floating chunk of its own in the memory model: every memory lemma would
gain a case for what the unsigned chunks of the same size already do.
Holding a host floating value: a NaN's payload would be lost on a copy,
since the host's arithmetic canonicalizes NaNs. Mapping `long double` to
`double`: a program's results would differ from the native builds', which
use the 80-bit format. Rounding a `float` constant through `double`:
two roundings differ from one on some constants (`1.00000005960464477550f`
gives `0x3f800000`, not `0x3f800001`). A constant in the JSON as decimal
text: every reader would have to round it again, exactly. An integer
to `float` through `double`: two roundings, so `0x8000008000000001` gives
`0x5f000000`, not `0x5f000001`. Converting a NaN through Lean's own
conversions: its payload would be lost. Clang's value in defined mode
for an out-of-range conversion: the oracle's plain gcc build is the one
defined mode follows elsewhere. Lean's own NaN results: they are
canonical, positive, where SSE's default NaN is negative, and they lose
a NaN operand's payload. Following gcc's choice of two NaNs under `+`
and `*`: it is not a function of the operands' values and order, so no
rule on values reproduces it. Keeping `x`'s NaN in `x += y` and
`x *= y`: where `y` is a call or a conversion neither compiler gives
it. Folding a static's initializer apart
from the run, as a translation-time evaluator: a second evaluator whose
agreement with `evalExpr` would need its own proof, for one NaN sign;
`Env.fold` changes only that sign in the one evaluator. Evaluating a
static's initializer exactly as the run does: `static double d = 0.0 /
0.0;` would be the negative default NaN, where both compilers give the
positive one. Rejecting a static whose value is a NaN: it rejects valid
code.
Accepting a floating operand anywhere in an integer constant expression,
as gcc and clang do with a warning in some positions: 6.6p6 allows it only
under a cast.

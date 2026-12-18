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
- Until conversions land, a floating value is assignable, passed and
  returned only at its own floating type; arithmetic, conditions, casts
  and `switch` on one are type errors. A floating value is zero when its
  bits but the sign are 0 (6.3.1.2).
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
bits the front end gives it.

## Consequences

Schema 27 and semantics version 24. Every corpus program runs in the same
steps. A program that only declares, copies or passes floating objects,
or sets one from a constant of its own type, runs; one with floating
arithmetic is a type error until the later steps.

## Alternatives considered

A floating chunk of its own in the memory model: every memory lemma would
gain a case for what the unsigned chunks of the same size already do.
Holding a host floating value: a NaN's payload would be lost on a copy,
since the host's arithmetic canonicalizes NaNs. Mapping `long double` to
`double`: a program's results would differ from the native builds', which
use the 80-bit format. Rounding a `float` constant through `double`:
two roundings differ from one on some constants (`1.00000005960464477550f`
gives `0x3f800000`, not `0x3f800001`). A constant in the JSON as decimal
text: every reader would have to round it again, exactly.

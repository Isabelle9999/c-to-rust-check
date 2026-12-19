# 0042 Floating input and output

Status: accepted, 2026-12-18

## Context

Floating values are declared, computed and converted (ADR 0041), but a
program could neither read one from text nor print one: `stdlib.h` did not
declare `strtod`, `strtof` or `atof`, and the printf and scanf families
reject their floating conversions. Each of these rounds an exact value
once to a format, and a later `fma` does too. This step adds the string
conversions, and the rounding and the parser the others will share.

## Decision

- One rounding function, `fltRound (dbl) (n d : Nat)`: the bits of `n / d`
  in binary64 or binary32, rounded to nearest, ties to even, on integers
  alone. It takes the least exponent from the format's least up at which
  the quotient fits the format's precision, so a subnormal needs no case
  of its own, divides once, and rounds by the remainder. The bits are the
  exponent's steps from the least times 2^(p-1), plus the quotient, so a
  carry moves to the next exponent by itself, and bits at or past the
  infinity's are the infinity. The front end rounds a constant by the same
  rule, in Python (ADR 0041).
- Its second result is a range flag: an overflow, or an inexact result
  that is tiny after rounding, that is, whose value rounded to p bits
  with no least exponent is below the least normal. This is glibc's rule
  for `ERANGE` on x86-64, whose hardware detects tininess after rounding.
- `fltScale (dbl) (m b : Nat) (x : Int)`: `m * b^x` for b 10 or 2. An
  exponent so far out of range that it decides the result alone, above
  1100 or below -(log2 m + 1200), gives the infinity or 0 with no power
  built, so `1e99999999999999999999` costs nothing; 0 is 0 whatever its
  exponent.
- One item parser, `fltItem`: the longest prefix of a byte list that is a
  floating item (7.22.1.3p3), its length, bits and range flag. It knows
  no white space and no memory, so scanf's conversions can give it an
  item's bytes as `strtod` gives it a string's.
- `strtod`, `strtof` and `atof` are steps, arms of `ioCall`, not C library
  units. `Step`, `step?` and `step_iff` gain no case, and
  `ioCall_extends` proves as it did. `atof` is `strtod` with a null end.
- The string is read to the first byte no item can hold, not to its null,
  so a loop over a string of numbers is linear in its length.
- The end is stored as its 8 bytes, as `strtol`'s `memcpy` stores it:
  7.22.1.3p5 gives the store to the library and names no lvalue type.
- `errno` is stored through the program's statics, as printf's family
  stores `EOVERFLOW` (`setErrno`, now shared).
- A NaN's payload, which C leaves to the implementation (p4), is glibc's:
  the characters read as `strtoull` with base 0 reads them.

## Grounds

C11 7.22.1.1, 7.22.1.3, 7.1.4p1, 7.5p3, 6.4.4.2 and F.5: a decimal or
hexadecimal item is correctly rounded, as glibc documents and Annex F
recommends. gcc's and clang's builds against glibc 2.43, at `-O0` and
`-O2`, give every row of `runStrtod` the bits, the end and the `errno` the
semantics gives: 1573 rows, among them values halfway between two
neighbours in all their decimal digits and the decimals next to them, both
sides of the tininess bound (`0x1.fffffffffffff7p-1023` sets `errno`,
`0x1.fffffffffffff8p-1023` does not, the bits being the same), and each
form of `nan(chars)`, `nan(0b1)` among them, whose payload is 0, base 0
having no binary prefix there.

## Consequences

Schema 28 and semantics version 25. `stdlib.h` declares the three, and a
program that reads numbers with them runs. No corpus baseline and no
battery result changes: the battery's floating rejections are printf's and
scanf's conversions and `math.h`. `atof` of a value out of `double`'s
range, undefined in C (7.22.1p1), is not trapped, a row of the deviation
table beside `atol`'s.

## Alternatives considered

C library units, as `strtol` is: correct rounding needs integers of over a
thousand bits, so the unit would hold its own big arithmetic, run step by
step, and the rounding would still be needed in Lean for printf, scanf and
`fma`. glibc's own code cannot be adapted under this repo's license.
Lean's `Float.ofScientific` and `Float32.ofScientific`: they round a
decimal, but give no range flag, so `ERANGE` would need the exact value
again, and take neither a power of two nor a ratio, which hexadecimal
items and `fma` need. Rounding `strtof` through
`double`: two roundings, so `1.00000005960464477550` gives `0x3f800000`,
not `0x3f800001`. Setting `ERANGE` on every subnormal or every inexact
one: glibc does neither. Reading the string to its null: each call of a
parsing loop would read the rest of the string. A store of the end through
a `char **` lvalue: it would trap a `const char *` end, which the
sanitizers accept.

# 0042 Floating input and output

Status: accepted, 2026-12-18

## Context

Floating values are declared, computed and converted (ADR 0041), but a
program could neither read one from text nor print one: `stdlib.h` did not
declare `strtod`, `strtof` or `atof`, and the printf and scanf families
reject their floating conversions. Each of these rounds an exact value
once to a format, and a later `fma` does too. The first step adds the
string conversions, and the rounding and the parser that scanf's
conversions and `fma` will share; the second adds printf's, the third
scanf's.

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
- The string is read to its null by `strAt`, as 7.1.4p1 makes the
  argument a string, so every unterminated array traps the same way,
  whatever byte follows the item. Reading only to the first byte no item
  can hold, as first decided, trapped `{'1', 'x', 'y', 'z'}` and not
  `{'1', ' '}`, though neither is a string.
- The end is stored as its 8 bytes, as `strtol`'s `memcpy` stores it:
  7.22.1.3p5 gives the store to the library and names no lvalue type.
- `errno` is stored through the program's statics, as printf's family
  stores `EOVERFLOW` (`setErrno`, now shared).
- A NaN's payload, which C leaves to the implementation (p4), is glibc's:
  the characters read as `strtoull` with base 0 reads them.

### printf

- `%f %F %e %E %g %G %a %A`, alone or with `l`, take a `double`
  (`Want.dbl`), and a float argument reaches them promoted. `%L` is
  rejected as `long double`, the type the front end rejects, and any other
  length as undefined (7.21.6.1p7).
- The argument is its bits (`PArg.flt`), and its digits are computed from
  the exact value `m * 2^e` on natural numbers, as `n / 10^k`, or for `a`
  as 13 hexadecimal digits. One function, `places`, cuts either to the
  precision with one rounding, to nearest, ties to even. `fltRound` does
  not serve: it rounds a ratio to a format's bits, not to digits.
- `e` counts `n`'s digits to place the point, so no logarithm is
  estimated, and a carry to 10 raises the exponent. `g` takes its exponent
  from `e`'s rounded digits, then rounds the exact value, not those
  digits, in the style it picks.
- Digits past the value's own, at most about 1100, are appended zeros, so
  a precision of a million builds a list and no power of ten. A precision
  past 16 MiB ends at the memory limit, as an integer conversion's does,
  whatever the value.
- `%a` writes glibc's form, one of those C allows: a leading 1 for a
  normal value, 0 for a subnormal with `p-1022`, and `0x0p+0`. A precision
  rounds the hexadecimal digits, and a carry stays in the leading digit:
  `%.0a` of 1.5 is `0x2p+0`, not `0x1p+1`.
- `%#g` follows glibc where it departs from p6: a value below 10^P that
  rounds to 10^P, and so leaves `f`'s style for `e`'s, loses its zeros,
  `1.e+06` for 999999.5. gcc's and clang's builds both print that, and the
  semantics is compared with them byte for byte, so it is a row of the
  deviation table, not a divergence.
- An infinity or a NaN takes the sign flags and the width; the precision
  and `#` do nothing, and the `0` flag pads it with spaces (p6). A NaN's
  sign bit prints as `-`, as glibc's `-nan`.

### scanf

- The same eight letters take a pointer to `float`, or with `l` to
  `double`, its pointee not `const` (`Want.fltPtr`). The other type's
  pointer is rejected, as gcc and clang reject it: a pointer is not
  promoted, and the store would be of the wrong size. `%L` is rejected as
  `long double`.
- The item is found in two steps (`scanFlt`). The bytes consumed are the
  longest prefix of some floating item within the width (7.21.6.2p9),
  which can end where no item does, at `1e+` or `0x`. Then `fltItem` reads
  those bytes, and they match only when it takes them all. `strtod` gives
  the shorter item there; scanf cannot, having one byte of push-back, so
  `1ex` is a failure that leaves `x`.
- The value, its one rounding and its range flag are `fltItem`'s, so scanf
  and `strtod` cannot differ on an item both take.
- In an item begun with `n` or `i`, glibc also consumes the byte that
  breaks it, where p9 leaves that byte unread. gcc's and clang's builds
  both do, and a program sees it in its next read, so the semantics
  follows glibc and the choice is a row of the deviation table, as
  `%#g`'s is.
- A value out of range is stored, an infinity, a subnormal or a zero, and
  sets `errno` to `ERANGE`, and does not trap `scanRange`: the object can
  hold it (7.21.6.2p10).
- What a call leaves in `errno` is one result of `scan`, stored once after
  the objects, not a store per item, because glibc can take an item's
  `ERANGE` back: a directive that reads again at the end sets `errno` to
  what it held when the end was first read, 0 when a conversion's white
  space reached it. So `sscanf(s, "%lf%c", &v, &c)`, the usual check for
  trailing bytes, leaves no `ERANGE` for `1e999`, and an empty input
  leaves 0 for an integer conversion too. C has no function set `errno`
  to 0 (7.5p3), so this is a row of the deviation table; keeping
  `ERANGE` would print a different result from every native build.
- An integer item past 64 bits sets `ERANGE` there too, as glibc's
  `strtol` and `strtoul` under its conversions do (`Asg.int`'s range
  flag, beside `Asg.flt`'s); it is undefined (p10), so this is defined
  mode's value, detection mode trapping `scanRange` first.
- The store is a store by the program, as an integer conversion's:
  `aliasViolation` in detection mode where the object's declared type
  refuses it, and allocated storage takes the floating type. It is an arm
  of `ioCall`, so `Step`, `step?` and `step_iff` gain no case.

## Grounds

C11 7.21.6.2p9-p12 for scanf: gcc's and clang's builds against glibc 2.43,
at `-O0` and `-O2`, give the result, the stored bits, `errno` and the
bytes left that the semantics gives on each of `runFltScanf`'s 5752 rows.

C11 7.21.6.1p4-p8 and F.5 for printf: gcc's and clang's builds against
glibc 2.43, at `-O0` and `-O2`, print every byte `runFltPrintf` compares,
157248 conversions over 323 values, as the semantics does.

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
program that reads numbers with them runs. No corpus baseline changes.
printf's conversions, within version 25, let 14 more battery vectors run,
and each passes; `042_float_union`, past its `%a`, is rejected for `%llx`
of a `uint64_t`. scanf's, within version 25 too, let 12 more run, and each
passes; the battery's other floating rejections are `math.h`'s. `atof` of
a value out of `double`'s
range, undefined in C (7.22.1p1), is not trapped, a row of the deviation
table beside `atol`'s.

Three program-level corpus programs, ten vectors each, run the
conversions end to end at zero divergence against the five builds and in
both modes: `float_table` prints by each of `%f`, `%e`, `%g` and `%a`,
`float_stats` reads by `%lf` and `%f`, and `float_calc` reads by `strtod`,
`strtof` and `atof`. None prints a NaN, whose sign after an operation the
compilers may choose differently.

`fltRound` leaves `fma` little: `x * y + z` of finite values is exactly an
integer over a power of two, so its magnitude is an `n / d` that
`fltRound` rounds once, as 7.12.13.1 asks. What remains is to form that
ratio and its sign from the three values' bits, and the cases with no
ratio to round: the sign of an exact zero, infinities and NaNs.

`math.h` is still rejected, `RejectUnsupported(include <math.h>)`, and so
its functions and its macros, `HUGE_VAL`, `INFINITY`, `NAN` and `isnan`
among them. A program without it gets an infinity or a NaN from `strtod`,
scanf or a constant expression such as `1.0 / 0.0`, and tests for a NaN by
`x != x`, as `float_stats` and `float_calc` do.

## Alternatives considered

For printf, Lean's own `Float.toString`: it gives neither a chosen
precision nor every digit. Rounding the 17 digits that identify a
`double`: two roundings, wrong near ties and at any longer precision.

For scanf, giving `fltItem`'s shorter item and leaving the rest: `1ex`
would store 1 and leave `ex`, which neither p9 nor glibc 2.43 does.
Leaving the byte that breaks `nx` unread, as p9 has it: every native build
would differ on the next read.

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
one: glibc does neither. Reading `strtod`'s string only to the first
byte no item can hold, so that a parsing loop is linear: an unterminated
array would trap or not by the byte after its item. A store of the end through
a `char **` lvalue: it would trap a `const char *` end, which the
sanitizers accept.

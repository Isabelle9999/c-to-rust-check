# 0050 What the library programs still need

Status: accepted, 2026-12-29

## Context

Of Battery 01's 1,003 library vectors 223 were rejected, two of them marked
undefined and so without their label. Most of the rejections are of a few
names: `fabsf`, `floorf` and `sqrtf` cost 156 vectors, in four programs. ADR
0043 left the `float` forms out with the rest of 7.12, though the eight that
have an exact result are as fixed by C in `float` as in `double`. This record
is of the constructs added so that these programs run, a step at a time: first
those eight, then `expf`, which rejected `gaussian_kernel_lib`'s five vectors,
one of the two marked undefined among them.

## Decision

- `math.h` declares `fabsf`, `sqrtf`, `ceilf`, `floorf`, `roundf`, `truncf`,
  `fmodf` and `fmaf`, each beside its `double` form. They are arms of
  `ioCall` as the `double` ones are, so `Step`, `step?` and `step_iff` gain
  no case, and a call through a pointer, `errno` and the order notes need
  nothing new. An operand is converted to `float` by the prototype.
- **One definition for both types.** Each function of ADR 0043 takes a flag,
  `dbl`, as `fltRound` and `fltNaN` already did, and the width of the
  fraction, the bias, the sign bit, the quiet bit and the default NaN follow
  from it. `mathVal` gives a typed value, so the step returns a `float` where
  the function does. Two sets of definitions could drift; with one, a row of
  `double`'s suite checks the rule `float` uses.
- **Never through `double`.** A `float` result is computed from the `float`
  operands' bits and rounded once, to `float`. For `sqrtf` the way through
  `double` happens to give the same: a `double` has more than twice a
  `float`'s bits and two to spare. For the rounding functions and `fmodf` the
  result is exact either way. `fmaf` is where it is wrong: a product of two
  floats is exact in `double`, but the sum with `z` is not, and a sum rounded
  to the midpoint of two floats has lost the side it was on.
  `fmaf(0x1.001p0f, 0x1.001p0f, 0x1p-80f)` would be `0x1.002p0f`, one last
  place low. And a signaling NaN is quieted by the conversion, so `fabsf`
  would not give its bits back. One rule for all eight needs no argument
  about each.
- `sqrtf` keeps the 110 bits `sqrt` scales its operand to: more than `float`
  needs, and no second constant.
- NaNs and `errno` are the builds', and follow the `double` forms: a NaN
  operand quieted, but by `fabsf`; `x`'s of two under `fmodf`, and `y`'s
  before `x`'s before `z`'s under `fmaf`; `0xffc00000` for an invalid
  operation, with `EDOM` from `sqrtf` and `fmodf`, never from `fmaf`.
- The front end needs no new rule. A name of 7.12 in the table of library
  prototypes is modeled, any other keeps
  `RejectUnsupported(math.h's <name>)`: the `long double` forms and the
  other functions' `float` forms still do.
- The schema goes to 30, since `libs` may name functions an importer of 29
  refuses, as 28 and 29 were made for.
- **`expf` is a C unit**, as `pow` is (ADR 0043) and for its reason: C does
  not fix the last bit, and the native library's value is its algorithm's,
  within some 0.502 units in the last place and not always the correctly
  rounded one, so a step computing it exactly would differ from the builds
  on some inputs, `expf(6.2f)` among them. The same algorithm exists under
  the MIT license; `frontend/lib/mathf.c` is adapted from that source, its
  table and polynomial bit for bit. `Step`, `step?` and `step_iff` gain no
  case, `expf` is not in `libs` and the schema stays 30.
- **A file of its own**, not a function more in `math.c`: a program sets up
  every static of a unit it links, and `pow`'s two tables hold 640 values that
  `expf` never reads, where its own holds 32. The names of the two units differ,
  so a program with both links them without a rename.
- The port has the choices of `pow`'s: only the branch that rounds to an
  integer by the shift constant, no barriers, hints or `double_t`, and a call
  of `fma` for each product that is only a term of a sum. Of those the one in
  `r` is needed; the others are written so that no compiler decides them.
- `errno` is the port's own addition, read from the builds: `ERANGE` from the
  first overflow up, and downward from the first `x` whose e^x is below the
  least subnormal, though the result is still that subnormal for some
  91,000 floats more before it is 0.

## Grounds

C11 7.12.1p2, 7.12.7.2, 7.12.7.5, 7.12.9.1, 7.12.9.2, 7.12.9.6, 7.12.9.8,
7.12.10.1, 7.12.13.1 and F.10. `runFltMathf` compares the eight functions'
bits and `errno`, in both modes, with gcc's and clang's builds at `-O0` and
`-O2` on 22,066 rows, operands read at run time. Three builds give every row.
gcc's `-O2` gives every row but 70, where it returns another NaN, in the
three cases it has for `double`: `floorf`, `ceilf` and `truncf` give a
signaling NaN back unquieted, `fmodf` of two NaNs keeps the one of greater
significand, and `fmaf` with `x` and `y` NaNs keeps `x`'s. No row differs in
a value that is not a NaN, or in `errno`. Of the 6,753 rows of `fmaf`, 247
would have another value if the sum were rounded to `double` first.

clang computes `fmaf` of three constants at translation time, at `-O0` too,
with another NaN where it does for `fma`. The semantics keeps the library's,
as gcc's `-O0` does, in the same row of the deviation table;
`test_fmaf_constant_operands` pins it.

C11 7.12.6.1, 7.12.1p5 and p6 and F.10.3.1. `test_expf_every_input` builds the
unit natively, contraction off, and compares it with glibc's `expf` on all 2^32
bit patterns, bits and `errno`: none differs. The same program with a line of
the unit changed shows what the bits depend on: with `r` as a rounded product
less `k` two inputs differ, `0x4202422f` and `0xc27c65d9`, with any or all of
the other four products unfused none does, and with any of the three bounds of
`errno` one last place off one input does. The semantics runs the unit
on 101,998 of these inputs (`test_expf_agrees`) and in both modes on `runExpf`'s
515 rows, against gcc and clang, with no divergence.

gcc computes `expf` of a constant at translation time, at `-O0` too, where the
result is a normal value, and then correctly rounded: another last bit for
`expf(6.2f)`. For any other result it calls the library, so `errno` is the
same, where `pow`'s is not. The semantics keeps the library's value, as
clang's `-O0` does: a row of the deviation table that
`test_expf_constant_operands` pins.

## Consequences

Semantics version 27. The 156 vectors of `hsl_to_rgb_lib`, `hsv_to_rgb_lib`,
`normalize_lib` and `tfm_lib` pass, each with gcc's bits: 891 of the 957 not
marked undefined, where 735 did, and 67 of all are still rejected. With `expf`
four of `gaussian_kernel_lib` pass too, 895 in all with 62 rejected, and its
fifth, marked undefined, has its label: `oobDeref`, J.2 47, at the store past
the end of an array of even size (`lib.c:19:10`). One vector marked undefined
is left without one, which needs a variable length array. No corpus
baseline changes. A unit that includes `math.h` can no longer give a
parameter or a local object one of the nine new names, as ADR 0043 has it
for `round` and `floor`: `RejectUnsupported(floorf hides the library
function)`.

## Alternatives considered

The `double` function between two conversions, as a library without the
`float` forms may do it: wrong for `fmaf`'s value and `fabsf`'s signaling
NaN, above. A second set of definitions with `float`'s constants: shorter
lines, and each rule written and proved twice. Lean's `Float32` operations:
at run time they are the C library's own, so the differential test would
compare that library with itself, and they lose a NaN's payload; ADR 0043
has the same reasons for `double`. Macros in the header,
`#define fabsf(x) ((float)fabs(x))`: no function to point to, and the two
wrong results again.

`expf` correctly rounded, as a step: not the native library's value on every
input, which the oracle would report as divergences. `expf` as `pow(e, x)` or
an `exp` rounded to `float`: the same, and another function's cost. The unit in
`math.c`: one file, but each program with `expf` would set up `pow`'s tables.

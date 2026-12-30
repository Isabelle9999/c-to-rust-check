# 0050 What the library programs still need

Status: accepted, 2026-12-29

## Context

Of Battery 01's 1,003 library vectors 223 were rejected, two of them marked
undefined and so without their label. Most of the rejections are of a few
names: `fabsf`, `floorf` and `sqrtf` cost 156 vectors, in four programs. ADR
0043 left the `float` forms out with the rest of 7.12, though the eight that
have an exact result are as fixed by C in `float` as in `double`. This record
is of the constructs added so that these programs run, a step at a time; the
first is those eight.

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

## Consequences

Semantics version 27. The 156 vectors of `hsl_to_rgb_lib`, `hsv_to_rgb_lib`,
`normalize_lib` and `tfm_lib` pass, each with gcc's bits: 891 of the 957 not
marked undefined, where 735 did, and 67 of all are still rejected. No corpus
baseline changes. A unit that includes `math.h` can no longer give a
parameter or a local object one of the eight new names, as ADR 0043 has it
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

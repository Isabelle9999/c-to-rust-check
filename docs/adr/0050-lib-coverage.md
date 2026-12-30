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
one of the two marked undefined among them, then structs and unions defined
in a block, which cost 34 vectors, each of a local of an untagged union type,
then `abort`, which cost the five of `bin2hex_lib`.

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
- **Block-scope tags are the front end's.** Lean identifies a struct type by
  its tag, in the type, in `compatible` and in the effective types, so two
  types with two names are already two types there. What C adds is which type
  a tag names at a place in the text, and names of objects are resolved in
  the front end in the same way. The scopes of tags are entered and left with
  the scopes of names, by one pair of helpers. No definition, theorem or
  field of the document changes.
- **Always a fresh name**, not only where the tag hides another: the rule
  then has no cases. A tag kept as written when nothing else has it would
  depend on what the rest of the program says, a later file-scope `T`
  included, which a pointer in an earlier block would silently point to. Two
  sibling blocks' `T`s would need the rename in any case. The name comes from
  the tag's place in its file, so a header's function gives two units one
  name.
- **Alike in two units is one type** (6.2.7p1), a block's tag too. The merge of
  units finds an earlier unit's type of the same source tag and the same
  members; without it detection mode reported `aliasViolation`, J.2 37, for an
  access C allows, and the oracle would excuse a wrong translation by it. Two
  types of one unit stay two, as C has them (6.7.2.3p5). Where those two are
  alike, C has the other unit's type compatible with both, which one name
  cannot be: it is one with only one of them, and a read of the other's object
  is still a false `aliasViolation` in detection mode (`docs/semantics.md`
  §5.19). Making the two one instead would hide a real violation inside their
  unit. Untagged types follow the same rule. They were matched by their members
  alone, so a later unit's alike ones all became one type: a header's `A` and
  `B` were rejected as `ConflictingTypes`, and a real violation in that unit was
  missed. Each is now matched first by its place in its file, which pairs a
  header's types whatever else a unit declares.
- **Enumerations have no scopes**, and what would need them is rejected: a tag
  defined twice in the file, or a constant that hides or repeats a name.
  Before, the first definition was silently kept, a wrong value.
- **Selection and iteration statements are scopes** of their own, beside
  their substatements (6.8.4p3, 6.8.5p5). For names this made no difference,
  since no declaration but a `for`'s stands outside a substatement; a tag can
  be declared in any expression with a type name, and `while (sizeof(struct T
  { int x; }) > n)` declares one the body sees and the next statement does
  not. A `while`'s condition is read before its body for this.
- **One definition, one node.** The parser gives each declarator of
  `struct S { int x; } a, b;` the same node, which was registered twice and
  so rejected. A node is now resolved once, which is also what C says: one
  specifier, one type.
- **`abort` ends a run by a trap of its own**, `Trap.aborted`, a constructor and
  never a string. It is an arm of `ioCall` beside `exit`'s that throws the trap,
  so `Step`, `step?` and `step_iff` gain no case, and a call through a pointer or
  inside an operand needs nothing new. It is no exit status: `abort` is an
  abnormal end (7.22.4.1p2), a native run has a signal and no status, and any
  number given for it would be one that `exit` can give too.
- **No report says undefined.** A call of `abort` is defined C, and the traps are
  otherwise all undefined behavior, so `Trap.j2` gives it no entry, the table of
  `docs/semantics.md` §5.5 no row, and `crun`'s reports an outcome `abort` with
  its location and no `trap`, `j2` or `clauses`. A reader of the reports that
  takes `undefined` for undefined behavior stays right without knowing the name
  of one trap. The exit code stays 5 and a function run prints
  `TRAP Trap.aborted`, since in the semantics it is a trap. Blocks left allocated
  are not listed, an abnormal end having no point at which they should have been
  freed; order notes are, since which output came before it may depend on them.
- **The C's abort is a result a translation must give.** The migration oracle
  reads the semantics' `abort` as what a compiled C that calls it leaves, a crash
  by SIGABRT, so the two agree. A translation that aborts too is exact. One that
  returns has lost a check, and one that panics ends in another way, which a
  caller can catch and which prints: both are divergences. A panic there may
  well be what a translator meant, but accepting it would need an entry in the
  policy with a kind of its own, whose condition is that the C's outcome is
  `abort` and the translation's a panic. No project has declared one, and a kind
  is added when one first does (ADR 0048).
- The trace keeps what was written before the call. Whether `abort` flushes open
  streams is implementation-defined (7.22.4.1p2); the native library does not, so
  a native run may show less on stdout, never other bytes.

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

C11 6.2.1p4, 6.2.3, 6.7.2.3, 6.8.4p3 and 6.8.5p5. `runBlockTags` runs 13 cases
in both modes, each with gcc's and clang's value at `-O0` and `-O2`, and again
from the elaborated render; 13 programs C rejects are rejected for their
reasons. Where gcc and clang agree that a program is valid and C may not have
it so, a tag declared with an object in a `for`'s first clause (6.8.5p3), it
is accepted as they do; where they differ, `const struct T;` in a block, it is
rejected.

C11 7.22.4.1 and 5.1.2.3p6. `runAbort` runs seven programs that call `abort` and
one that does not, in both modes, against gcc's and clang's builds at `-O0` and
`-O2`: each of the seven dies by SIGABRT with the stderr the semantics keeps. On
1,000 inputs of `bin2hex_lib` the compiled C and the semantics disagree on none,
its aborts among them. `test_abort_outcome` runs a translation that aborts, one
that panics and one that returns where the C aborts, and reduces a divergence
of the last kind to a reproducer, which holds the runner's bytes since the C
leaves no state.

## Consequences

Semantics version 27. The 156 vectors of `hsl_to_rgb_lib`, `hsv_to_rgb_lib`,
`normalize_lib` and `tfm_lib` pass, each with gcc's bits: 891 of the 957 not
marked undefined, where 735 did, and 67 of all are still rejected. With `expf`
four of `gaussian_kernel_lib` pass too, 895 in all with 62 rejected, and its
fifth, marked undefined, has its label: `oobDeref`, J.2 47, at the store past
the end of an array of even size (`lib.c:19:10`). One vector marked undefined
is left without one, which needs a variable length array. With block-scope
tags the 34 vectors of `float2half_lib`, `half2float_lib` and `ima_parse_lib`
pass, 929 in all with 28 rejected, and with `abort` the five of `bin2hex_lib`,
934 with 23 rejected. The 5 of `ima_parse_lib` trap
`aliasViolation` in detection mode, since the function reads bytes through
pointers to structs. A tag used as a struct and as a union at file scope,
which C forbids (6.7.2.3p3), was accepted and is now rejected. No corpus
baseline changes. A program that defined a function `abort` of its own, which C
forbids (7.1.3p2), is now rejected. A unit that includes `math.h` can no longer
give a parameter or a local object one of the nine new names, as ADR 0043 has it
for `round` and `floor`: `RejectUnsupported(floorf hides the library
function)`.

The migration report (ADR 0047) was made again with the same inputs, seed and
policy. The nine programs are judged on all their inputs but 18 of
`gaussian_kernel_lib`, which run out of fuel; the files of the other 71, and of
`half2float_lib` and `ima_parse_lib`, whose translations were all exact, are the
same byte for byte.

| | before | after |
|---|---|---|
| distinct inputs the semantics rejects | 5,801, of twelve programs | 2,457, of five |
| undefined, distinct inputs | 7,404 | 8,713 |
| unjudged | 10,236, in 70 translations | 4,989, in 23 |
| undefined | 106,795 | 126,269 |
| semantics defect | 573 | 1,248 |
| divergence | 14,951, in 99 groups | 16,922, in 131 |
| translations with a divergence | 77 | 98 |
| published passes with a divergence | 48 | 62 |
| test cases judged on every input | 53 | 57 |

An input counts once for each translation run on it but in the first two rows.
More are undefined or a defect than were unjudged, since an exact translation's
inputs are in those classes too once the semantics runs. Of the 32 new groups 16
are of a NaN's bits alone, 9 of one translator's functions that no longer have
the C's signature, and 7 are bugs in the translation's own arithmetic or tables.

The 45 new defects are of one known cause, S1: the driver's allocation over 16
MiB gives a null pointer. None is in a value, `errno` or a NaN, so S2 stays as it
was and there is no S3. The programs still rejected need a variable length array,
`srand`, `alloca.h`, or `%llx` for an argument of another type. The one vector
marked undefined that stays without a label is `test04.json` of
`030_mutable_buffer_overlap_extrahard_lib`, which needs the first of these.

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

Scopes of tags in Lean, a struct type carrying where it was declared: every
theorem on types would change to say what a name already says. Moving a block's
definition to file scope under its own tag, renamed only on a clash: fewer
names in the document, and the silent capture above. Numbering the tags of a
unit from 1 in order: a header's function would have another number in each
unit that has a block tag before it, and its one type would be two.

`abort` as `exit(134)`, the status a shell shows for the signal: a program that
exits with 134 would look the same, and a run that ended abnormally would be read
as one that returned. An outcome of `step?` beside `exit`'s instead of a trap: a
case more in `Step`, `step?`, the runner and every proof over them, for a
difference only the reports need. The trap reported as undefined with an empty
list of entries: each reader would have to know that this one is not.

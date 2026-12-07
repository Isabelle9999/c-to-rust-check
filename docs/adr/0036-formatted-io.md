# 0036 Formatted input and output

Status: accepted, 2026-11-24; extends 0035's library calls to 7.21.6's
printf and scanf families, declared and checked, and both families'
steps

## Context

The front end rejected every ellipsis, and the repo's `stdio.h` declared
only 7.21.7's character functions, so a program could not call `printf`
or `scanf`, which nearly every command-line program and most of a
migration suite's test cases use. A call's arguments past its parameters
were passed as they were and counted as an arity mismatch. A variadic
call's arguments are not converted by a parameter: they get the default
argument promotions (C11 6.5.2.2p7), and the format decides what each
must be (7.21.6.1p8, p9, 7.21.6.2p10, p13), undefined behavior when it is
not. Checking that at run time needs the type of every argument at the
call, which the core does not carry.

## Decision

- **Functions.** `printf`, `fprintf`, `sprintf`, `snprintf`, `scanf`,
  `fscanf` and `sscanf`, declared by the repo's `stdio.h` with their
  7.21.6 prototypes, `restrict` left out (it does not change a parameter's
  type for compatibility, 6.7.6.3p15). The front end reads a library
  prototype's ellipsis as a last `"..."` in its parameter list; any other
  ellipsis stays rejected, so a variadic function type and a variadic
  function a program defines (`va_list`) are not supported. `IoFn` names
  the seven, `ioSig` gives their fixed parameters, named as 7.21.6 names
  them, and `libVariadic` marks them.
- **Default argument promotions.** The elaborator casts each argument past
  the fixed parameters to its own type's promotions (`argPromote`), and
  `checkConversions` checks each such argument of the elaborated program
  against its own type's promotion. `validate` and `typeOf` accept at
  least the fixed parameters' number for a variadic callee.
- **The format is a string literal**, adjacent literals included; any
  other format is `BadFormat <callee> "the format is not a string
  literal"`. Every format check is then static; only the arguments'
  values are left to the run.
- **Conversions.** printf: `d i u o x X c s p %`, the flags `- + space #
  0`, a width and a precision, each possibly `*`, and the lengths `hh h l
  ll z t j`. scanf: `d i u o x X c s [ %` with widths and the same
  lengths, white-space directives and ordinary bytes. The flag, length and
  precision combinations C leaves undefined are rejected, each with its
  reason, as are floating conversions and `L` (floating types are not
  supported yet), `%n`, scanf's `*`, a scanf width of 0, wide characters,
  an unterminated scanset and a width or precision past `INT_MAX`. A
  scanset reads `]` first as a member and a `-` between two members, the
  first not above the second, as their range, as glibc does.
  `CSemantics/Format.lean` parses formats; it has no memory and no
  configuration, so the steps can use the same parse.
- **Argument types.** Each argument's promoted type must take its
  conversion: an integer of the conversion's type or its signed or
  unsigned counterpart (7.16.1.1p2), a pointer to a character type for
  `%s`, to `void` or a character type for `%p`; for scanf, a pointer to a
  non-`const` object of the type or of the one of its rank with the other
  signedness, or to a non-`const`
  character type for `%c`, `%s` and `%[`. Fewer arguments than the format
  takes is rejected; more are evaluated and ignored (7.21.6.1p2,
  7.21.6.2p2). gcc's `-Wformat`, in the oracle builds, rejects these
  mismatches too.
- Decided in the session that made this:
  - A `Spec`'s and a `Dir`'s conversion is a `Char`, the format's byte as
    a code point below 256, so the parse and the wants match on character
    literals; ordinary bytes and scanset members stay `UInt8`.
  - The format ends at its first null byte, as the library reads it.
  - An array argument after the format is left as it is: it decays to the
    pointer its promotion is, and `castIfNeeded` adds no cast between
    pointers to the same type, as for a fixed `char *` parameter.
  - A call through a pointer is given its callee's parameters before its
    arguments are elaborated, so the new promotion of arguments past the
    parameters does not apply to them; its elaborated form is unchanged.
  - scanf's `%d` into an `unsigned int *` is accepted, as the task gives
    it, though gcc's `-pedantic-errors` rejects it.
  - Amended 2026-12-03: that acceptance is not 7.16.1.1p2's counterpart
    rule, which is for `va_arg`'s integer values, not a pointer's pointee;
    7.21.6.2p12 gives `d` a pointer to a signed integer and `u` one to an
    unsigned integer, so an object of the other signedness is undefined
    (J.2 165). gcc and clang accept the call without `-Wformat-signedness`,
    so it stays accepted, and its store traps `scanRange` in detection mode
    whatever the value; defined mode stores glibc's value reduced to the
    object's width. `Asg.int` carries the conversion's type for the check.
  - An `sscanf` string that overlaps a `%s`, `%[` or `%c` destination
    (7.21.6.7p2) is not detected: the string is read to its null before
    any store, so the stores are of the bytes as they were, a deviation
    in docs/semantics.md §5's table, as for `sprintf`'s overlap.

## Grounds

C11 6.5.2.2p2, p7 (function calls), 6.7.6.3p15, 7.16.1.1p2 (`va_arg`'s
counterpart types), 7.21.6.1p2-p9, 7.21.6.2p2-p13, 7.21.6.3 to 7.21.6.7,
and J.2's entries for an invalid conversion specification and an argument
not of the type its conversion takes.

`runFormats` accepts each printf conversion with each flag C gives it a
meaning for, widths, precisions, `*` for both, each length, each scanf
conversion with widths and lengths, white space, ordinary bytes, `%%`,
three scansets, adjacent literals, the counterparts and extra arguments,
and gcc compiles the accepted program's render; it finds the elaborated
call's `char`, `short`, `unsigned char` and `_Bool` arguments cast to
`int`, an array and a `long` as they are and the format under its
`const char *` cast; and it rejects fifty-five calls, each with its callee
and message, two arities and a fixed argument's type.
`runOracleTest` gains one accepted function, with `%hhd` of an `int`, `%u`
of an `int`, `%d` of an `unsigned int`, `%s` of an `unsigned char *`, `%zd`,
`%jd` and `%td` of a `long` and three scanf conversions, and eighteen
rejected ones, from `%+u` to scanf's `%ld` into an `int *`, on each of
which gcc and clang agree with this verdict.
`tests/test_frontend.py::test_format_decls` reads the seven's prototypes
and rejects other declarations of them, a definition and a program's own
variadic function.

`runPrintf` runs `tests/locations/printf.c`'s defined cases, every flag,
width, precision and length on the edge values, `%c`, `%s`, `%%`, a null
`%p`, `fprintf` to stderr and stdin, `sprintf`'s and `snprintf`'s results
and buffers, the counterparts and an extra argument, in both modes and
against gcc and clang at `-O0` and `-O2`, which print glibc's bytes; the
two counterparts not representable in both trap `fmtArg` on their lines
in detection mode; the five undefined cases trap on their lines with
their output so far. glibc was probed where `-Wformat` rejects the call:
the `0` flag with `-` or a precision (`%-08d` of 5 is `5       `,
`%08.3x` of 255 is `     0ff`, `%05.*d` of -1 and 8 is `00008`), `#`
with a precision (`%#.3o` of 8 is `010`, `%#.0o` of 0 is `0`, `%#5.0x`
of 0 is five spaces), and `fprintf(stdin, "")` and
`fprintf(stdin, "ab")`, -1 each; `runPrintf` pins those bytes in Lean.
`fmtArg` is J.2's entry 153, counted as ADR 0018 counts: "There are
insufficient arguments for the format in a call to one of the formatted
input/output functions, or an argument does not have an appropriate type
(7.21.6.1, 7.21.6.2, 7.29.2.1, 7.29.2.2)." It follows 7.21.5.6's bullet
(setvbuf's array) and is 26 bullets before 179 (7.22.3.3, 7.22.3.5): the
eleven below between it and `scanRange`'s, `scanRange`'s, and the
thirteen below between that and 179.
Amended 2026-12-05: it was 154 and `scanRange` 166, each one past, the
count having left out one of the thirteen. The wording quoted here and
the bullets listed are a listing of J.2 from 7.21.5.6's bullet to 179,
made where no copy of the C11 text was reachable, as 179 was (ADR 0030);
two counts reached 153 and 165 on their own. They are still to be checked
against the text.

`runScanf` runs `tests/locations/scanf.c`'s defined cases, fed their
stdin, in both modes and against gcc and clang at `-O0` and `-O2`: each
conversion with widths, each length into an object of its type, `i`'s
three bases, white space and ordinary bytes, the push-back of `-x`, `12x`
and `0xg`, stdin's one position with `getchar` and `fgets`, `EOF` at the
start, the counts at matching failures, a short `%5c`, four scansets, a
local string and `fscanf` of each stream; the four out of range and the
three into the other signedness (`%u` into an `int *`, `%d` into an
`unsigned int *`, `%hhd` into an `unsigned char *`) store glibc's values
in defined mode and trap `scanRange` on their lines in detection mode,
and `%d` into a `long` through an
`int *` traps `aliasViolation` there, as the same store by the program
does; the six undefined cases trap on their
lines. gcc's build under the oracle's gcc+ubsan+asan flags reports a
`SUMMARY` for each store past an array, from ASan's scanf interceptor,
and none for an in-range defined case; not for the unterminated `sscanf`
string, which glibc reads with its own `strlen`, out of ASan's reach. glibc was probed for the
rules the cases do not reach: `sscanf("", "abc")` and
`sscanf("x", "x%d", &n)` give -1, `sscanf("  ", " ")` 0, `%2x` of `0x1f`
a matching failure, `%lu` of -18446744073709551615 1 and of -18446744073709551616
`ULONG_MAX`, `%ld` of -9223372036854775809 `LONG_MIN`, and
`fscanf(stderr, " ")` -1. `scanRange` is J.2's entry 165, counted as ADR
0018 counts: "The result of a conversion by one of the formatted input
functions cannot be represented in the corresponding object, or the
receiving object does not have an appropriate type (7.21.6.2,
7.29.2.2)." It is twelve after 153 (the format's multibyte sequence, a
precision, a missing `*` argument, `#` or `0`, a length, `%s`'s null,
`%n`, `%%`, an invalid specification, and output and assignment counts
past `INT_MAX` between them) and fourteen before 179 (a `c`, `s` or `[`
array too small, an `l` one's invalid multibyte input, `%p`'s input item,
the `v` functions' `va_list`, `fgets`'s array after a read error,
`ungetc`'s file position, the file position after a `fread` or `fwrite`
error, `fread`'s partial element, `fseek`, `fsetpos`, and 7.22.3's
pointer from a zero-size request, pointer to freed space and
`aligned_alloc` between them); listed as 153 was, above.

Three program-level corpus programs run the two families end to end, at
zero divergence against the five builds and in both modes: `table_fmt`,
a column formatter on each printf flag, `*` widths, precisions, `%.0d` of
0, a cut `%.4s` and each length on a value of its type, with `snprintf`
and `sprintf` cells and a usage line by `fprintf`; `num_reader`, a
`scanf` loop over each integer conversion and length, picked by mode
flags, checking every return, `EOF`, and a 0 reported and its byte
skipped with `getchar`; and `line_parse`, a `fgets` loop parsing each line
with `sscanf` by a scanset, `%c`, `%d` and `%[^\n]`, a malformed line
reported with its number. Each printf flag and each length of both
families is in a DEFINED vector; out-of-range values stay with
`runPrintf` and `runScanf`, since a DEFINED vector must not trap in
detection mode.

## Consequences

The JSON AST schema is 23: `libs` may name the seven; no field or kind
changes. The semantics version is unchanged: no step changes, and a run
that reaches one of the seven ends as a call outside the core does
(`notCore`) until their steps are added. `TypeError` gains `BadFormat`.
No corpus program calls one of the seven, so every baseline, golden
result and translation-validation count is unchanged. The steps of
`printf`, `fprintf`, `sprintf` and `snprintf` (docs/semantics.md §5.21)
then make the semantics version 20 and add `Trap.fmtArg`, and the
steps of `scanf`, `fscanf` and `sscanf` add `Trap.scanRange` in the same
version, with no new `Step` constructor. A program whose
format is built at run time is rejected; real programs nearly always use
literals.

## Alternatives considered

Writing printf in C through the semantics: it needs variadic functions
and would still need a model of each conversion's output. Run-time
formats: a non-literal format would need run-time type checks of variadic
arguments and an outcome that is neither a trap nor a rejection. A
run-time check of each argument against its conversion: the core's
values do not carry their C types (an `int` and an `unsigned int`, or two
pointer types, can be the same value), so the check would need the
elaborator to annotate every argument, and it would turn a mismatch the
compilers reject into a trap only some inputs reach. New `Step`
constructors per family: the seven share one call shape with 7.21.7's
functions, so they join `ioCall`'s family, which already lands `Step`,
`step?` and `step_iff` for every `IoFn`.

# c-to-rust-check

C-to-Rust migration aims to end memory-safety bugs in C, and much of the
translating is now done by automatic tools. A translation has to be both safe
and correct: safe, because the safety Rust adds is the reason to migrate;
correct, because the Rust must behave like the C it replaces. This project
addresses correctness. It runs the original C in Lean 4 and gives, for every
input, its defined result or the undefined behavior and where it occurs, so a
Rust translation can be checked beyond its tests and, for safe Rust, proved
equivalent.

## The problem

The two goals pull against each other. Some C behavior can only be reproduced
with unsafe Rust, so a safe, idiomatic translation changes some behavior on
purpose, for example by stopping where C would overflow or by returning an
error where C returned a sentinel. So "the Rust behaves like the C" has no
single meaning, and proving it requires a formal meaning for both languages,
and Rust does not have one yet.

In practice, a translation is judged by whether it reproduces the C program's
output, exit status and files on a test suite, so a bug on an input no test
tries goes unnoticed. Inputs on which the C has undefined behavior have no
correct output under the C standard, so they are usually left out of the
comparison or reviewed by hand. And whenever a check goes beyond the tests,
the same question returns for every disagreement: is it a translation bug, or
undefined behavior in the original C?

## How each part is handled

**A precise notion of correct:** A translation is correct when it gives the
same output and exit status as the C on every input where C's behavior is
defined, except for differences declared in a list, such as printing U+FFFD
where C prints a byte that is not UTF-8. Every report cites the entry that
excused a difference, so intended changes stay visible instead of being
counted as bugs or hidden.

**Undefined behavior, labeled from the source:** Every run of the C ends in
one of three ways: defined, with its result; undefined, with the C11 Annex J.2
entry and source line; or stopped by a resource limit. For an undefined
input, the report gives the label and what the compiled C did, so a project
can require the Rust to match it or accept any result. Undefined inputs are
never silently skipped and never counted as translation bugs.

**Inputs beyond the tests:** The C and the Rust both run natively on generated
boundary and random inputs, which is fast and covers all of C. The semantics
runs where a verdict is needed: on every input where they disagree and every
input a sanitizer cannot settle. It decides each case it can judge as
undefined behavior or a difference from the C, a translation bug or, where
noted, a value C leaves unspecified, and each bug is reduced to a small
reproducer; a case in C not yet covered, or past a limit, is listed as
unjudged, with what the compiled C did there.
*(Semantics on agreeing inputs a sanitizer cannot settle planned.)*

**Proof across the two languages:** Rust has no formal semantics, but safe
Rust has a model in Lean. With the C also in Lean, the two can be related by a
proof that covers every input, not only the tested ones. One program is proved
so far (`docs/adr/0016-first-refinement-proof.md`); proofs for more safe-Rust
translations follow.

**Trusting the checker:** The step function that runs the C is proved
equivalent to a relational small-step semantics, and deterministic, with no
`sorry`. It matches gcc and clang on every defined input of 118 programs,
stops on every input their sanitizers flag, and also catches undefined
behavior sanitizers miss, such as `i = i++`. It will also be compared with
other executable C semantics on shared test suites. *(Comparison planned.)*

**Not addressed:** Making translations safe. This project checks translations;
it does not produce them. Unsafe Rust is checked by running it against the C,
not by proof.

## Example

```c
int get(int i) {
  int a[4] = {10, 20, 30, 40};
  return a[i];
}
```

    $ lake exe crun get.c get --report 2
    {"outcome":"defined","result":"30","steps":4}
    $ lake exe crun get.c get --report 4
    {"clauses":["6.5.6"],"j2":[49],"loc":"get.c:3:3","outcome":"undefined","steps":4,"trap":"indexOOB"}

## How it works

The C is preprocessed by gcc and parsed to JSON, then validated, type-checked
and lowered in Lean to a core language whose expressions have no side
effects. A step function runs that core; it is the same object the theorems
are about. The parser and the lowering are checked by testing rather than
proved.

## Results

- 118 corpus programs, each built five ways by gcc and clang with and without
  sanitizers: every defined input matches, every flagged input is stopped
  with the sanitizer's label.
- Public C-to-Rust test vectors: 190 of 208 not marked undefined pass and
  none fail; the rest use C not yet covered (`bench/battery01/results.md`).
  Of the library vectors, 934 of 957 not marked undefined pass and none
  fail, each with gcc's bits, though the 5 of `ima_parse_lib`
  (`aliasViolation`, J.2 37, `lib.c:87:5`) and the 75 of `next_double_lib`
  (`aliasViolation`, J.2 37, `lib.c:19:5`) among them trap in detection
  mode; 22 use C not yet covered and one runs out of fuel. Of the 46 marked
  undefined, 45 stop with their Annex J.2 entry and one uses C not yet
  covered (`bench/battery01/lib-results.md`).
- Public translations of the 80 library programs: 1,360, by 17 translators,
  were built under two pinned toolchains, and the 1,180 that build were run
  on those vectors. 1,352 reproduce their published result and 8 differ, each
  with its cause recorded (`bench/battery01/translations.md`).
- Seeded inputs beyond those vectors, for the same 80 library programs:
  78,002 distinct inputs, each run natively on the C and on the 1,167
  translations that build and have the function, 1,109,168 inputs in all.
  14,951 diverge from the C where it is defined, in 99 groups, each reduced
  to a reproducer; 77 translations have a divergence, 48 published passes
  among them. Of the 77, 16 translations differ only in a value C leaves
  unspecified, a NaN's bits or what a `ctype.h` function returns, 16
  published passes among those. 10,236 inputs differ where the semantics has
  no verdict, in 70 translations, 59 of them published passes. Each
  undefined input has its Annex J.2 entry and what the compiled C did there
  (`bench/battery01/migration.md`).

## Coverage

Covered: the integer types of x86-64 LP64 and their conversions, enums,
typedefs, casts and constant expressions; `float` and `double`, their
arithmetic, comparisons and conversions, `float.h` and floating constant
expressions; every statement including `goto`; recursion, function
pointers and programs of several files; byte-level
memory with object lifetimes, pointers, arrays, the heap, pointer-integer
casts under C's provenance rules (ISO/IEC TS 6010) and effective types;
structs, unions, bit-fields, packed layout and flexible array members as the
x86-64 System V ABI lays them out; statics, initializers, and string and
compound literals; whole programs with arguments, exit status, `abort`, the
standard streams, the printf and scanf families with their floating conversions,
string.h, stdlib.h's conversions, `strtod`, `strtof` and `atof` among them,
ctype.h, `errno`, and math.h's constants, classification macros, exact
functions in `double` and `float`, `pow` and `expf`.

math.h's other functions, variable-length arrays and threads are not covered.
Anything outside the covered C is rejected before the run with a reason.
Deviations from ISO C, such as signed overflow wrapping by default, are listed
in `docs/semantics.md`.

## Build and run

Building needs the toolchain named in `lean-toolchain`, Python with
pycparser, and gcc; exact versions are in `VERSIONS.md`.

    lake build
    lake exe crun prog.c f --report <args>      # run function f
    lake exe crun dir main --outcome out.json   # run a whole program

## License

MIT; see LICENSE. Code adapted into the corpus and into the C library units
(`frontend/lib`) keeps its own license; see THIRD_PARTY_NOTICES.

# 0037 The C library: strings, conversions and characters

Status: accepted, 2026-11-24; extends 0035's and 0036's library with the
library's own C units, linked by name, and 7.22.6's `abs` and `div` and
7.5's `errno` as the first of them

## Context

A command-line program calls more of the library than 7.21's i/o:
string.h, the strto and ato families, `abs` and `div`, ctype.h,
`setlocale` and `errno`. Each Lean-modeled function is a step with its own
`Step` constructor, `step?` arm and `step_iff` case, and its traps are
written by hand. Most of these functions are short loops over bytes whose
undefined behavior is what the same loop's reads and arithmetic already
trap on in this semantics: a read past an array, a signed overflow, a
division of the minimum by -1. Written in C and run through the
semantics, such a function gets those traps for free. There was no way to
link C that is not the program's: the front end linked only the program's
own files, rejected a definition of any library name, the render printed
every function and object it was given, and a trap reported the running
function's own location.

## Decision

- **Functions.** string.h's `strlen`, `strcmp`, `strncmp`, `strcpy`,
  `strncpy`, `strcat`, `strncat`, `strchr`, `strrchr`, `strstr`,
  `strspn`, `strcspn`, `memcpy`, `memmove`, `memset`, `memcmp` and
  `memchr`; stdlib.h's `atoi`, `atol`, `atoll`, `strtol`, `strtoll`,
  `strtoul`, `strtoull`, `abs`, `labs`, `llabs`, `div`, `ldiv` and
  `lldiv`, with `div_t`, `ldiv_t` and `lldiv_t`; ctype.h's twelve `is`
  functions, `tolower` and `toupper` in the `"C"` locale (7.11.1.1p4);
  locale.h's `LC_` macros with glibc's values and `setlocale`, the locale
  staying `"C"`: `"C"`, `"POSIX"` and `""` succeed, a query returns the
  read-only `"C"`, any other name a null pointer (7.11.1.1p8); errno.h's
  `errno`, `EDOM`, `ERANGE` and `EILSEQ` with glibc's values.
- **C or Lean.** A function is written in C and run through the semantics
  where C code gives it the traps the standard gives it: the read-only
  string functions, the strto and ato families, `abs` and `div`
  (`abs(INT_MIN)` and `div(INT_MIN, -1)` then trap as signed overflow and
  `divOverflow`), and ctype. The copying functions are Lean models: they
  must detect overlap without comparing pointers across objects (a
  `crossObjectPtrOp` trap here) and carry effective types.
- **The library's C** is written for this repo (MIT), never copied from a
  C library, in `frontend/lib`. It is linked through linkage's mechanism
  (0034's units) under reserved names (7.1.3): every identifier a unit
  declares other than the standard names it defines begins with
  `__lib_`, so the program's names stay its own. `_LIB_C` maps each name
  a unit defines to its file; `export` appends each unit a unit linked so
  far names by an identifier, until none is new, each parsed once in the
  order first named.
- **Marked, and left to the real library in the render.** Each function
  and object of a library unit carries `lib: true` (schema 24), and `libs`
  never names a function in C. The render leaves them out and includes
  the real header of each library name the program uses (`libHeader`),
  `exit` now `stdlib.h`'s; the tags `__div`, `__ldiv` and `__lldiv`
  render as `div_t`, `ldiv_t` and `lldiv_t`.
- **A trap inside a library function reports the program's call**: the
  `callerLoc` of the outermost of the innermost frames that are calls of
  library functions (`trapLoc`); so do the step and memory limits there
  (`outLoc`), so no outcome names a library file.
- **The step functions as function pointers.** A declared library
  function the semantics runs as a step, the copying functions, 7.22.3's
  four, `exit` and 7.21.7's, is a designator with an object as a defined
  function is, at its prototype's type (`libFnType?`), and a call through
  a pointer to it takes the step a call by name takes. 7.21.6's, whose
  prototypes end in an ellipsis no pointer type here has, are rejected as
  addresses (`RejectUnsupported(address of printf)`).
- **errno** is 0 at the start (7.5p3), and no library function sets it to
  0. Its header form is an object, `extern int errno;`, defined by the
  library's `errno.c`; the render includes the real `errno.h`, whose
  macro takes the name over.
- **Copies, overlap, null arguments, the strto family, `atoi`, ctype**:
  as the decision record gives them, for the commits that add them:
  `memcpy` and `memmove` copy bytes as they are, provenance, indeterminate
  bytes and effective types with them; overlap traps in both modes with
  a new structured trap; a null argument traps in detection mode whatever
  the size, and with a size of 0 defined mode does nothing; the strto
  family follows 7.22.1.4 and glibc, a bad base `EINVAL` and 0; `atoi` of
  a value `int` cannot hold traps in detection mode and gives glibc's
  `(int)strtol(...)` in defined mode; a ctype argument neither `EOF` nor
  an `unsigned char` traps in detection mode and gives glibc's table
  result in defined mode.
- Decided in the session that made this:
  - abs is `n < 0 ? -n : n` and div computes `quot` by `/`, then `rem` by
    `%`, so the minimum's `abs` wraps in defined mode, as glibc gives, and
    is `signedOverflow` in detection mode, and `div` of the minimum by -1
    is `divOverflow` and a zero divisor `divByZero` in both modes; J.2's
    own 7.22.6 entry is not the one reported, a row in docs/semantics.md
    §5's deviation table.
  - A designator of a function in C with no declaration visible is
    rejected as a call of one is (`<name> undeclared`), so the linked
    definition is never reached through an undeclared name.
  - The render maps `exit` to `stdlib.h`, where 7.22.4.4 declares it; it
    had been `stdio.h`'s, so a program including only `stdlib.h` and its
    `errno.h` rendered with `stdio.h` first.
  - A program that defines `errno` at file scope, a tentative definition
    included, is rejected; one that declares it `extern` itself links
    `errno.c` as the header's declaration does.
- Decided in the session that added string.h's search and compare
  functions:
  - The ten are C in `string.c`, each byte read as an `unsigned char`
    through a pointer walked along the array, not by an index, so a null
    pointer's first read is `nullDeref` rather than the `ptrArithOOB` of
    `p + 0`.
  - The null check is `__lib_nonnull`, a `HeapFn` arm (`libNonnull`) as
    `free` is, declared by `frontend/lib/lib.h`, and only a library unit
    may declare it. `nullArg` is a new trap, J.2 108 as `badStream`; it
    exists in detection mode only.
  - The render includes no header for `__lib_nonnull`, and `string.h`
    after `stdlib.h`.
- Decided in the session that added string.h's copying functions:
  - The seven are `HeapFn` arms as `free` and `__lib_nonnull` are, so they
    are steps through the heap call's `Step` constructors, with no
    constructor or `step_iff` case of their own. `heapCall` now follows
    the string helpers it uses (`bytesLeft`, `strAt`, `strUpTo`,
    `storeChars`), moved ahead of it unchanged.
  - Each checks in one order: a null argument (`nullArg`, detection mode
    only), the bytes it reads, the overlap, the stores. An overlap is two
    byte ranges of one block that intersect, an empty one none.
    `overlap` is a new trap, J.2's entry 100, counted as ADR 0018 counts:
    the bullet citing clause 7 for a copy to an overlapping object by a
    library function other than as explicitly allowed, the first of
    clause 7's, eight before 108 (7.1.4); recalled from the list's order,
    not read from the text, as 153 was.
  - strcat's destination range is `|d| + |s| + 1` bytes from `d`, and
    strncat's `|d| + k + 1` for the `k` bytes it takes, its source range
    those `k` bytes and the null when it came before `n`. The address
    sanitizer checks less (nothing for an empty source; strncpy only
    `min(n, |s| + 1)` bytes) and, for strncat, one byte more. These are
    the copies between overlapping objects the standard makes undefined,
    so the model keeps them: an empty source at `d`'s own null for strcat
    or strncat, and strncpy's nulls written over its source, trap where
    the sanitizer is silent, and a strncat source just past the null it
    stores does not trap where the sanitizer reports it (§5's deviation
    table).
- Decided in the milestone's second review:
  - `memcmp` reads all `n` bytes of both and keeps the first
    difference, as the sanitizers' `memcmp` checks do, since 7.24.4.1
    compares the first `n` characters of each object and a read past one
    is undefined (7.24.1p1); stopping at the first difference let a size
    past the arrays return normally in detection mode.
  - A copy into allocated storage takes the source's records
    (`copyTys`): of allocated storage each byte's, as `realloc` keeps
    them; of a declared object its declared type's scalars.
- Decided in the milestone's third review:
  - `strcspn`, `strspn` and `strstr` read the set or needle to its null
    before searching, as the address sanitizer's checks of them do, since
    7.1.4p1 makes it a string; stopping at the answer let an unterminated
    one return normally in detection mode.
  - `__lib_strto` stores the end by `memcpy`, as bytes: 7.22.1.4p5 gives
    the store to the library and no lvalue type, so ADR 0029's rule on
    the program's lvalues does not apply, and `strtol(s, (char **)&e, b)`
    with `const char *e`, which the sanitizers accept, keeps `e`'s
    declared type and does not trap `aliasViolation`. stdlib.c includes
    `string.h` for it, so the render of a program linking stdlib.c
    includes `string.h` too.
- Decided in the session that added ctype.h and setlocale:
  - The fourteen are C in `ctype.c`, by comparisons on the `int`, no
    table and no static object, each `is` function returning the bit
    glibc's macro gives. The check is `__lib_ctype`, a `HeapFn` arm
    (`libCtype`) as `__lib_nonnull` is, only a library unit declaring it.
  - `ctypeArg` is a new trap, J.2's entry 113, counted as ADR 0018
    counts: after 108 (7.1.4), 109 the array parameter's (7.1.4), 110 and
    111 assert's (7.2), 112 the pragmas' (7.3.4, 7.6.1, 7.12.2); recalled
    from the list's order, as 100 was.
  - On -128 to -2, `tolower` and `toupper` give `c + 256`, which is what
    glibc's table holds there and gcc's and clang's builds give, not `c`
    itself; the classes give 0 there, as glibc's.
  - `setlocale` sets no `errno`; `locale.h`'s prototype names no
    parameter, as `string.h`'s do.
- Decided in the session that added the strto and ato families:
  - The seven are C in `stdlib.c` over one scan, `__lib_strto`, which
    accumulates in `unsigned long long` and gives the value there, a
    negative one negated; `strtol` takes it back to `long` by negating a
    value below `LONG_MAX`, so no conversion leaves its type's range and
    the library traps no `signedOverflow`. `isspace` is ctype.c's, so a
    program naming any of stdlib.c's functions links ctype.c and errno.c
    too.
  - The check is `__lib_int`, a `HeapFn` arm (`libInt`, `int (long)`) as
    `__lib_ctype` is, only a library unit declaring it. `convRange` is a
    new trap, J.2's entry 119, counted as ADR 0018 counts: after 113
    (7.4), 114 errno's (7.5), 115 to 118 the floating-point
    environment's (7.6.1, 7.6.2, 7.6.2.4, 7.6.4.3); recalled from the
    list's order, as 113 was.
  - `EINVAL` is not in `errno.h`, which gives the three macros the
    record names, so a bad base stores glibc's value, 22, written out.
- Decided in the review follow-up (ADR 0039):
  - `&errno` is no address constant: `errno` has thread storage duration
    (7.5p2), so a static whose initializer takes its address is
    `NotConstantInit` (6.6p9, 6.7.9p4), as gcc and clang reject it.
    Validation's names of objects with a constant address leave out the
    library's statics, `errno` the only one; the duplicate check still
    counts them.

## Grounds

C11 7.1.3p1 (reserved identifiers), 7.5p2-p3 (`errno`, 0 at startup),
7.22.6.1p2 and 7.22.6.2p2 (`abs` and `div` undefined when the result is
not representable, the quotient truncated toward zero), 6.5.5p6, 6.5p5.

`runLibLink` (`tests/GoldenTests.lean`, over `tests/locations/absdiv.c`)
runs each defined case, `abs`, `labs` and `llabs` of 0, 1, -1, the
maximum and the minimum plus 1, `div`, `ldiv` and `lldiv` of each sign
pair and of the limits, a `div_t` held, passed and returned, and `errno`
at the start, after a store, and its three macros, in both modes and
against gcc and clang at `-O0` and `-O2`; each undefined case traps on
the line of its call, its location naming no library file, the
minimum's `abs` giving the minimum in defined mode; and the render starts
with `stdlib.h`'s, `string.h`'s and `errno.h`'s includes, holds no `__lib_`, no `__div`
and no definition of `abs`, compiles, and its `f` gives the defined
cases' results against glibc's own functions.
`tests/test_frontend.py::test_lib_units` checks the six functions and
`errno` marked and kept out of `libs`, nothing linked for a program that
names nothing, a program's JSON alike with a call of `abs` and without,
every `frontend/lib` unit's own names reserved and each definition with
its prototype, and four rejections. `test_std_headers_agree` checks
`EDOM`, `ERANGE`, `EILSEQ` and the three structs' sizes against glibc's
headers, and includes `string.h`.

C11 7.1.4p1 (a null pointer argument), 7.24.1p3, 7.24.4p1, 7.24.5.
`runStrSearch` (over `tests/locations/strsearch.c`) runs each string
search and compare function's defined cases in both modes against gcc
and clang at `-O0` and `-O2`; a read past an array traps `oobDeref`,
`memcmp`'s past two arrays differing in their first byte too, and an
unterminated set or needle whose answer comes before its end, and
a never-written byte `indetUse` at the program's call; a null argument
traps `nullArg` in detection mode whatever the size, `nullDeref` in
defined mode where the call reads, and nothing for a size of 0; the
render includes `string.h`, holds no `__lib_`, and compiles.
`tests/test_frontend.py::test_string_decls` checks the ten marked and
kept out of `libs`, `__lib_nonnull` in it, and four rejections.

C11 6.5p6, 7.24.1p2, 7.24.2.1 to 7.24.2.4, 7.24.3.1, 7.24.3.2, 7.24.6.1.
`runStrCopy` (over `tests/locations/strcopy.c`) runs each copying
function's defined cases in both modes against gcc and clang at `-O0` and
`-O2`, its result a hash of the destination's bytes: sizes of 0, 1 and
the whole array, `strncpy`'s padding and unterminated copy, `strncat`
shorter and longer than its source, `memmove` both ways over an overlap,
`memset` of 0, 255 and 300, a copied pointer dereferenced, an `int`
copied into allocated storage read as `int`. In Lean only, that copy
read as `short` traps `aliasViolation` in detection mode, a copied
uninitialized `int` traps `indetUse` where it is used, and a character
loop's copy and `memset` read as `short` do not trap. Each overlap traps
`overlap` in both modes on its line, a null argument `nullArg` in
detection mode, each pointer parameter of `memmove`, `strcat`, `strncat`,
`strcpy` and `strncpy` among them, and a store past the array or a read past the source
`oobDeref`. The fixture built under the oracle's gcc+ubsan+asan flags
reports `memcpy-param-overlap`, `strcpy-param-overlap`,
`strncpy-param-overlap`, `strcat-param-overlap` and
`strncat-param-overlap` for the five overlaps and nothing for a defined
case; the overlapping `memcpy` has a size known only at run time, since
gcc expands a small constant one inline where the sanitizer does not see
it. `tests/test_frontend.py::test_string_decls` checks the seven in
`libs` and a `memcpy` declaration without its 7.24.2.1 prototype
rejected.

C11 7.4p1, 7.4.1, 7.4.2, 7.11.1.1. `runCtype` (over
`tests/locations/chars.c`) runs each of the fourteen functions on `EOF`,
0, `'\t'`, `' '`, `'0'`, `'9'`, `'A'`, `'Z'`, `'a'`, `'z'`, `'_'`, 127
and 200, and `setlocale` of `"C"`, `"POSIX"`, `""`, a query, `"fr_FR"`,
category 99 and a query after a failed request, in both modes against gcc
and clang at `-O0` and `-O2`, the native runs with no locale variable;
`isalpha(-2)`, `toupper(-50)` and `isdigit(-128)` give glibc's table
result in defined mode and trap `ctypeArg` in detection mode on their
lines; `isalpha(256)` and `tolower(1000)` trap `ctypeArg` in detection
mode; a store through `setlocale`'s result traps `literalWrite`.
`tests/test_oracle.py::test_ctype_agrees` runs `tests/oracle/ctype_all.c`,
the fourteen on every value from -1 to 255, under gcc and clang against
glibc and under the semantics, one stdout and exit code;
`test_std_headers_agree` checks the `LC_` macros.

C11 7.22.1p1, 7.22.1.2, 7.22.1.4. `runStrto` (over
`tests/locations/strto.c`) runs `strtol` in bases 0, 2, 8, 10, 16 and 36,
the prefixes `0x`, `0X` and `0` and a lone `0x`, each leading whitespace
byte, `+` and `-`, an empty string and one with no digits, `LONG_MAX`,
`LONG_MIN` and one past each, `strtoul` of -1 and of a negative number
past `ULONG_MAX`, `strtoll` and `strtoull`, bases 1 and 37, a null
`endptr`, `errno` left as a call found it, and `atoi`, `atol` and `atoll`
in range, each a mix of the value, the end's offset and `errno`, in both
modes against gcc and clang at `-O0` and `-O2`; `atoi("99999999999")` and
`atoi("-2147483649")` give glibc's value in defined mode, natively too,
and trap `convRange` in detection mode on their lines; `atoi(0)` and
`strtol(0, 0, 10)` trap `nullArg` in detection mode and `nullDeref` in
defined mode, and `strtol` of an unterminated array `oobDeref`; a
`const char *` end passed as `(char **)&e` gets gcc's and clang's end
offsets in both modes with no trap.
`tests/test_frontend.py::test_lib_units` checks stdlib.c's fourteen
functions, `__lib_strto` among them, and ctype.c's, which its `isspace`
links.

The corpus's program-level programs `tokenize` (string.h's search and
compare functions), `num_parse` (the strto and ato families, `errno`,
`abs` and `div`), `char_class` (ctype.h and `setlocale`) and `buf_shift`
(the copying functions) call every function of this record in a DEFINED
vector, each agreeing with the five builds in both modes. `buf_shift`'s
two UB vectors, a `memcpy` between overlapping ranges and a `memcpy` of a
null pointer with a size of 0, are `memcpy-param-overlap` and
`invalid-null-argument` in `bench/baseline/buf_shift.ub.txt`;
`runDetectOracle` runs each program-level UB vector as `main` in
detection mode and requires `overlap` for the five `*-param-overlap`
labels and `nullArg` for `invalid-null-argument`.

## Consequences

The JSON AST schema is 24 and the semantics version 21. No step changes:
a library function in C runs as the program's own functions do, so no
`Step` constructor, `step?` arm or `step_iff` case is added for it, and
its traps are the core's. Every program including `stdlib.h` gains the
three result structs in its JSON. Until the four corpus programs above,
no corpus program called a function in C, so every earlier baseline,
differential result and translation-validation count is unchanged. A later function written in C is a definition in a
`frontend/lib` unit, a `_LIB_C` row and a prototype; one that needs
another library name links its unit by naming it.

## Alternatives considered

The decision record's two: all of it in Lean, which loses the exact
traps the read-only functions get from the semantics for free and goes
against writing the library in C where possible; and `qsort`, `bsearch`,
`rand` and `getenv`, needed by no program in scope. The library compiled
once to a JSON document that Lean links at build time: it would keep the
front end's link step out of every run, but it needs a second linker in
Lean, beside the front end's, with its own renames and tag merging, and
the program's names could clash with the library's there. Every function
a Lean model: each would need its own step and proof, and its traps
written by hand rather than found by the semantics.

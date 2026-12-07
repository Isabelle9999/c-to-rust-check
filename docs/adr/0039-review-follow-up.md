# 0039 Review follow-up

Status: accepted, 2026-12-07; changes 0035's streams' representation and
library declarations, adds the trap `arrayArg` and widens `nullArg` to
the library functions modeled in Lean, and records the open findings of
the reviews of 0034 to 0038 closed

## Context

The reviews of the linkage, program-entry, formatted-io, libc-strings and
test-vectors milestones left two medium findings and 25 low ones open.
A decision record settles each: the reviewer's recommended fix, applied
as written unless the record says otherwise, each fix with a test that
fails without it except a text-only one. One medium finding is the cost
of the streams: `IOState.put` appended a write to everything written so
far, copying it, and a read walked stdin from its start to the shared
position, so a run's time grew with the square of its input and output.
Runs of many generated inputs that print come next.

## Decision

- **Streams** (record finding 1). `IOState` keeps Lists, so every proof
  keeps its shape. `stdin` holds the unread bytes, with no position: a
  read takes from its head and `fgets`, `scanf` and `fscanf` drop the
  bytes they consume. `outRev` and `errRev` hold the bytes written,
  newest first, and a write puts its bytes reversed on the front.
  `IOState.out` and `IOState.err` are their reversals, the bytes in
  order, so every reader of the trace is unchanged. `put_extends` is
  reproved by `List.reverse_append`; `next_extends`, `ioCall_extends` and
  `out_extends` keep their statements and axiom guards. No `Step`
  constructor, `step?` arm or `step_iff` case changes.
- **A library function declared with `()`** (record finding 11). Such a
  declaration gives no parameter types and is compatible with the
  prototype when its result type is the prototype's (6.7.6.3p15), so
  `int getchar();`, with `stdio.h` or without it, declares `getchar` as
  gcc and clang accept it; its calls are still checked and converted by
  the library's prototype. Another result type is `RejectUnsupported(<name>
  not its <clause> prototype)` as before, and so is `()` for a function
  with parameters: `void *malloc();` is compatible too, but clang under
  the oracle's `-Werror` rejects it after the prototype
  (`-Wdeprecated-non-prototype`), and `int printf();` is not compatible,
  its prototype having an ellipsis, so `getchar` is the one function
  this accepts.
- **The headers' parameter names** (record finding 11). No function the
  repo's headers declare names a parameter: `stdlib.h`'s `exit` was the
  one that did, and a program's `#define status` broke it.
- **The program-entry review's text** (record findings 8 to 11): a test
  with negative characters, README's `--report` sentence, §4's
  `exitStatus`, the `runEntry` count, `bench/README.md`'s perf-row
  command, no standard body named in `docs/cli.md`, and program-entry's
  own choices and differential counts recorded in ADR 0035.
- **Library argument traps** (record findings 2, 11's citation, 17 and
  18). An access a Lean-modeled library function makes through one of
  its pointer arguments, the copying functions' (`heapCall`) and 7.21's
  (`ioCall`: a string read by `strAt` or `strUpTo`, a store by
  `storeChars`, `storeBytes`, `loadBytes`, `fgets`' check of its
  destination, `printfOut`'s format and `%s` reads, `scanCall`'s
  stores), traps through one helper, `argTrap`, applied where those
  calls are made: in detection mode `nullDeref` becomes `nullArg` (J.2
  108) and `oobDeref` the new trap `arrayArg` (J.2 109), the cause being
  an invalid argument to a library function (7.1.4p1), not a unary `*`
  or pointer arithmetic the program does not contain. In defined mode
  each stays the access's own trap, and `deadDeref`, `indetUse`,
  `constWrite` and `literalWrite` stay as they are in both modes. The
  functions written in C keep their reads' own traps at the program's
  call, their null checks `__lib_nonnull`'s. `Step`, `step?` and
  `step_iff` share `heapCall` and `ioCall`, so no constructor changes and
  `ioCall_extends` keeps its tactic.
- **The library's checks tested** (record finding 2): ten null cases in
  `tests/locations/strsearch.c` and ten ctype cases in
  `tests/locations/chars.c`, added before `return -2;`.
- **`&errno`** (record finding 18): validation's names of objects with a
  constant address are the program's statics', not the library's, so
  `static int *ep = &errno;` is `NotConstantInit` (7.5p2, 6.6p9).
- Decided in the planning of this milestone:
  - stdio in linear time: the recommended fix as written, Lists kept,
    `stdin` the unread bytes, output stored newest first with
    `IOState.out` and `err` as reversals, `put_extends` reproved; before
    and after timings recorded, no timing gate.
  - Round 4's fixes 2 to 7 as written: `int getchar();` accepted as gcc
    and clang accept it, and the repo's headers name no parameter a
    program's macro can break.

## Grounds

C11 5.1.2.3p6, 6.6p9, 6.7.6.3p15, 6.7.9p4, 7.1.3, 7.1.4p1, 7.5p2,
7.21.6, 7.21.7, 7.24.

Times of `lake exe crun <dir> main --outcome <file> --fuel 100000000`, on
one machine, before and after the change: `p9` calls `putchar('x')` n
times, `p10` the same loop calling a function of its own, `p11` counts
`getchar` calls until `EOF` on n bytes of stdin.

| run | n | before | after |
|---|---|---|---|
| `p9` | 10000 | 1.8 s | 0.6 s |
| `p9` | 40000 | 16.3 s | 0.8 s |
| `p9` | 160000 | 324.2 s | 1.8 s |
| `p10` | 160000 | 2.7 s | 2.6 s |
| `p11` | 40000 | 5.3 s | 1.2 s |
| `p11` | 160000 | 68.4 s | 3.2 s |

The step counts are the same before and after (800211 for `p9` at
160000, 1280010 for `p11` at 160000).

`runEntry` (`tests/GoldenTests.lean`) runs `negchar`, `putchar(-191)`,
`fputc(-200, stderr)` and `putc(-158, stdout)`, in both modes and against
gcc and clang at `-O0` and `-O2`: stdout `Ab`, stderr `8`, status 219.
Converting the character as `(toInt c).toNat % 256`, which writes a null
for a negative one, fails it. `tests/test_frontend.py::test_lib_noproto_decl` exports `int
getchar();` with `stdio.h` and without it, `getchar` in `libs` and its
call not through a declaration without a prototype, and rejects `long
getchar();` and `int putchar();`; `::test_headers_name_no_parameters` parses every header of
`frontend/include` as the front end preprocesses it and finds no named
parameter, and exports a program defining `status` as a macro before
`stdlib.h`. Each fails with the old code.

`arrayArg` is J.2's entry 109, counted as ADR 0018 counts: "The
pointer passed to a library function array parameter does not have a
value such that all address computations and object accesses are valid
(7.1.4)." It is the bullet after 108, `nullArg`'s and `badStream`'s
(an argument to a library function with an invalid value, 7.1.4), and
four before 113, `ctypeArg`'s: 110 and 111 assert's (7.2), 112 the
pragmas' (7.3.4, 7.6.1, 7.12.2), the order ADR 0037 used to count 113.
It is recalled from the list's order, not read from the C11 text, which
was not reachable here, as 100, 113 and 153 were.

`runStrSearch` runs the ten new null cases, `strchr`, `strrchr`, both of
`strspn`'s and `strcspn`'s, and the second of `strcmp`'s, `strncmp`'s and
`memcmp`'s and the first of `strstr`'s, each null known only at run time:
`nullArg` in detection mode, `nullDeref` in defined mode, or 0 for
`strncmp` and `memcmp` with a size of 0. `runCtype` runs `isalnum`,
`isblank`, `iscntrl`, `isgraph`, `islower`, `isprint`, `ispunct`,
`isspace`, `isupper` and `isxdigit` of 256: `ctypeArg` in detection mode
and 0 in defined mode. Removing any one of the twenty `__lib_nonnull` and
`__lib_ctype` calls these reach from `frontend/lib/string.c` or
`ctype.c` fails `lake test`. `runIo`, `runPrintf`, `runScanf` and
`runStrCopy` give each undefined case's detection-mode trap, `nullArg`
or `arrayArg` where the cause is an invalid argument, and its defined
mode trap, the access's; `runUbTable` checks the new row of §5.5; the
corpus's detection oracle allows `arrayArg` for `heap-buffer-overflow`.
`runLibLink` rejects `static int *ep = &errno;` with `NotConstantInit`
for `ep`; with `sn` built from every static it is accepted.

## Consequences

The streams change no result: every trace, status and step count is
the one before, and the lean differential agrees on every program. The
semantics version is 22 for the argument traps: a detection-mode run of
a Lean-modeled library function given a null or too short argument
reports `nullArg` or `arrayArg`, J.2 108 or 109 and clause 7.1.4, where
it reported `nullDeref` or `oobDeref`, J.2 43 or 47; defined mode, every
defined result and every program written in C are unchanged. A program
taking `&errno` in a static's initializer, accepted before, is rejected.
In `bench/battery01/results.md`, `017_signed_length_confusion`'s
`test01` and `test08`, an `fgets` past its array, now report `arrayArg`
and J.2 109, the only rows that change.
`IOState`'s fields are now `stdin`, `outRev` and `errRev`; code that
built one with `out` or `err` builds it with their reversals. A program
declaring a library function with `()` and its result type, rejected
before, runs.

## Alternatives considered

Arrays or `ByteArray` for the streams: constant-time append and indexing,
but every framing lemma over the trace would be restated over another
type, where a reversed List keeps them. A position kept beside stdin with
an Array for it: the reads would be constant time, but the footprint and
the proofs that read stdin would need the position too. A timing test:
too flaky on a shared machine to gate.

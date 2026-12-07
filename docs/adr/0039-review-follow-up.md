# 0039 Review follow-up

Status: accepted, 2026-12-07; changes 0035's streams' representation and
library declarations, and records the open findings of the reviews of
0034 to 0038 closed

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
- Decided in the planning of this milestone:
  - stdio in linear time: the recommended fix as written, Lists kept,
    `stdin` the unread bytes, output stored newest first with
    `IOState.out` and `err` as reversals, `put_extends` reproved; before
    and after timings recorded, no timing gate.
  - Round 4's fixes 2 to 7 as written: `int getchar();` accepted as gcc
    and clang accept it, and the repo's headers name no parameter a
    program's macro can break.

## Grounds

C11 5.1.2.3p6, 6.7.6.3p15, 7.1.3, 7.21.7.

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

## Consequences

The semantics' results are unchanged: every trace, status and step count
is the one before, and the lean differential agrees on every program.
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

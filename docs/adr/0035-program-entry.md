# 0035 Program entry

Status: accepted, 2026-11-24; extends 0030's library calls to 7.21.7's
character input and output and 7.22.4.4's `exit`, 0034's preprocessor to
the repo's own standard headers, and 0018's counting of traps to
`badStream`

## Context

A run was one call of one function on arguments the runner parsed, and
its result was that function's value. A command-line program is not that:
it starts at `main` with its arguments as strings, reads stdin, writes
stdout and stderr, and ends with an exit status, by a return from `main`
or by `exit` from any depth. A migration test suite gives each case as
the arguments and stdin to run it on and the stdout, stderr and exit code
it must give, and the Rust translation is checked against the same three.
The front end rejected `#include <...>`, so a program could not name
`stdio.h`, and the only library calls were 7.22.3's four.

C11 5.1.2.3p6 makes the data written to files at program termination, and
the dynamics of interactive devices, the observable behavior; with the
exit status (5.1.2.2.3, 7.22.4.4p5) it is what a native build and a
translation can be compared on. The semantics had no notion of it.

## Decision

- **Entry** (5.1.2.2.1). `main` is `int main(void)`, `int main()`, or
  `int main(int argc, char *argv[])` and its equivalents (`char **argv`,
  typedef names, a top-level qualifier on a parameter); `validate` rejects
  any other function named `main` (`BadMain`). `argc` is the number of
  strings, and `argv[argc]` a null pointer. Each `argv[i]` is a modifiable
  `char` array holding its string and a null, and the `argv` array itself
  is modifiable (p2); all are ordinary blocks placed before the run
  (`placeStrings`), alive for all of it, so the bounds and lifetime traps
  apply to them as to any object.
- **`argv[0]` is `./driver`** in every run: the semantics' (`mainArgs`),
  each native build's, run as `./driver` from its build directory, and the
  vector runner's. `argv[1]` on are the vector's `argv`, as UTF-8.
- **Termination.** A return from the first call of `main` is `exit` with
  its value (5.1.2.2.3). Reaching `main`'s closing `}` returns 0 from
  every call of `main`, the first or a recursive one: the elaborator ends
  `main`'s body with `return 0;`, as gcc and clang do, so the transitions
  are unchanged. Only a return from the first call ends the run; a later
  call of `main` returns to its caller as any call does. `exit(status)` ends the
  run from any call depth (7.22.4.4) as the outcome `Outcome.exit`, and the
  runner's `RunResult.exited`, distinct from a trap, fuel, the memory
  limit and validation failure. The status is kept as given;
  `exitStatus` reads it, or `main`'s return value, or 0, and the exit
  code compared with the native builds and the vectors is `status & 255`,
  the exit code a native run's parent sees. `EXIT_SUCCESS` is 0 and `EXIT_FAILURE` 1, as
  in glibc. `abort`, `atexit`, `_Exit` and `quick_exit` are not declared,
  so a call of one is rejected as undeclared.
- **Observable behavior** (5.1.2.3p6). The bytes written to stdout, the
  bytes written to stderr, each in order, and the exit status. stdin is a
  byte string given when the run starts and consumed by reads, every read
  at one shared position. `Config.io` (`IOState`) carries all of it,
  stdin as its unread bytes and each output newest byte first, so a read
  or a write takes time in the bytes it moves (ADR 0039), and
  every I/O call is a step, `Step`, `step?` and `step_iff` together.
  Output is recorded when the call writes it: buffering is not modeled. A
  trapped run reports the trap and the output before it, since no trap
  writes output. `out_extends` proves no step removes output.
- **The repo's standard headers.** `frontend/include` holds `stdio.h`,
  `stdlib.h`, `stddef.h`, `limits.h`, `stdbool.h` and `stdint.h`, written
  for this repo (MIT), nothing copied from any C library, and passed to
  the preprocessor with `-isystem frontend/include`. `stdio.h` has `FILE`
  as an incomplete struct type, `stdin`, `stdout`, `stderr` (objects, and
  macros naming themselves, as 7.21.1p3 lists them), `EOF`, `NULL`,
  `size_t` and the functions below; `stdlib.h` has `exit`,
  `EXIT_SUCCESS`, `EXIT_FAILURE`, `NULL`, `size_t` and 7.22.3's four
  functions with their prototypes, so a program that declares those itself
  stays valid (6.7p3); the other four have types and macros only, and
  `stddef.h`'s `offsetof` (7.19p3) is the front end's own: it reads the
  type and the designator, and the importer folds them to the offset from
  the layout, an integer constant of type `size_t`, as `sizeof`'s. Every
  macro value and type is glibc's on x86-64. `stdint.h` has the
  `SIG_ATOMIC_*` and `WINT_*` limits, which 7.20.3 requires though no
  repo header declares `sig_atomic_t` or `wint_t`. A header declares only what
  the semantics provides, so a call of anything else is the front end's
  rejection of an undeclared name. Under `-isystem` gcc splits a line
  around a header's macro, and after the last `#include`, with line
  markers; the front end reads such a line as its pieces, so a literal or
  a designator on it is read, and only a line gcc's output holds twice
  otherwise, a header included twice without a guard, is rejected.
- **The functions.** `putchar`, `puts`, `fputs`, `fputc` and `putc` (to
  stdout or stderr), `getchar`, `getc` and `fgetc` on stdin, `fgets` on
  stdin, and `exit`, each checked and converted by its prototype. Their
  results follow 7.21.7: `getchar` returns the byte as `unsigned char`
  converted to `int`, or `EOF` at the end; `fgets(s, n, stdin)` reads at
  most `n - 1` bytes, stops after a newline, stores a null, and returns a
  null pointer when the end comes before any byte (7.21.7.2). Where C
  leaves a result to the implementation, it is glibc's: `puts` returns the
  length plus one, at most `INT_MAX`, and `fputs` 1; a write to stdin or a
  read from stdout or stderr returns `EOF` (a null pointer for `fgets`),
  except `fputs` of an empty string to stdin, which writes all of it and
  returns 1;
  `fgets` with `n <= 0` returns a null pointer and with `n == 1` stores
  the null alone. A store past the array is the existing bounds trap, and
  a string is read as `unsigned char` loads (7.24.1p3), with their traps.
  `fgets`'s `s` must point at a byte of a live, modifiable array before
  anything returns, stored to or not (7.1.4p1), so a null, dead, one-past
  or read-only `s` traps its store's trap even when nothing is read.
- **`badStream`.** A stream argument that is not one of the three, a null
  pointer included, is undefined (7.1.4p1, J.2 108) and traps
  `badStream` in both modes, before the rest of the call except `fputs`'s
  string, which glibc reads first. Each stream the program declares has a
  read-only block of one byte (`Config.files`), and a stream is a pointer
  to one at its own address; `files_unchanged` proves no step changes the
  table.
- **Incomplete struct types** (6.2.5p22, 6.7.2.3p8). A tag the program
  never defines, `FILE`'s `struct __file` among them, may be pointed to;
  an object, element, member or parameter of it, a dereference, pointer
  arithmetic, an index and `sizeof` through a pointer to it are rejected.
- **Program-level corpus.** A directory in `bench/corpus` holding
  `main.c`, with any other `.c` and `.h` files, is a program, beside the
  function-level `prog.c` ones, in the one list. Its inputs are
  `vectors/*.json`, each exactly `argv` and `stdin`, inputs only; the
  expected outputs come from its baseline, which the generator makes by
  running the five builds on each vector and comparing stdout, stderr and
  the exit code with the existing classes, DEFINED when all five agree.
  `bench/baseline/oracle-env.json` is unchanged. The Lean runner must match
  every DEFINED vector. The programs are written as command-line tools
  are, each freeing what it allocates.
- **`crun`'s program mode.** `crun <file|dir> main --outcome <file>
  [options] <argv>...` runs `main` on the arguments after its options and
  the bytes of `--stdin <file>`, and keeps the program and the run apart
  (CLAUDE.md: outcomes are never conflated). Its stdout and stderr are the
  program's bytes alone, and its exit code is `status & 255` only when the
  program exited. Everything else goes to the outcome file, a channel the
  program cannot write: one JSON object, `"outcome": "exit"` with
  `status`, `rc` and `steps` and the order and leak notes, a trap's or a
  limit's object, or `"outcome": "rejected"` with the front end's or the
  pipeline's message. A run that does not exit exits as a function run
  does (5 to 8, 1 to 4 for a rejection), codes a program's `exit` gives
  too, so only the outcome file tells them apart; `--outcome` is
  required, and `--steps` and `--report`, which would write to the
  program's streams, are refused.
- **Translation validation.** The elaborated render includes the real
  `stdio.h` and `stdlib.h` for the library names it uses, `stdlib.h` for
  an allocation function or `exit`, and prints none of the repo headers'
  declarations, `FILE` included, so it compiles and links against glibc.
- **The program mode's choices**, made when it was written and recorded
  here after review: `main` needs `--outcome`, the only channel the
  program cannot write; `--steps` and `--report` are refused in main
  mode, as they would write to the program's streams; and `max_align_t`
  is not added to `stddef.h`, for the reason under Consequences. The lean
  differential at program-entry's head: 99 agree, 0 divergent.

## Grounds

C11 5.1.2.2.1 (program startup), 5.1.2.2.3 (program termination),
5.1.2.3p6 (observable behavior), 6.2.5p22 and 6.7.2.3p8 (incomplete
types), 7.1.4p1 (use of library functions), 7.21.1p3, 7.21.7, 7.22.4.4,
7.24.1p3, and J.2's entry 108.

`runStdDecls` reads the repo's headers, finds each 7.21.7 call checked and
converted by its prototype (`putchar`'s `char` argument cast to `int`), the
three streams numbered, `FILE` usable only through a pointer and the
rejections of every other use, and compiles the render, which includes the
real headers and not `__file`, with gcc. `runIo` runs
`tests/locations/stdio.c`: f(0) to f(11) and f(18), each defined case fed
its stdin, give gcc's and clang's result, stdout and stderr at `-O0` and
`-O2`, in both modes, and so glibc's own results for `puts`, `fputs`, a
write to stdin, an empty string to it and a read from stdout; f(12) to f(17), a pointer that is not a
stream, a null stream, a null string, a string without a null, a line
past its array and a never-written string, trap `badStream`, `nullDeref`,
`oobDeref` and `indetUse` on their lines with the output before them, and
f(19) to f(22), `fgets` at the end of stdin or with `n == 0` into a null,
a literal and one past an array, trap `nullDeref`, `literalWrite` and
`oobDeref`. `tests/crun_test.sh` tells a program that exits 261, exit
code 5, from one that traps, exit code 5 too, by the outcome file, the
trapping one's stderr its own line alone.
`runEntry` runs thirteen programs, `exit` from a nested call, a status of
300, `EXIT_FAILURE`, a return, the closing brace, `int main()`, `argv`
read, written and swapped, a block left at `exit`, a typedef'd `argv`, a
literal on the line after the headers, a usage message on a line with
their macros, a recursive call reaching the closing brace and negative
characters written as `unsigned char`, in both modes and against gcc and clang at `-O0` and `-O2`
run as `./driver`; `argv[2][3]` past a null traps `oobDeref`, and five
other forms of `main` are `BadMain`. Two `putchar` calls with no order
between them (gcc writes `ba`, clang `ab`) are an order note, as is a
call whose `fgets` stores what the expression reads beside it (gcc 219,
clang 194), and calls on two streams are none.
`tests/test_frontend.py::test_split_lines` reads the lines gcc splits and
still rejects a header included twice without a guard. `runPrograms` runs every DEFINED vector of every
program-level program in both modes against its baseline, with no trap
and no leak in detection mode. The corpus's `arg_check`, `exit_nested`,
`line_filter` and `status_wrap`, ten vectors each, are at zero divergence
against the five builds. `tests/test_oracle.py::test_std_headers_agree`
compiles `tests/oracle/std_headers.c`, every macro's value, size and
signedness and every type's size and signedness of the six headers, and
`offsetof`'s values, with
gcc and clang against glibc's headers, and runs it under the semantics
against the repo's: one stdout and exit code.

## Consequences

Semantics version 19. The JSON AST schema is 22: a static's `stream`, and
`libs` naming 7.21.7's functions and `exit`. `Config` gains `io` and
`files`, `Outcome` `exit`, `RunResult` `exited`, `Obs` `io`, `Trap`
`badStream`, and `ValidationError` `BadMain`; `initConfig` takes stdin. A
program that includes no header and names no stream starts and runs as
before. The deviation table gains the `badStream` row.

Buffering is not modeled. It is observable only when a process ends
without flushing (a signal, `_exit`), which a program of the fragment
reaches only through undefined behavior, whose output is never compared,
and stdout and stderr are compared apart, so their interleaving, which
buffering changes, is not observed.

The order of output across calls whose order C leaves unspecified
(`f() + g()`, both printing) is an order note (§5.7 of
`docs/semantics.md`), as a migration suite's expected output comes from
one native build and the note explains a divergence from it. An I/O
call's footprint is a write of its stream, a byte below every block at 1
(stdin, whose position every read shares), 2 (stdout) or 3 (stderr), and
`fgets`'s the bytes it stores too; `exit` has none. Two calls on two
streams are not noted: stdout and stderr are compared apart.

A program that defines or declares a name the real headers declare and
the repo's do not, with a type of its own (`int div(int, int)` beside
`stdlib.h`, `int remove(int)` beside `stdio.h`), is accepted, but its
render does not compile against glibc's headers, so it cannot be
translation-validated.

`stddef.h` has no `max_align_t`: glibc's x86-64 one is aligned to 16, by
a `long double` member, and the fragment has no type aligned to more
than 8 (no floating types, no `_Alignas`), so no definition would agree.
A program naming it is rejected (`RejectUnsupported(ParseError)`). An
enumerator's value is read before any struct, so `offsetof` in one is
rejected as of an incomplete type.

Environment variables are not supported: `getenv` is not declared, and a
vector with `env` is reported as not supported.

Amended 2026-12-07 (ADR 0039): an invalid pointer argument to a 7.21.7
function, `puts`'s or `fputs`' string or `fgets`' destination, is
`nullArg` when null and `arrayArg` when the access passes its array
(J.2 108, 109; 7.1.4p1) in detection mode, and its access's trap
(`nullDeref`, `oobDeref`) in defined mode; a dead one is `deadDeref`, a
never-written byte `indetUse` and a literal `literalWrite` in both
modes.

## Alternatives considered

Preprocessing against glibc's own headers: pycparser cannot parse their
extensions (`__attribute__`, `__asm__`, `__extension__`, `_Float128`),
and defining those away would tie the parse to one glibc's text. Modeling
stdio buffering: it is not observable for a program the fragment defines.
Environment variables: no case of the migration suite sets `env`. The
trace as a field of every `RunResult`: `run` and its theorems, and every
function-level result, would change for data only a program run reads;
`runObs` already returns the final configuration's observations, and
`out_extends` makes the final trace the run's. A return from `main` as a
step to `exit`: the run's last return already ends it with the value, a
step would special-case the entry function in `Step`, `step?` and
`step_iff`, and `exitStatus` reads the same status after the run. JSON in
the baseline line: one value has several JSON spellings (key order,
escapes), and the gates compare lines byte for byte, so the line is
`rc=<n>;out=<bytes>;err=<bytes>` with one escape for each byte.

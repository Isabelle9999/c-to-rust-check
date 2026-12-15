# 0039 Review follow-up

Status: accepted, 2026-12-07; changes 0035's streams' representation and
library declarations, adds the trap `arrayArg`, for every library
function, and widens `nullArg` to the library functions modeled in
Lean, bounds printf's widths and each call's output by the object limit, gives its length past `INT_MAX` as glibc does, adds the
document's `names` (schema 25) so messages name the source's names,
gives the front end and `crun` `-I <dir>`, fetches Battery 01 by its
commit, and records the open findings of
the reviews of 0034 to 0038 closed

## Context

The reviews of the linkage, program-entry, formatted-io, libc-strings and
test-vectors milestones left two medium findings and 25 low ones open.
Each is settled below with its reason, each fix with a test that fails
without it except a text-only one. One medium finding is the cost
of the streams: `IOState.put` appended a write to everything written so
far, copying it, and a read walked stdin from its start to the shared
position, so a run's time grew with the square of its input and output.
Runs of many generated inputs that print come next.

## Decision

- **Streams**. `IOState` keeps Lists, so every proof
  keeps its shape. `stdin` holds the unread bytes, with no position: a
  read takes from its head and `fgets`, `scanf` and `fscanf` drop the
  bytes they consume. `outRev` and `errRev` hold the bytes written,
  newest first, and a write puts its bytes reversed on the front.
  `IOState.out` and `IOState.err` are their reversals, the bytes in
  order, so every reader of the trace is unchanged. `put_extends` is
  reproved by `List.reverse_append`; `next_extends`, `ioCall_extends` and
  `out_extends` keep their statements and axiom guards. No `Step`
  constructor, `step?` arm or `step_iff` case changes. The timings
  before and after are in Grounds; no test gates on time (Alternatives).
- **A library function declared with `()`**. Such a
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
  this accepts. The reason: a program gcc and clang build under the
  oracle's flags is not rejected for a declaration they accept.
- **The headers' parameter names**. No function the
  repo's headers declare names a parameter: `stdlib.h`'s `exit` was the
  one that did, and a program's `#define status` broke it, where the
  real header builds.
- **The program-entry review's text**: a test
  with negative characters, README's `--report` sentence, §4's
  `exitStatus`, the `runEntry` count, `bench/README.md`'s perf-row
  command, no standard body named in `docs/cli.md`, and program-entry's
  own choices and differential counts recorded in ADR 0035.
- **Library argument traps**. An access a Lean-modeled library function makes through one of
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
  `constWrite` and `literalWrite` stay as they are in both modes. `Step`,
  `step?` and `step_iff` share `heapCall` and `ioCall`, so no
  constructor changes and `ioCall_extends` keeps its tactic.
  The functions written in C (`frontend/lib`) read through their
  arguments by the program's own steps, so the runner relabels: a trap
  raised while the innermost frames are library calls (`libLoc` set) is
  `libTrap`'s (`CSemantics/Run.lean`), an `oobDeref` through `argTrap`,
  `arrayArg` in detection mode, and every other trap as it is. One
  cause, a read past an argument's array, then has one J.2 entry,
  where `strlen` past its array gave 47 and `strcpy` past its array 109.
  A `nullDeref` there is left as it is, so a null argument is `nullArg`
  only by `__lib_nonnull`, and the tests of those checks still fail when
  one is removed. The relabel is in `run` and `runObs`, after `step?`,
  so `Step`, `step?` and `step_iff` are unchanged; `run_halt_stable` and
  `runObs_run` keep their statements.
- **The library's checks tested**: ten null cases in
  `tests/locations/strsearch.c` and ten ctype cases in
  `tests/locations/chars.c`, added before `return -2;` so that no
  existing case's line moves.
- **`&errno`**: validation's names of objects with a
  constant address are the program's statics', not the library's, so
  `static int *ep = &errno;` is `NotConstantInit` (7.5p2, 6.6p9).
- **The formatted-io review's lows**.
  - `sizeof` in a static's initializer is folded in a typing context
    with the program's string literals, as every other context has them,
    so `static int k = sizeof(printf("%d\n", 1));` is 4, where
    `checkFormat` found no literal and the static was a
    `ConversionMismatch`.
  - A `void` argument after a format is `IncompleteType` (6.3.2.2p1,
    6.5.2.2p4), by a check in `checkFormat`, as gcc and clang reject it;
    it ran before.
  - scanf's hex prefix under a width and `%%`'s white-space skip get
    cases 31 and 32 of `tests/locations/scanf.c`.
  - A width, or a precision of `d i u o x X`, past `maxObj` (16 MiB)
    ends the call with `outOfMemory` before its bytes are built, nothing
    written or stored, where a `*` or literal width up to `INT_MAX` built
    a list that long. `printfOut`'s error is an `Outcome`, a trap or the
    limit, and `ioCall`'s block is in `Except Outcome`, its traps lifted
    by `.trapped`. A `%s` precision builds no bytes and is not bounded.
  - The limit is per call too: `printfOut.go` counts the call's bytes as
    it forms them, each literal byte and each conversion's output, and
    the first that takes the count past `maxObj` ends the call with
    `outOfMemory`, nothing written or stored. A bound per conversion
    alone let `%16777216d` repeated build that many times 16 MiB before
    anything was written, and `%.16777216d` of -1 give 16777217 bytes.
    The count is checked after each conversion is formed, so a call
    holds at most 16 MiB and one conversion's bytes, which the
    conversion's own bound keeps near 16 MiB.
  - A length past `INT_MAX` gives -1, the bytes written or stored as they
    are, and stores 75, glibc's `EOVERFLOW` on x86-64, in `errno` where
    the program links `frontend/lib/errno.c` (`printfRes`), where it was
    clamped to `INT_MAX`. `ioCall` takes the configuration's statics as a
    new argument, passed alike by the three I/O constructor families of
    `Step`, by `step?` and in `step_iff`; `ioCall_extends` keeps its
    statement and axioms, its tactic now splitting the one block. C11
    makes such output undefined (J.2 163), so §5's deviation table gains
    a row: undefined, not trapped, glibc's -1 and `EOVERFLOW` given.
  - VERSIONS.md's 19 to 20 entry and ADR 0036's Consequences give the
    final state: schema 23, semantics version 20, `BadFormat`, `fmtArg`
    and `scanRange`, and the three corpus programs that call the seven.
  - The limit is checked after
    the conversion's argument is read, so that argument's own trap
    (`fmtArg`, `nullArg`) comes first, in the order of the reads; the
    `errno` store is a store to a declared `int`, through `store`, not an
    argument access, so it is not `argTrap`'s; `ioFoot` counts `errno`'s
    four bytes as written for a length past `INT_MAX`, so the order
    notes see it.
- **The linkage review's lows**.
  - Source names. The front end records each name it emits in place of a
    source name, `fresh`'s (internal functions and objects, hoisted block
    statics, tags, enumeration constants) and `_declare`'s (locals), and
    emits those the document uses as the optional top-level `names`
    object, emitted name to source name; schema 24 becomes 25, and
    `CProgram` gains `names`, read and written by `FromJson`. A renamed
    local avoids every name any unit mentions, and a renamed tag every
    such name too, where each avoided only its function's names or the
    tags, so no emitted name that differs from its source name is a
    source name anywhere in the program, and the map's replacement is
    exact. `srcNames`, beside `renderResult`, replaces each double-quoted
    emitted name in a message by its source name; `crun` applies it to
    `validate`'s and the type checker's messages, on stderr and in main's
    outcome file, and to the result line, so a program renaming an
    internal `h` and one renaming `v` give `Trap.argType "h"` and
    `ConflictingTypes "v"` where they gave `h_1` and `v_1`. The order
    notes name the calls unquoted, so `crun` maps each of their names
    through `names` itself, on stderr's `order-dependent:` lines, in
    `--report`'s `order` and in main's outcome file, where they named
    `h_1`.
  - The composite branches: `test_noproto_decls` gains two
    programs, a block's `int g();` under the file's `int g(int);` and
    under an outer block's, each with no `noproto` call.
  - `badCall`'s render: docs only. Reading `T (*)()` as a function type
    without a prototype would need the schema's function type to carry
    one, wider than this milestone; §5.19 and ADR 0034 say that the render
    cannot be read back and that translation validation does not cover a
    program with a mismatched call.
  - `sizeof`: a use of an undefined internal function in `sizeof`'s
    operand, which 6.9p3 allows, stays rejected, now listed as not
    supported in §5.19 and ADR 0034 rather than cited as 6.9p3's rule.
- **Header search and `-I`**. The front end
  preprocesses with no `-iquote`: gcc searches the including file's own
  directory first for a quote include, as the native builds do, so a
  nested header's `"t.h"` that only the unit's directory holds is
  rejected (`preprocessor: t.h: No such file or directory`, at the
  header's line) where `-iquote <the unit's directory>` found it and
  gcc and clang do not. `c_to_json.py` takes `-I <dir>` pairs before its
  units and passes each to gcc before `-isystem frontend/include`, for
  the program's units and not the library's in `frontend/lib`; `crun`
  takes `-I <dir>` among its options and passes them on. Battery 01's
  runner gives `crun` `-I` the test case's source directory, as a test
  case's native build passes its source directory with `-I`.
- **A variable length array under `sizeof`**. In an
  array length, a `sizeof e` whose operand's own type is a variable
  length array type, an array whose length, or an element array's,
  names anything but an enumeration constant (6.7.6.2p4), is evaluated
  (6.5.3.4p2), so its names count and the length is `RejectVLA`, where
  it was `RejectUnsupported(sizeof e in an array length)`. The operand's
  type is read from the type names in it (`_etype`,
  `frontend/c_to_json.py`): a cast's or compound literal's, through
  `*`, `[]`, a call, `&`, `+`, `-`, `?:`, the comma, increments and
  assignment; a declared object of a program the front end accepts has
  no variable length array in its type, so any other operand has none.
  A variable length array type elsewhere in the operand does not count:
  `sizeof((int (*)[n])p)` is a pointer's size and `sizeof(k +
  sizeof(int[n]))` evaluates neither, so both, constant lengths gcc and
  clang `-pedantic` accept at file scope, keep `sizeof e`'s reason,
  where a walk counting any array declarator in the operand gave them
  `RejectVLA`.
- **The battery runner**.
  - The second pass fraction counts only the passes of the vectors it
    divides by, those of the test cases neither rejected nor
    unsupported; it counted every pass.
  - A `rejected` outcome whose reason does not start `Reject`,
    `TypeError` or `ValidationError`, a front-end crash or one of
    `crun`'s own errors before the run, stops the runner, naming the
    vector and `not a rejection`, where it was counted as explained.
  - `\s`, `\S`, `\w` and `\W` stop the runner, their sets in the corpus's
    regex engine not Python's; no pattern at the pinned commit uses one.
  - The results give a third line, `test cases passing every non-UB
    vector: p/n`, n the test cases neither rejected nor unsupported with
    a vector not marked `has_ub`, p those whose every such vector passes.
  - `scripts/fetch_battery.sh` fetches the pinned commit itself: `git
    init`, `remote add origin`, `fetch --depth 1 --filter=blob:none
    origin <commit>`, `sparse-checkout set Public-Tests/B01_synthetic`
    and `checkout FETCH_HEAD`, the head still checked and a failure still
    removing the directory, so a moved tag changes nothing.
  - Repo text names the corpus's regex engine and its runner in another
    language, not the project behind either, and README says that one
    passing vector, an `atoi` out of `int`'s range, is undefined.

## Grounds

C11 4p2, 5.1.2.3p6, 6.3.2.2p1, 6.5.2.2p4, 6.6p9, 6.7.6.3p15, 6.7.9p4, 7.1.3, 7.1.4p1, 7.5p2,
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

`runFormats` runs `static int k = sizeof(printf("%d\n", 1));` to 4 and
rejects `printf("x%d\n", k, g())` with `void g(void)` as
`IncompleteType`; without `lits` in the static's context the first is a
`ConversionMismatch`, without the check the second runs. `runScanf` runs
case 31, `sscanf("0x5 0x5", "%1x%c %2i", ...)`, 3 with 5, 0 and `x`, and
case 32, `sscanf("  %7", "%%%d", ...)`, 1 with 7, gcc's and clang's
values at `-O0` and `-O2`; dropping `intItem`'s
`w1 ≥ 2` bound fails case 31 and dropping the white-space skip before
`%%` fails case 32. `runPrintf` runs case 23, a `*` width of 20000000 to
`printf`, and case 24, a precision of 20000000 on `%d` to `fprintf` on
stderr: each ends with `outOfMemory` on its line, nothing written, in
both modes; and so do case 25, `printf("%16777216d%16777216d", k, k)`,
and case 26, `printf("%.16777216d", -1)`, which without the count per
call wrote 33554432 and 16777217 bytes. No run builds 2^31 bytes in a test's time, so it calls
`printfRes` on the memory of a program naming `errno`: 2147483647 gives
itself with `errno` unchanged, 2147483648 gives -1 with `errno`'s bytes
75, 0, 0, 0. The output count is J.2's entry 163, counted as ADR 0036
counts 153 and 165: "The number of characters transmitted by a formatted
output function is greater than INT_MAX (7.21.6.1, 7.21.6.3, 7.21.6.8,
7.21.6.10)", the eleventh of the twelve bullets after 153 that ADR 0036
lists, before the assignment count's, 164, and `scanRange`'s 165;
recalled, as those were, not read from the C11 text. It names `printf`
and `fprintf`, not `sprintf` and `snprintf`, whose length past `INT_MAX`
C11 gives no `int` for (7.21.6.5p3, 7.21.6.6p3), undefined by omission
(4p2); the row covers both.

`runStrSearch` runs cases 69, 70 and 78 to 81, `strlen`, `memcmp`,
`strspn`, `strcspn` and `strstr` reading past an argument's array, to
`arrayArg` in detection mode and `oobDeref` in defined mode, each at the
program's call, and `runStrto` case 47, `strtol` of an unterminated
`char[2]`, likewise; without `libTrap` they give `oobDeref` in both
modes.

`tests/test_frontend.py::test_link_source_names` exports a
two-unit program, each unit with an internal `h`, with `names` mapping
`h_1` to `h`, a local hiding an outer
one with an entry, a program renaming nothing with no `names`, and a
local renamed beside another function's `x_1` as `x_2`, which was `x_1`
before. `tests/test_oracle.py::test_crun_source_names` runs that program's
`f 3` to `TRAP Trap.argType "h"` and rejects a block `extern long v;`
against another unit's `int v = 3;` with `ConflictingTypes "v"`, on
stderr and in main's outcome file; with `srcNames` the identity they
print `h_1`. `test_crun_order_source_names` runs two calls of such an
`h` in one expression: `order-dependent: h, h` on stderr and `["h",
"h"]` in `--report`'s and main's `order`, which named `h_1` before.
`test_noproto_decls` fails with the two composite branches
replaced by `proto`.

`tests/test_frontend.py::test_preprocess_rejects` rejects a unit's
`#include "sub/a.h"` whose `sub/a.h` includes `"t.h"`, present only in
the unit's directory, at `sub/a.h:1:10`; `test_include_dirs` rejects
`#include <local.h>` without `-I` and exports it with one;
`test_sizeof_vla_lengths` gives `char b[sizeof(*(int (*)[n])p)];`
`RejectVLA`, and keeps `sizeof((long)k)` and `sizeof(*(int (*)[E])p)`,
`E` an enumeration constant, at `sizeof e`'s reason; it gives
`sizeof((int (*)[n])p)`, `sizeof(k + sizeof(int[n]))` and
`sizeof(*(int (**)[n])p)` `sizeof e`'s reason, which were `RejectVLA`,
and an element `((int (*)[n])p)[0]`, an array of them `*(int
(*)[E][n])p` and a call's pointee `RejectVLA`.
`tests/test_oracle.py::test_fetch_battery_by_commit` runs the fetch
script through a `git` that logs its arguments: the five steps in order,
then `rev-parse HEAD`, and no `clone` and no tag;
`test_battery_not_rejection` stops on a test case with no `main`;
`test_battery_include_dir` passes a test case including `<local.h>` from
its source directory; `test_battery_vectors` gives `0/0 (n/a)` for the
second fraction of a test case with a passing and an `env` vector, where
it gave `1/0`; `test_battery_patterns` refuses the four classes;
`test_battery_outcomes` searches `\n$` in `e\n`, which `re.match` would
not find, and gives the test case line `2/5 (40.0%)`;
`test_battery_results` checks that line against the vector table.
`test_battery_explain`'s test case that fails to build now does so by
glibc's `__GLIBC__`, since a `stdio.h` in its source directory is the
front end's too under `-I`. Each of these tests fails with its fix
undone: `re.match` in `_matches`, the old numerator, a crash accepted,
`\s` allowed, no `-I` from the runner or the front end, `-iquote` back,
the `sizeof` operand always skipped, and a fetch by tag.

## Consequences

The streams change no result: every trace, status and step count is
the one before, and the lean differential agrees on every program. The
semantics version is 22 for the argument traps: a detection-mode run of
a Lean-modeled library function given a null or too short argument
reports `nullArg` or `arrayArg`, J.2 108 or 109 and clause 7.1.4, where
it reported `nullDeref` or `oobDeref`, J.2 43 or 47, and a library
function written in C reading past an argument's array reports
`arrayArg` where it reported `oobDeref`; defined mode and every defined
result are unchanged. A program
taking `&errno` in a static's initializer, accepted before, is rejected.
In `bench/battery01/results.md`, `017_signed_length_confusion`'s
`test01` and `test08`, an `fgets` past its array, now report `arrayArg`
and J.2 109, the only rows that change.
`IOState`'s fields are now `stdin`, `outRev` and `errRev`; code that
built one with `out` or `err` builds it with their reversals. A program
declaring a library function with `()` and its result type, rejected
before, runs. In the same version, a printf conversion whose width or
precision passes 16 MiB, or a call whose output passes 16 MiB, ends the
run at the memory limit, and a printf
length past `INT_MAX` is -1 with `errno` `EOVERFLOW`; no corpus program
reaches either, so no baseline or result changes. A `void` argument
after a format, accepted before, is rejected, and a static initialized to
`sizeof` of a printf call, rejected before, runs.
The JSON AST schema is 25: a document may carry `names`, and the
importer rejects 24. A message that named a renamed name names the
source's; no other output, result or step count changes. A local or tag
renamed beside a name another function or unit has may take a higher
`_k`; no corpus program has one, so every golden document changes only
in its schema version and its `names`.
A program whose nested header quotes a header only its unit's directory
holds, accepted before, is rejected, as gcc and clang reject it; one
whose `sizeof` in an array length has a variable length array type is
`RejectVLA`. `c_to_json.py` and `crun` take `-I <dir>`; without it
every output is the one before. In `bench/battery01/results.md` no row
changes, the regenerated file gaining only `test cases passing every
non-UB vector: 27/27 (100.0%)`, and `causes.json` stays empty.

## Alternatives considered

Arrays or `ByteArray` for the streams: constant-time append and indexing,
but every framing lemma over the trace would be restated over another
type, where a reversed List keeps them. A position kept beside stdin with
an Array for it: the reads would be constant time, but the footprint and
the proofs that read stdin would need the position too. A timing test:
too flaky on a shared machine to gate.

Docs only for the renamed names, saying that traps and `validate`'s
messages name the program-wide name: a message naming `h_1`, which the
source never contains, is the one place a user cannot find what it reports. A
source name carried on each renamed node: every `CExpr`, `CStmt` and
`Trap` holding a name would change, where one map read only by the
printer changes no semantics. Replacing quoted names without the front
end's guarantee: a source name like `x_1` would read as `x`.

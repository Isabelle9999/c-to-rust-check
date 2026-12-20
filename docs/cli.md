# crun — the Lean C-semantics runner CLI

`crun` runs a single entry function of a C file through the full pipeline
(front-end parse, validate, type-check, elaborate, run) and prints the
canonical result, or a located diagnostic. It is built by `lake build crun`
and run as `lake exe crun ...` from the repository root (it shells out to
`frontend/c_to_json.py` by a path relative to the current directory, exactly
as the other scripts in this repository do).

## Usage

```
lake exe crun <file.c|dir> <fn> [--fuel N] [--steps] [--detect] [--report] [--defined] [--stdin <file>] [-I <dir>]... [--] <arg>...
lake exe crun <file.c|dir> main --outcome <file> [--fuel N] [--detect] [--stdin <file>] [-I <dir>]... [--] <argv>...
```

The second form, the entry function `main`, is the program mode below.

- `<file.c|dir>` — a C source file, in the same supported fragment as
  `bench/corpus/` (see `docs/semantics.md` §1 and the type set in §5), or
  a directory: its `main.c`, else its `prog.c`, then its other `.c` files
  in name order, linked as one program; with neither, its `.c` files in
  name order. A directory with no `.c` file exits 1 naming it.
- `<fn>` — the name of the function to call: the name the front end
  emits, else the source's name when exactly one function has it, as a
  program's own `static int abs(int)`, emitted as `abs_1`, does.
- `<arg>...` — one decimal integer token per scalar parameter, in
  declaration order. A pointer-to-integer parameter followed by a scalar
  one takes an array, given as `<len> <elem0> <elem1> ...`: the length
  token, that many element tokens, and the trailing scalar length
  parameter bound to `<len>` without an extra token (the same convention
  as `bench/baseline/*.txt` and `LeanDiff.lean`). The elements, read as
  the pointer's element type, are placed in a block of their own, and the
  parameter gets the first one's address. Any other pointer parameter
  takes no token, so an entry function with one is an argument mismatch
  (exit 4).
- `--fuel N` — fuel passed to the runner (default `100000`).
- `--stdin <file>` — the run's stdin, the file's bytes (default empty).
- `-I <dir>` — an include directory, given to the front end, which passes
  it to the preprocessor before the repo's own headers, so a quote or
  `<name>` include finds a header there as a native build given `-I`
  does (`docs/semantics.md` §5.19); repeatable, searched in order.
  Without it a quote include is searched for only in the including
  file's directory.
- `--steps` — print `STEPS <n>` to stderr before the result, where `<n>` is
  the number of `step?` transitions taken. stdout is unaffected by this
  flag; it is what `scripts/bench_perf.sh` uses to build the performance
  baseline.
- `--detect` — detection mode (ADR 0017). Five things trap that the run
  otherwise lets through: signed overflow in `+`, `-`, `*` and unary `-`
  (`Trap.signedOverflow`); a signed `<<` of a negative value or with a
  result outside its type (`Trap.badLeftShift`); a pointer cast, or an
  integer cast to a pointer type, whose address is not aligned for that
  pointee (`Trap.misaligned`); a pointer cast to an integer type that
  cannot hold its address (`Trap.addrTruncated`); an access to an object
  through an lvalue type C11 6.5p7 does not allow for its effective type
  (`Trap.aliasViolation`). Without it the run
  wraps, keeps a misaligned pointer, truncates the address and reads or
  writes the bytes, as gcc and clang do. It also reports what a defined
  run leaves allocated (C11 7.22.3, `docs/semantics.md` §5.15): one
  `[file:line:col: ]leak: <n> bytes` line on stderr per block still
  allocated when the run ends, naming the call that made it, printed
  before the result. A leak is not undefined behavior, so this is a note
  and not a trap: stdout and the exit code are unchanged. Unsigned
  arithmetic that wraps is defined (C11 6.2.5p9) and common, so it gets no
  line here; `--report` lists where, as `wraps`.
- `--report` — print the run as one JSON object instead (ADR 0018), in
  detection mode. `outcome` is `defined` (with `result`, the line the run
  prints without the flag), `undefined` (with `trap`, its C11 Annex J.2
  entries `j2` and their `clauses`, `docs/semantics.md` §5.5, and `loc`),
  or `resource` (with `limit`, `fuel` or `memory`, and `loc`); every object
  has `steps`. A `defined` run whose result can depend on call order
  (below) also has `order`, a list of `{loc, calls}`, and one that leaves
  a block allocated also has `leaks`, a list of `{loc, bytes}`, one per
  block, in block order. One whose unsigned `+`, `-`, `*` or unary `-`
  wrapped also has `wraps`, a list of `file:line:col` strings, each
  statement once, in the order they first wrapped (`docs/semantics.md`
  §5.4); a shift, a conversion and the library's own code are not listed,
  and `--defined` lists none. Exit codes are as without the flag. A program
  rejected before the run is reported as in the table below, not as JSON.
- `--defined` — with `--report`, the run is in defined mode, as without
  `--detect`; the report's JSON is otherwise unchanged. Without
  `--report` it changes nothing; program mode, which has no `--report`,
  is in defined mode unless `--detect`. With `--detect` it exits 1 with
  `crun: --defined and --detect together`.
- `--` — ends the options and is not passed on: every token after it is an
  argument, so `crun d main --outcome o.json -- --fuel` runs `main` with
  `argv[1]` `--fuel`. Without it, `main`'s options end at its first
  argument.

A defined run whose result can depend on the order of a call and the rest
of its expression (C11 6.5.2.2p10, `docs/semantics.md` §5.7) prints, to
stderr before the result, `file:line:col: order-dependent: <calls>` once
per location and calls, each call by its source name, as `--report`'s
`order` names them; stdout and the exit code are unchanged.

## Pipeline and exit codes

| Step | On failure |
|---|---|
| 1. parse (`frontend/c_to_json.py`, then JSON deserialize) | exit **1**: the front-end's own `file:line:col: RejectXxx` message, or a deserialize error |
| 2. `validate` (surface form) | exit **3**: `ValidationError`, located when available |
| 3. type-check (`CSemantics.Types.typeOf` over every expression in the surface form) | exit **2**: `TypeError`, located when available |
| 4. `elabProg`, then `validate`, `checkConversions`, `checkCoreForm`, `checkStatics` (`CSemantics/Run.lean`'s `fullPipeline`; `validate` again is mechanically required — `ValidatedProgram`'s constructor is private to it, and the runner needs one built from the elaborated, core-form program; `checkConversions` runs before `checkCoreForm` so a construct the elaborator left unlowered is still elaborated, validated, and conversion-checked in full before being stopped; `checkStatics` sets up the objects with static storage once and rejects an initializer that traps, `docs/semantics.md` §5.8) | exit **3**: `ValidationError` |
| entry-function lookup / argument binding | exit **4**: no such function, or an argument/arity mismatch |
| 5. run (`step?`-bounded by fuel) | result-dependent, see below |

Run-phase outcomes, matching `CSemantics/Run.lean`'s `RunResult` and
`renderResult`:

| Outcome | stdout | exit code |
|---|---|---|
| `.done v` | the decimal value (or `DONE_VOID`, or `PTR <address>` for a pointer, or `{x = 1, y = 2}` for a struct, `docs/semantics.md` §5.3) | **0** |
| `.trapped t loc` | `[file:line:col: ]TRAP <constructor>` | **5** |
| `.outOfFuel loc` | `[file:line:col: ]OUTOFFUEL` | **6** |
| `.outOfMemory loc` | `[file:line:col: ]OUTOFMEMORY` | **8** — the allocator ran out of addresses, during the run or placing a static or an array argument before it (`docs/semantics.md` §5.2, §5.8) |
| `.stuck c` | `STUCK` | **7** — diagnostic only; never produced for a program the pipeline accepts (`run_not_stuck`, see `docs/semantics.md` §4) |

A function run's stdout and stderr also carry what the function writes
through `stdio.h`, before the result; an `exit` prints `EXIT <status>`.

## Program mode

`crun <file.c|dir> main --outcome <file> [--fuel N] [--detect] [--stdin
<file>] <argv>...` runs a program (C11 5.1.2.2, `docs/semantics.md`
§5.20). The options end at the first other token, which is `argv[1]`;
`argv[0]` is `./driver`, as the native builds run, and `argc` counts it.
stdin is the bytes of `--stdin <file>`, or empty.

The program and the run are kept apart:

- crun's stdout and stderr are the program's stdout and stderr, byte for
  byte, and nothing else: no result line, no `STEPS`, no notes.
- crun's exit code is the program's status `& 255`, as a native run's parent
  sees it (`exit(257)` exits 1), when the program exited: returned from
  `main`, reached its closing `}` (status 0) or called `exit`.
- the outcome file, which the program cannot write, gets the run as one
  JSON object on one line, written for every run past the options:

| `outcome` | Fields | Exit code |
|---|---|---|
| `exit` | `status` as given, `rc` (`status & 255`), `steps`, and `order`, `leaks` and `wraps` as under `--report` | `status & 255` |
| `undefined` | `trap`, `j2`, `clauses`, `loc`, `steps`, as under `--report` | **5** |
| `resource` | `limit` (`fuel` or `memory`), `loc`, `steps` | **6** or **8** |
| `stuck` | `steps` | **7** |
| `rejected` | `message`, the diagnostic a function run prints on stderr | **1** to **4**, as in the pipeline table |

A program's `exit` can give any code from 0 to 255, these among them, so
the exit code says what the program did only when the outcome file says
`exit`. Without `--outcome` nothing runs (exit 1, the message on
stderr), and `--steps` and `--report`, which would write to the program's
streams, are refused the same way; `--outcome` with any other entry
function is refused too. Detection mode is `--detect`, as for a function
run; its leak notes and its `wraps` go to the outcome file.

```
$ lake exe crun tests/locations/entry.c main --outcome out.json a bc
./driver          # stdout
a
bc
done              # stderr
$ echo $?
1
$ cat out.json
{"outcome":"exit","rc":1,"status":257,"steps":30}

$ lake exe crun tests/locations/main_mode.c main --outcome out.json
so far            # stderr, the program's own line
$ echo $?
5
$ cat out.json
{"clauses":["6.5.6"],"j2":[46],"loc":"main_mode.c:8:3","outcome":"undefined","steps":6,"trap":"ptrArithOOB"}
```

A location prefix (`file:line:col:` or `file:line:`) is included whenever
the diagnostic or trap carries one; `file` is the per-statement `loc`'s own
file when set, else the program's own file name (see `docs/semantics.md`
§8).

## Examples

```
$ lake exe crun bench/corpus/max2/prog.c max2 3 5
5
$ echo $?
0

$ lake exe crun bench/corpus/sum_array/prog.c sum_array 5 2 4 6 8 10
30

$ lake exe crun tests/locations/div_zero.c f 0
div_zero.c:3:5: TRAP Trap.divByZero
$ echo $?
5

$ lake exe crun bench/corpus/gcd/prog.c gcd 12 8 --steps
STEPS 19          # stderr
4                 # stdout
```

## Test

`tests/crun_test.sh` drives `crun` on three corpus programs (`max2`, `gcd`,
`popcount32`) and on the trapping fixture `tests/locations/div_zero.c`,
checking both stdout and exit code for each, and runs
`tests/locations/entry.c` and `tests/locations/main_mode.c` in program
mode, checking stdout, stderr, the exit code and the outcome file: a
program that exits 261 and one that traps both exit 5 and are told apart
by the outcome file.

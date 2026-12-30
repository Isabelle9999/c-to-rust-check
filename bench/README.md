# bench

This corpus is the seed set for differential validation of the semantics
against native execution. Five build variants compile each program; the oracle
compares outputs and classifies each input as DEFINED, UB, RESOURCE, or
DISAGREE. The Lean runner executes the elaborated core program, and its output
must match the oracle's output on every DEFINED input. Surface-form seeds
exercise the surface-to-core elaborator end to end. New programs are drawn
from public C to Rust migration test suites first (see
`docs/adr/0001-direction.md`).

## directory convention

`bench/corpus/<name>/prog.c` contains the target function(s) only — no `main`, no `#include <...>`. A program may be several files: `prog.c`, which holds the target, plus `.c` and `.h` files of its own in its directory. Its units are `prog.c`, then its other `.c` files in name order, all compiled together, and `prog.c` and the other units may `#include "x.h"` the program's own headers. The first line of every `prog.c` is a comment header:

```
/* tier | name | signature */
```

where `tier` is `core` or `surface`, `name` is the function name, and `signature` is the full C signature.

A program may instead be program-level: `bench/corpus/<name>/main.c`, which defines `main`, plus `.c` and `.h` files of its own, and its inputs `vectors/*.json`, each an object with exactly the keys `argv` (a list of strings, `argv[1]` on; `argv[0]` is `./driver`) and `stdin` (a string). A vector holds inputs only: the expected exit code, stdout and stderr come from the baseline. Its units are `main.c`, then its other `.c` files in name order. The first line of its `main.c` is the same header with `main` as the name and `int main(int argc, char *argv[])` (or `int main(void)`) as the signature, and the second a comment giving its provenance, as for any other program.

A program that allocates declares `malloc`, `calloc`, `realloc` and `free`
itself, with the standard prototypes over `unsigned long`, or, program-level,
includes `stdlib.h`, and frees what it allocates, since the sanitizer
build's leak checker fails a leaking input.

A program may call through a pointer to a function it defines itself, but
never through a pointer whose type is not the function's: no build in the
oracle checks that and the semantics traps it, so
`tests/locations/fnptrs.c` covers it instead.

## tier rules

**core** — follows a discipline where all expressions are pure and terminate; assignments and function calls appear only as statements; no side effects occur inside expressions; only `while` loops are used. The constructs `for`, `do-while`, `continue`, compound assignment, `++`/`--`, `?:`, comma, `switch`, and a nested block (`{ ... }`) do not appear.

**surface** — uses one or more constructs from the elaborator target set: `for`/`do-while`, `continue`, compound assignment, `++`/`--`, `?:`, comma, `switch`, or a nested block. The harness runs gcc on the original surface program and the Lean runner on the elaborated core output, validating the elaborator end-to-end. The elaboration architecture moves side-effecting subexpressions into explicit statement sequences before evaluation.

`goto` and labels may appear in either tier, since they are core statements. So may function declarations, several units and the program's own headers.

Eleven programs use floating-point types: `float_sums`, `float_convert`, `float_bytes`, and the program-level `float_table`, `float_stats`, `float_calc`, `float_roots`, `float_round`, `float_powers`, `float_shade` and `float_blur`, the last five on `math.h`, `float_shade` and `float_blur` on its `float` functions; `float_convert`'s inputs with `x % 4` of 3 or -3 convert a `double` out of `int`'s range, which clang's sanitizer build reports as `float-cast-overflow`. No program uses variable-length arrays. No function-level program uses `#include <...>` or `main`. A program's preprocessor lines are `#include "x.h"` of its own headers, `#define`, conditionals, include guards and `#pragma pack`; a program-level one may also `#include <...>` the repo's standard headers (`frontend/include`: `stdio.h`, `stdlib.h`, `stddef.h`, `limits.h`, `float.h`, `stdbool.h`, `stdint.h`, `string.h`, `ctype.h`, `locale.h`, `errno.h`, `math.h`), and its native builds compile against glibc's.

A bit-field's declared type in the corpus is `_Bool`, `int`, `signed int` or `unsigned int`; the others are implementation-defined, covered by `tests/locations/bitfields.c`.

## adding a program

`bench/corpus` is the single source of truth for "every program": the
differential gate, the translation-validation harness, and the test suites
all read this directory instead of keeping their own lists. Adding a program
takes its directory (`bench/corpus/<name>/prog.c`, and its other `.c` and
`.h` files if it has any), its `bench/spec.py`
entry (its input sampling domain), and its generated golden
(`tests/golden/<name>.json`, from `python3 frontend/c_to_json.py` over its
units in order) and baseline (`bench/baseline/<name>.txt` and
`.sha256`, from `python3 bench/gen_baselines.py`), and a regenerated
`bench/perf-baseline.txt` (`bash scripts/bench_perf.sh`; a test checks it
lists exactly the corpus programs) — and nothing else.

A program-level program takes its directory (`main.c`, its other `.c` and
`.h` files, and `vectors/*.json`) and no `bench/spec.py` entry; its golden
from `python3 frontend/c_to_json.py` over its units in order; its baseline
from `bench/gen_baselines.py`'s `generate_program('<name>')`, which runs the
five builds on each vector and leaves `bench/baseline/oracle-env.json` as it
is; and its `bench/perf-baseline.txt` row, the `steps` of the `--outcome`
file of `lake exe crun bench/corpus/<name> main --outcome <file> --stdin
<file> <argv>...` on its first DEFINED vector. Its vectors
must all be DEFINED, but for one written to be undefined, which
`bench/baseline/<name>.ub.txt` lists and the detect oracle runs in
detection mode for a trap its label allows, and each must stay within
`scripts/lean_diff.sh`'s fuel.

## input classification

Each input is classified by running five build variants (gcc plain, clang plain, gcc+ubsan+asan, clang+ubsan+asan, clang+msan) and applying these rules in order:

| Class | Condition |
|-------|-----------|
| **LEAK** | a sanitizer build's leak checker reports a block still allocated at exit; a leak is not UB and a corpus program frees what it allocates, so generation fails immediately |
| **UB** | any sanitizer build exits nonzero with a `SUMMARY:` line; the check name is recorded |
| **RESOURCE** | any build is killed by a signal without a `SUMMARY:` line, or exceeds the 10 s timeout |
| **DEFINED** | both plain builds exit 0 with identical stdout; all three sanitizer builds exit 0 with that stdout; and a second plain-gcc run produces the same output |
| **DISAGREE** | plain builds differ while all sanitizers are clean; generation fails immediately |

## baseline provenance

`bench/baseline/<name>.txt` holds the committed native-oracle transcript for each corpus program.  Each file begins with a `# seed=SEED count=N` header, followed by one line per DEFINED case in the form `<stdin>\t<output>`.  Cases are boundary first (all combinations of per-parameter boundary values: min, max, 0 and ±1 where in range; arrays: empty and one-element), then `N_RANDOM=100` seeded-random cases.

A program-level program's baseline has the same header, then one line per DEFINED vector in name order, `<vector path from the repo root>\trc=<status & 255>;out=<stdout>;err=<stderr>`, stdout and stderr with a backslash written as two, and `;` and every byte outside 0x20-0x7e as `\x` and two lowercase hex digits. A vector is DEFINED when all five builds and a second plain-gcc run agree on the exit code, stdout and stderr; a nonzero exit code is a result, not a failure.

`bench/baseline/<name>.ub.txt` lists UB inputs as `<stdin>\t<check-name>` (created only when non-empty).

`bench/baseline/<name>.resource.txt` lists RESOURCE inputs as `<stdin>\t<reason>` (created only when non-empty).

`bench/baseline/<name>.sha256` pins the DEFINED transcript with a SHA-256 digest.

`bench/baseline/oracle-env.json` records the gcc and clang versions and exact flags used for each build variant; compiler version information is stored there, not in the transcript files, so the transcripts remain independent of compiler version.

These files are produced by running `python3 bench/gen_baselines.py` from the repository root.  The script compiles a harness for each program via `oracle/gen_harness.py` and runs all five build variants.  The seed (`SEED = 20260101`) is committed; given the same Python version the generator is deterministic and regenerates byte-identical output when all inputs remain DEFINED.

The transcripts are the reference set the Lean runner is differentially tested against: for every DEFINED case the Lean evaluator must produce output that is byte-for-byte identical to the oracle's output.  This follows a committed-corpus differential methodology, with the random component seeded for reproducibility.

## third-party code

Programs whose header says `adapted` contain code derived from third-party
sources; their notices are in `THIRD_PARTY_NOTICES`. All other programs were
written for this repository. `frontend/lib` holds adapted code too: a library
unit whose opening comment says `adapted` lists its changes there and has its
own entry in `THIRD_PARTY_NOTICES`, pinned by `tests/test_corpus.py` as well.

Only permissively licensed code is adapted. An adapted program stays one file
with no headers: it declares its own typedefs and allocation functions,
expands macros by hand, replaces a library call the fragment lacks by a loop,
and adds an entry function that builds its data from two integers and calls
the upstream functions. They keep their names, but a name coined from an
upstream project's name is renamed, since public text outside
`THIRD_PARTY_NOTICES` names no project; generic words and algorithm names
stay. A defect upstream that the corpus rules forbid (a leak) is fixed. The
program's header lists every change from upstream, renames and fixed defects among
them, and its `THIRD_PARTY_NOTICES` entry gives the upstream file, commit and
license text, which `tests/test_corpus.py` pins by hash.

## known frontend issue found while authoring this corpus

`frontend/c_to_json.py`'s integer-literal parser used to strip a trailing
integer-literal suffix with a trailing-strip regex matching characters from
`{u, U, l, L, f, F}` at the end of the literal text.  For a **hex** literal,
this also matched trailing hex digits that happen to be `f`/`F`:
`0x0000FFFF` had its literal text's `"FFFF"` tail consumed as a bogus
"suffix", leaving `"0x0000"` to parse as the value — silently turning
`0x0000FFFF` into `0` with no error.  This was caught by the Lean
differential gate (`scripts/lean_diff.sh`): `ctz32`/`ffs32` disagreed with
the gcc oracle until it was found and fixed.  The parser now determines the
radix from the literal's prefix and walks the digit run valid for that
radix from the front, so trailing hex digits can never be misread as a
suffix; `ctz32` and `ffs32` use their natural hex masks again.

`frontend/c_to_json.py` previously also dropped a bare file-scope enum
definition (`enum E { ... };` with no declarator) silently: its file-scope
loop expected such a `Decl`'s `.type` to be a `TypeDecl` wrapping an `Enum`
node, but pycparser gives a `Decl` whose `.type` is directly the `Enum`
node, so the branch never matched and the declaration fell through to
`RejectUnsupported(Decl)`. This mattered because `CSemantics/Render.lean`
renders a program's `enums` field as exactly that shape (a file-scope `enum
Tag { ... };`), so the render-then-reparse round trip in
`scripts/translation_validate.sh` failed for any enum-typed program. Fixed
by adding the matching branch for the actual pycparser shape (registering
the enum's members, emitting no spurious declaration); `enum_weekday_next`
is in `scripts/translation_validate.sh`'s `PROGRAMS`, which the script
reads from `bench/corpus`, and passes both `identity` and `elab` modes.

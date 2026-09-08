# bench

This corpus is the seed set for differential validation of the C-to-Lean interpreter against gcc-native execution. The oracle harness compiles and runs each program with pinned gcc; the Lean runner executes the elaborated core program; agreement is required on all boundary values and seeded random inputs. Surface-form seeds exercise the surface-to-core elaborator end-to-end, following the differential methodology of Cedar (AWS, FSE 2024) and KCC (Ellison & Roşu, POPL 2012).

## directory convention

`bench/corpus/<name>/prog.c` contains the target function(s) only — no `main`, no `#include`. The first line of every file is a comment header:

```
/* tier | name | signature */
```

where `tier` is `core` or `surface`, `name` is the function name, and `signature` is the full C signature.

## tier rules

**core** — follows Clight discipline (Blazy & Leroy, J. Automated Reasoning 2009): all expressions are pure and terminate; assignments and function calls appear only as statements; no side effects occur inside expressions; only `while` loops are used. The constructs `for`, `do-while`, compound assignment, `++`/`--`, `?:`, comma, and `switch` do not appear.

**surface** — uses one or more constructs from the elaborator target set: `for`/`do-while`, compound assignment, `++`/`--`, `?:`, comma, or `switch`. The harness runs gcc on the original surface program and the Lean runner on the elaborated core output, validating the elaborator end-to-end. The elaboration architecture follows CompCert's SimplExpr pass (Leroy et al.).

No program uses `goto`, `#include`, floating-point types, variable-length arrays, unions, or `main`.

## baseline provenance

`bench/baseline/<name>.txt` holds the committed native-oracle transcript for each corpus program.  Each file begins with a `# seed=SEED count=N` header, followed by one line per case in the form `<stdin>\t<output>`.  Cases are boundary first (all combinations of per-parameter boundary values: min, max, 0 and ±1 where in range; arrays: empty and one-element), then `N_RANDOM=100` seeded-random cases.

These transcripts are produced by running `python3 bench/gen_baselines.py` from the repository root.  The script compiles a harness for each program via `oracle/gen_harness.py`, runs it with the pinned gcc invocation (`gcc -std=c11 -Wall -Wextra -Werror -O0`), and records each input–output pair.

`bench/baseline/<name>.sha256` pins the transcript with a SHA-256 digest.  The seed (`SEED = 20260101`) is committed; given the same Python version the generator is deterministic and regenerates byte-identical output.

The transcripts are the reference set the Lean runner will be differentially tested against: for every case the Lean evaluator must produce output that is byte-for-byte identical to the oracle's output.  This follows the committed-corpus differential methodology of Cedar (Amazon Web Services formal-methods team, FSE 2024) and the seeded randomized differential testing approach of Csmith (Yang et al., PLDI 2011).

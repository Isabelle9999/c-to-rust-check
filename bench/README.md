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

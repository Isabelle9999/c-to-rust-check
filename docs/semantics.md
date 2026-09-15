# Lean C Semantics — Reference

This document describes the formal small-step semantics implemented in
`CSemantics/Step.lean`, how the fuel-bounded runner maps those steps to
observable outcomes, the integer-arithmetic deviations from ISO C, and how
to run the differential correctness gate.

---

## 1. Core form

The interpreter operates on a strict subset of C called **core form**.
A program is in core form when:

- **Expressions** are `intlit`, `var`, `binop`, `unop`, and `index` only.
  No `assign`, `incdec`, `ternary`, `comma`, or `call` in expression position.
- **Statements** are `decl`, `assign` with a plain `=` operator, `exprstmt`,
  `ite`, `ret`, `whl`, and `brk`.  The right-hand side of an `assign`, the
  initializer of a `decl`, and the expression of an `exprstmt` may be a `call`
  expression — calls are permitted in statement position only.  Surface forms
  `for_`, `dowhile`, and `switch` are rejected.
- **Assignments** target either a bare variable (`x`) or an array cell
  (`a[i]`).  No compound operators (`+=`, `-=`, …), no nested lvalue
  expressions.

The **elaborator** (`CSemantics/Elab.lean`) translates surface C to core
form before validation: it lifts calls that appear inside a larger expression
(i.e., in expression position) into a fresh temporary, leaving calls that
already occupy a full statement position in place.  It also lifts compound
assignments, `incdec`, `ternary`, and `comma` to explicit statement sequences,
and rewrites `for_`, `dowhile`, and `switch` to `whl`/`ite`/`brk` chains.
`validate` enforces core form and rejects programs that violate it,
including any `brk` not enclosed by a `whl` body (`BreakOutsideLoop`
error).

The call family's `Step` rules are pending; `step?` returns `none` for
call-containing configurations.  Consequently the seven programs currently
in the differential gate contain no calls.

Design rationale: keeping the executable fragment small (no compound
operators, no pointer arithmetic, calls only in statement position) makes it
possible to state and machine-check the full step-iff theorem relating the
executable `step?` function to the relational `Step` inductive without
resorting to sorry.  The approach follows the style of CompCert C (Leroy et
al.), which similarly isolates a core expression language and proves a
correctness theorem for it before extending the surface.

---

## 2. Continuation design

The interpreter state is a `Config`:

```
structure Config where
  cont  : Cont          -- what to do next
  env   : Env           -- scalar and array bindings
  calls : List Frame    -- call stack (currently always empty; call family pending)
```

`Cont` is a three-constructor inductive:

```
inductive Cont where
  | stop                                             -- program finished
  | seq  (rest : List CStmt) (k : Cont)             -- statement list, then k
  | loop (cond : CExpr) (body : List CStmt) (k : Cont)  -- retest frame for whl
```

The `loop` frame is created by `whl-enter` when the condition is nonzero
and is consumed by `loop-retest` when the body reaches `seq []`:

```
whl-enter (nonzero):  seq (whl c b :: rest) k  →  seq b (loop c b (seq rest k))
loop-retest (nonzero): seq [] (loop c b k')     →  seq b (loop c b k')
loop-retest (zero):    seq [] (loop c b k')     →  cont k'
```

`brk` skips to the nearest enclosing `loop` frame's exit continuation via
`unwindToLoop`, which traverses `seq` frames but halts at `stop` or
`loop`. The `unwindToLoop_spec` theorem proves that a `some` result
always corresponds to an `EnclosedBy` witness.

This is a standard continuation-passing style following the Kseq/Kloop
continuation design from Clight (CompCert, Leroy et al.).

---

## 3. Runner outcomes

`run (c : Config) (fuel : Nat) : RunResult` produces one of four outcomes:

| Outcome | Meaning |
|---|---|
| `.done (v : Option Value)` | Program halted normally; `v` is the return value (`.none` for void). |
| `.trapped (t : Trap)` | A defined-trap condition was hit; `t` names the cause (see §4). |
| `.outOfFuel` | The fuel counter hit zero before halting. Increase fuel or check for divergence. |
| `.stuck (c : Config)` | `step?` returned `none` for a non-halted config. Should not occur for validated core programs. |

`stuck` is a diagnostic escape hatch, not a semantic outcome.  For any
program that passes `validate` on elaborated core form, `step?` is total on
reachable configs: the `step_iff` theorem proves `step? c = some n ↔ Step c n`,
and the stuck-freedom test (`runStuckFreedomTests` in `tests/GoldenTests.lean`)
exercises all seven corpus programs with 100 000 fuel and asserts `.done`.

`outOfFuel` is distinct from `stuck` so that divergent programs (infinite
loops) are distinguishable from genuinely stuck states.  `run_halt_stable`
proves that once a terminal result is reached it is stable under additional
fuel.

---

## 4. Integer semantics and deviations from ISO C

All arithmetic uses fixed-width Lean types (`Int32`, `Int64`, `UInt32`,
`Int8`) with the usual arithmetic conversions (C11 §6.3.1.8): `int8`
promotes to `int32` first; then `int64 > uint32 > int32` by rank.

The following behaviors are **defined** in this semantics but are
**undefined behavior** in ISO C.  Code that relies on the C-UB column is
not portable; the Lean column states what this interpreter does.

| Scenario | ISO C | This semantics |
|---|---|---|
| Signed integer overflow | Undefined behavior | Wraps modulo 2³² (or 2⁶⁴ for `long`); Lean's `Int32`/`Int64` arithmetic wraps |
| `INT_MIN / -1` | Undefined behavior | `.trapped .divOverflow` |
| `INT_MIN % -1` | Undefined behavior | `.trapped .divOverflow` |
| Division by zero | Undefined behavior | `.trapped .divByZero` |
| Modulo by zero | Undefined behavior | `.trapped .modByZero` |
| Shift by ≥ width | Undefined behavior | `.trapped .shiftOverflow` |
| Read of uninitialized variable | Undefined behavior | `.trapped (.uninitRead name)` |
| Array index out of bounds | Undefined behavior | `.trapped (.indexOOB name idx len)` |
| Expression evaluation order | Unspecified | Fixed left-to-right (elaborator makes all side-effecting subexpressions explicit before evaluation) |
| Right-shift of negative signed integer | Implementation-defined | Arithmetic (sign-extending) shift; Lean's `Int32.shiftRight` is arithmetic |

The divergence from ISO C is intentional and follows the same philosophy as
CompCert: prefer a precise, testable specification over undefined behavior
that silently produces surprising values.  The deviations are tested by the
trap-path suite (`runTrapTests` in `tests/GoldenTests.lean`), which asserts
exact trap constructors for division-by-zero, `INT_MIN/-1`, and
modulo-by-zero inputs.

---

## 5. Running the differential gate

The differential gate compares the Lean runner's output against `gcc`
baselines compiled and run on the host.  It covers the seven programs
currently in core form after elaboration.

**One-shot run:**

```
bash scripts/lean_diff.sh
```

This prints `PASS: <name>` / `FAIL: <name>` for each program and exits
non-zero on any failure.

**As part of `lake test`:**

```
lake test
```

`lake test` compiles and runs `tests/GoldenTests.lean`, which calls
`scripts/lean_diff.sh` as the final step.  A non-zero exit from the script
propagates as a test failure.

**In CI** (`lean-differential` job in `.github/workflows/ci.yml`):

The CI job runs `bash scripts/lean_diff.sh` directly.  The `lean-build`
job runs `leanprover/lean-action@v1` which checks that the project compiles
without errors.

**Adding a program to the gate:**

1. Add a `tests/golden/<name>.json` file (produced by the C-to-JSON
   front-end) and a `bench/baseline/<name>.txt` file (tab-separated
   `input<TAB>expected_output` lines, `#`-prefixed comment lines ignored).
2. Add `<name>` to the `PROGRAMS` array in `scripts/lean_diff.sh`.
3. Add a `runOne "name" "fn" [args]` call in `runStuckFreedomTests` in
   `tests/GoldenTests.lean`.
4. Run `lake test` to confirm 7-of-N pass before and N-of-N after.

Programs with calls, `for_`, or array parameters that `validate` still
rejects are listed in the corpus but not yet in `PROGRAMS`.  They move
into the gate when the corresponding language feature lands in `step?` and
`Step`.

---

## 6. Theorem inventory

All core theorems are axiom-guarded with `#guard_msgs in #print axioms`.
No `sorryAx` appears anywhere in the build.

| Theorem | File | Axioms |
|---|---|---|
| `step?_sound` | `Step.lean` | `[propext, Quot.sound]` |
| `step?_complete` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_iff` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_det` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `halt_no_step` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `unwindToLoop_spec` | `Step.lean` | `[propext]` |
| `run_zero` | `Run.lean` | `[propext, Quot.sound]` |
| `run_mono_of_cont` | `Run.lean` | `[propext, Quot.sound]` |
| `run_halt_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_stuck_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |

`Classical.choice` appears in completeness and stability proofs because
`cases` on inductive types under dependent pattern matching uses it
internally.  `Quot.sound` is required by `BEq` instances derived from
`DecidableEq` on `HashMap`-backed types.  `propext` is required by `simp`
lemmas that rewrite propositions.  None of these is a proof-irrelevance or
excluded-middle assumption about the semantics itself.

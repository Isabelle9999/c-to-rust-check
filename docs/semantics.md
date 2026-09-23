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
  cont  : Cont                      -- what to do next
  env   : Env                       -- scalar and array bindings
  calls : List Frame                -- call stack; empty at program entry
  funcs : Std.HashMap String CFunc  -- function table; fixed for the run
```

`funcs` carries the program's function table, populated by `validate`; no
step modifies it.  `funcs_unchanged` (Frame.lean) proves
`Step c (.cont c') → c'.funcs = c.funcs`.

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

## 3. Calls and arrays

Scalars are passed **by value**: the callee receives a fresh copy of each
scalar argument in its own `Env.scalars`; modifications to a parameter do
not affect the caller's variables.

Arrays are passed **copy-in / copy-out**: `evalCallArgs` creates a fresh
copy of the caller's array for each array parameter and records an alias
pair `(param, callerVar)`.  On return, `propagateArrays` writes the
callee's (possibly modified) array back into the caller's environment under
the original name.  A callee write through an array parameter is therefore
visible to the caller after return — for distinct arrays this yields C's
by-reference behavior.

Copy-in/copy-out cannot model C pointer aliasing.  If the same caller
variable were passed to two array parameters, the two copies would diverge
after the first write through either, and `propagateArrays` would silently
discard one update on return.  `validate` therefore rejects any call that
passes the same array-typed variable to more than one array parameter,
returning `DuplicateArrayArg (fn, arrayVar)`.  See §5 for the entry.

The suspended-caller state is a **frame**:

```
structure Frame where
  cont    : Cont                    -- caller's continuation after the call
  env     : Env                     -- caller's scalar and array bindings
  dest    : Option String           -- destination variable (none for exprstmt)
  callee  : String                  -- name of the callee
  aliases : List (String × String)  -- (callee param, caller array variable)
```

**Return** restores the caller's scalars, propagates the aliased arrays, and
binds the return value into the destination if `dest = some x`.  If the
callee returns void (`ret .none`) but the frame expects a value
(`dest = some _`), execution traps with `.noReturnValue callee` rather than
leaving the destination unbound.  **Recursion** is bounded only by the fuel
counter; no separate depth limit exists.

This follows Clight's **Kcall continuation** (CompCert, Leroy et al.),
which records the caller's continuation and local state in a frame on a call
stack and propagates results back on return.

---

## 4. Runner outcomes

`run (c : Config) (fuel : Nat) : RunResult` produces one of four outcomes:

| Outcome | Meaning |
|---|---|
| `.done (v : Option Value)` | Program halted normally; `v` is the return value (`.none` for void). |
| `.trapped (t : Trap)` | A defined-trap condition was hit; `t` names the cause (see §5). |
| `.outOfFuel` | The fuel counter hit zero before halting. Increase fuel or check for divergence. |
| `.stuck (c : Config)` | `step?` returned `none` for a non-halted config. Should not occur for validated core programs. |

`stuck` is a diagnostic escape hatch, not a semantic outcome.  For any
program that passes `validate` on elaborated core form, `step?` is total on
reachable configs: the `step_iff` theorem proves `step? c = some n ↔ Step c n`,
and the stuck-freedom test (`runStuckFreedomTests` in `tests/GoldenTests.lean`)
exercises all eleven corpus programs with 100 000 fuel and asserts `.done`.

`outOfFuel` is distinct from `stuck` so that divergent programs (infinite
loops) are distinguishable from genuinely stuck states.  `run_halt_stable`
proves that once a terminal result is reached it is stable under additional
fuel.

---

## 5. Integer semantics and deviations from ISO C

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
| Call to undeclared function | Undefined behavior | `.trapped (.unknownFunction name)` |
| Array parameter given non-array-variable argument | Constraint violation | `.trapped (.badArrayArg param)` |
| Callee returns void; caller expects a value | Undefined behavior | `.trapped (.noReturnValue fn)` |
| Same array variable passed to two array parameters | Undefined behavior (aliased writes) | Rejected by `validate`; `ValidationError.DuplicateArrayArg (fn, arrayVar)` |

The divergence from ISO C is intentional and follows the same philosophy as
CompCert: prefer a precise, testable specification over undefined behavior
that silently produces surprising values.  The deviations are tested by the
trap-path suite (`runTrapTests` in `tests/GoldenTests.lean`), which asserts
exact trap constructors for division-by-zero, `INT_MIN/-1`, and
modulo-by-zero inputs.

---

## 6. Running the differential gate

The differential gate compares the Lean runner's output against `gcc`
baselines compiled and run on the host.  It covers all eleven programs
in the corpus.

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
4. Run `lake test` to confirm it passes.

---

## 7. Theorem inventory

All core theorems are axiom-guarded with `#guard_msgs in #print axioms`.
No `sorryAx` appears anywhere in the build.

| Theorem | File | Axioms |
|---|---|---|
| `step?_sound` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step?_complete` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_iff` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_det` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `halt_no_step` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `unwindToLoop_spec` | `Step.lean` | `[propext]` |
| `arrWrite_length` | `Frame.lean` | `[propext]` |
| `arrWrite_get_same` | `Frame.lean` | `[propext]` |
| `arrWrite_get_other` | `Frame.lean` | `[propext]` |
| `arrWrite_other_arrays` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_preserves_untouched_array` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `scalar_assign_preserves_arrays` | `Frame.lean` | `[propext, Quot.sound]` |
| `array_assign_preserves_scalars` | `Frame.lean` | `[propext, Quot.sound]` |
| `funcs_unchanged` | `Frame.lean` | `[propext, Quot.sound]` |
| `run_zero` | `Run.lean` | `[propext, Quot.sound]` |
| `run_mono_of_cont` | `Run.lean` | `[propext, Quot.sound]` |
| `run_halt_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_stuck_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |

`Classical.choice` appears in soundness, completeness, and stability proofs
because `cases` on inductive types under dependent pattern matching uses it
internally.  `Quot.sound` is required by `BEq` instances derived from
`DecidableEq` on `HashMap`-backed types.  `propext` is required by `simp`
lemmas that rewrite propositions.  None of these is a proof-irrelevance or
excluded-middle assumption about the semantics itself.

---

## 8. Source locations

The front end (`frontend/c_to_json.py`) emits a `"loc"` field on every
statement node and every function definition it serializes to JSON.  The
schema version is bumped to **2** (field `schema_version: 2` in the top-level
object).  The Lean importer accepts both versions; the field is silently
ignored by parsers that do not use it.

### Loc structure

```
{ file : Option String, line : Nat, col : Option Nat }
```

`file` is the source path as emitted by pycparser, normalized to be relative
to the repository root via `os.path.relpath`.  `col` uses 1-based column
numbers matching pycparser's `Coord.column` attribute.  Both fields are
optional so that hand-constructed programs (unit tests, bench programs) can
omit them without issue.

### How locations propagate at runtime

`CStmt.codeLoc l s` is a pure annotation wrapper: its step fires once,
sets `c.curLoc := some l`, and replaces itself with the inner statement `s`.
Subsequent steps inherit that `curLoc` until another `codeLoc` fires.

When the runner raises a trap, `trapLoc c t` selects the reported location:

| Case | Location used |
|---|---|
| `noReturnValue f` | `c.calls.head?.bind (·.callerLoc)` — the call site |
| Any trap at loop retest (`c.cont = .seq [] (.loop _ _ _ loc)`) | `loc` — the loop-entry location stored when the loop first entered its body |
| All other traps | `c.curLoc` — the most recent `codeLoc` annotation |

`outOfFuel` always uses `c.curLoc`.

### Rendered output format

When `loc = some l`, results are prefixed in GNU format:

```
file:line:col: TRAP ...
file:line: TRAP ...          (when col is absent)
file:line:col: OUTOFFUEL
```

When `loc = none` (hand-constructed programs, schema v1 inputs), the prefix
is omitted and output is identical to the pre-location format.

### Front-end rejection format

Rejections from the front end also use GNU format:

```
file:line:col: RejectName
```

The rejection name is unchanged; only a location prefix is prepended when
coordinate information is available from pycparser.

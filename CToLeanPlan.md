# C-to-Lean interpreter plan

## Status and scope

This document is the working plan for `lean-c-semantics`: an executable,
proved-sound C-subset interpreter in Lean 4. Branches implementing this plan
are created from `main` and target `main` in their pull requests. One PR per
milestone slice; each PR is several commits of one coherent unit each. Every
commit builds; every proof obligation introduced in a PR is discharged in
that PR.

The final architecture has:

- a surface AST covering broad procedural C — all loop forms, compound
  assignment, `++`/`--`, `?:`, comma, `switch`, and side-effectful
  expressions — and a core language in Clight discipline;
- an elaborator inside Lean lowering surface to core (desugaring plus
  temporary introduction), validated end-to-end by the differential
  oracle, with per-rule correctness proofs as an upgrade track;
- one relational small-step semantics, `Step`, over core configurations;
- one deterministic executable step function, `step?`, proved equivalent to
  `Step` (`step_iff`);
- a fuel-bounded runner obtained by iterating `step?`, exposing
  `run : CProgram → FuncName → List Value → Fuel → RunResult`;
- block-based memory, structs, pointers, and heap allocation on the main
  line (core rungs 2-3), not stretch goals;
- an industrial front door: CIL/Frama-C-style normalization turning
  real-world C into the accepted surface;
- a wrapper generator producing, per C function, a native-signature Lean
  definition `f : Int32 → Int32 → ... → Except Trap Value` for downstream
  consumers (the spec synthesizer, in a separate repository);
- no separate, unproved executable semantics;
- a differential-testing harness against gcc-compiled native execution,
  scaled through GCC torture subsets, SV-COMP imports, and a Csmith
  campaign;
- a corpus ladder from hand-written seeds to unmodified real-world
  functions.

This architecture composes four published precedents. The relational +
executable + equivalence-proof pair is CH2O's structure for C — "a (small
step) operational semantics, an executable semantics, and soundness and
completeness theorems connecting these semantics" (E1) — and the same shape
this team already validated at production scale in the Wasm/iris migration
(E7). The elaboration-to-core layer is how every broad-coverage C semantics
is built: Cerberus elaborates a substantial fragment of C into a small Core
language and gives semantics only to Core (E4), CompCert's SimplExpr pass
proves the hardest rule class of that lowering semantics-preserving (E17),
and CIL is its twenty-year industrial embodiment underlying Frama-C itself
(E16). The executable-model-plus-differential-testing discipline is Cedar's
verification-guided development, the flagship Lean-native precedent: an
executable Lean model differentially tested against a production
implementation on millions of random inputs, with releases CI-gated on the
model, proofs, and differential tests staying current (E6). The
validate-against-native-C methodology is KCC's: an executable C semantics
validated by running the GCC torture suite and comparing against gcc
behavior (E5).

## Evidence base

Every design decision cites one of these. Read the cited source before
implementing the milestone that uses it.

| ID | Source | What we take from it |
|---|---|---|
| E1 | CH2O, Krebbers. https://robbertkrebbers.nl/research/ch2o/ ; thesis https://robbertkrebbers.nl/research/thesis.pdf (POPL'14, CPP'15) | Operational + executable semantics pair with soundness/completeness proofs; C11 pitfall catalog (sequence points, memory model) |
| E2 | CompCert C, Leroy. https://compcert.org/doc/ ; manual https://compcert.org/man/manual.pdf | Block-based memory model `(block, offset)`; machine integers; the documented "more defined than ISO C" stance (defined wraparound etc.) |
| E3 | Clight, Blazy & Leroy, JAR 2009. https://xavierleroy.org/publi/Clight.pdf | The fragment discipline: "assignments and function calls are presented as statements and cannot occur within expressions... all Clight expressions always terminate and are pure"; motivation: determinism of evaluation |
| E4 | Cerberus, Memarian et al., PLDI 2016 Distinguished Paper; thesis UCAM-CL-TR-981 (2023). https://github.com/rems-project/cerberus | Executable reference semantics as a test oracle; elaboration into a simpler core; front-end boundary excludes the preprocessor (input is preprocessed C) |
| E5 | KCC, Ellison & Roşu, POPL 2012. https://github.com/kframework/c-semantics | Executable C semantics validated against the GCC torture suite (99.2% of 776 programs); the "acts like gcc" differential principle; UB catalog follow-up: Hathhorn et al., PLDI 2015 |
| E6 | Cedar, AWS. "How We Built Cedar" (FSE 2024, arXiv:2407.01688); https://github.com/cedar-policy/cedar-spec ; https://lean-lang.org/use-cases/cedar/ | Executable Lean model + differential random testing vs production implementation (millions of inputs); Lean model ~10x smaller than production code; CI-gated releases; QuickCheck-style PBT alongside DRT |
| E7 | Iris migration plan (internal template, `IirisMigration.md`) | `Step`/`step?`/`step_iff`/fuel-runner shape; structured `TrapReason`; validation as a front-end outcome; per-PR checklist and ledger discipline |
| E8 | opencompl/lean-mlir. https://github.com/opencompl/lean-mlir | Repo layout (Research Codebase Manifesto); `#guard_msgs in #print axioms` no-sorry guards on core theorems; CI standards |
| E9 | Software Foundations Vol. 1-2. https://softwarefoundations.cis.upenn.edu/ | Canonical `Step` constructor shapes for assign/if/while in an imperative core (Imp) |
| E10 | Csmith, Yang et al., PLDI 2011. https://users.cs.utah.edu/~regehr/papers/pldi11-preprint.pdf | Randomized differential testing of C implementations as the established validation method |
| E11 | pycparser. https://github.com/eliben/pycparser | Battle-tested pure-Python C99 parser; phase-1 front-end via JSON AST export |
| E12 | SV-COMP sv-benchmarks + task-definition format 2.0. https://github.com/sosy-lab/sv-benchmarks ; SV-COMP 2024 report (Springer) | Published benchmark task format (per-task `.yml`: `input_files`, `properties`, `options.language`, `options.data_model`); the C benchmark pool for later import |
| E13 | GCC C-torture suite. https://gcc.gnu.org/onlinedocs/gccint/C-Tests.html | Standard executable-semantics validation corpus, per E5's methodology (fetched by script, not vendored: GPL) |
| E14 | opencompl/sail-riscv-lean ; BasisResearch/ship-your-interpreter | Rejected-alternative evidence: the Lean Sail RISC-V model is "neither executable nor polished" (README), and machine-level interpretation costs ~383k steps for three toy computations |
| E15 | RefinedC, Sammler et al., PLDI 2021; CN, Pulte et al., POPL 2023; Clift (github.com/eisbaw/Clift, WIP) | Positioning: foundational C verification exists in Rocq; in Lean 4, Clift is an AutoCorres-style lifter for interactive proofs with clang + a Python importer inside its TCB. The remaining gap this project fills: an executable C semantics designed as a differentially-tested oracle (Cedar-style), with a proved `Step`/`step?` equivalence and a front-end validated against gcc-native execution rather than trusted. Clift is also the existence proof that AI can draft large C-semantics volumes in Lean; our oracle + kernel gates supply the validation it lacks |
| E16 | CIL, Necula, McPeak, Rahul & Weimer, CC 2002; goblint-cil (maintained fork); Frama-C kernel built on modified CIL. https://people.eecs.berkeley.edu/~necula/cil/ ; https://github.com/goblint/cil | Industrial C normalization: implicit conversions made explicit, side effects lifted out of expressions via temporaries, loop forms unified; the front door turning real-world C into our accepted surface; Frama-C's own analyses run on CIL-normalized code |
| E17 | CompCert `SimplExpr` pass (Leroy et al.; CompCert sources and manual, https://compcert.org/doc/) | A machine-checked, semantics-preserving elaboration that pulls side effects out of expressions into statements targeting Clight — the correctness precedent for our elaborator's hardest rule class and the model for the per-rule proof upgrade track |

## Fixed design decisions

Changing one requires an explicit architecture PR that updates this document
and explains the effect on `Step`, `step?`, the runner, the wrapper
generator, and the differential harness.

### Front-end: pycparser JSON export now, native Lean parser later

**Decision:** phase 1 parses preprocessed, self-contained C with pycparser in
a small Python script emitting a JSON AST; Lean deserializes that JSON into
`CProgram`. A native Lean parser is milestone M8, not a prerequisite.

**Evidence:** the separate-front-end boundary is Cerberus's: "the frontend
does not model the C preprocessor, and instead receives as input"
preprocessed C (E4, thesis ch. 1). pycparser (E11) is the standard
pure-Python C99 parser. Aeneas ships the same shape (Charon front-end binary
feeding a Lean back-end), and CH2O treats translation of actual C into its
core as a distinct front-end concern (E1).

**Rejected alternatives:** clang `-ast-dump=json` (heavier dependency,
schema churn across versions); opencompl/C-parsing-for-Lean4 as phase-1
(macro-based, parses C embedded in Lean source; better suited to the M8
native-parser track).

### Core and surface: elaboration architecture

**Decision:** the project distinguishes the accepted SURFACE language from
the proved CORE. The surface covers broad procedural C: `for` and
`do-while`, compound assignment (`+=` family), `++`/`--`, `?:`, the comma
operator, `switch`, and side-effectful expressions. An elaborator inside
Lean lowers surface programs to core normal form — desugaring plus
introduction of temporaries so that core expressions are pure, with a
fixed left-to-right evaluation order where ISO leaves order unspecified
(documented deviation, following CompCert C's stance, E2). All semantics,
proofs, and the runner live on the core only. Trust model, stated in the
README and the paper: the core is verified (`step_iff`, determinism,
kernel-checked); the elaborator is validated, not verified, in v1 — the
differential harness runs gcc on the ORIGINAL surface program and the Lean
runner on the ELABORATED core program, so every agreement exercises the
elaborator end-to-end. Per-rule elaboration correctness proofs are an
explicit upgrade track (M9), and the hardest rule class already has a
machine-checked precedent (E17).

**Evidence:** elaboration-to-core is how every broad-coverage C semantics
is built: Cerberus elaborates a substantial C fragment into a small Core
and gives semantics only to Core (E4); CompCert's SimplExpr performs
exactly our hardest rule — moving side effects out of expressions into
statements targeting Clight — and is proved semantics-preserving (E17);
CIL is the industrial embodiment of the same normalization and underlies
Frama-C (E16). The validated-not-verified v1 stance is Cedar's production
trust model (E6). Sequence-point nondeterminism, the largest complexity
source in full-C formalization (E1), is resolved by construction: the
elaborator assigns one defined order.

**Rejected alternatives:** surface-equals-core (the narrow-subset trap:
per-construct semantics and proofs for every surface form; no precedent
scales that way); trusting an external normalizer blindly (CIL without
end-to-end differential checks would enter the TCB; the oracle keeps it
out).

### Core rungs and the accepted surface

**Decision:** the CORE grows in rungs; the SURFACE grows by elaborator
rules; real-world reach grows by the CIL front door (M8). Core rung 1
adopts Clight's expression discipline verbatim — "assignments and function
calls are presented as statements and cannot occur within expressions"
(E3) — with: `int`, `long`, `unsigned`, `char` scalars; one-dimensional
arrays passed with an explicit length parameter; arithmetic, comparison,
logical, and bitwise operators; `if`/`else`, `while`, compound statements,
`return`; direct function calls as statements or initializers. Core rung 2
(M7): structs and pointers to stack objects under block-based memory (E2).
Core rung 3 (M8): heap allocation (`malloc`/`free`) with structured
leak and use-after-free trapping — main line, not stretch. Surface v1
target: every construct in the elaboration decision above. Out of scope
for v1, documented in one table: `goto`, `setjmp`, floating point,
bitfields, unions with type punning, VLAs, threads, and the preprocessor
(input is preprocessed C, per the front-end boundary, E4).

**Evidence:** E3 is the published anchor for the core: Clight's
pure-expression rule exists precisely "to ensure determinism of
evaluation" — the property the synthesizer-facing semantics needs. The
rung discipline mirrors CompCert's staged subsets (E2); the heap rung's
trap discipline follows the structured-trap decision below.

### Semantics shape: relational `Step`, executable `step?`, proved `step_iff`

**Decision:** target

```lean
theorem step_iff {c c' : Config} : step? c = some c' ↔ Step c c'
```

with determinism and terminal-no-successor theorems, and a fuel iterator
`run` over `step?` returning distinct `done / trapped / invalid / outOfFuel`
results. Fuel exhaustion is a runner outcome, never a semantic state.

**Evidence:** E1 proved this exact pair for C (operational + executable +
soundness/completeness); E7 validated the same shape end-to-end in
production for Wasm, including retiring its legacy big-step interpreter. E9
gives the constructor shapes for the imperative core.

**Rejected alternatives:** big-step-only executable eval (cannot express
divergence or mid-execution traps cleanly; E7 retired exactly this);
relational-only semantics (the synthesizer needs a callable function).

### Step granularity

**Decision:** one `Step` executes one statement, or one administrative
transition (entering/leaving a block scope, call setup, return unwinding,
trap propagation). Because rung-1 expressions are pure (E3), expression
evaluation is a deterministic total helper
`evalExpr : Env → CExpr → Except Trap Value` used by both `Step` and
`step?`; it is not itself a stepping relation.

**Evidence:** granularity policy from E7 ("one instruction; explicit
administrative transitions; do not split an ordinary instruction merely
because its implementation uses helpers"). The pure-expression shortcut is
licensed by E3's core rule, and surface programs reach this shape by
construction: the elaborator's temporary-introduction rule is the
SimplExpr transformation class (E17), so `evalExpr` purity is an invariant
of elaboration output, enforced by a `coreNF` predicate at validation.
Pointer-bearing surface forms arriving at rung 2 (`*p += 1`, `p->f++`)
are handled as elaborator rules designed against E1's sequence-point
checklist, never as core extensions.

### Values and integer semantics

**Decision:** runtime values use Lean core fixed-width integers:

```lean
inductive Value
  | int32 : Int32 → Value      -- int
  | int64 : Int64 → Value      -- long
  | uint32 : UInt32 → Value    -- unsigned
  | int8 : Int8 → Value        -- char (signed; documented choice)
```

Arithmetic wraps two's-complement on all types, including signed — a
documented deviation from ISO C (signed overflow is UB) following CompCert
C, which "gives a defined semantics to more programs than ISO C" (E2,
manual). Division by zero, `INT_MIN / -1`, and shifts ≥ bit-width trap. A
later UB-flagging mode (M8) can report signed overflow in the style of E5's
UB work (Hathhorn et al., PLDI 2015) without changing the default
deterministic semantics, which the synthesizer requires.

**Evidence:** E2 for machine integers and the defined-semantics precedent;
Lean core fixed-width types are native and `#eval`-fast, which matters
because differential and property-based testing evaluate candidate functions
on large input sets — Cedar reports ~5 microseconds per Lean test case as
what makes millions-of-inputs DRT practical (E6).

**Rejected alternatives:** unbounded `Int` (silently wrong on
overflow-dependent programs); `BitVec 32` everywhere (correct but slower
`#eval` and noisier statements than the dedicated types).

### Environment and memory

**Decision:** rung-1 state is

```lean
structure Env where
  scalars : Std.HashMap String Value
  arrays  : Std.HashMap String (Array Value)

structure Config where
  stmt  : StmtCont
  env   : Env
  calls : List Frame
```

No addresses, no aliasing: rung 1 forbids taking addresses, so arrays are
name-owned Lean `Array`s. Rung 2 replaces this with a block-based memory —
values gain `ptr (block, offset)`, memory maps blocks to contents, the
environment maps names to blocks — per CompCert's memory model (E2), the
standard for C formalization, refined for C11 subtleties by E1.

### Traps, invalidity, and stuckness

**Decision:** structured

```lean
inductive Trap
  | divByZero | modByZero | shiftOverflow
  | indexOOB (name : String) (idx : Int) (len : Nat)
  | unboundVar (name : String)
```

`.done value` and `.trapped reason` are terminal. Malformed inputs (unknown
AST node, arity mismatch, undeclared function, rung-violating construct) are
front-end/validation outcomes rejected before stepping begins — never
runtime traps, never `Step` transitions. Three layers:
`parseJson / validate / initConfig`, mirroring E7's
`decode / validate / instantiate` resolution.

**Evidence:** E7's resolved decision, verbatim: "invalidity is a
front-end/driver outcome, not a runtime expression and not a `Step`";
structured trap reasons over strings likewise E7.

### Differential oracle: gcc-native execution, DRT + PBT

**Decision:** every corpus function gets an auto-generated C `main` harness
that reads an input tuple, calls the function, and prints the result in one
canonical form; it is compiled with pinned gcc (`-std=c11 -Wall -Werror`,
pinned `-O` level recorded in `VERSIONS.md`) and executed. The Lean runner
must agree with the native run on every (function, input) pair drawn from
uniform random sampling plus boundary values (0, ±1, type min/max) with
committed seeds. Divergence is a CI failure. Traps are compared by category
where natively observable (nonzero exit for div-by-zero); OOB is Lean-side
only at rung 1 and documented as stricter-than-native. GCC torture tests
that fit the current rung are fetched by pinned script (not vendored; GPL,
E13) and run through the same comparison in M7.

**Evidence:** E6 (Cedar's DRT: random inputs to both the Lean model and the
production implementation, agreement required, corpus minimized into CI;
plus QuickCheck-style PBT for properties, which we reuse for boundary
values); E5 (KCC validated its C semantics exactly this way against gcc on
the torture suite); E10 (randomized differential testing as the established
methodology); E7 (compare observable outcomes, never internal states).

### Wrapper generator for the synthesizer

**Decision:** for each parsed C function, generate a Lean definition with a
native signature:

```lean
-- generated from max2.c
def max2 (x y : Int32) : Except Trap Value :=
  (run max2Program "max2" [.int32 x, .int32 y] defaultFuel).toExcept
```

so a downstream consumer sees a typed Lean function with the C parameter
names, and generated specifications read at source level.

**Evidence:** E6's model-as-API precedent (Cedar's Lean model is the
executable specification consumers test against); the readability
requirement is the decisive lesson of the rejected machine-level route
(E14): register-indexed statements are unusable as specification targets.

## Definition of done

v1 is complete only when all of the following hold:

- Surface: every construct in the elaboration decision is accepted,
  elaborated, and covered by golden elaboration tests plus end-to-end
  differential tests.
- Core: every rung-1 through rung-3 construct has `Step` constructors, a
  `step?` branch, and membership in the proved `step_iff`; determinism and
  terminal-no-successor are proved; `#guard_msgs in #print axioms` guards
  on every core theorem are clean (E8).
- The fuel runner distinguishes done / trapped / invalid / out-of-fuel.
- Differential scale: zero divergence on the corpus (boundary values plus
  ≥1,000 seeded samples per function); the rung-compatible GCC torture
  subset pass fraction recorded (E5, E13); ≥100 SV-COMP tasks imported and
  green (E12); a Csmith campaign of ≥10,000 generated programs constrained
  to the surface with zero unexplained divergence (E10).
- CIL front door: ≥25 unmodified functions from real codebases normalized,
  run, and green end-to-end (E16).
- The wrapper generator emits compiling Lean for every corpus function;
  the downstream synthesizer completes end-to-end runs on ≥10 of them; at
  least one generated specification is kernel-proved end-to-end from a
  `.c` file with no manual edits.
- ≥3 elaboration rules carry machine-checked correctness proofs (upgrade
  track started, E17).
- CI gates all of the above on every PR; warnings are errors.
- README documents the surface, the core rungs, and a single table of all
  deviations from ISO C (wrap on signed overflow, OOB trap, fixed
  left-to-right elaboration order), plus a five-minute quickstart.

## Cross-cutting invariants

- Validation guarantees every referenced variable and function resolves;
  stepping preserves it.
- Array writes preserve length; reads/writes are in-bounds or trap without
  partial mutation.
- A valid call stack determines an unambiguous continuation.
- `Step` never applies to `.done` or `.trapped`.
- Trap propagation cannot resume normal execution.
- `step_iff` is never temporarily broken on `main`.

## Milestones

### M0 — Baseline, corpus, and oracle

Tasks:

- Pin toolchains in `VERSIONS.md`: `lean-toolchain` exact version, gcc
  version and flags, Python + pycparser versions (`requirements.txt`).
- Seed corpus, ten programs under `bench/corpus/<name>/prog.c`, each file
  target functions only (no `main`, no includes), convention documented in
  `bench/README.md`:
  - six core-form (Clight-discipline) seeds: max2, clamp01, abs_i, fact,
    gcd, sum_array;
  - four surface-form seeds exercising the elaborator target set:
    bin_search (`for`, `?:`), weekday (`switch`), accumulate (`+=`, `++`
    inside a `for`), min3 (nested `?:`, comma).
- `frontend/c_to_json.py`: pycparser → JSON AST accepting the full v1
  SURFACE; named rejections only for out-of-scope constructs (goto,
  include, float, VLA, bitfield, union). Golden JSON committed per corpus
  file.
- `oracle/gen_harness.py` + `oracle/run_native.sh`: generate the C `main`
  harness (canonical one-line output per call), compile with the pinned
  gcc invocation, run on an input file; document the canonical output
  format in `oracle/README.md`. Baselines always run the ORIGINAL
  program.
- Baseline transcripts: boundary values plus 100 seeded random inputs per
  function, run natively, committed with SHA-256s (E7's discipline).

Exit checks:

- Golden JSON exists and is byte-stable for all ten programs.
- Every program has a committed native baseline transcript and hash.
- A coverage matrix lists every C construct in the corpus with its tier
  (surface / core rung) and owning milestone.

### M1 — AST, values, environment, validation, coreNF

Tasks:

- `CExpr`, `CStmt`, `CFunc`, `CProgram` inductives matching the JSON
  schema one-to-one (surface constructs included); `Repr`, `BEq` derived.
- `Value`, `Env`, `Trap`, `Config`, `Frame` per fixed decisions.
- JSON deserializer (`fromJson?`) with golden tests against M0's files.
- `coreNF : CProgram → Bool`: the core-normal-form predicate (no surface
  constructs, expressions pure).
- `validate : CProgram → Except ValidationError ValidatedProgram`
  enforcing resolution and surface-scope membership; `initConfig`
  additionally requires `coreNF`.

Exit checks:

- All golden JSON deserializes; negative cases (unbound var, bad arity,
  goto) rejected with the right constructor.
- `coreNF` accepts the six core seeds and rejects the four surface seeds.
- Representative straight-line, if, while, call, and array configs are
  constructible in tests without placeholders (E7 M1 shape).

### M2 — Elaborator: surface to core

Rules, each its own commit with golden elaboration tests (surface AST in,
core AST snapshot out):

- `for` → `while`; `do-while` → `while`;
- compound assignment (`+=` family) → assignment;
- `++`/`--` (statement and expression positions) → temporaries +
  assignment;
- `?:` → `if`/`else` with a result temporary; comma → sequencing;
- `switch` → if-chain with scoped `break` handling;
- side-effectful expressions → statement sequences with temporaries,
  fixed left-to-right order (the E17 rule class; deviation documented).

Cross-cutting:

- Property check: elaborator output satisfies `coreNF` — proved where
  cheap, `native_decide`-checked on the corpus otherwise.
- Fresh-name hygiene for temporaries (no capture of source identifiers).

Exit checks:

- All ten corpus programs elaborate; `coreNF` holds on every output;
  goldens committed and byte-stable.
- Hand-written adversarial inputs (nested `?:` inside `for` condition,
  `++` on both operands) elaborate correctly per goldens.

### M3 — Small-step kernel for the scalar core

Scope: constants, variables, scalar assignment, all core operators via
`evalExpr`, `if`/`else`, `while`, compound statements, `return`.

For every transition family (E7's recipe, verbatim): relational `Step`
constructors; the matching `step?` branch; local soundness and
completeness lemmas; composition into `step?_sound`, `step?_complete`,
`step_iff`; deterministic successors and terminal-no-successor; positive,
trap, and boundary tests (`#eval` + `native_decide` where cheap).

Exit checks:

- factorial, gcd, abs, clamp01 produce correct values through the runner.
- The scalar surface seeds run end-to-end (elaborate → run) matching
  their native baselines.
- A div-by-zero program reaches `.trapped .divByZero`; `while (1)`
  returns `outOfFuel`.
- `#guard_msgs in #print axioms step_iff` is clean (E8).

### M4 — Runner, differential harness, CI

Tasks:

- Fuel iterator with the four-way result; iterator lemmas: zero fuel,
  terminal stability, fuel monotonicity after terminal (E7 M3).
- `Diff` executable: per function, regenerate M0's seeded input set, run
  gcc on the ORIGINAL program and the Lean runner on the ELABORATED
  program, compare canonical outputs; a live mode reruns gcc on fresh
  seeds.
- CI: lake build with warnings-as-errors, proof guards, golden tests
  (deserializer and elaborator), the differential suite on scalar corpus
  functions.

Exit checks:

- Zero divergences on scalar functions across boundary values plus 1,000
  seeded random samples each (E6's agreement gate; E10's methodology).
- CI green and required for merge.

### M5 — Arrays and calls (corpus-complete)

Tasks:

- Array read/write with OOB traps; length-preservation and framing lemmas
  (E7 M4 shape).
- Direct calls: `Frame` push/pop administrative steps, argument binding,
  return routing; recursion bounded only by fuel.
- Extend `step_iff`, determinism, and the differential harness (array
  serialization documented in `oracle/README.md`).

Exit checks:

- All ten corpus programs agree with the native oracle (boundary + 1,000
  seeded samples; zero divergence).
- Mutation sanity: hand-mutate three programs (`<` to `<=`, off-by-one
  bound), confirm the differential suite catches each against the
  unmutated oracle.

### M6 — Wrapper generator and synthesizer end-to-end

Tasks:

- `WrapperGen` executable: parsed signature → Lean source with
  fixed-width argument types, C parameter names, doc comment with the
  original signature; output under `generated/`, CI-compiled.
- Run the downstream spec synthesizer against ≥10 wrapped functions;
  commit a reproducible transcript (config, seeds, metrics). This unlocks
  the paper-level comparison with C-side specification generators (e.g.
  AutoSpec, CAV 2024).

Exit checks:

- All wrappers compile with zero warnings.
- At least one generated specification is kernel-proved end-to-end from a
  `.c` file with no manual edits.

### M7 — Structs and pointers: core rung 2

Tasks (separate reviewable PRs):

- Architecture PR first: block-based memory per E2 (`Value.ptr (block,
  offset)`, alloc-on-decl, frame-scoped deallocation); elaborator rules
  for pointer-bearing surface forms (`*p += 1`, `p->f++`) designed
  against E1's sequence-point checklist.
- Struct declaration, field read/write; `&`/`*` on stack objects; pointer
  parameters (array decay documented).
- Per-family `Step`/`step?`/`step_iff`; per-block framing lemmas.
- Differential extension for struct-bearing programs.

Exit checks:

- A pointer-swap and a struct-accumulator program agree with the oracle.
- No rung-1 theorem statement changed except by explicit generalization
  PRs.

### M8 — Heap, CIL front door, and scale campaigns

Tasks (three tracks, separate PR chains):

- Core rung 3: `malloc`/`free` with structured trapping — leak-on-return
  detection, use-after-free, double-free (trap taxonomy extended); the
  usual per-family proof obligations.
- CIL front door: a normalization step (goblint-cil or Frama-C
  pretty-printing, E16) ahead of `c_to_json.py`; a real-codebase set of
  ≥25 unmodified functions (utility functions from established open-source
  C projects) normalized, run, and differentially green end-to-end.
- Scale campaigns: pinned fetch-script for the rung-compatible GCC
  torture subset with recorded pass fraction (E5, E13); SV-COMP
  task-definition-2.0 converter and ≥100 imported tasks (E12); Csmith
  campaign ≥10,000 generated programs constrained to the surface, zero
  unexplained divergence (E10).

Exit checks: the Definition-of-done numbers for this milestone's rows.

### M9 — Release and upgrade tracks

Tasks:

- Docs: surface and core tables, ISO-deviation table, quickstart, wrapper
  example; tag v0.1; announce on Lean Zulip.
- Elaboration-proof upgrade track: machine-checked correctness proofs for
  ≥3 elaborator rules, modeled on E17.
- Stretch (each gets a plan addendum first): native Lean front-end
  (adapting opencompl/C-parsing-for-Lean4); UB-flagging mode (signed
  overflow, per Hathhorn et al., E5); iris-lean separation-logic
  integration for rung-2/3 programs (E7's adapter milestones as
  template).

Exit checks:

- A fresh WSL machine reproduces build + differential suite from README
  alone.
- Zero `sorry`, zero warnings, CI green, all suites green.

## Per-PR checklist

Every PR description answers:

- Which milestone and coverage-matrix rows does this PR address?
- Does it add both `Step` and `step?` support, with `step_iff` extended in
  the same PR?
- New surface construct? Then the elaborator rule, its golden elaboration
  tests, and end-to-end differential coverage land in the same PR, with
  the core untouched unless a core rung changes.
- Are determinism and invariant preservation proved for new families?
- Which differential benchmarks cover the change; agree/divergence counts?
- Are success, trap, and boundary cases tested?
- Does it touch a fixed design decision? (If yes: architecture-PR rules.)
- Which commands were run (`lake build`, diff suite, wrapper compile)?

Do not merge a feature transition with only an executable test and no
relational correspondence proof (E7, verbatim rule).

## Continuous checks

- each PR: `lake build`, proof guards, focused `#eval` tests, affected
  differential functions;
- deserializer or schema changes: full golden suite;
- milestone boundaries: clean build from scratch, full differential suite
  with fresh seeds, wrapper compilation, coverage-matrix review.

## Coverage ledger

Update in every PR.

| Construct | Tier | Elab/Step | step_iff | Diff tests | Status | Notes |
|---|---|---|---|---|---|---|
| int literals, vars | core 1 | — | — | max2, clamp01, abs_i, fact, gcd, sum_array, bin_search, weekday, accumulate, min3, pow2sum | Not started | M3 |
| arithmetic ops | core 1 | — | — | max2, clamp01, abs_i, fact, gcd, sum_array, bin_search, accumulate, min3, pow2sum | Not started | M3; wrap semantics (E2) |
| div/mod/shift traps | core 1 | — | — | gcd, bin_search, pow2sum | Not started | M3 |
| if/else | core 1 | — | — | max2, clamp01, abs_i, bin_search, weekday | Not started | M3 |
| while | core 1 | — | — | fact, gcd, sum_array, bin_search, accumulate, pow2sum | Not started | M3 |
| return | core 1 | — | — | max2, clamp01, abs_i, fact, gcd, sum_array, bin_search, weekday, accumulate, min3, pow2sum | Not started | M3 |
| arrays r/w | core 1 | — | — | sum_array, bin_search, accumulate | Not started | M5; OOB trap |
| direct calls | core 1 | — | — | pow2sum | Not started | M5 |
| for / do-while | surface | — | n/a | bin_search, accumulate, pow2sum | Not started | M2 elaborator |
| compound assign | surface | — | n/a | accumulate, pow2sum | Not started | M2 elaborator |
| ++ / -- | surface | — | n/a | accumulate, pow2sum | Not started | M2 elaborator |
| ?: and comma | surface | — | n/a | bin_search, min3 | Not started | M2 elaborator |
| switch | surface | — | n/a | weekday | Not started | M2 elaborator |
| side-effectful exprs | surface | — | n/a | accumulate, min3 | Not started | M2; E17 rule class |
| structs | core 2 | — | — | — | Not started | M7 |
| pointers (stack) | core 2 | — | — | — | Not started | M7 |
| heap malloc/free | core 3 | — | — | — | Planned | M8; trap discipline |
| CIL front door | pipeline | — | n/a | — | Planned | M8; E16 |
| goto, floats, VLAs, unions, threads | — | — | — | — | Excluded v1 | documented table |

## M2 correction: behavior-preservation gate (added mid-milestone)

The original M2 exit check ("coreNF holds on every elaborated output") is
necessary but not sufficient: it proves surface constructs were removed, not
that the elaborated program computes the same result as the original. A rule
that deleted a condition would pass coreNF while being semantically wrong.

M2 therefore adds a differential elaborator-correctness harness as an
explicit build step, gating all remaining elaborator work:
- an AST-to-C renderer (CStmt/CExpr/CProgram back to compilable C text);
- a script that, per corpus program, elaborates it, renders BOTH the
  original and the elaborated AST to C, runs both through the gcc oracle on
  the committed baseline inputs, and requires byte-identical output.
Behavior preservation via the oracle, not coreNF, is the real correctness
criterion for the elaborator. coreNF remains a secondary check (confirms
core-form output); the differential harness is the primary gate.

## Prompting rule 9 (added): engineering reflection before every prompt
Before writing any prompt, reflect explicitly on whether the proposed method
is good engineering practice, whether a stronger practitioner would do it
differently, and whether a better or more standard approach exists (with
evidence). The reflection precedes the prompt; its conclusions shape the
prompt. This is a check on the planner, not on the executor.

## M3 corrections (pre-M3 read against M1.5/M2 lessons)

- M4's runner, differential harness, and CI are merged into M3: M3's exit
  checks require the runner. M5-M9 keep their numbers.
- Continuation shape: StmtCont becomes a Clight-style continuation type
  (Kstop | Kseq stmts k | Kloop cond body k | Kcall frame k) so break
  unwinds to the enclosing loop and return to the enclosing call. Core form
  contains brk (from effectful-condition restructuring), so a flat statement
  list is insufficient.
- Call position: calls are statements (Clight). Core form permits a call only
  as the entire rhs of an assign or decl initializer, or as an exprstmt. The
  elaborator lifts nested calls to temporaries; coreNF rejects calls in any
  other position and requires assign op "=". evalExpr therefore never
  evaluates a call; its .call branch returns a structured trap that is
  unreachable for coreNF programs.
- Shadowing: the validator rejects duplicate declarations within a function
  (parameters and decls unique), making the flat name-keyed Env sound. This
  completes the scope item deferred from the foundation review.
- Uninitialized reads: a declaration without initializer binds the name as
  declared-but-unassigned; reading it traps (uninitRead), stricter than
  native, which reads indeterminate memory. Documented as a deviation.
- Logical && and || short-circuit in evalExpr so an unevaluated operand
  cannot trap (0 && (1/0) does not trap in C).
- Mixed-type binops follow C11 usual arithmetic conversions (6.3.1.8):
  int8 promotes to int32; int32 with int64 -> int64; int32 with uint32 ->
  uint32. Comparison and logical results are int32 0/1.
- The Lean-side differential gate is validated against an injected bug
  before it gates anything, as the elaborator gate was.
- Every transition family lands Step, step?, and its step_iff proof in a
  single prompt; proofs are never deferred against a moving definition.

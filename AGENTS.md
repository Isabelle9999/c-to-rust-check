# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

An **executable, proved-sound C-subset interpreter in Lean 4** (`lean-c-semantics`). Preprocessed C source is parsed to a JSON AST (pycparser front-end), deserialized into Lean inductives, validated, ELABORATED from a broad procedural surface (for/do-while, compound assignment, ++/--, ?:, comma, switch, side-effectful expressions) down to a Clight-discipline core (expressions pure, side effects in statements), then executed by a fuel-bounded runner over an executable step function `step?` that is proved equivalent (`step_iff`) to a relational small-step semantics `Step`. The core is verified; the elaborator is validated end-to-end by differential testing against gcc-native execution of the ORIGINAL programs, in the style of Cedar's Lean-model DRT and KCC's gcc-suite validation. A wrapper generator emits native-signature Lean functions per C function for downstream consumers (the spec synthesizer, in a separate repository).

The authoritative plan is `CToLeanPlan.md`. Read it before any milestone work. Every design decision there carries an evidence ID (E1-E15); do not contradict a fixed decision without an architecture PR that updates the plan.

## Repository layout
CSemantics/       <- Lean source (AST, semantics, runner, validation)
frontend/         <- pycparser -> JSON exporter (Python)
oracle/           <- gcc harness generator + native runner scripts
bench/corpus/     <- hand-written rung-1 benchmark programs
generated/        <- wrapper-generator output (CI-compiled, never hand-edited)
tests/            <- golden JSON, eval test files, differential seeds
CToLeanPlan.md    <- the plan; milestone tasks and exit checks
VERSIONS.md       <- pinned lean-toolchain, gcc + flags, python, pycparser

## Build / run / verify

```bash
lake build                                          # build all Lean
lake exe diff -- bench/corpus                       # differential suite vs gcc oracle
python frontend/c_to_json.py <file.c>               # parse one file to JSON
bash oracle/run_native.sh gcc "" <bench_dir>        # plain-gcc run for one benchmark
bash oracle/run_native.sh clang "" <bench_dir>      # plain-clang run
bash oracle/run_native.sh gcc \
  "-fsanitize=undefined,address -fno-sanitize-recover=all -g" <bench_dir>  # gcc+ubsan+asan
bash oracle/run_native.sh clang \
  "-fsanitize=memory -fno-sanitize-recover=all -g" <bench_dir>             # clang+msan
python3 bench/gen_baselines.py                      # regenerate all baselines (five builds)
pytest tests/ -v                                    # python tests incl. oracle harness tests
bash scripts/lean_diff.sh                           # lean differential gate
bash scripts/translation_validate.sh                # elaborator translation validation
```

`oracle/run_native.sh` requires compiler and sanitizer-flag set as explicit required arguments; no default silently picks gcc.  `bench/gen_baselines.py` compiles five build variants per program and classifies each input as DEFINED, UB, RESOURCE, or DISAGREE.  `bench/baseline/oracle-env.json` records compiler versions and flags.

A clean `lake build` plus a zero-divergence differential run is the CI gate. Warnings are errors.

## Architecture

Four layers (mirrors `CToLeanPlan.md` fixed decisions):

- **Front-end.** `frontend/c_to_json.py` (pycparser) emits JSON for the full v1 surface; Lean `fromJson?` deserializes to `CProgram`. Rejections happen here or in `validate`, never at runtime.
- **Elaborator.** Surface-to-core lowering in Lean: desugaring plus temporary introduction with fixed left-to-right order. Output satisfies `coreNF`; validated end-to-end by the differential harness (gcc runs originals, Lean runs elaborated).
- **Semantics.** Relational `Step` over `Config`; executable `step?`; `step_iff` proved per transition family; determinism and terminal theorems. Expressions are evaluated by a pure total `evalExpr` (licensed by the Clight fragment rule).
- **Runner.** Fuel iterator over `step?` with four-way result: done / trapped / invalid / outOfFuel. Fuel exhaustion is never a semantic state.
- **Consumers.** Wrapper generator producing native-signature Lean defs; differential harness comparing against gcc-native execution on seeded random plus boundary inputs.

## project rules

read CToLeanPlan.md before milestone work. cite the evidence ID when a change touches a fixed decision.
every new transition family lands Step, step?, and its step_iff extension in the same PR. never merge step? without the relational side.
every new surface construct lands its elaborator rule, golden elaboration tests, and end-to-end differential coverage in the same PR.
core semantics modules never reference surface-only constructs. coreNF is the boundary.
no sorry anywhere. guard core theorems with #guard_msgs in #print axioms.
fuel exhaustion, validation failure, and traps are three different outcomes. never conflate them.
traps are structured constructors, never strings.
semantics changes require a differential run on affected corpus functions before the PR. report agree/divergence counts in the PR description.
generated/ is tool output. regenerate it, never hand-edit it.
bench/corpus files are evidence. never modify a benchmark to make a test pass; fix the semantics or record the divergence for discussion.
deviations from ISO C (signed-overflow wrap, OOB trap) live in one README table. adding a deviation updates that table in the same PR.
new C constructs require a coverage-ledger row in CToLeanPlan.md in the same PR.
gcc torture tests are fetched by pinned script, never vendored (GPL).

## behavior
do not guess silently. state assumptions before acting.
if anything is ambiguous, ask instead of choosing.
if a simpler solution exists, say so before implementing.
if the request seems wrong or overcomplicated, say so.
do not act certain when uncertain.
report what you read in full vs sampled, with line counts. never call a sampled file read.

## code style
minimum code to solve the problem. no extra features.
no abstractions for one-time use.
short names.
no decorative dividers. no emoji.
comments: plain lowercase, a word or two, no full sentences.
no all-caps in comments or output.
match existing style when editing existing code.

## scope and diffs
only change what the task requires.
touch as few files as possible. create only files actually needed.
broad rewrites vs. targeted fix work follow exactly to instructions. 
do not refactor, reformat, or fix neighboring issues unless asked. mention them separately.
preserve existing structure unless changing it is required.

## reading code
read surrounding code before editing.
identify local conventions before introducing new patterns.
before defining anything new, search for an existing equivalent and show the raw search output.
name the existing artifact in this repo whose shape you are mirroring.
if nothing in the repo resembles your new definition, treat that as a design defect until proved otherwise.
precedence for design decisions: this repo first, then established libraries (Lean core, Std, Mathlib, pycparser), then papers (the plan's evidence base E1-E15). never lift a shape from a paper into this codebase without checking how this codebase already expresses it.
if context is missing, say so.

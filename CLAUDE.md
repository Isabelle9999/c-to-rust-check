# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

`c-to-rust-check` is an executable, proved-sound semantics of C in Lean 4,
built as a trusted reference for C to Rust migration. Its purpose: run C as
the oracle a Rust translation is checked against, label undefined behavior
with a location and C11 Annex J.2 entry, and be the C side of proofs that a
safe Rust translation, once modeled in Lean, refines the original. Most of
this is not built yet; README.md's sections are fixed: later milestones update its numbers, its Coverage paragraph and its *(planned)* markers, and keep its structure. Direction:
`docs/adr/0001-direction.md`.

Pipeline: preprocessed C is parsed to a JSON AST by `frontend/c_to_json.py`
(pycparser), deserialized into Lean, type-checked, validated, elaborated from
the surface language to a core where expressions are pure and side effects
happen only in statements, and run by a fuel-bounded runner over an
executable step function `step?` proved equivalent (`step_iff`) to a
relational small-step semantics `Step`. The core is proved; the elaborator is
validated end to end by differential testing against gcc and clang.

Each task prompt is self-contained. Do not read or create planning documents.

## Repository layout
CSemantics/       <- Lean source (AST, semantics, runner, validation)
frontend/         <- pycparser -> JSON exporter (Python)
oracle/           <- gcc harness generator + native runner scripts
bench/corpus/     <- benchmark programs: feature tests and code adapted from real projects, provenance recorded
tests/            <- golden JSON, eval test files, differential seeds
VERSIONS.md       <- pinned lean-toolchain, gcc + flags, python, pycparser

## Build / run / verify

```bash
lake build                                          # build all Lean
lake exe lean_diff <golden.json> <baseline.txt> <name> <fuel>  # one program vs its committed baseline
python frontend/c_to_json.py <file.c>               # parse one file to JSON
bash oracle/run_native.sh gcc "" <bench_dir>        # plain-gcc run for one benchmark
bash oracle/run_native.sh clang "" <bench_dir>      # plain-clang run
bash oracle/run_native.sh gcc \
  "-fsanitize=undefined,address,pointer-compare,pointer-subtract -fno-sanitize-recover=all -g" <bench_dir>  # gcc+ubsan+asan
bash oracle/run_native.sh clang \
  "-fsanitize=memory -fno-sanitize-recover=all -g" <bench_dir>             # clang+msan
python3 bench/gen_baselines.py                      # regenerate all baselines (five builds)
pytest tests/ -v                                    # python tests incl. oracle harness tests
bash scripts/lean_diff.sh                           # lean differential gate
bash scripts/translation_validate.sh [name ...]     # elaborator translation validation
bash scripts/ci_local.sh [job ...]                  # every CI job by act in docker (needs act 0.2.99 and docker)
```

`oracle/run_native.sh` requires compiler and sanitizer-flag set as explicit required arguments; no default silently picks gcc.  `bench/gen_baselines.py` compiles five build variants per program and classifies each input as DEFINED, UB, RESOURCE, or DISAGREE.  `bench/baseline/oracle-env.json` records compiler versions and flags.

A clean `lake build` plus a zero-divergence differential run is the CI gate. Warnings are errors.

## Architecture

Layers:

- **Front-end.** `frontend/c_to_json.py` (pycparser) emits JSON for the full v1 surface; Lean `fromJson?` deserializes to `CProgram`. Rejections happen here or in `validate`, never at runtime.
- **Elaborator.** Surface-to-core lowering in Lean: desugaring plus temporary introduction with fixed left-to-right order. Output satisfies `coreNF`; validated end-to-end by the differential harness (gcc runs originals, Lean runs elaborated).
- **Semantics.** Relational `Step` over `Config`; executable `step?`; `step_iff` proved per transition family; determinism and terminal theorems. Expressions are evaluated by a pure total `evalExpr` (licensed by the core's pure-expressions, side-effects-in-statements rule).
- **Runner.** Fuel iterator over `step?` with four-way result: done / trapped / invalid / outOfFuel. Fuel exhaustion is never a semantic state.
- **Validation.** Differential harnesses compare the Lean runner and the elaborated programs against the multi-oracle baselines (gcc, clang, sanitizers).

## project rules

the task prompt is the specification. if it conflicts with this file or the code, stop and ask.
every new transition family lands Step, step?, and its step_iff extension in the same PR. never merge step? without the relational side.
every new surface construct lands its elaborator rule, golden elaboration tests, and end-to-end differential coverage in the same PR.
core semantics modules never reference surface-only constructs. coreNF is the boundary.
no sorry anywhere. guard core theorems with #guard_msgs in #print axioms.
fuel exhaustion, validation failure, and traps are three different outcomes. never conflate them.
traps are structured constructors, never strings.
semantics changes require a differential run on affected corpus functions before the PR. report agree/divergence counts in the PR description.
bench/corpus files are evidence. never modify a benchmark to make a test pass; fix the semantics or record the divergence for discussion.
deviations from ISO C (signed-overflow wrap, OOB trap) live in the deviation table in docs/semantics.md. adding a deviation updates that table in the same PR.
new C constructs are documented in docs/semantics.md in the same PR.
a change to a public interface or to the semantics gets an ADR in docs/adr/.
gcc torture tests, when added, are fetched by a pinned script, never vendored (GPL).
public text names no companies, organizations, other projects, papers, or people. allowed: tools, dependencies, and data the repo runs or downloads; the C standard (ISO/IEC 9899 and ISO/IEC TS 6010) and the x86-64 System V ABI; license notices in THIRD_PARTY_NOTICES.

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
precedence for design decisions: this repo first, then Lean and pycparser, then design precedent cited by name in the task prompt. never lift a shape from an external source into this codebase without checking how this codebase already expresses it.
if context is missing, say so.

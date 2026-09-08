# Sources

Tracking file for every paper, repository, and reference used in this
project's design. Evidence IDs (E1-E15) match `CToLeanPlan.md`. When a new
source informs a decision, add it here and cite its ID in the plan.

## Core evidence

| ID | Citation | Link | Role in this project |
|---|---|---|---|
| E1 | Krebbers. *The C standard formalized in Coq* (PhD thesis, Radboud, 2015); "An operational and axiomatic semantics for non-determinism and sequence points in C" (POPL 2014); "A typed C11 semantics for interactive theorem proving" (CPP 2015) | https://robbertkrebbers.nl/research/ch2o/ | The operational + executable semantics pair with soundness/completeness proofs, for C specifically; catalog of C11 pitfalls (sequence points, memory model) consulted before rung-2 work |
| E2 | Leroy. *CompCert C verified compiler* (manual, v3.x); Leroy & Blazy memory model papers | https://compcert.org/man/manual.pdf | Block-based `(block, offset)` memory model for rung 2; machine-integer semantics; precedent for documented defined semantics beyond ISO ("gives a defined semantics to more programs than ISO C") |
| E3 | Blazy & Leroy. "Mechanized semantics for the Clight subset of the C language." *J. Automated Reasoning* 43(3), 2009 | https://xavierleroy.org/publi/Clight.pdf | The rung-1 fragment rule, verbatim: assignments and calls are statements, expressions are pure, motivated by determinism of evaluation |
| E4 | Memarian et al. "Into the depths of C: elaborating the de facto standards." PLDI 2016 (Distinguished Paper); Memarian, *The Cerberus C semantics* (UCAM-CL-TR-981, 2023) | https://github.com/rems-project/cerberus | Executable reference semantics as test oracle; elaboration into a simpler core; front-end boundary: preprocessed C in, no preprocessor modeling |
| E5 | Ellison & Roşu. "An executable formal semantics of C with applications." POPL 2012; Hathhorn, Ellison & Roşu. "Defining the undefinedness of C." PLDI 2015 | https://github.com/kframework/c-semantics | Validation methodology: executable C semantics tested against the GCC torture suite (99.2% of 776 programs); the "acts like gcc" differential principle; UB catalog for the M8 UB-flagging mode |
| E6 | AWS Cedar team. "How We Built Cedar: A Verification-Guided Approach." FSE 2024 (arXiv:2407.01688); cedar-spec repository; Lean case study | https://github.com/cedar-policy/cedar-spec ; https://lean-lang.org/use-cases/cedar/ | The Lean-native architecture precedent: executable Lean model + differential random testing against a production implementation on millions of inputs; CI-gated releases; PBT alongside DRT; Lean eval speed (~5 microseconds/test) making DRT practical |
| E7 | Iris migration plan (internal working document, `IirisMigration.md`) | internal | The `Step`/`step?`/`step_iff`/fuel-runner target shape validated at production scale (Wasm); structured `TrapReason`; validation-as-front-end; per-PR checklist and coverage-ledger discipline |
| E8 | opencompl. lean-mlir: a minimal development of SSA theory | https://github.com/opencompl/lean-mlir | Repository structure (Research Codebase Manifesto); `#guard_msgs in #print axioms` no-sorry guard pattern; CI standards for Lean projects |
| E9 | Pierce et al. *Software Foundations*, Vol. 1 (Logical Foundations, Imp) and Vol. 2 (PLF) | https://softwarefoundations.cis.upenn.edu/ | Canonical relational-semantics constructor shapes for assign/if/while |
| E10 | Yang, Chen, Eide & Regehr. "Finding and understanding bugs in C compilers." PLDI 2011 (Csmith) | https://users.cs.utah.edu/~regehr/papers/pldi11-preprint.pdf | Randomized differential testing as the established validation method for C implementations |
| E11 | Bendersky. pycparser | https://github.com/eliben/pycparser | Phase-1 front-end: battle-tested pure-Python C99 parser feeding the JSON AST export |
| E12 | Beyer et al. SV-COMP / sv-benchmarks; task-definition format 2.0 (SV-COMP 2024 report, Springer LNCS) | https://github.com/sosy-lab/sv-benchmarks | Published benchmark task format for M7 imports; the community C benchmark pool this interpreter unlocks |
| E13 | GCC C-torture test suite | https://gcc.gnu.org/onlinedocs/gccint/C-Tests.html | Executable-semantics validation corpus for M7, per E5's methodology; fetched by pinned script, never vendored (GPL) |
| E14 | opencompl/sail-riscv-lean; BasisResearch/ship-your-interpreter | https://github.com/opencompl/sail-riscv-lean ; https://github.com/BasisResearch/ship-your-interpreter | Rejected-alternative evidence for the machine-level (RISC-V) route: the Lean Sail model is non-executable (README), and machine-level interpretation cost ~383k steps for three toy computations |
| E15 | Sammler et al. "RefinedC: automating the foundational verification of C code with refined ownership types." PLDI 2021; Pulte et al. "CN: verifying systems C code with separation-logic refinement types." POPL 2023 | https://plv.mpi-sws.org/refinedc/ ; POPL 2023 | Positioning/novelty: foundational C verification exists in Rocq; no executable C interpreter exists in Lean 4 |

## Superseded / idea-provenance only

| Source | Link | Status |
|---|---|---|
| Apoth3osis. "Verified Compilation from Lean to C: A Proof-Carrying Pipeline with Minimal Trust" (non-peer-reviewed whitepaper) | n/a (PDF in project files) | Opposite direction (Lean→C). Contributed the fragment-ladder framing to early discussions; that idea is now attributed to its published pedigree (E2 staged subsets, E3, E1 incremental coverage). Not cited in the plan. |

## Adjacent systems (paper positioning, not design evidence)

| Source | Link | Relevance |
|---|---|---|
| Ho & Protzenko et al. Aeneas (ICFP 2022) + Charon | https://github.com/AeneasVerif/aeneas | The translation (not interpretation) route into Lean, for Rust; the front-end-binary + Lean-back-end shape we mirror; complements this project in the synthesizer pipeline |
| Cajal. Talos: WebAssembly interpreter in Lean 4 | https://github.com/cajal-technologies/talos | The adjacent Lean interpreter project (Wasm level); differentiation: source-level C semantics vs bytecode-level |
| eisbaw. Clift: lifting C into Lean 4, AutoCorres2-inspired (WIP) | https://github.com/eisbaw/Clift | The adjacent C-in-Lean project: clang AST → Python importer → monadic lifting for interactive Hoare/separation proofs; clang and the importer sit inside its TCB. Differentiation: we build an executable, differentially-tested interpreter oracle with a proved Step/step? equivalence; Clift builds an interactive-verification lifter. Discovered 2026-09; triggered narrowing of our novelty claim (see plan E15) |
| Wen et al. "AutoSpec" (CAV 2024) | CAV 2024 proceedings | C-side specification generation over Frama-C; the comparison class this interpreter enables at the paper level (M5) |
| Frama-C / ACSL / WP | https://frama-c.com | The established C specification/verification platform; deductive-verification baseline ecosystem for comparisons |
| Miri (Rust MIR interpreter) | https://github.com/rust-lang/miri | The dynamic-interpreter-for-UB-detection precedent informing the M8 UB-flagging mode framing |

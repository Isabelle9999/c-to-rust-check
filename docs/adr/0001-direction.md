# 0001 Direction: a reference C semantics for C to Rust migration

Status: accepted, 2026-10-06

## Context

Moving C code to Rust is funded and encouraged by government policy, and
automatic translators exist, both rule-based and model-based. None of them can
show that a translation keeps the original program's behavior:

- Translators, and the benchmarks that evaluate them, judge a translation by
  its tests, so the evidence is bounded by test coverage.
- Inputs whose behavior is undefined in C have no correct expected output, so
  test-based evaluation sets them aside or handles them informally.
- Tools that verify Rust in Lean cover safe Rust and do not model C, so the C
  original stays outside any proof.

We know of no C semantics that is at once executable, proved sound, written in
Lean, validated against real compilers, and usable next to a Lean model of
safe Rust.

## Decision

This repository is a reference semantics of C for checking C to Rust
migrations:

1. It runs C as a trusted oracle. A translation is checked by running the
   original C under this semantics and the translated Rust natively on the
   same inputs, including inputs beyond the project's own tests.
2. It labels undefined behavior automatically, with a source location and the
   C11 Annex J.2 entry, so a divergence caused by undefined behavior in the C
   original is not reported as a translation bug.
3. It is the C side of proofs that a safe Rust translation, once modeled in
   Lean, refines the original C.

## Consequences

- The Rust side of the oracle runs as a native binary. This covers unsafe
  Rust, which automatic translators often emit. Proofs cover safe Rust only.
- Defined mode reproduces the concrete behavior of gcc and clang. A detection
  mode reports undefined behavior instead.
- New test programs come from public migration test suites first, with their
  license terms honored in THIRD_PARTY_NOTICES.
- The memory model is designed so that C values, arrays, and structs can be
  related to a Lean model of the corresponding Rust values.

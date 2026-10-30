# 0017 Detection mode

Status: accepted, 2026-10-30

## Context

Signed overflow and the undefined left shifts (C11 6.5p5, 6.5.7p4) wrap in
this semantics, as gcc and clang do at run time, so a run reproduces what a
compiled program prints. That is what the differential gate needs, and it
is why the deviation table lists them. It also means a run cannot say that
an input is one C leaves undefined: the refinement proof of ADR 0016 had to
write its definedness condition by hand.

## Decision

A run has a mode, chosen at its start and kept by every call. Defined mode
is the default and is unchanged. In detection mode a signed `+`, `-`, `*`,
unary `-` or `<<` whose mathematical result lies outside its type traps
with `Trap.signedOverflow`, and a negative value shifted left traps with
`Trap.negativeShift`. Every other rule is the same in both modes.

The mode is a field of `Env`, `detect`, rather than a parameter of the
evaluator: every expression is already evaluated in an `Env`, so no
signature changes, and the two rules that build a callee's environment copy
it from the caller's. `Step` and `step?` change only where they build a
callee's environment, `step_iff` keeps its proof, and `run_not_stuck`
holds in both modes.

## Grounds

C11 6.5p5 and 6.5.7p4. `runDetectOracle` checks the mode against the
sanitizer builds: on 5,531 corpus inputs the baselines record as defined,
both modes give the same result; on the 141 inputs a sanitizer flags (two
programs, `pair_order` and `ub_arith`), detection mode traps. The trap-class
test reaches both new traps, one of them inside a call. Detection mode
found one overflow in this repository's own test fixture, which relied on
wrapping; the fixture was corrected.

## Consequences

The deviation table's two wrap rows hold in defined mode only. A
definedness condition can now be stated as "the detection-mode run does
not trap" instead of being written per program. Not detected yet: strict
aliasing (it needs the general pointer casts, which come later), and the
other undefined behaviors already trap in both modes.

## Alternatives considered

A parameter of `evalExpr` and every function that calls it: the same
behavior with more code changed and every test call site edited. Making
detection the only mode: a run would no longer match the compilers on the
inputs where they wrap, which is what the differential gate compares.

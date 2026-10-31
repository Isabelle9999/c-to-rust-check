# 0018 Undefined behavior report

Status: accepted, 2026-10-30

## Context

A trap said what went wrong (`Trap.divByZero`) but not which undefined
behavior of C it is, so a reader had to find the rule in the standard. To
check a translation against the C, a tool needs that per input, in a form
it can read: defined with the result, undefined with the rule and the
place, or cut short by a budget of ours. Detection mode (ADR 0017) used
two traps for left shifts, while C11 has one entry for them.

## Decision

Each trap names the entries of C11 Annex J.2 it is: `Trap.j2`, with the
clauses J.2 cites for each entry in `j2Clause`. J.2 is an unnumbered list;
entry n is its n-th bullet, counted in order in the C11 text (203 in all).
`docs/semantics.md` §5.5 is the table, with a policy and a test per row.
Every trap has one entry except `crossObjectPtrOp`, which is two (48 for
subtraction, 53 for relational operators).

The detection-mode left-shift trap is `badLeftShift`, raised for a
negative left operand and for a result outside the type, J.2's one entry
for both (52). It replaces `negativeShift`; a shift's out-of-range result
no longer raises `signedOverflow`, which is now J.2's entry 36 only.

## Report

`crun --report` prints the run as one JSON object, in detection mode:
`outcome` is `defined` (with `result`), `undefined` (with `trap`, `j2`,
`clauses`, `loc`) or `resource` (with `limit`, `fuel` or `memory`, and
`loc`), and every object has `steps`. Exit codes are unchanged. A resource
outcome is never undefined behavior and never a result: the step budget
bounds loops and recursion alike, and the 16 MiB limit bounds objects.
The differential gate still fails on a defined input that exhausts fuel,
since the budget is ours to set.

## Grounds

ISO/IEC 9899:2011 Annex J.2 and the clauses each entry cites. The table is
pinned by `runUbTable`, which compares its rows with `Trap.j2` and
`j2Clause`; every trap in it is reached by `runTrapClasses`, the left
shift both ways. The detect oracle now checks the trap against the
sanitizer's own label for each flagged input.

## Consequences

A per-input report exists for the oracle and for a translation check to
read. Not yet in the table: entry 35 (unsequenced side effects), which the
sequencing check will reject before a run; every J.2 entry for a construct
the fragment does not accept is out of scope until it does.

## Alternatives considered

Keeping `negativeShift` and `signedOverflow` for shifts: a shift's
undefined behavior would name the entry for `+ - *`. Numbering by the
clause alone (6.5.7): one clause holds several entries (51 and 52), so the
entry would be ambiguous. A recursion depth limit to mirror a native stack
overflow: the step budget already ends such runs, as a resource outcome.

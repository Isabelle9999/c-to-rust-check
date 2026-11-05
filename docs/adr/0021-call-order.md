# 0021 Call order

Status: accepted, 2026-11-04

## Context

A called function's body is indeterminately sequenced with the rest of
its expression (C11 6.5.2.2p10): it runs entirely before or entirely after
each other evaluation, in an order C leaves unspecified. The elaborator
fixes one order, left to right, so for `f(p) + g(p)` with both writing
`*p`, or `x + f(&x)` with `f` writing `x`, a run gave one of the results
C allows and said nothing of the others. gcc and clang give different
ones for such programs. Unspecified is not undefined: the run must not
trap, but a translation that takes the other order is not wrong.

## Decision

- The elaborator lists a call among the accesses of its operand as a
  call entry, `(guard, true, f(t))` in `unseq`, `t` the variable that
  takes its result. It pairs with any memory object and any other call,
  so the checks of ADR 0019 include it where the other side has either.
  A call that is a whole assignment's right operand is checked against
  the target's accesses. `evalExpr` skips call entries.
- `runObs` runs `step?` with an observer that keeps, for each active
  call, its footprint: the bytes its statements read and write, its own
  calls' included, recorded under the result variable when it returns.
  At a check, a call entry whose guard holds is compared with the other
  side's memory accesses and calls' footprints, and a byte one writes and
  the other touches gives a note: the check's location and the calls.
- The run goes on with its result, which C allows. `crun` prints each
  note to stderr; `--report` lists them under `order`.

## Grounds

Footprints are what the order can change: a call can only reach the
caller's objects through memory, and the result can only change when
one evaluation writes what another reads or writes. The observer reads
the configurations `step?` produces and changes none, so `Step`,
`step?` and their theorems stay as they are, and `runObs_run` proves
its result is `run`'s. The cost is one footprint per active call,
linear in the run.

## Consequences

A note says another order can change the result, not that it does: two
calls storing the same value are noted. Checks with call entries appear
in three corpus programs and take steps; only `stored_values` has notes
(`runCallOrder`). A conflict whose object depends on call order, left
out by ADR 0019, is now reported as order-dependent; undefined behavior
that only another order would reach is still not found.

## Alternatives considered

Running every allowed order and reporting every result: exact, but
exponential in the calls, and `Step` would become nondeterministic,
changing the determinism theorems. Footprints, then replaying the noted
expression in the other orders to keep only notes whose result differs:
exact notes, but it needs saving and restoring configurations and
elaborating each order. Deciding it statically: what a call touches is
known only when it runs.

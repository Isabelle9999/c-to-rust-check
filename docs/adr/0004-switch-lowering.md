# 0004 One switch lowering for every case shape

Status: accepted, 2026-10-11

## Context

The elaborator previously lowered a `switch` only when every case ended in
`break` and had no other free break: fall-through, a case ending in
`return`, a last case without `break`, a `break` inside an `if`, and
pycparser's representation of stacked labels (`case 1: case 2: s` as case 1
with an empty body, then case 2) all left the surface `switch` unlowered.
`fullPipeline` never checked core form, so such a program reached the
runner and `step?` returned `none` on it — `crun` printed `STUCK` (exit 7)
for C the front end otherwise accepts and gcc and clang run without
complaint.

## Decision

Number every case entry 1..n in source order, the default included (an
empty body — a stacked label — is just a body like any other), and lower
every switch, regardless of shape, to:

```
T t = <controlling expression>;    (T is its promoted type, 6.8.4.2p5)
U x; ...                           (hoisted declarations)
int k = d;                         (d: the default's number, else n + 1)
if (t == (T)c1) k = 1; else if (t == (T)c2) k = 2; ...
while (1) {
    if (k <= 1) { body1 }
    ...
    if (k <= n) { bodyn }
    break;
}
```

Execution enters at the first matching case, or the default wherever it
sits (`k`'s initializer), and falls through — the guards are `k <= i`, not
`k == i` — until a `break` leaves the one-pass loop or a `return` leaves
the function; a `break` inside an `if` or an inner loop still targets its
own nearest enclosing loop or switch, now uniformly a `while`. A variable
declared at the top level of a case's statements is hoisted ahead of `k`,
as a bare, non-const redeclaration; the declaration's own place keeps only
its assignment (nothing, if it had none), so a jump to a later case skips
just the initializer, not the object's existence.

`CSemantics/Run.lean`'s `fullPipeline` now also runs `checkCoreForm` on the
elaborated program, between validating it and `checkConversions`: after
this lowering nothing the front end accepts should reach the runner not in
core form, and this makes any future gap a located rejection (exit 3)
instead of a `step?` stuck state.

Items before the switch's first case label become a leading, unlabeled
case entry of their own (C11 6.8.4.2p7's own example): numbered like any
other, but the if-chain and the default's own position never select it,
so it never runs — the lowering still hoists any declaration out of it the
usual way. Three checks run on the surface switch before any of this
(`CSemantics/Types.lean`'s `checkSwitchLabels`): the controlling
expression must be of integer type (`NotScalar` otherwise, 6.8.4.2p1);
after converting every case constant to that expression's own promoted
type, no two may be equal (`DuplicateCase`, 6.8.4.2p3); and no switch may
carry more than one `default` (`DuplicateDefault`, 6.8.4.2p3).

## Grounds

C11 6.8.4.2p4 (a switch jumps to, into, or past its body according to the
controlling expression and its case and default labels) and p5 (the
controlling expression undergoes the integer promotions and each case
constant converts to that promoted type; control goes to the matching
case, else to the default label, else past the body); its p7 example (an
object declared in a switch body exists from the start of the body, but a
jump past its declaration skips the initializer and leaves it
indeterminate); C11 6.2.4p6 (an automatic object's lifetime is its
enclosing block's, not its declaration's); C11 6.8.6.3 (`break`
terminates the smallest enclosing `switch` or iteration statement).

## Consequences

No `Step`, `step?`, or `step_iff` change, and no new proof: the lowering
uses only constructs already in core form and already proved — `while`,
`if`, `break`, assignment, and declaration — so every switch, of any shape,
runs on the same rules a `while` loop already does.

The front end's rejection of `continue` (`frontend/c_to_json.py`) becomes
load-bearing rather than incidental: supporting `continue` inside a
lowered switch would mean passing it through this one-pass loop to
whichever loop C's `continue` actually targets, which this lowering does
not do.

Once core form has its own block statement, the lowered switch belongs
inside one, so its hoisted objects' lifetimes end with the switch body
(C11 6.2.4p6) instead of with the enclosing statement list. Until then
the difference cannot be observed: no object's address can be taken.

## Alternative considered

A `switch` statement in core form with its own `Step`, `step?`, and
`step_iff` family. Rejected: it would duplicate proof work the `while`/`if`/
`break` rules already did, for no behavior a lowering using them can't
already express.

# 0003 Implicit conversions: explicit at the elaborator, checked by validation

Status: accepted, 2026-10-10

## Context

C converts a value to its destination's type at four points without any
cast appearing in the source: assignment, initialization, argument
passing, and return. The executable semantics previously performed no
such conversion at these points, converting only at an explicit cast.

## Decision

The elaborator inserts a cast wherever C converts a value implicitly:
assignment (6.5.16.1), initialization (6.7.9p11), argument passing
(6.5.2.2p7), and return (6.8.6.4p3). It also types the `?:` and `switch`
temporaries it introduces by C's own rules — `?:`'s common type
(6.5.15p5) and the `switch` controlling expression's promoted type
(6.8.4.2p5) — rather than by a fixed guess, so a value at either site
reaches its destination through the same, single conversion rule as
every other site, not narrowed early and then widened back. Core form is
type-exact at all of these sites as a result, and validation checks that
it is. The step rules convert a value only where a cast already appears
in the core program; they gain no new conversion behavior of their own.

## Grounds

C11 6.5.16.1p2, 6.5.16.2p3, 6.5.2.4p2 (assignment, compound assignment,
`++`/`--`), 6.7.9p11 (initialization), 6.5.2.2p7 (argument passing),
6.8.6.4p3 (return), 6.5.15p5 (`?:`'s common type), 6.8.4.2p5 (the
`switch` controlling expression and its case constants). The oracle
compilers' own syntax trees show an explicit conversion node at each of
these points, confirming the elaborator's placement matches where a real
C implementation performs the conversion.

## Consequences

The step rules and their proofs are unchanged: every rule that already
converts a value does so only by evaluating a `.cast` node already
present in the core program, a case the rules and proofs already cover.
The core rendered back to C, after elaboration, shows these casts
explicitly where the original surface program had none.

## Alternative considered

Converting inside each step rule that assigns, initializes, passes an
argument, or returns, rather than in the elaborator. Rejected: this needs
every variable's declared type available in the runtime environment
(today the environment carries only values, not declared types), and
reopens the step-rule proofs that this change leaves untouched.

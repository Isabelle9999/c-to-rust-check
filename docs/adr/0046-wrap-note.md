# 0046 Where unsigned arithmetic wrapped

Status: accepted, 2026-12-20; withdrawn by 0048, which removed the note

## Context

A translation may be allowed to stop where C's unsigned arithmetic wraps: a
project declares that as an accepted difference. Such an entry may excuse a
difference only on an input where the C did wrap, or it would excuse any
stop at all. The compiled C does not say that it wrapped, since nothing went
wrong: 6.2.5p9 reduces the result modulo one more than the type's maximum.
So the semantics has to say it, and where.

## Decision

- **A note of the observer.** `Obs.wraps` is a list of locations, empty by
  default, beside the order notes of ADR 0021 and the leaks of ADR 0030. It
  is kept in detection mode alone.
- **What wraps.** `wrapsE` (`CSemantics/Run.lean`) walks an expression as
  `readsE` does, with its rule for `&&` and `||`, and finds a `+`, `-` or
  `*` whose converted operands (`conv`) have an unsigned type, or a unary
  `-` of one, with a mathematical result outside the type. An operand that
  is indeterminate or traps gives none, and neither does a pointer's
  arithmetic. The elaborator's checks (`unseq`, `quiet`) are not looked at:
  they hold copies of what the program evaluates elsewhere, or does not
  evaluate.
- **What is looked at.** `stepExprs` gives what a step evaluates, reads and
  stores to. It was the first half of `stepFoot`, which now calls it, so the
  two cannot drift. The expressions are evaluated in the memory the step
  evaluates them in (`seen`).
- **Where.** `noteWraps` adds the location a signed overflow at that step
  would trap at (`trapLoc`): the statement's, and the loop's for a test after
  its body, where the current location is still the body's last statement.
  Each location is there once, in the order first met.
- **The last step.** `observe` sees the steps that go on. A `return` from
  the entry function and a call to `exit` evaluate an expression and end the
  run, so `runObs` notes their wraps there.
- **The program's alone.** Nothing is noted inside the library's own
  functions (`libLoc`): `strtoul` of `"-5"` negates in `unsigned long long`
  (7.22.1.4p5), which the program did not write. An argument the program
  passes is the program's.
- **In the report.** `crun --report` and the `--outcome` file have `wraps`, a
  list of `file:line:col` strings, for a defined run or an exit, and no such
  key when there are none. `crun --detect` prints nothing for it.

## Grounds

A trap would be wrong, since the behavior is defined: detection mode gives
a defined run the result defined mode gives (ADR 0017), and every hash in
the corpus would stop. A field of the configuration, written by the steps,
would be a state of C that C does not have; `Step`, `step?` and each theorem
over them would carry it, for something no later step reads. The observer
reads the configurations the run goes through and changes none, and
`runObs_run` proves the result is `run`'s whatever it holds.

A leak and an order note each get a line on stderr because a programmer
wants to hear of them. A wrap is often the point: a hash, a checksum or a
random number generator wraps on most of its turns. A line for each would
bury the two others, and the one who needs the list is a program that reads
the report.

A shift that loses bits and a conversion that reduces its value are out
because what the note excuses is arithmetic that stops when it is out of
range. 6.5.7p4 and 6.3.1.3p2 define both by a reduction of their own, and a
translation writes them with operations that reduce too. With them in, an
input where only a cast reduced a value would excuse a stop that has nothing
to do with it. `unsigned char` arithmetic is `int` arithmetic
(6.3.1.1p2), so the reduction of its result is the store's conversion.

clang's `-fsanitize=unsigned-integer-overflow` reports the same four
operators. Built with it and run once, outside the gates, on 888 baseline
inputs spread over the function-level corpus programs, it gave the lines
`wraps` gives on every one, 294 of them with a wrap. On the fixture it gave them in
each case but the `do` loop's, whose test it places on the test's own line.

The statement is the finest location the semantics has (an expression
carries none), and it is enough to look at the translation beside it.

## Consequences

A note says that the statement wrapped, not which operator did, nor how
often. Two statements at one location, which a macro can give, are one note.

A translation that computes `unsigned char` sums in a type of 8 bits can stop
where the C does `int` arithmetic and a reducing store. The C did not wrap
there by this note, so such a stop stays a difference no entry names.

The initializers of objects with static storage are computed before the first
step, and their wraps are not noted. They are constant expressions, the same
on every input.

A run in detection mode looks at each step's expressions a second time. The
longest corpus run, `avl_tree` at 15,840 steps, takes 54.1 ms where it took
48.6, the front end apart (the median of 40); a run in defined mode takes
what it did. No step changes and the semantics version stays 26.

## Alternatives considered

Building the C with a sanitizer that reports unsigned wraps: only one of the
two compilers has one, it would be a sixth build, and it tells of the
compiled C where the rest of the verdict is the semantics'. Deciding it from
the source, by whether the program has unsigned arithmetic at all: nearly
every program does, so the entry would excuse every stop. Having `evalExpr`
return the wraps with the value: exact and evaluated once, but every proof
over it would carry the list. Noting every wrap with its operands: a list as
long as the run, where the question is whether and where.

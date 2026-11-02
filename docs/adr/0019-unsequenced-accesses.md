# 0019 Unsequenced accesses

Status: accepted, 2026-10-31

## Context

C11 6.5p2 makes it undefined for one evaluation to write a scalar object
that another evaluation, with no order between them, reads or writes
(J.2 entry 35). The elaborator fixes one order, left to right, so a run of
`i = i++ + 1` gave a value where C gives none. The plan was a static check
rejecting such expressions, with conservative aliasing for pointers.

## Decision

The run detects it, per input. For each pair of evaluations with no order
between them, the elaborator lists the accesses each makes (lvalues, with
a write flag and a guard for the unused operand of `&&`, `||` and `?:`)
and adds `unseq a b`, a core expression, as a statement after both have
run. It evaluates each access to its object, a variable's name or a memory
range, and traps with `Trap.unsequenced` when a write on one side shares a
byte with an access on the other. The object is the one the access has
when it happens: where an operand's value is used by a statement before
the check and later code of the expression may change an index, pointer
or condition, the elaborator keeps the guard and address in snapshot
temporaries, taken with `quiet` (0 where the operand would trap) so a
snapshot never traps before the program does, and drops the ones no check
reads. `++` and `--` store as `+= 1` does. A read is checked against the
side effects inside its own address (`a[a[0]++]`, 6.5.2.4p2); an
assignment's value, and a member of it, is the value stored, not a read. An assignment's store is checked only
against the side effects in its operands that do not precede their
values: one inside a call's arguments precedes the call, and one before a
`,`, `&&`, `||` or `?:` sequence point precedes what follows, so
`x = f(x++)` and `x = (x++, 5)` are defined (6.5.16p3, 6.5.2.2p10). A
pair whose accesses can never be one object gets no check. Accesses inside
a called function do not count: a call's body is indeterminately
sequenced with the caller (6.5.2.2p10).

`unseq` is pure, like division: it is evaluated by `evalExpr` inside an
expression statement, so `Step`, `step?` and their proofs gain no rule.

## Grounds

A static check is wrong both ways: with conservative aliasing it rejects
programs C defines (`*p = (*q)++` with `p` and `q` different), and with
names alone it misses the pointer cases; deciding it in general means
deciding whether two pointers are equal. C also makes the expression
undefined only when it runs, so rejecting the program is stricter than C.
Executable C semantics detect it during the run for these reasons. The
check compares the objects each side touches, so it finds the conflict
whichever order the elaborated program uses. `runUnseq` runs
`tests/locations/unsequenced.c`: its undefined inputs trap on their lines,
and its defined ones give the values gcc and clang give. No corpus
program's elaboration has a check.

## Consequences

Entry 35 is in the undefined behavior table, and `crun --report` names it.
Two calls in one expression whose result depends on which runs first,
`f(p) + g(p)` with both writing `*p`, are unspecified, not undefined, and
are not reported yet: that needs the objects each call touches at run
time, a separate mechanism. For the same reason a conflict whose object
depends on which order a call runs in is checked in the order the run
uses. An expression with a side effect in an arm of
`?:` or the right operand of `&&` or `||` gains one temporary recording
which ran.

## Alternatives considered

A static check, rejected above. Tracking every access in the run state:
the same answer, with every load and store and `evalExpr` itself changed,
for accesses the elaborator already knows. Checking at each access in run
order, with the objects written since the last sequence point: it misses a
read that runs before the write, as in `i + i++` run left to right.

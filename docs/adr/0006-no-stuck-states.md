# 0006 No stuck states

Status: accepted, 2026-10-13

## Context

`docs/semantics.md` said `step?` is total on validated core programs, but
no theorem said so, and it was false: `a[i] = f(x)`, with `f` returning
the element's type, was core form, the elaborator kept it, and `step?` has
no rule storing a call result anywhere but a variable, so `run` returned
`.stuck` (crun prints `STUCK`, exit 7) for a program gcc and clang compile
and run.

## Decision

The elaborator stores a call result straight into a variable only; for any
other target it declares a temporary of the callee's return type, calls
into it, and assigns the temporary to the target, as it already did when
the two types differ. Core form (`coreNFStmt`) admits only statements
`step?` has a rule for: a call on the right of `=` only when the target is
a variable; an assignment target that is a variable or `a[i]` with `a` a
variable; and a `brk` only inside a `whl` body (its new `inLoop`
argument), which `validate`'s `checkBreaks` already required.

`Runnable` (`CSemantics/Run.lean`) is the invariant: every statement left
to run, in the continuation, in each suspended caller's continuation and
in every function body, is core form, each `brk` among them has a `loop`
frame below it (`contOK`), and a `loop` frame sits only under a `seq`.
`step_progress` proves `step?` is never `none` on a `Runnable` config,
`step_runnable` that every `Step` keeps a config `Runnable`, and
`run_not_stuck` that `runProgram` never returns `.stuck` for a program
`fullPipeline` accepts: its initial config is `Runnable` because
`checkCoreForm` passed on every function in `validate`'s table.

## Grounds

C11 6.5.16p3: the operands of an assignment are evaluated unsequenced and
the store comes after both, so evaluating the call before the target is an
order C allows; 6.5.2.2p10: the called function's body is indeterminately
sequenced with the caller's other evaluations. 6.8.6.3p1: a `break`
appears only in a loop or switch body.

## Consequences

No `Step` or `step?` change, so `step_iff` is unchanged. A program that
assigns a call result to an array element runs instead of getting stuck.
`coreNF` admits fewer statements: a call stored into anything but a
variable (the elaborator no longer produces one), an assignment to anything
but a variable or `a[i]` (the type checker and the exclusion of `*` already
stop those), and a `brk` outside a loop (`validate` rejects it first).
`noncall`, `seqCanPop`, `unwindToLoop`, `coreNFExpr`, `coreNFStmt` and
`coreNFFunc` are public so the proofs in `Run.lean` can unfold them. A new
transition rule extends `step_progress` and `step_runnable` alongside
`step_iff`.

## Alternative considered

A `Step` rule (and `step?` case) storing a call result into an array
element on return, with the frame's destination widened from a variable
name. Rejected: each destination kind (an array element now, `*p` once
pointers run) would need its own call and return rules and `step_iff`
cases, while the temporary reuses the existing ones.

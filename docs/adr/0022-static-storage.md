# 0022 Static storage

Status: accepted, 2026-11-05

## Context

C11 6.2.4p3 gives an object declared at file scope, or in a block with
`static`, static storage duration: it exists for the whole run and is
initialized once, before it starts. The front end rejected file-scope
objects and read a block-scope `static` as an ordinary local, so a
function counting its calls in one returned 1 every time, where gcc and
clang count. Its initializer must be a constant expression (6.7.9p4), and
without one the object is zero (6.7.9p10).

## Decision

- Each static is a `CStatic` in `CProgram.statics`: name, type,
  initializer, location. JSON schema 9 adds the `statics` array.
- The front end makes one name mean one static in every function: a
  block-scope static, and a file-scope object named like a declaration
  inside a function, get a name nothing else in the file has, as names in
  nested blocks already do (ADR 0007); locals and parameters keep theirs,
  so the oracle harness still finds an entry function's parameters by
  name. A file-scope object's declarations merge into one (6.9.2), and
  `validate` checks their types are compatible; a block-scope `extern`
  names it.
- `validate` accepts as an initializer only a constant expression of
  6.6: an integer constant expression for an integer, a null pointer
  constant or an address constant for a pointer. The elaborator replaces
  an integer one by its value and lowers a pointer one to core form.
- `initStatics` allocates a block for each static, writes zero to all its
  bytes, then each initializer's value, and makes a `const` one read-only.
  `initConfig` starts every run from that memory, and `Config.statics`
  maps each static to its block. Every function starts with the statics
  among its objects, so a static is read and written as `*&x`, like any
  memory object.
- An initializer that traps is rejected by `fullPipeline`
  (`StaticInitTrap`). A static that cannot be placed (past the 16 MiB
  object limit) makes the run the memory outcome, as an object in a block
  does.

## Grounds

Static initialization happens before the run (5.1.2p1) and its
initializers are constants, so it is the same for every run and is not a
step: `Step` changes only in what a call's environment starts with, and
`step_iff`, `step_det` and `run_not_stuck` hold as before.
`statics_unchanged` proves no step changes the table. Zero bytes read as
0 for an integer and as a null pointer, which is what 6.7.9p10 requires
on x86-64. Reading statics through the object path reuses every memory
rule already proved, including its traps, so a write through a pointer to
a `const` static traps `constWrite`. Since a trapping initializer traps in
every run, rejecting it reports the same fact before any input is chosen.

## Consequences

A program that used a block-scope static gives C's result now; the
semantics version goes to 6. Every function's environment holds every
static, so `Env.objs` is as large as the statics plus its own objects.
Initializers `{ ... }`, string literals and compound literals come next;
a static of array, struct or union type can only be zero until then.
Linkage across files waits for more than one translation unit.

## Alternatives considered

Running the initializers as statements before the entry function: the
traps would be run-time traps, but a `const` static could not be written
by an ordinary store, and every run would take steps for work that is
the same each time. A second table looked up after `Env.objs`: every
lookup of an object would change, in `evalExpr` and the proofs, where
seeding `Env.objs` changes only the call rules.

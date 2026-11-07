# 0025 Compound literals

Status: accepted, 2026-11-06

## Context

C11 6.5.2.5 makes `(T){ list }` an unnamed object of type `T`, set by
its list as a declaration's object is, and an lvalue. Outside a function
it has static storage; inside one it has automatic storage associated with
the enclosing block (p5), so it lives to that block's end, even when it is
made in an arm of `?:`, `&&` or `||`; one in a loop's condition or step is
one object for the whole loop, set again on each pass (6.8.5p5,
6.5.2.5p15). The elaborator made those arms blocks of their own whenever
they declared an object, and a loop's condition and step blocks of each
pass, which would end such an object too early; and it hoisted a switch
case's objects without `const`. The front end rejected every compound
literal.

## Decision

- JSON schema 12: `{"kind": "compound", "type": T, "items": [...]}`, the
  type as a declared object's (an array of unknown size open). The front
  end's parser takes postfix operators after a compound literal and gives
  one to `sizeof` whole, which pycparser 3.00 does not.
- A surface expression `CExpr.compound ty items`. The importer gives an
  open array its list's length, and makes one outside a function a static
  named apart from every other name. The type checker checks each one's
  list as a declaration's.
- The elaborator lowers one in a function to an object of its own name,
  `obj t ty (agg ...)` where the literal is evaluated, and the object in
  its place.
- `blockObjs`, the objects a block allocates on entry, takes those declared
  in an `if`'s arms and in a loop's own list too. The elaborator no longer
  makes the arms of `?:`, `&&` and `||` blocks, nor a loop's condition and
  step blocks of each pass; an `if`, `switch` or loop whose condition, step
  or init makes an object is a block of its own (6.8.4p3, 6.8.5p5), as an
  `if`'s arm and a loop's body are when they declare one. `initObj` sets a
  `const` object again on a later pass (`setWritable`).
- The switch lowering no longer hoists a case's objects: the switch body's
  block allocates them on entry, so they keep `const`, and the deviation
  table's exception for them goes.
- The importer folds a static initializer's `sizeof` only when its
  operand's compound literals check; generated names keep apart from the
  enumerators too.
- The renderer declares an object of an arm before its `if`, and one of a
  loop's own list before the loop, and sets it where it was made by a copy.

## Grounds

An object needs nothing new from the semantics but its allocation: the
`obj` rule sets it, and a `const` one turns read-only once set, as a
declared one does. Allocating an arm's and a loop's objects when the block
is entered is C's own rule (6.2.4p6: the lifetime starts on entry to the
block), and the elaborator's arms are no blocks of C. No step rule
changes; `initObj` only writes a `const` object it sets again. Hoisting the
declaration with its `const` dropped would also give the lifetime, but a
write to a `const` object made there would no longer trap.

## Consequences

The semantics version goes to 9. Programs with compound literals run; one
read after its block ends traps `deadDeref`, and a write to a `const` one
traps `constWrite`. A call's struct result inside an arm of `?:` or `&&`
is now allocated by the block around it, and so is one in a `for` step:
`stored_values` takes 9 steps fewer, with the same values. A store through
a cast pointer into a `const` object declared in a `switch` case now
traps. `sizeof e` of a compound literal in a constant expression stays
rejected, as every `sizeof e` there is.

## Alternatives considered

A core expression for a compound literal: every pass would need a case for
it, and its object would still need memory. Hoisting the object out of the
arm or loop without `const` (as the switch lowering hoisted a case's
objects): it loses the `constWrite` trap, and gives `&` of a hoisted
`const` scalar the wrong type. Keeping arms as blocks: an object made in
an arm would end with it, and a pointer to it, which C keeps valid, would
trap `deadDeref`.

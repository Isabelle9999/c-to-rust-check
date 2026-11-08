# 0026 Initializer order

Status: accepted, 2026-11-07

## Context

C11 6.7.9p23 leaves the order of a list's expressions unspecified, and the
footnote to p19 (DR 208) lets an item that a later one overrides go
unevaluated. The run took its own order: every item's side effects left to
right, an overridden item's included, then every value as the object was
set. gcc and clang take another, and agree on it: an item that a later
item sets again, or sets a subobject around, is not evaluated, and the
rest run in the order of their subobjects, each one's side effects and
value before the next. So on `{[0] = f(), [0] = 2}`, `{[1] = f(), [0] =
g()}` and `{x, x++}` the run gave a value neither compiler gives. As a
reference that a translation is checked against, a result no compiler
gives is a mismatch on a correct translation.

## Decision

- `settle` (Types.lean) takes `resolveInit`'s leaves and gives the ones a
  list runs: a leaf that a later leaf's path is a prefix of is dropped
  (the later one sets that subobject or one around it, the zeroing items
  for a list in braces and another member of a union included), and the
  rest are ordered by offset, a subobject before the ones in it. A leaf
  past every byte set so far drops nothing, so dropping is linear on a
  list that goes forward; the sort is n log n.
- The elaborator lowers a declaration's list, a compound literal's and a
  static's from `settle`'s leaves. Items run in turn: each item's
  statements, then its value, kept in a temporary when a later item has
  statements (side effects) that could change it.
- The type checker and `validate` still see every item: gcc and clang
  reject an overridden item of the wrong type, and gcc an overridden item
  of a static that is not constant.
- Where gcc and clang differ, an expression for a struct whose members
  later items set, the run is clang's: the expression is evaluated and
  keeps the members no item sets, as ADR 0023 has it.
- The renderer leaves out a zeroing item for the whole object, which
  `settle` puts first.

## Grounds

Both rules are C's own permissions, so the run stays a C semantics; they
are the ones both compilers take, as the cases of
`tests/locations/inits.c` and the corpus program `init_order` check
(overrides of an item, of a list in braces, of a union member; out of
order designators; a later item's side effect on an earlier item's read;
nested lists; compound literals). No step rule changes: `agg` is built
from fewer, reordered items. A compound literal's items are found among
its list's own expressions, so the elaborator's recursion on them stays
structural.

## Consequences

The semantics version goes to 10. A list whose items go back, override
an item with side effects, or read what a later item changes gives gcc's
and clang's value. Every corpus program runs in the same steps; the
corpus gains `init_order`. A compound literal's list now elaborates in
time linear in its items apart from one sort (n log n), and an
expression's snapshotting (`snap`), which appended to its lists, in
linear time. An item that reads the object it
initializes still reads it uninitialized (`indetUse`). An item that is not
evaluated cannot trap: `{[0] = 1 / z, [0] = 3}` with `z` zero gives 3, as
gcc and clang do, though C would let an implementation evaluate it and
meet the division by zero; the run reports this no more than it reports a
list whose result another order could change.

## Alternatives considered

Keeping the run's order and reporting lists whose result another order
could change, as calls are (§5.7): the run would still give a value no
compiler gives, on programs C defines. Dropping overridden leaves inside
`resolveInit`: the type checker would no longer see them.

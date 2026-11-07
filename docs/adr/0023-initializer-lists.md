# 0023 Initializer lists

Status: accepted, 2026-11-05; the order of a list's items superseded by
0026

## Context

C11 6.7.9 lets an array, struct or union be initialized by a list in
braces: items in order, each for the next subobject, or for the one a
designator names (`[2] = x`, `.f = x`, `.a[1].f = x`); inner braces may be
left out (p20); an array of unknown size takes its length from the list
(p22); and every subobject the list does not set is zero (p21). The front
end rejected every list, so an array or struct could only be zero or set
member by member.

## Decision

- JSON schema 10: `{"kind": "initlist", "items": [{"desig"?: [{"field":
  f} | {"index": E}], "init": E}]}`, a list's own items nesting as
  `initlist`; an object's array type of unknown size is `{"array": T,
  "open": true}`. pycparser gives `.f` and `[f]` the same node, so the
  front end tells them apart by the source before the name.
- The surface `CExpr.initList` keeps the list as written. `resolveInit`
  turns it into the subobjects it sets, in order: each with its
  designators from the object, type, byte offset and expression. The
  importer sets an open array's length from it, before any `sizeof` reads
  the type.
- A later item overrides an earlier one for the same subobject (p19). A
  list in braces initializes its whole subobject, so it overrides what
  earlier items set in it, the rest zero (p21); so does a designator naming
  another member of a union than the one set so far. A designator into a
  subobject that an expression set overrides only what it names, and the
  rest keeps the expression's value. The first two add an item that zeroes
  the subobject, so the items written in order give C's object; gcc and
  clang agree on both, and clang on the third, where gcc zeroes the rest.
- The type checker checks each item against its subobject's type
  (`BadInitializer` for a list C rejects, `NotAssignable` and the rest as
  for any initialization); `validate` checks a static's items are
  constants.
- The elaborator lowers a list to the core expression `CExpr.agg ty
  items`: the object's type and each item's designators, offset, type and
  expression, each made pure first, left to right. `evalExpr` gives it as
  a value: zero bytes, then each item's value's bytes at its offset. The
  declaration's `obj` rule stores it like any struct value, and
  `initStatics` stores a static's.

## Grounds

`agg` is an expression, so `Step`, `step?` and their theorems are
unchanged: `evalExpr` already returns struct values as bytes, and the
`obj` rule already stores one; `agg` only builds the bytes. Every item is
evaluated before the object is written, so an item reading the object
being initialized reads it uninitialized; C leaves the order of the items
and the writes unspecified (6.7.9p23), and this is one order it allows.
Resolving designators when the program is read keeps the rules of 6.7.9
in one function the type checker, the validator, the elaborator and the
importer share.

## Consequences

The semantics version goes to 7. A program with an initializer list runs
with C's values. The items of a list run left to right, which C allows;
unlike operands and calls (§5.6, §5.7), the run does not report a list
whose result another order could change. String literals, `char s[] =
"abc"` and compound literals come next.

## Alternatives considered

A new step that zeroes an object, then assignments for each item: three
new transition families and their proofs, where `agg` needs none, and an
object half initialized between steps. Lowering a list to statements in
the front end: designators and brace elision need the types, which the
front end does not have.

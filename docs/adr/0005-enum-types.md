# 0005 Enum types follow C11

Status: accepted, 2026-10-13

## Context

Three gaps against C11 6.7.2.2, each checked with gcc 13.3 and clang 18.1:

1. Every enum type was treated as plain `int`. An enum's integer type is
   implementation-defined (6.7.2.2p4); gcc and clang on x86-64 use
   `unsigned int` when no enumerator is negative, else `int`. So
   `enum E { A, B } e = A; (e - 1) > 0` is `1` in C and `0` here.
2. The importer dropped an enum type's `const`: `{"enum": "E", "const":
   true}` parsed as `.enum "E"`, so `const enum E x = A; x = B;` ran.
3. An enumerator value outside `int`'s range was accepted, against
   6.7.2.2p2: `enum E { X = 2147483647, Y }` gave `Y = 2147483648`, which
   then became a `long` literal.

Enumeration constants are always `int` (6.7.2.2p3) regardless of their
enum's own integer type; that part was already correct.

## Decision

`CType.enum` gains an `isConst` field, parsed and rendered the same as
`.ptr`'s.  `enumIntType (members : List (String × Int)) : IntType` gives
`unsigned int` when no member's value is negative, else `int` (6.7.2.2p4).
`resolveIntType` looks its `.enum` case's tag up in the program's enum
definitions and returns that enum's own `enumIntType`, instead of a fixed
`int`; every function that used to take the flat list of enum tag names
now takes the enum definitions (`List CEnumDef`) themselves, so the lookup
has each enum's members to compute from.  `validate` rejects, with
`EnumValueRange`, any enumerator whose value falls outside `IntType.minVal`/
`maxVal` of `int` (6.7.2.2p2).  The elaborator's enum pre-pass
(`resolveEnumsType`) maps `.enum n c` to `.scalar` of `n`'s own integer
type, keeping `c`, instead of always `int`.

Enum identity is kept through type checking rather than resolved away: a
new `compatible` relation (6.2.7p1, 6.7.3p10, 6.7.6.1p2) replaces the plain
`==` used everywhere two pointees are compared. Two pointers are
`compatible` when their own consts match and their pointees are
`compatible`; an enum and a scalar are `compatible`, either order, when
their consts match and the scalar is the enum's own integer type; anything
else must be equal. An enum is never `compatible` with another enum, even
one sharing its integer type.

## Grounds

6.7.2.2p2 (an enumerator's value must fit in `int`), p3 (an enumeration
constant has type `int`), p4 (each enum type is compatible with char, a
signed integer type or an unsigned integer type; which one is
implementation-defined); 6.2.7p1 (compatible types) and 6.7.6.1p2 (pointer
types are compatible when their referenced types are compatible, with the
same qualifiers). Compiler evidence: the ten accept/reject oracle cases
added alongside this change (a const enum assignment, a const-pointee enum
write, an enum pointee read through its own integer type's pointer and
through the other one, a pointer to one enum initialized from a pointer to
another, and both in- and out-of-range enumerator values), and
`bench/corpus/enum_underlying`, where gcc and clang give `1` for `d = 0`
and `15` for `d = -1` — values only reachable when
`enum Level`'s own type is `unsigned int` and `enum Delta`'s is `int`.

## Consequences

No `Step`, `step?`, or `step_iff` change: enums are resolved away before
`coreNF`, so the executable semantics never sees `CType.enum`. For types
without enums, `compatible` is the equality it replaces, so those programs
are unaffected. Programs with enums now get C's answers: unsigned
arithmetic where the enum's type is unsigned, `const` enforced, and
out-of-range enumerators rejected.

## Alternative considered

Resolving every `.enum` `CType` to its integer type before type checking,
instead of keeping it through `typeOf`/`checkAssignable`/`compatible`.
Rejected: it would make `enum F *p = &e` (`e : enum E`, same underlying
type) indistinguishable from `unsigned *p = &e`, accepting a pointer
conversion between two unrelated enum types that C11 6.7.6.1p2 rejects.

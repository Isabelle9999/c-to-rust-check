# 0029 Effective types

Status: accepted, 2026-11-09, amended 2026-11-11 (an effective type must
cover the whole access, a member access is checked at the pointer's own
type and where its address is formed, the range the check needs covers the
whole access, and the records are per byte range), amended 2026-11-12
(forming a member's address is not an access, so the member check moves to
the loads and stores through it, and the char-struct leniency is a recorded
missed report), amended 2026-11-12 again (a member access counts the
aggregate bullet only over an object no member holds), amended 2026-11-13
(an array object of scalars counts as its elements for the aggregate
bullet, by leaf), amended 2026-11-14 (a character-typed member access
through another tag traps, as gcc optimizes on it); settles 0002 D7,
deferred there and in 0017

## Context

0002 D7 deferred type-based aliasing: defined mode has none, since every
oracle build is unoptimized, and a detection mode "would add its own
effective-type bookkeeping when built". 0017 then listed strict aliasing as
the one undefined behavior detection mode did not reach, because it needed
the general pointer casts.

0027 and 0028 landed them. Any object pointer now casts to any other, a
character pointer reads and writes any object's bytes, and an address goes
out through an integer and back to a pointer. So a program can read and
write an object at a type it was not declared with — exactly what 6.5p7
makes undefined — and the semantics gave it the bytes with nothing to
report. One such program is already in this repository's fixtures: the
nested round trip §5.13 keeps for exposure, `*(int *)*(uintptr_t
*)(uintptr_t)&p`, reads an `int *` object through an `unsigned long`
lvalue.

## Decision

- A declared object's effective type is its declared type, and never
  changes, whatever is stored into it (6.5p6, first sentence). It is
  recorded at offset 0 of the object's block when the block is allocated
  (`setEffTy`, in `allocObjs`, `CSemantics/Step.lean`), so every local, every
  compound literal's object and, through the same `allocObjs`, every static
  and every string literal has one; an array argument's placed block records
  its array type (`placeArray`, `CSemantics/Validate.lean`).
- The record is a list of offset-and-type pairs per block (`Mem.effTys`),
  newest first, not one type for the block, and it is read per byte range:
  the newest pair covering a byte is that byte's effective type, the bytes
  a pair does not cover keep what an older pair gave them, and a byte no
  pair covers has none. So allocated storage takes an effective type from a
  store at the offset and over the bytes the store writes, which is 6.5p6's
  second sentence and what the `heap` milestone adds, and a second store
  over the same bytes replaces what the first gave them. For a declared
  object the list holds the one pair the allocation put there, covering the
  whole block.
- The effective types at an offset (`effTypesAt`, `CSemantics/Eval.lean`)
  are what the newest recorded type covering that byte gives there: the
  type itself at its own offset, a struct's members that cover the offset,
  every member of a union at 0, and an array's element at the offset
  reduced modulo the element's size, recursively. A struct's padding has
  none. The member offsets come from `Mem.layouts`, which `initConfig`
  fills from `layoutOf` for every tag, so the subobject types and the
  accesses read one layout (§5.3).
- The lvalue types an access may use are 6.5p7's own list, not 6.2.7
  compatibility (`aliasOk`): a type compatible with an effective type at
  that offset, qualified or not; its signed or unsigned counterpart; an
  aggregate or union type with such a type among its members at any depth,
  which is what allows a whole-struct copy and a struct lvalue over one
  member's own object; and any character type (`char`, `signed char`,
  `unsigned char`), whatever the object holds. An enum is its compatible
  integer type (6.7.2.2p4), which the elaborator has already resolved to.
- Plain `char` is the counterpart of neither `signed char` nor `unsigned
  char` (6.2.5p15), so the aggregate bullet allows a `struct { signed char
  s; }` or `struct { unsigned char s; }` lvalue over a plain `char` object
  in neither direction. This semantics allows that direction (`aliasBase`)
  and refuses the reverse, `struct { char s; }` over a `signed char`
  object. The allowed direction is a missed report, kept deliberately:
  gcc lets every character type alias everything, and detection mode must
  not trap a program whose undefinedness is in doubt. A deviation row
  records it.
- Only an effective type whose own extent covers the whole access counts,
  because p7 is a rule about the object accessed: an aggregate lvalue of
  size n at an offset accesses an object there of at least n bytes, and
  nothing smaller. So `struct A { int x; int y; }` read or written through
  a `struct B` with the same members is a violation — the only object
  covering those eight bytes is the `struct A`, whose tag makes it
  incompatible — while an `int` object read through `struct wrap { int
  i; }` stays allowed, since the `int` covers the access and `wrap` holds
  an `int` member. Without that restriction every struct or union with an
  `int` first member would pass over every object with an `int` first
  member, which is exactly what gcc and clang optimize on at `-O2`
  (`a->x = 1; *b = (struct B){2, 2}; return a->x;` gives 1 at `-O2` and 2
  at `-O0`).
- That extent rule was stated too broadly at first: 6.5p7 does not ask that
  one object cover the whole access. An array object of scalars counts as
  its consecutive elements for the aggregate bullet (`overArray`), so an
  aggregate lvalue over an array is allowed when each of its scalar leaves
  is a character type or one the element type allows, starting at an
  element's start. `struct pt { int x; int y; }` over `int a[2]` is then
  allowed for `*q`, `struct pt t = *q`, `*q = s`, `q->y` and `q->y = 13`:
  each `int` member reads or writes an `int` element, and gcc and clang
  do not optimize on it (`a[1] = 1; q->y = 2; return a[1];` gives 2 at
  `-O2`). A struct with a leaf the element type does not allow (`struct
  { int x; short y; }` over the same array) stays refused. The rule takes
  the array only where it is the object itself, or an element of an
  enclosing array, never an array member of another struct: a struct read
  over an object of another struct type stays refused, which gcc optimizes
  on (`struct wrap` over `struct pt`'s `x`, below). An array whose elements
  are arrays or structs counts by its own type alone, so a struct spanning
  two rows of `int a[2][2]` is refused.
- A member access through a pointer designates a member of an object of the
  pointer's own type (6.5.2.3p3, p4), so at a load or store through it that
  type is checked for the object at the pointer's offset, by the rule
  above, and not only the member's own type at its offset (`designOk`,
  `CSemantics/Eval.lean`). `pb->y` and `pb->y = 14` through a `struct B *`
  holding a `struct A`'s address are therefore violations even though both
  structs have an `int y` at offset 4; gcc and clang optimize on this one
  too (`a->x = 1; b->x = 2; return a->x;` gives 1 at `-O2`). C11's text is
  read this way here; it does not settle it. The check walks the address
  the access goes through as far as it stays the member's own subobject: a
  member of a member (`pb->in.x`), an array member's element (`pb->arr[1]`,
  read or written) and `+` or `-` on its decay (`*(pb->arr + 1)`, the same
  access by 6.5.2.1p2), but not a cast. Forming the address alone accesses
  nothing, and 6.5p7 governs accesses, so `&pb->y` is no violation (an
  earlier amendment refused it where the address was formed), and a read
  through the `int *` it gives is an `int` read of an `int` object.
  For the pointer's type, the aggregate bullet counts only an object no
  struct or union member holds: the recorded type at the offset and, for an
  array, its elements (`aliasOk`'s `whole`). So `struct wrap { int x; }`
  over a `struct pt { int x; int y; }`'s `x` is refused for `w->x`, read or
  written — `pt`'s member holds that `int`, and there is no `struct wrap`
  object — while `struct wrap` over an `int` object or an `int` array's
  element stays allowed. gcc and clang optimize on the refused shape (`p->x
  = 1; w->x = 2; return p->x;` gives 1 under both at `-O2` and 2 at
  `-O0`), and clang's type sanitizer reports it.
  Over an array of scalars, the pointer's type is checked by the member the
  access designates at that level alone (`effTypeOk`'s `memb`): its leaves
  must be allowed for the elements they cover, as for a whole aggregate
  above. So `q->arr[1]` through a `struct outer { struct inner in; int
  arr[2]; }` over `int a[4]` is allowed, read or written, and through `+`
  on its decay, since `arr`'s leaves are `int` elements; `q->in.x` is
  refused, since the walk checks `in` at its level too and `struct inner`'s
  `short y` lies over an `int` element.
  The decision record says the pointer's type is checked "by the same rule"
  as a whole-struct access; this reading differs from that rule only for
  the pointer's type, and every load or store keeps the rule above. It is
  narrower over an object a struct or union member holds, where the
  aggregate bullet counts only the object no member holds (`w->x` above),
  and wider over an array of scalars, where only the designated member's
  leaves are checked against the elements and not every leaf of the
  pointer's type: `q->arr[1]` through `struct outer` over `int a[4]` is
  allowed, though a whole `struct outer` read there is refused for `in`'s
  `short` leaf.
  The member's own type does not change any of this. A character-typed
  member access through a pointer to another struct or union tag traps as
  any member access through the wrong tag does: `p->b[1]`, `p->b[0] = 9`
  and `(*p).b[3]` over an `unsigned char b[4]` member, `ph->len` over an
  `unsigned char` member, and `ub->b[0]` through a `union bits *` over a
  `struct pt`. 6.5p7's character bullet allows the lvalue's own type, but
  the access still designates a member of an object of the pointer's type,
  and there is none. gcc 13.3 optimizes on these shapes at `-O2`
  (write-then-read functions over them give `3 1 1` at `-O2` against `9 2
  0` at `-O0`, and `-fno-strict-aliasing` gives the `-O0` values back), so
  they are not programs in doubt, as the character-struct leniency above
  is. An access through a plain character pointer stays allowed: `unsigned
  char *q = p->b; q[2]` reads a character lvalue that no member access
  designates. The walk also goes through an element of an element, so
  `pb->a[1][0]` over a two-dimensional `int a[2][2]` member, read or
  written, is refused as `pb->arr[1]` is.
- Pointer types are compatible only as 6.7.6.1 says, identically qualified
  pointers to compatible types, so `int *` and `void *` are not compatible
  and 6.5p7 gives no counterpart rule inside a pointee as it does for
  integers. An `int *` object read through `void **` is therefore a
  violation that detection mode reports, though real code writes it — a
  generic container's slot, a `void **` out-parameter filled with a typed
  pointer. The pointees' qualifiers must match too (6.7.6.1p2, 6.7.3p10),
  so a `char *` object read through `const char **` is refused as plainly,
  and that idiom is commoner still. Saying so plainly is the point: the
  mode reports what C11 makes undefined, not what a compiler happens to let
  through.
- A union member read after another member was written reinterprets the
  bytes and never traps (6.5.2.3p3 and footnote 95). It follows from the
  rule above with no case of its own: every member of the union is an
  effective type at its offset, so a read or write through any of them is
  allowed, whether it goes through the member syntax or through a pointer
  into the union.
- Detection mode traps `aliasViolation` at the access, J.2 entry 37,
  counted as 0018 says. Defined mode reads or writes the bytes, as gcc and
  clang do at `-O0`, the oracle's level: a deviation row, like the
  misaligned one. The check is `effTypeOk` (`CSemantics/Eval.lean`), called
  inside `loadVal` and before the two stores (`storeAt`, `storeIndex`),
  with `designOk` beside it at each; a
  pointer with no provenance, one into a dead block, or one whose access
  does not lie whole in its block is left to the access's own trap, and in
  defined mode the check returns at once. The range is the one `load` and
  `store` take (`inRange`), over the whole extent of the access and not its
  first byte alone, so an access that starts inside its block and runs past
  the end keeps `oobDeref` — the label the `heap` milestone checks against
  the address sanitizer, there a buffer overflow. No transition family, no
  rule and no `step_iff` case changes.
- Where the block is live and the pointer in range, the type is checked
  before anything else about the access, so a punned write to a `const`
  object or a string literal reports `aliasViolation` and not `constWrite`
  or `literalWrite`, and a punned read of bytes never written reports it and
  not `indetUse`. A dead block is the one case taken out: there the
  lifetime, not the type, is what the report must name, which keeps
  `deadDeref` and J.2 entry 9 for a use after the end of an object's
  lifetime however the pointer was typed — the label the `heap` milestone
  checks against the address sanitizer. Ordering the other three would need
  `effTypeOk` to know a read from a write for no gain in what is reported.
- No sanitizer in the oracle's five builds reports aliasing, so a violating
  input is DEFINED in the baselines and agrees with defined mode. The
  refused cases are Lean fixture tests instead, one per bullet above, and
  clang's type sanitizer (`-fsanitize=type`) is not added as an oracle
  build: a sixth build would change `bench/baseline/oracle-env.json`, and
  the sanitizer is experimental. A session may run it by hand and note what
  it reports.

## Grounds

C11 6.5p6 (the effective type of an object: a declared one's is its
declared type; storage with no declared type takes the lvalue's on a store,
or the source's when a value is copied into it as an array of character
type), p7 (the lvalue types an access to an object's stored value may use),
6.5.2.3p3 and footnote 95 (a union member read other than the one last
stored reinterprets the bytes per 6.2.6), p3 and p4 (what a member access
designates, and the pointer type it requires), 6.2.6.1p5 (a read at a
character type is defined whatever the representation, which p4's object
representation is about), 6.2.7p1 (compatible types), 6.7.6.1p2 and
6.7.3p10 (pointer compatibility, identically qualified pointees),
6.7.2.2p4 (an enum's compatible integer type); Annex J.2 entry 37.

gcc and clang on x86-64, at `-O0` and `-O2`, agree on every value the
allowed accesses pin (`tests/locations/aliasing.c` f(0) to f(16), f(30),
f(31), f(33) to f(35), f(38) to f(44) and f(57)): a union
written through one member and read through the others, an int table read
through `unsigned *`, byte-wise reads through each of the three character
types, a whole-struct copy, a struct lvalue over one member's object, an
enum object through `int *`, a union lvalue over a struct's leading `int`,
a member's address through a pointer to another tag and an `int` read
through it, `struct wrap` over an `int` object and an `int` element, an
array member's element over an `int` array, `struct pt` over `int
a[2]` read and written by member and whole, and a character array
member's byte through an `unsigned char *` taken from a pointer to another
tag. A
refused access's value is this semantics' own, and is compared with no
native build: at `-O2` either compiler may assume the violation away. So no
refused access is a corpus input, and the corpus program `alias_views`
holds the allowed views only.

## Consequences

Semantics version 13. The JSON AST schema stays 13: nothing in the front
end changes. The deviation table gains one row and the undefined-behavior
table gains `aliasViolation`; the memory gains two fields, neither of which
`Mem.wf` constrains (`setEffTy_wf` is `hwf` itself). Those two fields are
hash maps, and `Std.HashMap`'s own operations depend on `Classical.choice`
and `Quot.sound` (`#print axioms Std.HashMap.getD`), so `Mem.wf` and
`Mem.mk.injEq` do, and so does every memory theorem: the `#print axioms`
guards in `Memory.lean` and the theorem table in §7 record all three
axioms for each. There is no constructive form short of replacing the hash
map with a list, which every other `Config` field would have to follow.

What the representation does, exactly: `setEffTy` pushes a pair onto the
block's list, and `effTypesAt` takes the first pair covering the byte
asked about, so a store's type wins over an older one for the bytes it
covers and nothing else. The list keeps the older pairs, so repeated
stores to one offset make it grow and the lookup is linear in it; both are
bounded by the number of stores to the block, which only allocated storage
can make large.

A program that punned a pointer through an integer lvalue now traps in
detection mode. §5.13's nested round trip written that way is one: its
value in defined mode is unchanged, so the corpus and the gate are
untouched, but `runExposure` expects `aliasViolation` from it in detection
mode, which is the honest report — the shape that motivated taking
exposures to a fixed point is a 6.5p7 violation when the read that takes
the exposure is through an `unsigned long` lvalue, and C defines only the
exposure, not the punned read. §5.13's other nested round trip reads the
same bytes through `unsigned char *`, which 6.5p7 allows, and traps in
neither mode.

Two gaps in the detection, both recorded now and reachable only once there
is allocated storage and a library: a value copied into an object as an
array of character type does not give the destination the source's
effective type (6.5p6's third sentence), and `memcpy` has no model, so
neither of 6.5p6's two ways for storage to acquire a type is implemented.
A third is the lenient default the representation needs: bytes no record
covers refuse no lvalue type at all. Today every block a run allocates
records its declared type over the whole block, since `allocObjs` and
`placeArray` are the only two allocation sites, so the rule is live
everywhere a program can reach; the default is there for allocated
storage, which must be free of a type until a store gives it one. A fourth
is that the check reads the effective type at the offset the access starts
at and not at every byte it covers, so an `int` read at the start of an
`int` two of whose bytes a later `short` store took is allowed. A fifth,
reachable today, is the missed report kept above: a plain `char` object
accessed through a struct whose member is `signed char` or `unsigned char`.
A sixth, reachable today: a whole-aggregate or union access counts every
effective type at its offset for the aggregate bullet, a member's
subobject too, so `*w` read or written through `struct wrap { int x; }`
over a `struct pt`'s `x`, or a `union bits` lvalue there, is allowed, while
`w->x` is refused above for want of a `struct wrap` object. That reasoning
fits `*w` as well; gcc `-O2` acts on the write (`p->x = 1; *w = t; return
p->x;` gives 1, 2 at `-O0`) and clang's type sanitizer reports the read.
It is a missed report, recorded in the deviation table rather than
refused, since the decision record's rule allows it literally and
refusing it would refuse f(16), a union lvalue over a struct's leading
`int`.

## Alternatives considered

Treating all pointer types as one for aliasing, so that `void **` over an
`int *` is allowed: closer to what some compilers let through, and it would
keep common code quiet, but detection mode reports what C11 makes
undefined, and a mode that silently allows what a translation must not rely
on is worth less than one that names it. A sanitizer-backed oracle for
aliasing, so that a violating input would be UB in the baselines: a sixth
build changes the guarded `bench/baseline/oracle-env.json`, and clang's
type sanitizer is experimental, so the baselines would move for a tool
whose reports are not yet stable. One effective type per block instead of a
list at offsets: enough for every declared object, since the declared type
covers the whole block, but it would have to be replaced for allocated
storage, where a store gives a type at its own offset and two stores can
give two.

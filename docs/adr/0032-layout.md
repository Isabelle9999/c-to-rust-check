# 0032 Layout

Status: accepted, 2026-11-12; takes up the bit-field storage units and
the packed layout 0002 deferred (D1, D6), and extends 0014's layout to
bit-fields, packed definitions and flexible array members

## Context

0014 laid structs and unions out by the x86-64 System V ABI with every
member a whole object at a byte offset, and the front end rejected the
three shapes whose layout is not that: a bit-field, a definition under
`#pragma pack`, and a flexible array member. Those are the shapes C keeps
its binary formats in: a device's status word or a protocol header as
bit-fields, a wire or on-disk record declared without padding, a
length-prefixed buffer allocated with its payload. A translation to Rust
replaces each with something else (shifts and masks or a bit-field crate,
`#[repr(packed)]`, a slice beside a header), so the C side has to run them
with the layout gcc and clang give, or a byte-level comparison of the two
sides compares nothing.

A bit-field is also the one member C does not make an object (6.5p6,
6.5.3.2p1): it has no address, its value lies in bits of bytes its
neighbours share, and two of them in one byte are still two memory
locations for the rules on unsequenced accesses (6.5p2, 3.14). The
memory model is per byte (0002 D1), so a bit-field needed its own access,
not `*` of an address.

## Decision

- **Placement.** A bit-field is a member with a width (`CStructDef.widths`,
  6.7.2.1p9), and `place` (`CSemantics/Types.lean`) places every member in
  bits, as the ABI 3.1.2 does: a bit-field of declared type T takes the
  next bits of the unit of T's size it lies in, from the least significant
  bit, and starts the next unit when fewer bits are left than its width,
  so it never straddles one (p11); a width of 0 moves to the next multiple
  of T's alignment (p12); an unnamed bit-field pads, and does not count
  toward the struct's alignment. `layoutOf` is defined from `place`, and
  `bitAt` gives a bit-field's bit within its first byte and its width, so
  `sizeof`, `_Alignof` and every offset are gcc's and clang's. A plain
  `int` field is signed, as both give on x86-64. The declared types are
  `_Bool`, `int`, `signed int` and `unsigned int` (p5) and the other
  integer and enum types gcc and clang accept, laid out as they lay them.
- **The lvalue.** A bit-field is the core lvalue `CExpr.bitfield p f off
  shift width ty`, where any other member is `*` of its address: `p` points
  to the struct, the field's bits start at bit `shift` of the byte `off`
  bytes in, and `ty` is its declared type. `evalExpr` reads it from the
  `(shift + width + 7) / 8` bytes it lies in, sign-extended for a signed
  declared type (p10); a never-written byte among them gives an
  indeterminate value, as any other read does. A store is a transition
  family of its own, `storeBits` (`CSemantics/Step.lean`) and the `Step`
  constructors `assignBits` and `assignBitsTrap`, with their `step?`
  branches and `step_iff` cases in the same change. The elaborator converts
  the right operand to the declared type (6.5.16.1p2), and the store
  reduces it modulo 2^width, `_Bool` by comparing with 0, so a value a
  signed field cannot hold wraps as gcc gives (6.3.1.3p3), in both modes.
  An assignment's value is the field's after the store (6.5.16p3); `++`,
  `--` and compound assignment compute at the field's promoted type
  (6.3.1.1p2, 6.5.3.1p2) and store as `=` does, so on a field promoted to
  `int` the operation traps `signedOverflow` in detection mode where it
  overflows `int`, as any `int` operation does. `&` and `sizeof` of a
  bit-field are `BitfieldOperand` (6.5.3.2p1, 6.5.3.4p1).
- **Its type.** `bitType` is 6.3.1.1p2 as clang applies it to every
  integer type: a field narrower than `int` is `int`, one of `int`'s width
  `int` when signed and `unsigned int` otherwise, and one wider, only a
  `long` or `long long` field, its declared type.
- **The other bits.** A store replaces the field's bits and stores its
  bytes whole, so a `const` block traps `constWrite` and a literal's
  `literalWrite`. A byte it shares that no store has written has its other
  bits taken as 0, and an indeterminate value is stored as 0 bits: a byte
  here is a value or indeterminate, never part of each. An initializer
  list writes a field's bits the same way, and the bits no member holds are
  0.
- **Packed definitions.** `#pragma pack(N)`, `pack()`, `pack(push)`,
  `pack(push, N)` and `pack(pop)` at file scope, N one of 1, 2, 4, 8 and
  16, which pycparser keeps as pragma nodes and gcc and clang honor alike
  on x86-64 (6.10.6 leaves a pragma to the implementation). The front end
  keeps the value in effect and its stack, and a definition made under one
  carries it (`CStructDef.pack`). `place` aligns each member to the smaller
  of N and its type's alignment, so the struct is aligned to at most N, and
  a bit-field takes the next bits after the last one used, straddling a
  unit or not, as gcc and clang do under any pack value. A packed member is
  read and written as its bytes: a load or store checks no alignment. Its
  address, `&e` for a member whose struct's pack value (or an enclosing
  member's struct's) is below its type's alignment, elaborates to a cast to
  `T *` of the member's address, so detection mode traps `misaligned` at
  the `&` when the address is not aligned for T, as at any pointer cast
  (0027), and defined mode keeps the pointer and reads its bytes.
- **Flexible array members.** The last member `T a[];` of a struct with
  another named member (p18) is `.array T 0`, flagged by `CStructDef.flex`;
  `layoutOf` needs no case for it, since its size is 0 and its alignment
  T's, so `sizeof` leaves the array out with the padding the ABI puts after
  it. `e->a` and `e.a` are its first element's address, a `T *`, so
  `p->a[i]` is bounded by the block the struct lies in (0002 D8), not by a
  length: an allocation of `sizeof(struct S) + n * sizeof(T)` bytes has
  room for n elements, and a declared object's elements past its block
  trap `oobDeref`. `sizeof p->a` and `&p->a` are `IncompleteType`, a list
  item that reaches the array is `BadInitializer` (a gcc extension), and
  `validate` rejects such a struct, or a union holding one at any depth, as
  an array's element or a struct member's type (`FlexibleMember`, p3).

## Grounds

C11 6.2.6.1p6, 6.3.1.1p2, 6.3.1.3p3, 6.5p2 and p6, 6.5.3.2p1, 6.5.3.4p1,
6.5.16p3, 6.5.16.1p2, 6.7.2.1p3, p4, p5, p8-p12, p15-p18, 6.7.9p9 and p10,
6.10.6; the x86-64 System V ABI 3.1.2. gcc and clang agree on every layout
here, under `#pragma pack` too, and the tests check it from both sides:
the fixtures `tests/locations/bitfields.c`, `packed.c` and `flex.c` read
sizes, alignments, offsets and the bits a store or a list set through
`unsigned char *`, each against gcc and clang at `-O0` and `-O2` and the
same in both modes; `oracleCases`' layout groups assert sizes and
alignments both compilers accept and reject; and the corpus programs
`bitfield_flags`, `packed_records` and `flex_buffer` run at zero
divergence against the five builds, `flex_buffer`'s read past its
allocation the address sanitizer's `heap-buffer-overflow` and detection
mode's `oobDeref` on the same inputs. Where the two compilers split, the
arithmetic of a field wider than `int` past its width, this follows clang,
as 0023 settles a split; the fixture pins both values.

The memory sanitizer's shadow is bit-precise: a bit-field store leaves the
other bits of a never-written byte poisoned, and a later read of them is
reported. This memory's determinacy is per byte (0002 D1, a byte cell is
a value or `undef`), so a byte holds one or the other, and taking the
unset bits as 0 is the choice that never traps on a program C defines.

## Consequences

Semantics version 16. The JSON AST schema is 19: 17 for a member's
`"bits"`, 18 for a definition's `"pack"`, 19 for a member's `"flex"`. One
`CExpr` constructor, `bitfield`, matched where every constructor is, and
one transition family, `assignBits` and `assignBitsTrap`; no `CType` or
`Value` constructor is new. Every corpus program from before runs in the
same steps.

The deviation table gains five rows: the gap a bit-field store leaves,
taking a never-written byte's other bits and an indeterminate value as 0
bits, so detection mode reports no `indetUse` where the memory sanitizer
reports the use; a value a signed field cannot hold, wrapped as gcc gives;
a field wider than `int` at its declared type, clang's; `++` or `--` on a
field promoted to `int` that overflows it (`unsigned u : 31` at
2^31 - 1), undefined in C and trapped `signedOverflow` in detection mode,
which the undefined behavior sanitizers of gcc and clang report for
`s.u += 1` but not for `s.u++`; and the address
of a misaligned packed member, which detection mode traps at the `&` while
the undefined behavior sanitizer reports only at the load, as for a
misaligned cast (0027). gcc and clang accept that `&` under `-Werror`
(`-Waddress-of-packed-member` fires for `__attribute__((packed))` only),
so an input that takes the address and accesses nothing through it is
defined to the oracle and traps here in detection mode. No bit-field store traps in either mode but
through its block (`constWrite`, `literalWrite`) or its pointer, though
the arithmetic of a `++`, `--` or compound assignment before it can
(`signedOverflow`, detection mode), and the packed `&` is the one trap
detection mode gains.

The checks for unsequenced accesses count in bits (0019): a byte range is
8 times its address and size and a bit-field its own bits, so two fields
of one byte stored in one expression are defined, as 6.5p2 makes them. A
bit-field is no object of 6.5p6, so its store records no effective type
and `Mem.layouts` leaves it out (0029); nor is it a member of its unit's
type for 6.5p7's aggregate bullet, since 6.7.2.1p10 gives it a type of its
own width, so a struct of `unsigned` bit-fields over an `unsigned` object
or array traps `aliasViolation` in detection mode (`Mem.bitTags` keeps such
a struct whole over an array); a flexible member's elements are
the struct's subobjects past `sizeof`, its element type at every offset
from its own. A struct with a flexible member is never an array's element
or a struct's member; a union may hold one. `crun` and the oracle harness
print a bit-field from its bits and leave out an unnamed one and a
flexible member.

Not supported: `__attribute__((packed))`, which pycparser does not parse;
a `#pragma pack` in a function or a member list; a packed array member's
decay, which gives an `int *` whose decay and loads detection mode does
not check, though its conversion to another pointer type, `const int *`
at a call too, traps `misaligned` there as any cast does, where the
sanitizers report nothing without an access; `&p->a`
for a flexible member, since no `CType` is a pointer to an array of
unknown length; and assigning a pointer to a `_Bool` field. A bit-field of
a declared type other than the four of p5 is checked by the fixtures
only, since `-pedantic-errors` refuses it and the corpus keeps to those.

## Alternatives considered

Lowering bit-fields in the elaborator to shifts and masks over their
storage unit, a load and a store of the whole unit at its type: no step
rule would be new, but a unit is a value or indeterminate, so a field read
whose neighbour no store reached would trap `indetUse` where C defines it,
two fields of one unit would be one object to the unsequenced-access check
and to effective types, and a store would write bits no member of the
expression names. A `CType` constructor for a bit-field's type, the
declared type with a width: every match over types would grow a case for
a type no object, pointer or `sizeof` may have, where a width is a
member's property and `bitType` gives its type in an expression. A field
wider than `int` computed at its own width, as gcc does: it needs an
integer type of every width up to 64, which C does not name and clang does
not give. `__attribute__((packed))` read by a pass over the source before
pycparser: the front end reads string literals and locations back from
the source, and an attribute stands in many positions; a pragma is a node
pycparser already keeps, so packing stays on it until a corpus program
needs the attribute. A flexible member typed by its allocation's length:
the struct's type would depend on the block it lies in, where `typeSize`
is a function of the type alone (0014), and the block bound D8 already
checks gives the same traps.

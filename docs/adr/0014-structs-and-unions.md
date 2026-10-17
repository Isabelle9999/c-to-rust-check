# 0014 Structs and unions

Status: accepted, 2026-10-17

## Context

ADR 0002 decided that structs and unions live in memory (D3), laid out by
the x86-64 System V ABI with their members in `CProgram` (D6), and that a
result may be shown as a structured view (D10). Until now the front end
rejected every struct and union.

## Decision

**Types.** `CType.struct tag size align isConst` names a struct or union
by its tag (C11 6.2.3: one tag namespace) and carries its size and
alignment, computed when the document is read (schema 8), so `typeSize`
and `typeAlign` stay functions of the type alone, as the evaluator, the
allocator and `sizeof` need. The members are in `CProgram.structs`, in
definition order; `layoutOf` gives their offsets (ABI 3.1.2, C11
6.7.2.1p15-17). Every tag is known from the start of the definitions, so a
member may point to a struct defined later or to its own.

**Member access.** `e.f` and `e->f` are the surface `CExpr.member`. The
elaborator turns each into `*p'`, where `p'` is the core `CExpr.field p f
off ty`, the member's address `off` bytes into the struct or union `p`
points to, which must lie whole in `p`'s live block. A member is then read,
written, incremented and subscripted by the rules already in place for
`*p`, `*p = e` and `a[i]`: no step rule is new, and `step_iff` keeps its
proof.

**Values.** `Value.agg ty bytes` is a struct or union value: its object's
bytes, padding and never-written bytes included (6.2.6.1p6: never a trap
representation). Loading one copies the bytes, storing one writes them, so
assignment, initialization, arguments and returned values copy whole
structs, and a union member reads the bytes another member wrote as its own
type (6.5.2.3p3). Every struct and union variable and parameter is a
memory object.

**Static rules.** Assignment needs the same type on both sides
(6.5.16.1p1); a struct or union with a `const` member is not assignable
whole (6.3.2.1p1); a condition must be a scalar (6.8.4.1p1, 6.8.5p2).

**Results.** `crun` prints a struct result as `{x = 1, a = {2, 3}}` and a
union as its first member, the one an initializer sets (6.7.9p17); the
oracle harness prints the same way, so the differential gate compares
struct results.

## Grounds

C11 6.2.3, 6.2.6.1p6, 6.3.2.1p1, 6.5.2.3, 6.5.16.1p1, 6.7.2.1, 6.7.9p17,
6.8.4.1p1; the x86-64 System V ABI 3.1.2. Thirteen accept/reject oracle
cases agree with gcc and clang; three corpus programs (struct_layout,
linked_nodes, struct_by_value) agree with gcc, clang and the sanitizer
builds on all their inputs.

## Consequences

One `CType` constructor, two `CExpr` constructors and one `Value`
constructor, matched where every constructor is; no step rule changes.
Reading a never-written struct whose address is never taken (6.3.2.1p2)
does not trap: every struct is an object (deviation table). Not yet:
definitions in a block, bitfields, flexible array members, anonymous
members, initializer lists, `?:` on structs and pointers to a tag never
defined.

## Alternatives considered

A struct type naming only its tag, with sizes looked up in the program's
table: every use of `typeSize` (pointer arithmetic, allocation, `sizeof`
when read) would need the table passed in. Struct values as a tree of
member values: a union's members share bytes, and copying the bytes keeps
padding and partly written structs exact.

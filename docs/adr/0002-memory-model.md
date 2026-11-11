# 0002 Memory model: blocks, provenance-carrying pointers, and lifetimes

Status: accepted, 2026-10-08; D1's byte-copy deviation, D2's casts, and
D8's and D9's deferral of pointer casts and misaligned access amended by
0027; D9's deferral of integer-pointer casts, with exposure and synthesis
at them, amended by 0028

## Context

The current model holds named scalars and arrays with no addresses: no
pointer, address, or `struct`/`union` type exists; arrays are passed
copy-in/copy-out, and validation rejects passing one array to two array
parameters of a call, both for lack of memory to alias into. The
project's direction record commits this repository to a memory model
relatable to a Lean model of Rust values, needing real pointers,
objects, and storage duration. This record fixes that representation —
blocks, pointers, lifetimes, indeterminate values, layout, aliasing,
pointer traps, and a decode/encode pair — for later commits to build on.
No Lean, Python, or test file changes accompany it; implementation
follows in later commits.

Ten decisions follow: the decision, its grounding C11, ISO/IEC TS 6010,
or x86-64 ABI section, its consequences, and what is deferred.

## D1 — Memory contents

**Decision.** Memory is a set of blocks, each with a base address, a
size, a live flag, a read-only flag, and a byte array; kind and an
exposed flag are added later, by whichever commit first needs them.
Alignment is not stored — it only places the base at allocation time.
Freeing sets live to false and drops the bytes, keeping base and size so
a later access is still recognizable as dangling. A byte cell is
never-written, a plain byte, or one of a stored pointer's eight ordered
bytes. Reading a range at an integer type gives indeterminate if any
cell was never written, else treats a pointer fragment as that byte of
the address. Reading at a pointer type gives the pointer whole only when
all eight cells are, in order, one stored pointer's fragments; a
never-written cell among them gives indeterminate; any other mix gives a
pointer built from those bytes with no provenance. Only a whole-pointer
copy the semantics itself performs (struct assignment, later a library
copy) carries provenance across; a byte-at-a-time copy does not, so the
pointer it reconstructs can never be dereferenced here, though TS 6010
allows it after exposure — this record's one deviation from TS 6010,
closed when D9's exposure lands. Scalars encode little-endian (x86-64).

**Grounds.** C11 6.2.6.1p4 (non-bit-field object representation,
copyable to `unsigned char[n]`), p5 (a non-representing representation
is a trap representation, undefined on a non-character read). TS 6010
§4.2.4 (per-byte abstract addresses); §4.3.3 (`memcpy`-like copies carry
provenance without exposing; byte-at-a-time ones do not).

**Consequences.** A new module holds the block type, the byte cell, the
memory map, and total allocate/free/load/store (and byte-range)
operations; the configuration gains a memory field.

**Deferred.** Floating-point encoding; bit-field storage units.

## D2 — Pointer values

**Decision.** A pointer value is an address paired with a provenance — a
block id, or none — per TS 6010's own PNVI-ae-udi model name. `CType`
gains `CType.ptr (pointee : CType) (isConst : Bool)`, mirroring the
scalar constructor: `const int *` is a non-const pointer to a const
int. `CExpr.addrOf` and `CExpr.deref` are their own expression
constructors, not a reuse of the unary-operator shape, since one takes
an lvalue and the other produces one; `CExpr.member` joins them (`p->f`
is member-access of dereference), and indexing is grounded the same way
via `a[i] = *((a)+(i))`. The allocator is deterministic: the first base
is above address 0, so null is never inside a block; each base is
aligned for its type; at least one unallocated byte separates
consecutive blocks, so one block's one-past-end address never equals the
next block's base; no address is reused — TS 6010 §4.2.2 would allow
reusing an address once its storage instance's lifetime ends, but never
reusing one is this record's own choice, so every dangling access stays
detectable instead of silently landing on a new, unrelated block; an
allocation past the largest representable address fails as resource
exhaustion, not wraparound. Null is address 0 with no provenance. The
only pointer cast meaningful now is qualifier-only, keeping address and
provenance; every other cast is deferred to D9.

**Grounds.** TS 6010 §4.2.1 (pointer = provenance-address pair, access
consistent with provenance), §4.2.2 (an address may be reused once a
storage instance's lifetime ends — permitted, not required), §4.2.3
(provenance = referenced instance or one past), §4.2.6 (ambiguous
provenance, kept from arising by the block gap). C11 6.3.2.3p3 (null
pointer constant), 6.5.9p6 (pointer equality, including the
one-past/start-of-next case this allocator never produces), 6.5.2.1p2.

**Consequences.** `Value` gains `Value.ptr`, carrying pointee type,
address, and optional provenance; every exhaustive value match elsewhere
grows a case. The frontend's outright rejections of address-of,
dereference, and pointer-typed parameters/locals are what this lifts.

**Deferred.** `intptr_t`/`uintptr_t`, integer-pointer casts, every
pointer-to-different-type cast — D9.

## D3 — Temporaries and memory objects

**Decision.** A memory object is an array, struct, union, or a scalar
whose address is taken, local or parameter alike; every other scalar
stays a temporary, with no separate fast path for arrays. The
address-taken analysis runs once per function, on the elaborated form,
keyed by name: validation already guarantees no two declarations in one
function share a name, over every name declared anywhere in it across
every nested statement list, and elaboration's fresh temporaries are
proven not to collide with any of them — so a name list is unambiguous
here.

**Grounds.** C11 6.5.3.2p1 constrains `&`'s operand to a function
designator, the result of `[]`/unary `*`, or an lvalue naming an object
that is neither a bit-field nor declared `register`. 6.3.2.1p2 marks
reading an uninitialized, never-address-taken, register-eligible lvalue
undefined — the complementary, already-split-out temporary case.

**Consequences.** The address-taken analysis is a new pure function, in
the shape of the existing flow-insensitive name-collecting walks. Array
indexing by name becomes sugar for address-of, arithmetic, and load,
routed through D1 uniformly.

**Deferred.** Nothing separable; a prerequisite for D4 and D6.

## D4 — Lifetimes

**Decision.** An object's lifetime is C11 6.2.4p6 taken literally: from
entry into the statement list declaring it until that list ends, any
way. On entering a list, every memory object (D3: an array, a struct, a
union, or an address-taken scalar) declared directly in it is allocated,
in order — for a function body, also every parameter that is a memory
object, from the arguments — and `Kont.scope (blocks : List BlockId) (k
: Kont)` is pushed beneath the list's frame; a new constructor, not a
field on the existing one, so unwinding sees and frees through it. A
list allocating nothing pushes nothing, so a program with no memory
objects takes today's exact steps. Every exit frees every such frame
passed through: completion pops and frees its own; `brk` frees each one
up to the loop's exit; `ret` frees every one of the current activation;
`continue` and `goto`, when either exists, follow the same rule. A
declaration with an initializer stores it; one without resets the
object's bytes to never-written. Each loop iteration re-enters the body
list, so allocates fresh blocks (6.8.5p5); a `for` init's lifetime ends
with the loop by the same paragraph. Core form gains `CStmt.block (body
: List CStmt)`, C11's compound statement (6.8.2: entering a block enters
the statement list it contains); the `for_` lowering wraps the init
declaration and the loop in one such block, instead of splicing the
init into the loop's enclosing list as it does today, and the frontend —
which today accepts a `for` header's own parts but rejects a bare nested
compound statement anywhere a single statement is expected — gains that
acceptance too. A future jump applies the same rule to every statement
list it leaves or enters.

**Grounds.** C11 6.2.4p6: lifetime runs "from entry into the block...
until execution of that block ends in any way," recreated "each time"
on recursive entry, indeterminate again "each time the declaration is
reached" absent an initializer. 6.8.2 (a compound statement — a block —
is a statement list with its own scope; what `CStmt.block` represents).
6.8.5p5 makes each iteration a fresh entry and gives the `for` init its
shorter lifetime. (The jump-into-a-block footnote is on paragraph 7,
variable-length arrays, not this case.)

**Consequences.** See Effect on existing proofs, below: this decision is
exactly what changes there.

**Deferred.** `goto`/`continue` themselves; variable-length arrays, with
their own lifetime rule.

## D5 — Indeterminate values

**Decision.** Indeterminacy lives per byte in memory and per scalar in a
value. 6.3.2.1p2 is decided by the address-taken analysis, not by
storage. Reading never-written bytes of an object whose address is
never taken traps with `uninitRead`: a temporary, as today, or a member
of a struct or union. Copying such a struct or union whole traps only
if none of its bytes was ever written. An object whose address is taken
copies freely whatever its bytes hold (6.2.6.1p6). Using an array member
counts as taking the enclosing object's address (6.3.2.1p3). For an
object whose address is taken, reading never-written bytes gives an
indeterminate value instead; it flows unchanged through assignment,
initialization, argument passing, return, casts, and struct/union
copies, and traps, with the one constructor `indetUse`, only when it
decides the condition of `if`/`while`/`?:`/`&&`/`||`/`switch`; is used to
compute the address of a load or store; is a divisor; or crosses a
function boundary as a scalar argument or return value. Everything
else, a shift amount included, propagates. Probing clang's memory
sanitizer against one minimal program per case reports exactly this
list — every condition form, every address-of-load-or-store form, every
divisor form, and both function-boundary forms — with one exception: a
`?:` whose both branches are constant. The function-boundary cases are
specifically `-fsanitize-memory-param-retval`, on by default since
clang 16, not a C11 requirement on its own, matched here to match the
clang oracle. The constant-ternary exception does not change the
decision: 6.5.15p4 (like 6.5.13p4 for `&&` and 6.5.14p4 for `||`) still
makes the condition decide what is evaluated next, so the trap stays;
the oracle is silent only because clang compiles a `?:` with two
constant operands to a branchless `select` at the LLVM IR level, which
its instrumentation does not flag the way a branch does — confirmed by
inspecting the emitted IR, not assumed. A temporary assigned an
indeterminate value holds it like a memory object; only one declared and
never assigned still traps immediately on read, as today.

**Grounds.** C11 6.7.9p10 (an unexplicitly-initialized automatic object
is indeterminate); 6.2.4p6; 6.3.2.1p2 (today's unassigned-temporary
case, and every other never-address-taken object); 6.2.6.1p5-6 (a
struct/union value is never a trap representation); 6.3.2.1p3
(array-to-pointer decay — why indexing counts as address-taking);
6.5.13p4, 6.5.14p4, 6.5.15p4 (the condition decides what is evaluated
next, for `&&`, `||`, `?:`); Annex J.2: "The value of an object with
automatic storage duration is used while it is indeterminate (6.2.4,
6.7.9, 6.8)" — a *use*, not a load.

**Consequences.** `Value` gains `Value.indet`. Every trap point above
gains a check ahead of its existing logic, all through the one
`indetUse` constructor; everything else needs no special case.

**Deferred.** Nothing; all decided above.

## D6 — Layout

**Decision.** `CType` gains `CType.struct (tag : String)` and
`CType.union (tag : String)`, with member lists held alongside the
program's enum definitions, mirroring how an enum type refers to its
definition by name. A member may be any complete object type,
struct/union/pointer/array included; self-reference is only through a
pointer member, since an inline field list cannot express a
self-referential type at all. Layout is computed once per program, in
definition order, into a table; each definition may use only an earlier
one by value, so one pass suffices, no termination proof beyond
structural recursion needed. `CType.array (elem : CType) (len : Nat)`
replaces today's array type: the element becomes any type, and a
length is now part of the type; a lengthless array type never occurs,
since a parameter array is adjusted to a pointer first. The new layout
functions are `typeSize`, `typeAlign`, and `fieldOffset` — not Lean's
own `sizeOf`, which this repository's termination proofs already use.

**Grounds.** ABI §3.1.2: "Structures and unions assume the alignment of
their most strictly aligned component. Each member is assigned to the
lowest available offset with the appropriate alignment. The size of any
object is always a multiple of the object's alignment... An array uses
the same alignment as its elements, except that a local or global array
variable of length at least 16 bytes or a C99 variable-length array
variable always has alignment of at least 16 bytes." C11 6.7.2.1p3 (no
member of one's own type; a pointer to one is fine), p15 (declaration-
order addresses, no leading padding), p16-17 (union size; trailing
padding permitted). 6.7.6.3p7 (array parameter adjustment).

**Consequences.** The frontend's outright struct/union rejection is
lifted; its bit-field rejection stays, and flexible array members are
rejected explicitly once structs are accepted. The corpus-wide union ban
is policy, lifted separately once union reads are tested.

**Deferred.** Bit-fields; packed layout (neither in C11 or the ABI); the
ABI's 16-byte large-array alignment, unobservable until addresses are.

## D7 — Aliasing

**Decision.** Defined mode has no type-based-aliasing undefined
behavior, since every oracle build is unoptimized. A detection mode
would add its own effective-type bookkeeping when built; nothing for it
is built now.

**Grounds.** C11 6.5p6 (an undeclared-type object takes the effective
type of the lvalue that first stores through it, or the source's on a
`memcpy`/`memmove`/character-array copy) and p7 (the types an lvalue may
access a value through). 6.5.2.3p3 and footnote 95 (a union member read
other than last-written reinterprets the bytes per 6.2.6 — defined at
byte level, which a future shadow structure must not block).

**Consequences.** None now; defined mode just does not check this rule.

**Deferred.** The detection mode itself, and its bookkeeping.

## D8 — Pointer undefined behavior traps

**Decision.** Each of the following traps, as its own structured
constructor — every one of them new: `nullDeref` (dereferencing null);
`deadDeref` (dereferencing into a dead block); `oobDeref` (dereferencing
outside the block's range, one-past included); `ptrArithOOB` (arithmetic
leaving the block's start-to-one-past range, or starting from a
no-provenance pointer); `crossObjectPtrOp` (subtracting or relationally
comparing pointers into different blocks, or either against null
relationally); `deadPtrUse` (any use of a dangling pointer other than
copying it — dereference is `deadDeref` above, so this is arithmetic or
comparison on one); `constWrite` (a write through a pointer to a
read-only block, including via a const-dropping cast). Equality compares
addresses, not provenance. Misaligned access leaves this list — nothing
here can yet produce one, since that needs a reinterpreting cast,
deferred to D9 with its trap. Subscripting is checked more finely than
block bounds: a subscript whose base has array type checks the index
against that type's own length — below the length for an access, up to
it for `&a[i]` (6.5.3.2p3), since taking that address elides the
dereference. This catches `a[1][7]` for `int a[4][5]`: 7 is checked
against the inner `int[5]`'s length of 5, not the whole block's 20
elements, so the access traps even though its byte offset stays inside
the block — exactly Annex J.2's own example. The existing `indexOOB`
survives for this role unchanged. Pointer arithmetic that is not a
subscript through a known array type is checked only against the block.

**Grounds.** C11 6.2.4p2 (a pointer's value becomes indeterminate when
its object's lifetime ends); 6.5.6p8-9 (arithmetic/subtraction stay
within, or one past, the same array); 6.5.8p5 (relational comparison
needs the same aggregate/array); 6.5.9p6 (equality); 6.7.3p6 (modifying
`const` via non-`const` is undefined); 6.5.3.2p3 (`&a[i]` elides the
dereference, so its bound runs one past an ordinary access's);
6.5.3.2p4's footnote (invalid dereference: null, misaligned, or "the
address of an object after the end of its lifetime"); Annex J.2's
out-of-range-subscript entry, naming `a[1][7]` for `int a[4][5]` as its
own example (6.5.6). TS 6010 §4.3.4 (equality needs no matching
provenance; relational comparison does) and §4.3.5 (arithmetic preserves
provenance, stays within or one past the block).

**Consequences.** The existing array-bounds trap, `indexOOB`, is the
precedent every new pointer trap follows in shape — a structured
constructor, a step branch, a paired soundness/completeness case — and
is itself kept, not replaced, for exactly the type-level subscript check
above.

**Deferred.** Misaligned access, general pointer-to-pointer casts, and
the rest of D9; a pointer that has decayed from a sub-array and so lost
its own, tighter length (`int *p = a[1]; p[7]`), checked only against
the block, since nothing here tracks a sub-array's bound once its type
is gone.

## D9 — Integer and pointer conversions

**Decision.** Exposure and synthesis are deferred with every cast not
covered by D2's qualifier-only case: the grammar has no integer-pointer
casts, no general pointer-to-pointer casts, no `void *`, no `%p`, and no
character-typed access to a pointer's own bytes today, so nothing can
expose or synthesize yet. Converting a pointer to `_Bool` is the one
exception: it only compares the pointer with null (6.3.1.2) and exposes
nothing, so it is accepted and is not one of the deferred integer-pointer
casts. Once unions exist (D6), a union of a pointer
and an `unsigned char` array (`union { int *p; unsigned char b[8]; }`)
would give exactly that access — already specified by D1's cross-type
read, not by anything this decision adds. When general pointer casts
land, the misalignment check belongs at the cast, not the first
dereference. D2's allocator gap guarantees TS 6010 §4.2.6's ambiguous
provenance never arises, so no disambiguation rule is needed. A
no-provenance pointer is never a stand-in for "ambiguous, to resolve
later"; it is one this record genuinely lacks a storage instance for, as
D1's cross-type read can produce.

**Grounds.** C11 6.3.2.3p5-7 (pointer-integer conversions
implementation-defined except as specified; a misaligned pointer-pointer
conversion is undefined, checked at the conversion). TS 6010 §4.2.5
(exposure/synthesis), §4.2.6, §4.3.1-4.3.2 (triggering operations, none
present here).

**Consequences.** D1's deviation: once unions exist, reading a
pointer's bytes through a `b`-typed member and reading it back through
the `p`-typed member is exactly the byte-at-a-time case D1 already
decided — giving a pointer with no provenance, not a trap and not a new
gap this decision has to close. Otherwise, nothing in the accepted
grammar reaches any of this.

**Deferred.** Integer-pointer casts, general pointer-pointer casts and
their alignment trap, `void *`, the heap, exposure/synthesis.

## D10 — Structured view

**Decision.** A total function decodes a memory object into a value
tree, with a matching encode and round-trip lemma; structured results
are limited to structs/unions, since C disallows an array return type.
Decoding is per scalar: determinate, or indeterminate when its bytes are
not all determinate; a union decodes to raw bytes, since the last-
written member is not recoverable from bytes alone.

**Grounds.** C11 6.7.6.3p1 (no array return type); 6.2.6.1p4 (decode is
this paragraph's inverse); 6.5.2.3p3 and footnote 95 (why a union
decodes to bytes).

**Consequences.** Extends D1's scalar encode/decode round trip to arrays
and structs — the existing value-wrapping theorems (the integer
range-correctness family) are a different thing, about modular
arithmetic, not byte encoding. Printing an aggregate, and later relating
a C value to a Lean Rust model, both go through this decode.

**Deferred.** What a decoded pointer means on a Rust-side refinement;
decoding an aggregate-typed union member, needing nested aggregates.

## Totality and proof obligations

Every function introduced here — allocation, freeing, load, store and
their byte-range forms, the address-taken analysis, the layout
functions, encode/decode — is total, matching every existing definition;
none is partial, no `sorry` accompanies any of it, and every new core
theorem is guarded by `#guard_msgs in #print axioms`.

The proof obligations mirror the per-byte reasoning any memory model of
this shape needs: a load right after a same-range store at the same
address returns the stored value, and is unaffected by a store at a
disjoint address or range (likewise for the byte-range forms); a fresh
allocation does not disturb a load through any pre-existing, live block,
and the new block's own bytes read back as indeterminate; a load through
a freed block traps rather than returning a stale byte; the allocator's
gap guarantee — no two blocks' ranges overlap, with at least one
unallocated byte between any two — holds after every allocation; and the
scalar encode/decode pair round-trips. Each follows from the
block-indexed, per-block byte-array shape, proved the way the existing
array-write lemmas prove the same facts for today's one-array-per-name
storage, generalized to any block in a block-indexed memory.

## Effect on existing proofs

Every theorem about today's step function, runner, and value-wrapping is
a fact about shapes this record only adds to: determinism, the
soundness/completeness pair, fuel stability, and the integer round-trip
lemmas keep their statements unchanged, since none quantifies over
anything new here. A few definitions change what they mean, not just
their statements: `declNone` and `declOk` no longer allocate — D4 moves
allocation to list entry — so for a memory object they instead store the
initializer into its already-allocated block, or reset it to
never-written when there is none; `seqEmpty` now also frees every scope
frame closing at that point, on ordinary completion; loop retest
re-enters the body list and so allocates the fresh blocks each iteration
needs; `ret` frees every scope of the current activation before
resuming the caller; `unwindToLoop` now frees each scope frame it passes
on the way to a loop's exit continuation, not just finds that
continuation, so `unwindToLoop_spec` is restated to describe what is
freed, not only which continuation is reached. The array-write lemmas
proved today are specific to one name-indexed array per variable; they
retire once arrays move into memory, replaced by the general load/store
lemmas over any block, which prove the same facts without reference to
array identity by name.

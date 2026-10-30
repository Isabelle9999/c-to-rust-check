# 0008 Pointers at run time

Status: accepted, 2026-10-14

## Context

Pointer syntax and its static rules were in (ADR 0002 D2, D8, D9), but
core form excluded `&`, `*`, pointer declarations, parameters and returns,
so `fullPipeline` stopped every pointer program with `NotCoreForm`. ADR
0002 fixed the representation: memory as blocks of byte cells (D1),
pointer values and the allocator (D2), address-taken variables as memory
objects (D3), lifetimes (D4), and pointer traps (D8). The memory module
(`CSemantics/Memory.lean`) implemented D1 and D2 with their lemmas, unused.

## Decision

**State.** `Value.ptr pointee p` is a pointer value: an address and a
provenance (`Ptr`), with the type that loads and stores through it use.
The configuration gains the memory (`Config.mem`), and an environment
maps each memory object it can name to its type and block (`Env.objs`).
`evalExpr` takes the memory.

**Objects.** A memory object is a variable whose address `&` takes
anywhere in its function (D3). The elaborator finds them on the surface
body, which takes the same addresses as the elaborated one: elaboration
adds no `&` of a variable and drops none. It declares an object with
`CStmt.obj` instead of `decl`, reads and writes it as `*&x`, and stores a
call result into it through a temporary, so every access to an object is
a load or store through a pointer. An address-taken parameter is renamed,
and the body starts by declaring the object from it.

**Lifetimes.** A statement list that declares an object directly becomes a
`block`, which core form now admits: a function body, a loop or `if`
body, a compound statement, and a lowered `switch` with a hoisted object.
Entering a block allocates one memory block per object declared directly
in it, in order, sized and aligned by the object's type, and pushes
`Kont.scope ids` under the block's statements. `obj` stores its
initializer, and a `const` object then turns read-only. The scope's blocks
are freed when the block's statements end, when `break` leaves the block
(every scope up to the loop's), and when `return` leaves the function
(every scope of the activation). A list that declares no object stays as
it was, so a program without `&` takes the same steps as before.

**Expressions.** `&x` is a pointer to x's block. `*e` loads at e's address
by e's pointee type, and `*e = v` stores there. Pointers compare by
address; a pointer converted to `_Bool`, or used as a condition, is
compared with null; a cast that changes only qualifiers keeps address and
provenance, and a null pointer constant becomes the null pointer.

**Traps** (D8). A load or store at null traps `nullDeref`, at a freed
block `deadDeref`, and outside its block `oobDeref`, which nothing
reaches before pointer arithmetic; a store to a read-only block traps
`constWrite`. A load of never-written bytes traps `indetUse`, D5's
constructor, at the load: D5's indeterminate values, which travel until a
use traps, come later.

**Out of memory.** An allocation past the largest address (D2) ends the
run with its own outcome, `outOfMemory` (crun exit 8), neither a trap nor
fuel exhaustion.

## Grounds

C11 6.2.4p2 (a pointer to an object past its lifetime is indeterminate)
and p6 (an automatic object lives from entry into its block until the
block ends in any way; each entry makes a new one); 6.5.3.2p1-4 (`&` and
`*`; `*&E` is `E`; an invalid dereference is undefined); 6.5.9p6 (pointer
equality); 6.3.1.2 (conversion to `_Bool`); 6.7.3p6 (modifying a const
object through a non-const lvalue is undefined); 6.8.5p5 (a `for` init's
objects end with the loop). The sanitizer builds report a null
dereference (UBSan null-pointer-use) and a dereference of an object whose
block ended or whose function returned (ASan stack-use-after-scope and
stack-use-after-return); `tests/oracle/dangling.c` pins these three. No
sanitizer reports a store to a const local through a cast pointer.

## Consequences

New `Step` rules, each with its `step?` case and `step_iff` cases:
`blockEnter`, `blockOutOfMemory`, `scopeExit`, `objOk`, `objTrap`,
`assignDeref`, `assignDerefTrap`; `brkUnwind` and the three frame returns
free scopes. `run_not_stuck` still holds: `contOK` passes through scope
frames, and `seqCanPop` is false on one, like a loop frame. A freed
object's binding in `Env.objs` stays, unreachable by name since names are
unique per function. Comparing a pointer whose object's lifetime ended
compares its address instead of trapping (D8's `deadPtrUse` comes with
pointer arithmetic), and an object declared directly in a `switch`
case's statements is hoisted without `const`, so a store through a cast
pointer does not trap; both are in the deviation table. Arrays stay
name-owned and copied in and out of calls.

## Alternatives considered

Reading an object by name in `evalExpr`, through `Env.objs`: every
assignment rule would need an object case beside its variable case;
`*&x` reuses the dereference rules. Allocating each object at its own
declaration, with a scope frame per declaration: lifetimes look the same
without jumps, but D4 allocates on entry to the statement list, which a
jump into a block needs. Reporting an allocation failure as a trap: it is
a resource limit, not undefined behavior.

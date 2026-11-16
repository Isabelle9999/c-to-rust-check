# 0031 Function pointers

Status: accepted, 2026-11-11; extends 0022's static blocks to functions
and 0021's call entries to a callee known only at run time

## Context

A function could only be called by its name. C's other use of a function,
as a value, was outside the fragment: no type named a function, a
designator anywhere but a call's callee was an unknown variable, and a call
whose callee was any expression but a name had no form in the document.
That left out the code a migration suite's C keeps its control flow in: an
interpreter's dispatch table, a comparator handed to a sort, a callback a
library calls back through, a struct of operations. Translating those to
Rust is where a closure, a trait object or a `fn` item replaces a raw
pointer, so the C side has to run them.

C11 also makes a call through a pointer of the wrong type undefined
(6.3.2.3p8) and no sanitizer build in the oracle reports it, so the
semantics is the only place that label can come from.

## Decision

- A function type is a `CType` of its own, `CType.fn ret params`, beside
  `void`: its result and its parameters' types, each parameter at the
  unqualified version of its type and an array parameter as the pointer it
  is adjusted to (6.7.6.3p7, p15), and no qualifier (6.7.3p9). No object
  has one, so it stands only as a pointer's pointee and as a function
  designator's type: C allows no array of functions (6.7.6.2p1), no member
  of function type (6.7.2.1p3) and no cast to one (6.5.4p2), and a typedef
  naming one, which C allows, is not supported. Two function types are
  compatible when their results are and their parameter lists are of one
  length and pairwise compatible (6.7.6.3p15). The document carries it as
  `{"fn": <result>, "params": [...]}` (schema 15).
- `decay` converts a function type to a pointer to the function
  (6.3.2.1p4), at every site that already decays an array, and `*e` on a
  pointer to a function is the function again. That is what makes `f`,
  `&f`, `*f` and `**f` one value, `&__fn_f` after elaboration, and `fp(x)`
  and `(*fp)(x)` one call.
- A function pointer is a pointer value, `Value.ptr`, over a block per
  function: `fnObj f`, `__fn_f`, as a string literal's object is `__litK`,
  at the function's `fnType`. `initStatics` allocates one for each function
  an expression names, after the statics' blocks, so no static's address
  moves, and puts them in `Config.statics`, so a static's initializer may
  take a function's address (6.6p9) and every callee sees them. A block is
  one byte: nothing C defines reads a function's bytes, and a size keeps
  two functions' addresses apart. It is read-only, so a store into it
  traps `constWrite`, where gcc and clang fault. `Config.fns` maps each block to its
  function; `fns_unchanged` says no step changes it.
- So a function pointer is stored as fragments, copied byte by byte and
  compared like any pointer, with nothing in the memory model of its own:
  `==` and `!=` compare addresses (6.5.9p6), and a byte copy keeps the
  fragments and so the provenance. Exposure and synthesis are TS 6010's
  rules over every block and a function's is no exception: an integer-typed
  read of a stored function pointer's bytes exposes the block, and a pointer
  then rebuilt from bytes no pointer store wrote takes it by synthesis and
  calls the function, as gcc and clang do. Without that read the rebuilt
  pointer has no provenance, and calling it traps.
- Conversions between function pointer types are allowed, compatible or
  not (6.3.2.3p8), and a null pointer constant converts to any of them
  (6.3.2.3p3). Two function pointers assign, compare and share a `?:` when
  their pointees are compatible (6.5.16.1p1, 6.5.9p2, 6.5.15p6). A
  function pointer converts to `_Bool`, compared with null, by a cast, an
  initializer or an assignment (6.3.1.2, 6.5.16.1p1), as an object pointer
  does. A conversion to or from an object pointer, `void *` included, or
  any other integer is rejected by the type checker (`NotAssignable` implicitly, `BadCast` as
  a cast). 6.3.2.3p1 is about object pointers, so `void *` is no function
  pointer's partner; the pinned gcc and clang reject the implicit
  conversions under `-pedantic-errors`, and gcc an explicit cast to an
  object pointer too. Arithmetic, subscripts, relational comparison and
  `sizeof` need an object pointee and are `IncompleteType`.
- An indirect call is `CExpr.callPtr fn args` (schema 16) and one resolve
  step: in an initializer, an assignment to a variable or an expression
  statement, it evaluates its callee (`fnOf`, in the memory `seen` gives)
  and continues as the same statement over a direct call to the resolved
  name, so the six call rules run unchanged on the next step and no frame
  logic exists twice. `Step` gains seven constructors (`ptrDecl`,
  `ptrDeclTrap`, `ptrAssignUnbound`, `ptrAssign`, `ptrAssignTrap`,
  `ptrExprstmt`, `ptrExprstmtTrap`), `step?` their branches and `step_iff`
  their cases, in one change. The elaborator evaluates the callee, then
  the arguments left to right, each cast to its parameter's type, as a
  direct call's. A callee that the arguments' statements could change (one
  read from memory, not a plain local, a temporary or a function's
  address) is read into a temporary before them, so a call in an argument
  that stores to the callee's object does not change the function called,
  as gcc and clang read it.
- `fnOf`'s checks, in order: an indeterminate callee is `indetUse` (D5); a
  null one is `nullDeref`, J.2 entry 43, since `fp(x)` is `(*fp)(x)`
  (6.5.3.2p4); a callee with no provenance, at a block that is no
  function's, or past a function block's base is `badFnCall`; and so is
  one whose pointee type is not compatible with the function's `fnType`,
  J.2 entry 26 (6.3.2.3p8). Both traps are the same in both modes: C
  leaves the call undefined and no build gives it a value worth
  reproducing. Enums are resolved to their integer types before the run,
  so a call through a type that differs from the function's only in which
  enum (of one integer type) stands where is not trapped (6.5.2.2p9; a
  deviation row, fixture f(30)).

## Grounds

C11 6.2.5p20 (function types), 6.3.2.1p4 (a function designator's
conversion), 6.3.2.3p3 and p8 (null pointer constants; conversions between
function pointer types and the call through an incompatible one), 6.5.2.2p1
and p2 (the callee's type, the arguments), 6.5.3.2p1 and p4 (`&f`, `*fp`),
6.5.9p2 and p6, 6.5.15p6, 6.5.16.1p1, 6.6p9 (a designator is an address
constant), 6.7.3p9, 6.7.6.3p7, p10 and p15; Annex J.2 entries 26 and 43,
counted as 0018 counts: 26 is the third of J.2's bullets for 6.3.2.3, after
24 (`addrTruncated`) and 25 (`misaligned`).

No build in the oracle checks an indirect call's types: clang's function
sanitizer is in none of the five, and gcc has none. So the four traps are
fixture tests (`tests/locations/fnptrs.c`, f(22) to f(25): `badFnCall`
through an incompatible type and through an address a `long` wrote,
`nullDeref` and `constWrite`, f(31), `badFnCall` through an address
one past a function's own, and f(32) to f(34), `badFnCall` through a type
of the function's arity with another parameter or result type, on their
lines in both modes), with the
native builds turning off only
`-Wcast-function-type` (gcc) and `-Wcast-function-type-mismatch` (clang)
for the incompatible cast; and the corpus holds well-typed dispatch only:
`fn_dispatch`, a const file-scope table indexed by an opcode, `fn_sort`, an
insertion sort taking its comparator through a parameter, and `fn_apply`,
reduce and filter helpers whose callbacks pass through two frames, each at
zero divergence against the five builds. Every value the fixture's defined
cases, f(0) to f(21) and f(26) to f(29), pin is gcc's and clang's at `-O0`
and `-O2`.

## Consequences

Semantics version 15. The JSON AST schema is 16: 15 for the function type,
16 for `callptr`. The undefined-behavior table gains `badFnCall`, and the
deviation table five rows: a call through an incompatible type, a call
through an address that is no function's, a call through a null function
pointer, and a store through an object pointer at a function's address,
all traps in both modes, and a call through another enum's function type,
not trapped. Every corpus program from before
runs in the same steps.

An order note (0021) for an indirect call names the callee's own spelling
when it is a variable, `fp`, and `(*)` otherwise, `tab[i](x)` among them,
since the function is known only at run time; the call entry is
`callAcc (calleeName fe) t`.

A function's block costs one byte, with the free byte after it every block
has, and shifts the blocks a run allocates later — locals, array arguments,
heap blocks — up by that much for each function the program names. No
corpus program observes an address, but detection mode's `misaligned` and
`addrTruncated` depend on this allocator's layout, as 0027 and 0028
recorded, and that layout now includes the functions. A program that names
no function starts in the memory it started in before.

A call through a pointer whose address is no function's shares the
mismatched call's J.2 entry, which J.2 gives none of its own: 6.5.2.2 and
6.3.2.3 leave such a call undefined without a bullet that names it, and
`badFnCall`'s 26 is the nearest. A pointer with no provenance therefore
traps `badFnCall` at a call where an access through it traps `oobDeref`.

Not supported: a conversion between a function pointer and an object
pointer or an integer other than `_Bool`, which 6.3.2.3p5 and p6 leave to
the implementation and gcc and clang accept as a cast (clang `(void *)f`
too, gcc not under `-pedantic-errors`); a variadic function type, which the
front end rejects; a typedef naming a function type, `typedef int
F(int);`, which the front end rejects; an unprototyped one, since `()` is
read as `(void)` (6.7.6.3p10's prototype), so `int (*fp)() = g;` with `g`
taking an `int` is `NotAssignable` at the initializer and a call through
such a pointer with arguments is `ArityMismatch`; a struct or union tag
first declared in a parameter list, whose scope ends with the list or the
function (6.2.1p4), which the front end rejects; a parameter declared
with a function type, `int fn(int)`, which 6.7.6.3p8 adjusts to a pointer
to the function and the front end rejects; a function
declaration other than the four allocation functions', a forward
prototype of a function defined later included, which the front end
rejected before this change (`declared, not defined`); and an
enumeration constant named like a function the program defines, which
the front end rejects (`declared as an enumeration constant`): at file
scope C forbids it (6.7p3); in a block C lets it hide the function to the
block's end (6.2.1p4), but the front end keeps enumeration constants for
the whole file. A rejection, never
a wrong value.

## Alternatives considered

A `Value` constructor of its own for a function pointer, naming the
function and no block: it needs no memory. But a stored pointer is
fragments of a block, so storing, byte-copying, comparing and the
`void`-pointer work's byte reads would each need a case for it, and every
exhaustive match over values would grow one; a block gives all of those
for one byte, and `Config.fns` is the one map that knows which blocks are
functions. Function blocks left out of exposure and synthesis: no
conversion between a function pointer and an integer exists here, so it
looks unneeded, but a stored function pointer's bytes are still read at an
integer type, through a union's `long` member say, and a pointer rebuilt
from the integer they give would have no provenance and trap `badFnCall` where gcc
and clang call the function (fixture f(29)); one rule over every block
keeps that program defined and needs no case for functions. A copy of the six call rules for the
indirect case, entering the frame from the callee's value: it would put the
frame logic in two places and double `step_iff`'s call cases, where one
resolve step reuses them as they are proved. Accepting function-to-object
pointer conversions as a gcc extension (and clang's): code that loads a
function by name through `void *` relies on it, but C gives no such
conversion, gcc
rejects the cast under the oracle's `-pedantic-errors`, and a function's
one-byte block read as an object would be a value no native run has; it
stays rejected until a program in the corpus needs it.

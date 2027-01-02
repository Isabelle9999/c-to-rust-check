# Lean C Semantics — Reference

This document describes the formal small-step semantics implemented in
`CSemantics/Step.lean`, how the fuel-bounded runner maps those steps to
observable outcomes, the integer-arithmetic deviations from ISO C, and how
to run the differential correctness gate. It is the reference semantics
described in `docs/adr/0001-direction.md`.

---

## 1. Core form

The semantics operates on a strict subset of C called **core form**.
A program is in core form when:

- **Expressions** are `intlit`, `var`, `binop`, `unop`, `index`, `cast`,
  `addrOf` of a variable or an array element, `deref` (§5.2), `field`
  (§5.3), `unseq` and `quiet`, the check of §5.6 and §5.7 and its
  snapshots, and `agg`, an initializer list's value (§5.9). No `assign`, `incdec`,
  `ternary`, `comma`, `call`, `sizeofExpr`, or `enumConst` in expression
  position (`enumConst` is eliminated earlier still, by the enum pre-pass —
  see below).
- **Statements** are `decl`, `obj` (a memory object's declaration, §5.2),
  `assign` with a plain `=` operator, `exprstmt`, `ite`, `ret`, `whl`, `brk`
  (only inside a `whl` body), `block` (a statement list that declares
  memory objects, §5.2), `label` and `goto` (§5.18), and `badCall`, a
  call through a declaration without a prototype that does not match the
  definition (§5.19).  The right-hand
  side of an `assign` to a bare variable, the initializer of a `decl`, and
  the expression of an `exprstmt` may be a `call` expression — calls are permitted in statement
  position only.  Surface forms `for_`, `dowhile`, `switch` and `contin`
  (`continue`) are rejected, and so is the surface call `callNp`, a call
  through a declaration without a prototype, in any position (§5.19).
- **Assignments** target a bare variable (`x`), an array element (`a[i]`,
  `a` an array: a variable, an element of an enclosing array, or `*p`), or
  `*e`.  No compound operators (`+=`, `-=`, …).
- **Types** (`CType`) are `scalar (ty : IntType) (isConst : Bool)`, `array
  (elem : CType) (len : Nat)`, `enum (name : String) (isConst : Bool)`, or
  `ptr (pointee : CType) (isConst : Bool)` (§3, §5.2).  `IntType` is a
  signedness/rank pair (§5) — core form places no further restriction on
  which of the twelve integer types a declaration, parameter, array element,
  or cast target uses, nor on `const`.  Before validation, a separate enum
  pre-pass (`resolveEnumsProg`) substitutes every `enumConst` with its
  literal integer value and every `enum` `CType` with its own integer type
  (§5), keeping its `const` (recursing into a pointer's pointee), so no
  `enum` type or `enumConst` expression survives into elaboration, `coreNF`,
  or `evalExpr`.

The **elaborator** (`CSemantics/Elab.lean`) translates surface C to core
form before validation: it lifts calls that appear inside a larger expression
(i.e., in expression position) into a fresh temporary, leaving calls that
already occupy a full statement position in place, except a call whose
result is stored in an array element, through `*e`, or in a memory object
(§5.2), which also goes through a temporary.  It also lifts compound
assignments, `incdec`, `ternary`, and `comma` to explicit statement sequences
(the statements of `&&`'s or `||`'s right operand run inside an `ite` on the
left operand, C11 6.5.13p4, 6.5.14p4; those of a `?:` arm, of `&&`'s or
`||`'s right operand, or of a `for` step that declare a memory object form
a block, so the object exists where it is used). An assignment's or
`++E`'s value is the value it stored (6.5.16p3), in a temporary: read
back right after the store for a variable, and for any other lvalue the
converted right operand, which the store takes (the store may change
the lvalue's own address, as in `a[a[0]] = 5`); so a call later in the
expression that changes the object does not change the value (`(x = 3)
+ f(&x)`). A `,`'s left operand is evaluated as an expression statement
is (6.5.17p2), so it traps as one would; only a temporary or a constant
is dropped (ADR 0020). The elaborator also
rewrites `for_`, `dowhile`, and `switch` to `whl`/`ite`/`brk` chains, and
keeps a `block` that declares a memory object (§5.2) and splices any other
block's statements into the enclosing list (sound because every
declaration in a function has its own name, below). One
lowering handles every `switch`, regardless of case shape (fall-through,
stacked labels, a `break` inside an `if` or a nested loop, a `return` from a
case, a case with no trailing `break`): it numbers the cases 1..n in source
order, dispatches through a selector variable set either by an `if`-chain
matching the controlling expression against each case's constants or, when
none match, by the default's own position (or `n + 1` with no default), and
runs the numbered bodies in a one-pass `while (1)` loop whose guards
(`k <= i`, not `k == i`) let execution fall through case to case until a
`break` or `return`. A variable declared directly in a case's statements
moves ahead of the dispatch without its initializer, which stays in place
as an assignment, so a jump to a later case skips only the initializer
(C11 6.8.4.2p7); a memory object (§5.2) stays in place, since the switch
body's block allocates it on entry, and a jump past it skips only its
initialization. Statements before a switch's first case label become a
leading case of their own, numbered the same way but never selected by the
`if`-chain or the default — it is never entered — though a variable
declared there still hoists, and still loses only its initializer, like
any other case's — see `docs/adr/0004-switch-lowering.md`.
A `continue` is lowered to the goto 6.8.6.2p2 defines, to a fresh label
after its innermost loop's body (before a `for`'s step, before a `do`'s
test), so one in a switch passes through the switch's `while (1)` to its
loop. Labels a goto names are kept through every lowering: one in case i
of a switch is followed by `k = i` for that switch's selector and every
enclosing one's, and a block or switch holding one stays a block; a label no goto
names is dropped. The gotos of a function are numbered in statement order
(§5.18).
After the enum pre-pass and before the rest, a `callNp` whose arguments, their types promoted
(6.5.2.2p6), match the definition's parameters in number and type becomes
a `call`, converted as a call through a prototype is (`matchNp`); any
other is lowered to its arguments' statements, left to right as a call's,
then `badCall`, then a temporary of the callee's result type that nothing
reads (§5.19).
`fullPipeline` (`CSemantics/Run.lean`) enforces core form on the elaborated
program via `checkCoreForm`, rejecting any function the elaborator left not
fully reduced (`NotCoreForm` error, located at the function's own `f.loc`).
`validate` itself still rejects any `brk` not enclosed by a loop or
`switch` body (`BreakOutsideLoop` error), before that gate; core form
repeats the condition so that core form alone is what `run_not_stuck`
(§4) needs.

**Names.** C lets a name be declared again in another block of a function,
hiding the outer declaration until that block ends (C11 6.2.1p4). The
frontend (`frontend/c_to_json.py`) resolves each identifier against the
blocks in scope where it appears, and gives every declaration in a
function its own name: the first declaration of a name keeps it, and one
in another block gets a numbered name (`x_1`, never one the function
already uses). The innermost declaration in scope wins, so a local or
parameter hides an enumeration constant of the same name. Two
declarations of one name in the same block keep their name, and
`validate` rejects them (`Redeclaration`, 6.7p3), as gcc and clang do. A
`for` whose init declares variables arrives as a `block` holding those
declarations and then the loop (6.8.5p5). Validation, type checking and
elaboration can therefore treat a function's names as unique — see
`docs/adr/0007-block-scopes.md`. A name is usable from its declarator to
the end of its block, a `switch` body being one block (6.2.1p4, p7);
`validate` rejects a use anywhere else (`UnboundVar`).

The elaborator also makes every implicit conversion explicit at the four
points C11 performs one: assignment (6.5.16.1), initialization (6.7.9p11),
argument passing (6.5.2.2p7), and return (6.8.6.4p3), and types the `?:` and
`switch` temporaries it introduces by C11's own rules rather than a fixed
guess — see `docs/adr/0003-implicit-conversions.md` for the design record.
At each of the four sites, it compares the source expression's static type
(`CSemantics/Types.lean`'s `typeOf`) against the destination's — the
assignment target's or array element's own type, the declared type of a
`decl`'s initializer, the callee's parameter type, or the enclosing
function's return type — and wraps the source in `.cast destTy e` whenever
they differ.  Compound assignment and `incdec` need no separate handling:
both already desugar to a plain assignment (`x = x op e`), so the general
assignment rule casts their write-back to `x`'s own type.  Compound
assignment is all ten of 6.5.16.2's operators, `*=`, `/=`, `%=`, `+=`,
`-=`, `<<=`, `>>=`, `&=`, `^=` and `|=`, each `op` the binary operator
with its own rules, so `c <<= 1` on an `unsigned char` shifts the
promoted `int` and stores it converted back, and a shift count outside
the promoted type traps `.shiftOverflow` (6.5.7p3).  The `?:`
temporary is typed by calling `typeOf` on the elaborated ternary itself
(6.5.15p5, p6), not a fixed `int`: the usual arithmetic conversion of its
two arms' own types, so a `long long`-ranged chosen arm reaches its
destination unnarrowed, or — when an arm is a pointer (§5.2) — that
`.ternary` rule's own pointer result, so the rule exists only once; the
`switch` scrutinee's temporary is typed with
the controlling expression's own promoted type (6.8.4.2p5), and each case
constant converts to that same type in the comparison chain, rather than
both narrowing to a fixed `int`.  A call whose return type doesn't match
the destination can't be cast in place — `.cast` wrapping a bare call
would violate core form, since a call may only occupy a full statement
position — so `T v = f(args);` or `v = f(args);` with a mismatched `f` is
rewritten into a same-typed temporary holding the call's result, followed
by a cast assignment into `v`; `a[i] = f(args);`, `*p = f(args);` and a
call stored in a memory object go through such a temporary whatever `f`
returns.  `CSemantics/Validate.lean`'s
`checkConversions` checks the result on an already-elaborated program: it
recomputes the same static-type comparison at each of the four sites (plus
each call argument) and raises `ValidationError.ConversionMismatch` naming
the site and both types if the elaborator omitted a needed cast, so an
elaborator bug is rejected rather than silently computing with a
mismatched type.  This is a separate pass from `validate` itself, run only
after elaboration (mirroring `typeCheckProg`, which is likewise run on the
surface program and not inside `validate`) — `validate` alone still accepts
the pre-elaboration surface program, where a legal implicit conversion has
not yet been made explicit and so is not yet type-exact.  `CSemantics/
Run.lean`'s `fullPipeline` runs the whole sequence — validate the surface
program, type-check it, elaborate, validate the elaborated program, check
conversions, check core form — once, shared by `Crun.lean`,
`LeanDiff.lean`, and `tests/GoldenTests.lean`.  Conversions are checked
*before* core form so that a construct the elaborator left unlowered is
still elaborated, validated, and conversion-checked in full, and is
stopped by `NotCoreForm` only at the very end, never earlier and never at
runtime.

Design rationale: keeping the executable fragment small (no compound
operators, no pointer arithmetic, calls only in statement position) makes it
possible to state and machine-check the full step-iff theorem relating the
executable `step?` function to the relational `Step` inductive without
resorting to sorry.  This mirrors a staged-verification strategy: isolate a
core expression language, prove a correctness theorem for it, then extend
the surface.

---

## 2. Continuation design

The machine state is a `Config`:

```
structure Config where
  cont  : Kont                      -- what to do next
  env   : Env                       -- scalar and memory-object bindings
  calls : List Frame                -- call stack; empty at program entry
  funcs : Std.HashMap String CFunc  -- function table; fixed for the run
  mem   : Mem                       -- memory blocks (§5.2)
```

`funcs` carries the program's function table, populated by `validate`; no
step modifies it.  `funcs_unchanged` (Frame.lean) proves
`Step c (.cont c') → c'.funcs = c.funcs`.

`Kont` is a four-constructor inductive:

```
inductive Kont where
  | stop                                             -- program finished
  | seq  (rest : List CStmt) (k : Kont)             -- statement list, then k
  | loop (cond : CExpr) (body : List CStmt) (k : Kont)  -- retest frame for whl
  | scope (ids : List BlockId) (k : Kont)           -- a block's memory blocks
```

The `loop` frame is created by `whl-enter` when the condition is nonzero
and is consumed by `loop-retest` when the body reaches `seq []`:

```
whl-enter (nonzero):  seq (whl c b :: rest) k  →  seq b (loop c b (seq rest k))
loop-retest (nonzero): seq [] (loop c b k')     →  seq b (loop c b k')
loop-retest (zero):    seq [] (loop c b k')     →  cont k'
```

`brk` skips to the nearest enclosing `loop` frame's exit continuation via
`unwindToLoop`, which traverses `seq` and `scope` frames but halts at
`stop` or `loop`. The `unwindToLoop_spec` theorem proves that a `some`
result always corresponds to an `EnclosedBy` witness.

A `scope` frame is pushed by entering a `block`, beneath the block's
statements, and holds the memory blocks it allocated (§5.2):

```
block-enter:  seq (block b :: rest) k  →  seq b (scope ids (seq rest k))
scope-exit:   seq [] (scope ids k)     →  seq [] k           (ids freed)
```

`brk` frees the blocks of every `scope` frame it passes on the way to the
loop's exit, and a return to a caller those of every `scope` frame of the
returning activation.

A `label` does nothing, and a `goto` replaces the continuation with the one
`jump` builds for its label from the running function's body (§5.18):

```
label-skip:  seq (label l :: rest) k   →  seq rest k
goto-jump:   seq (goto l n :: rest) k  →  k'            (jump c l n k = ok (k', env, m))
goto-halt:   seq (goto l n :: rest) k  →  halt o        (jump c l n k = error o)
```

The running function is the head call frame's callee, or `Config.entry`,
the function the run started in, with no call frame.

A `badCall` evaluates its arguments by `evalDet`, left to right in the
memory a call's are evaluated in, and halts either way (§5.19):

```
badcall-arg:       seq (badCall f n args :: rest) k  →  halt (trapped t)   (an argument traps t)
badcall-mismatch:  seq (badCall f n args :: rest) k  →  halt (trapped t')  (t' = argCount f if n, else argType f)
```

A call of one of 7.21.7's functions, of `exit` or of `abort`, in any of the three
statement positions a call takes (`s` below: `decl x ty (call f args)`,
`x = call f args` or `exprstmt (call f args)`), is one step: `ioCall`
evaluates its arguments by `evalDet`, left to right in the memory a
call's are evaluated in, and halts on its outcome or continues with its
memory, streams and value (§5.20):

```
io-halt:      seq (s :: rest) k  →  halt o                           (ioCall = error o: a trap, abort's among them, or exit's status)
io-continue:  seq (s :: rest) k  →  seq rest k                       (ioCall = ok (m, io, v): mem m, io io, s's x, if any, bound to v)
io-novalue:   seq (s :: rest) k  →  halt (trapped (noReturnValue f))  (ioCall = ok (m, io, none), s with a destination)
```

This is a standard continuation-passing style: one frame kind holds a
pending statement sequence, another holds a loop's retest point, and a
third the memory blocks a statement list allocated.

---

## 3. Calls and arrays

Arguments are passed **by value**: the callee receives a fresh copy of
each argument in its own `Env.scalars`; modifications to a parameter do not
affect the caller's variables.  A pointer is a scalar: the callee gets the
address, and the object it points to lives in the configuration's memory,
shared by every frame (§5.2).

An array is a memory object (§5.2) whose type, `CType.array elem len`,
carries its length; the element may be any type, an array included, so
`int a[4][5]` is 4 arrays of 5 ints.  A parameter declared as an array is a
pointer to its element (C11 6.7.6.3p7), and an array used as a value is its
first element's address (6.3.2.1p3), so a call passes that address: the
callee's writes land in the caller's array, and two parameters may point
into the same one — see `docs/adr/0011-arrays-as-objects.md`.

The suspended-caller state is a **frame**:

```
structure Frame where
  cont    : Kont                    -- caller's continuation after the call
  env     : Env                     -- caller's scalar and memory-object bindings
  dest    : Option String           -- destination variable (none for exprstmt)
  callee  : String                  -- name of the callee
```

**Return** restores the caller's bindings and binds the return value into
the destination if `dest = some x`.  If the
callee returns no value (`ret .none`, by reaching its `}`; a void
function's call is never given a destination) but the frame expects one
(`dest = some _`), execution traps with `.noReturnValue callee` rather than
leaving the destination unbound.  **Recursion** is bounded only by the fuel
counter; no separate depth limit exists.

A call pushes a frame recording the caller's continuation and local state
onto the call stack; return pops it, propagates results, and resumes the
caller.

A call through a pointer to a function (6.5.2.2p1) takes one step more
before that: a resolve step evaluates the callee, finds the function its
pointer points to (`fnOf`), or traps, and leaves the same statement as a
call by that name, which the rules above then enter.  Its frame's
`callee` is the resolved name, so nothing after the resolve step tells
the two calls apart (§5.16).

A function may be declared before its definition, at file or block scope,
and called before it is defined; a `static` one has internal linkage, and
a program of several translation units is linked by name before Lean sees
it, so the function table holds one function per name and a call names
one (§5.19).  A call through a declaration without a prototype passes its
arguments promoted, not converted (6.5.2.2p6): when they match the
definition's parameters it is the call above, and otherwise it is
`badCall`, which evaluates them and traps `argCount` or `argType`, never
entering the callee.

A call of a library function the program declared pushes no frame: it is
one step, which gives its memory and value or halts.  The library is
7.22.3's allocation functions (`heapCall`, §5.15), 7.21.7's `putchar`,
`puts`, `fputs`, `fputc`, `putc`, `getchar`, `getc`, `fgetc` and `fgets`
and 7.21.8.1's `fread`, which also read or write the standard streams, 7.21.6's `printf`,
`fprintf`, `sprintf`, `snprintf`, `scanf`, `fscanf` and `sscanf`, whose
literal formats are checked against their promoted arguments (§5.21), and
7.22.4.4's `exit` and 7.22.4.1's `abort` (`ioCall`, §5.20).  `exit` ends the run
from any call depth, every suspended caller with it, as the outcome `exit` with
its status, and `abort` as the trap `aborted`.  A library
function written in C (§5.22), `abs` or `div` among them, is not one of
these: it is a function of the program, linked from `frontend/lib`, and a
call of it is called as the program's are, a frame pushed.

---

## 4. Runner outcomes

`run (c : Config) (fuel : Nat) : RunResult` produces one of six outcomes:

| Outcome | Meaning |
|---|---|
| `.done (v : Option Value)` | Program halted normally; `v` is the return value (`.none` for void). |
| `.exited (status : Int)` | A call of `exit` ended the run (7.22.4.4), at any call depth; `status` is its argument as given (§5.20). |
| `.trapped (t : Trap)` | A defined-trap condition was hit; `t` names the cause (see §5). Each is undefined behavior but one: `.aborted` is a call of `abort` (7.22.4.1), which is defined and which no report calls undefined (§5.20). |
| `.outOfFuel` | The fuel counter hit zero before halting. Increase fuel or check for divergence. |
| `.outOfMemory` | An allocation would have passed the largest address, or an object is over 16 MiB, beyond any native stack (§5.2), or a printf conversion's width or precision is (§5.21), or a static's or an array argument's block cannot be placed before the run (§5.8): a resource limit, like fuel, not a trap. |
| `.stuck (c : Config)` | `step?` returned `none` for a non-halted config. Never produced for a program `fullPipeline` accepts (`run_not_stuck`). |

`stuck` is a diagnostic escape hatch, not a semantic outcome.
`run_not_stuck` (`CSemantics/Run.lean`) proves that for a program
`fullPipeline` accepts, `runProgram` never returns it, for any entry
function, arguments and fuel.  The proof is an invariant, `Runnable`:
every statement left to run — in the continuation, in each suspended
caller's continuation, and in every function body — is core form, each
`brk` among them has a `loop` frame below it (`contOK`, which looks through
`scope` frames), and a `loop` frame sits only under a `seq`.  `initConfig`
gives a `Runnable` config for such a
program (`checkCoreForm` passed on every function in `validate`'s table),
`step_runnable` proves every `Step` keeps a config `Runnable`, and
`step_progress` proves `step?` is never `none` on a `Runnable` config.  The
stuck-freedom test (`runStuckFreedomTests` in `tests/GoldenTests.lean`)
also runs every function-level corpus program on its first baseline input
with 100 000 fuel and asserts `.done`.

A run of `main` has an exit status, `exitStatus` (`CSemantics/Run.lean`):
an `.exited` run's status, and `main`'s return value for `.done (some v)`
(5.1.2.2.3), its closing `}` included, which the elaborator makes
`return 0`; a trap, `aborted` among them, fuel, the
memory limit and `stuck` have none.  The exit code compared with the
native builds is `status & 255`.  A run's trace, the bytes it wrote to
stdout and stderr, is not a field of the result: `runObs` returns it in
`Obs.io`, the streams of the configuration the run stops in, which every
outcome has, a trapped run's the output before the trap (§5.20).

`outOfFuel` is distinct from `stuck` so that divergent programs (infinite
loops) are distinguishable from genuinely stuck states.  `runObs` runs the
same steps with an observer that notes results depending on call order
(§5.7); `runObs_run` proves it gives `run`'s result.  `run_halt_stable`
proves that once a terminal result is reached it is stable under additional
fuel.

---

## 5. Integer semantics and deviations from ISO C

Arithmetic is **not** pinned to fixed-width Lean types.  `CSemantics/Ast.lean`
defines a `Rank` (`bool_`, `char_`, `plainChar_`, `short_`, `int_`, `long_`,
`longLong_`) and an `IntType` (`signed : Bool`, `rank : Rank`) covering the
twelve canonical C integer types: `bool`, `char`, `schar`, `uchar`, `short`,
`ushort`, `int`, `uint`, `long`, `ulong`, `llong`, `ullong`.  Every value
(`Value.int (ty : IntType) (v : Int)`) carries its own `IntType`; there is no
single fixed-width representation.

A `Target` (`CSemantics/Runtime.lean`) records a width in bits per rank,
whether plain `char` is signed, and whether a signed right-shift is
arithmetic; `x86_64` (System V LP64: `char`/`short`/`int`/`long`/`long long`
= 8/16/32/64/64 bits, signed `char`, arithmetic right-shift) is the only
`Target` instantiated today, and is hardwired into `mkVal`, `evalExpr`, and
`typeOf`.  `mkValFor t ty v` reduces `v` modulo `ty.modulus t` (`2^width`)
and re-centers it into `[minVal, maxVal]` when `ty.signed`; `mkVal := mkValFor
x86_64`.  `convert t dst v := mkValFor t dst (convertSrc dst v)` is the C11
§6.3.1.3 conversion — for every destination type, in-range or out, signed or
unsigned.  `convertSrc` is the identity (`v.toIntVal`) for every rank except
`bool_`: converting to `_Bool` compares the source with zero (C11 §6.3.1.2)
rather than reducing its bit pattern modulo 2, so e.g. `2`, `256`, and
`4294967296` all convert to `1`, not `0`.  `mkVal_inRange`/`mkVal_idem`/
`convert_x86_inRange`/`convert_idem`/`convert_bool` (§7) prove this wrapping
is always in range, idempotent, and (for `_Bool`) the zero-compare rule.

An enum type (`.enum name isConst`) resolves to its own integer type (C11
§6.7.2.2p4): `enumIntType` gives `unsigned int` when no enumerator's value is
negative, else `int` — the same rule gcc and clang use on x86-64.  An
enumeration constant (`.enumConst`) is always type `int` (§6.7.2.2p3),
regardless of its enum's own integer type.  Every enumerator's value must
fit in `int` (§6.7.2.2p2); `validate` rejects one that doesn't with
`ValidationError.EnumValueRange`.  `isConst` is kept across resolution, the
same as for a scalar.  Two types are `compatible` (§6.2.7p1, 6.7.3p10,
6.7.6.1p2) when: two pointers, their own consts match and their pointees are
compatible; an enum and a scalar, their consts match and the scalar is the
enum's own integer type — in either order; anything else, when equal.  An
enum is never compatible with another enum, even one sharing its integer
type: `enum E *p; enum F *q = p;` is rejected the same as any other
pointee-type mismatch.

`promoteType`/`promote` (C11 §6.3.1.1): any rank below `int_` (`bool_`,
`char_`, `plainChar_`, `short_`) promotes unconditionally to signed `int`,
regardless of its own signedness — `int` can represent every value of those
ranks on this target, so there is no "promotes to `unsigned int`" case here.
`convType`/`conv` (C11 §6.3.1.8, usual arithmetic conversions): after
promotion, equal types are left alone; equal rank with mixed signedness
converts the signed operand to unsigned; otherwise the operand of lower rank
converts to the higher-rank type, unless the lower-rank operand is unsigned
and the higher-rank signed type cannot represent its whole range, in which
case both convert to the unsigned version of the higher-rank type.  Every
binary operator applies `conv` to its operands first, then dispatches on the
now-equal `IntType`.  The relational operators `<`/`<=`/`>`/`>=` (C11
§6.5.8p6), the equality operators `==`/`!=` (§6.5.9p3), `&&` (§6.5.13p3),
`||` (§6.5.14p3), and unary `!` (§6.5.3.3p5) always have type plain `int`
(value `0` or `1`), statically (`typeOf`) as well as at run time
(`evalExpr`), regardless of their operands' type — `conv`'s common type
plays no part in their own result type, only in how their operands compare.
The shift operators `<<`/`>>` are the exception to `conv` from the other
side (C11 §6.5.7p3): each operand is promoted separately instead, and the
result has the *promoted left* operand's type — the right operand (the
count) contributes only its value, never its type.

Integer literals (`CSemantics/LitType.lean`, `literalType`) pick the first
type from the C11 §6.4.4.1 Table 6 candidate list (keyed by radix and
suffix) that can represent the literal's value; a character-constant literal
(`radix = .char_`) is always type `int` (C11 §6.4.4.4p10); a literal with no
candidate wide enough to hold it is `.trapped (.unrepresentableLiteral v
radix suffix)` at evaluation and `TypeError.Unrepresentable` at type-check
(§5.1).

A case label, an enumerator's value and a `_Static_assert` (at file scope
or in a block) are integer constant expressions (C11 6.6, ADR
`0010-integer-constant-expressions.md`): integer, character and
enumeration constants, `sizeof` and `_Alignof` of a type, and casts to
integer types, under unary, binary and `?:` operators.  `constValue` (`CSemantics/Types.lean`) evaluates one with
`evalExpr`, by the rules used at run time (6.6p11), counting only the
operands that are evaluated: not the arm of `?:` that is not chosen, nor
the right operand of `&&` or `||` when the left decides.  One whose
evaluation traps, or whose signed `+`, `-`, `*`, `<<` or unary `-` leaves
its type (6.6p4), has no value: an enumerator without one is rejected
when the document is read, and a case label or assertion is `NotConstant`
(§5.1).  A null pointer constant is one whose value is 0 (6.3.2.3p3).

`sizeof` and `_Alignof` (C11 6.5.3.4, ADR `0013-sizeof-and-alignof.md`)
give an `unsigned long`, x86-64's `size_t`.  Of a type, they are its size
(`typeSize`) and alignment (`typeAlign`), a literal from the moment the
document is read, so they serve in every constant expression above; the
type must be complete, so an enumeration it names is defined before it,
and an array type of 2^63 bytes or more is rejected when read.
`sizeof e` is the size of `e`'s type, found by the type checker without
evaluating `e` and without turning an array into a pointer, so `sizeof a
/ sizeof a[0]` counts `a`'s elements; the elaborator puts that size in its
place (`.sizeofExpr` never reaches the core), and nothing in `e` runs: no
increment, call or trap.  `sizeof e` is an integer constant expression
(6.6p6) when `e`'s type is complete and not a variable length array type
(6.5.3.4p2), so it serves in an array length, a case label, an
enumerator's value, a bit-field's width, a `_Static_assert`, a
designator's index and an `offsetof` index (ADR
`0040-battery-coverage.md`).  The front end gives each `sizeof e` in those
positions the types of the objects and functions it depends on, as
declared at that point, each once: those its operand names and those
their types and lists name (`vars`; an array of unknown size with its
initializer, a parameter at the pointer it is adjusted to, a function at
its type, so `sizeof &main` is constant), a `sizeof` within them read
among the same map; the importer gives it its value as it gives a
static initializer's (`foldSizeof`), its string literals typed by their
bytes and an open compound literal, as in `sizeof (int[]){1, 2, 3}`, by
its list.  One whose operand's type is incomplete keeps no value,
and its position fails as any other expression that is not constant.
Only the operand's own type counts: an array whose length, or an element
array's, names anything but an enumeration constant, as `*(int (*)[n])p`
has, makes an array length using it `RejectVLA` there; a variable length
array type elsewhere in the operand, as in `(int (*)[n])p`, a pointer,
or `k + sizeof(int[n])`, leaves `sizeof e` constant, and its own type name
is `RejectVLA`, the semantics having no variable length arrays
(`test_sizeof_vla_lengths`).

The following behaviors differ from ISO C.  Most are **defined** in this
semantics but are **undefined behavior** in ISO C; code that relies on
those is not portable.  One goes the other way in both modes, trapping on
a program C defines: a character read of a never-written byte.  Detection
mode adds one more, an integer cast to a pointer type its address is not
aligned for, where C leaves the conversion to the implementation and makes
only the access undefined, and one on a program outside C, the address of
a member under `#pragma pack` not aligned for its type, which it traps at
the `&` where gcc and clang give a pointer (§5.17).  One row follows C
where the sanitizers do not: `++` or `--` on a bit-field promoted to `int`
that overflows it traps in detection mode, which neither sanitizer reports
(§5.17).  One row reports a library function's undefined behavior by the
trap of the operation in its C, not by J.2's entry for the function:
`abs` and `div` of the minimum (§5.22).  One row is a limit of
this allocator, not of C: a request past 16 MiB of live allocated storage
is a null pointer, which C allows and no native build gives.  Seven rows
are gaps rather than deviations.  Six are on allocated storage: a copy
into it through a character type, a loop's or a str copy's, leaves the
bytes it writes with no effective type, whatever they had, where C gives
them the source's, so detection mode reports nothing about a later access
to them, while `memcpy` and `memmove` now carry the source's (§5.22); an access
path through a struct, a bit-field's too, is not checked there, nor are a
bit-field's own bits; a read
through a union member is not checked there; nor is a whole-union read,
a union inside a struct read whole, or a read whose address is
arithmetic on a union member's (§5.15).  The seventh: a bit-field store
takes a never-written byte it shares, and an indeterminate value it
stores, as 0 bits, so detection mode reports nothing about a later read
of them where clang's memory sanitizer does (§5.17).  The Lean column
states what
this semantics does.

| Scenario | ISO C | This semantics |
|---|---|---|
| Signed integer overflow | Undefined behavior | Wraps modulo `2^width` for the operand's own `IntType` (`int` → 2³², `long`/`long long` → 2⁶⁴, `short` → 2¹⁶, `char` → 2⁸, …); `mkVal` wraps every arithmetic result. In detection mode (§5.4), `.trapped .signedOverflow` |
| `INT_MIN / -1` (and the same for any signed type's minimum) | Undefined behavior | `.trapped .divOverflow` |
| `INT_MIN % -1` | Undefined behavior | `.trapped .divOverflow` |
| Division by zero | Undefined behavior | `.trapped .divByZero` |
| Modulo by zero | Undefined behavior | `.trapped .modByZero` |
| Shift count ≥ the promoted left operand's width, or negative | Undefined behavior | `.trapped .shiftOverflow` |
| Signed `<<` with a negative left operand, or a result that doesn't fit the promoted left operand's type (C11 §6.5.7p4) | Undefined behavior | Same as signed integer overflow above: `a * 2^count` wraps modulo `2^width` for the promoted left operand's own `IntType`; no trap. In detection mode (§5.4), `.trapped .badLeftShift` |
| Read of uninitialized variable | Undefined behavior | `.trapped (.uninitRead name)` |
| A forward `goto` over a scalar declaration, both ends in a list entered anew since the scalar was last set: the next pass of a loop body (`for (i = 0; i < 2; i++) { if (i) goto M; int x = 5; M: r += x; }`) | Undefined behavior: the declaration is not reached in this instance, so the value is indeterminate (6.2.4p6, 6.3.2.1p2) | The scalar keeps the earlier pass's value, and the read gives it instead of trapping `.trapped (.uninitRead name)`, in both modes: a missed report, never a false trap. `jump` keeps a passed declaration's binding in the lists both ends share, since a run may have reached it in this instance, and sees the positions, not which declarations this instance reached (§5.18) |
| A backward `goto` within a switch body over a scalar declared directly in a case without an initializer (`case 1: r = 0; M: ; int x; if (r) return x; x = 7; r = 1; goto M;`) | Undefined behavior: reaching the declaration again makes the value indeterminate (6.2.4p6, 6.3.2.1p2) | The scalar keeps its value, and the read gives it instead of trapping `.trapped (.uninitRead name)`, in both modes: a missed report, never a false trap. The switch lowering hoists the declaration ahead of the dispatch (§1, C11 6.8.4.2p7), and a second declaration in its place to reset it would be one `validate`'s `Redeclaration` check rejects (§5.18) |
| Use of an indeterminate value: a memory object's never-written bytes, or a value computed from them (§5.2) | Undefined behavior where it is used | `.trapped .indetUse` where it decides a condition, computes an address, divides, or crosses a call, `.mallocIndet` or `.reallocIndet` for bytes `malloc` gave or `realloc` added (§5.15); a copy or an operation on it gives another indeterminate value |
| Subscript of an array outside its length, also inside the enclosing array (`a[1][7]` in `int a[4][5]`) | Undefined behavior | `.trapped (.indexOOB name idx len)`, against the subscripted array type's own length |
| Pointer arithmetic leaving its array (start to one past the end), or from a null pointer | Undefined behavior | `.trapped .ptrArithOOB` at the arithmetic, whether or not the result is dereferenced |
| Arithmetic, comparison, subtraction or truth test of a pointer to an object whose lifetime ended | Undefined behavior | `.trapped .deadPtrUse` |
| Copy of a pointer to an object whose lifetime ended (assignment, argument, returned value) | Undefined behavior (its value is indeterminate, 6.2.4p2) | Copied; no trap (D8) |
| `<`, `<=`, `>`, `>=` or `-` on two pointers into different objects, or on a null pointer | Undefined behavior | `.trapped .crossObjectPtrOp` |
| Pointer arithmetic or subtraction leaving a row but staying in its enclosing array (`int *p = a[1]; p[7]`, or `a[1] - a[0]`, in `int a[4][5]`) | Undefined behavior | Checked against the whole block, so no trap: a pointer does not carry its row's length (D8) |
| Dereference of a null pointer | Undefined behavior | `.trapped .nullDeref` |
| Dereference of a pointer to an object whose lifetime ended | Undefined behavior | `.trapped .deadDeref` |
| Store to a `const` object through a pointer that casts `const` away | Undefined behavior | `.trapped .constWrite` |
| Store to a string literal (6.4.5p7) | Undefined behavior | `.trapped .literalWrite` (§5.10) |
| Pointer cast to a type its address is not aligned for (6.3.2.3p7), or an integer cast to such a pointer type | Undefined behavior at the cast for a pointer source; for an integer source C leaves it to the access (6.3.2.3p5) | Kept: a load or store through it reads or writes the bytes at that address, as gcc and clang do on x86-64. In detection mode (§5.4), `.trapped .misaligned` at the cast either way, the stricter direction for an integer source (§5.12) |
| The address of a member of a struct under `#pragma pack`, not aligned for the member's type (`&s.i` for `int i` at offset 1 under `pack(1)`) | Outside C: C has no `#pragma pack` (6.10.6 leaves a pragma to the implementation) | Kept: a load or store through it reads or writes the bytes at that address, as gcc and clang do on x86-64. In detection mode (§5.4), `.trapped .misaligned` at the `&`, as at a pointer cast (§5.17). gcc and clang accept the `&` under `-Werror` and their sanitizers report only an access through it, so an input that takes the address without such an access is DEFINED to the oracle and traps here in detection mode. A packed array member's decay (`s.a` for `int a[2]` at offset 1) is not checked, nor a load through it, but its conversion to another pointer type, `const int *` at a call too, traps `.misaligned` in detection mode as a cast does, on an input the sanitizers call DEFINED without an access |
| Pointer cast to an integer type that cannot hold its address (6.3.2.3p6) | Undefined behavior | Truncated by `convert`, as gcc and clang do. In detection mode (§5.4), `.trapped .addrTruncated` at the cast |
| Access to an object through an lvalue type 6.5p7 does not allow for its effective type (6.5p6) | Undefined behavior | Kept: the load or store reads or writes the bytes, as gcc and clang do at `-O0`. In detection mode (§5.4), `.trapped .aliasViolation` at the access (§5.14) |
| `free` or `realloc` of a pointer that is not the base of a live block an allocation returned: a declared object's address, a string literal, an interior pointer, one with no provenance | Undefined behavior | `.trapped .invalidFree`, in both modes (§5.15) |
| `free` or `realloc` of a block already freed | Undefined behavior | `.trapped .doubleFree`, in both modes (§5.15) |
| Call through a pointer to a function type not compatible with the function's (6.3.2.3p8) | Undefined behavior | `.trapped .badFnCall`, in both modes (§5.16) |
| Call through a pointer whose function type differs from the function's only in which enum (of one integer type) stands where (6.5.2.2p9) | Undefined behavior | Not trapped: enums are resolved to their integer types before the run, so the call runs (§5.16) |
| Call through a pointer that is not a function's address: no provenance, an object's block, past a function's own | Undefined behavior, with no J.2 entry of its own | `.trapped .badFnCall`, J.2 26 as for the incompatible type, in both modes (§5.16) |
| Call through a null function pointer (6.5.3.2p4) | Undefined behavior | `.trapped .nullDeref`, J.2 43, in both modes (§5.16) |
| Store through an object pointer at a function's address (one a union or a byte copy rebuilt from a function pointer) | Undefined behavior, with no J.2 entry of its own | `.trapped .constWrite`, J.2 64 as for a `const` object, in both modes, where gcc and clang fault: a function's block is read-only (§5.16) |
| A call through a declaration without a prototype whose promoted arguments do not match the definition's parameters in number or type (6.5.2.2p6) | Undefined behavior | `.trapped (.argCount f)` or `.trapped (.argType f)`, J.2 38 / 39, in both modes; no native build reports it (§5.19) |
| A stream argument not one of the three standard streams, a null pointer included (7.1.4p1) | Undefined behavior | `.trapped .badStream`, J.2 108, in both modes; a native build faults or reports nothing (§5.20) |
| A null pointer argument to a string.h function, a search, compare or copying one (`strlen(NULL)`, `memcmp(NULL, s, 0)`, `memcpy(NULL, s, 0)`, `strcpy(NULL, s)`; 7.1.4p1) | Undefined behavior | Detection mode traps `.trapped .nullArg`, J.2 108, at the program's call, whatever the size, as the undefined behavior sanitizer's nonnull check reports for glibc's declarations. Defined mode: with a size of 0 the call does nothing, as glibc, and a copying function returns its destination; otherwise the access traps `.trapped .nullDeref` (§5.22) |
| A copy between overlapping objects by `memcpy`, `strcpy`, `strncpy`, `strcat` or `strncat` (`memcpy(d + 1, d, 4)`, `strcat(t, t)`; 7.24.2.1p2, 7.24.2.3p2, 7.24.2.4p2, 7.24.3.1p2, 7.24.3.2p2) | Undefined behavior | `.trapped .overlap`, J.2 100, in both modes, at the program's call, before any byte is stored, where glibc gives no stable result; the address sanitizer reports it as `memcpy-param-overlap`, `strcpy-param-overlap` and the like. Also traps where the address sanitizer does not: an empty source at `d`'s own null for `strcat` or `strncat`, and `strncpy`'s nulls written over its source. Where no byte overlaps, `strncat` with its source at `d+|d|+k+1`, just past the null it stores, does not trap, though the address sanitizer's `strncat-param-overlap` reports it. `memmove` and `memset` have no overlap (§5.22) |
| An integer argument of a printf conversion's signed or unsigned counterpart type whose value its own type cannot represent (`printf("%u", -1)`, `printf("%d", 3000000000u)`; 7.21.6.1p9, 7.16.1.1p2) | Undefined behavior | Defined mode prints what glibc prints, the value reduced to the conversion's type as `va_arg` reads it; detection mode traps `.trapped .fmtArg`, J.2 153, on the call (§5.21) |
| Output of `printf` or `fprintf` past `INT_MAX` bytes (J.2 163, 7.21.6.1p14), or an `sprintf` or `snprintf` length past it, which C11 gives no `int` result for (7.21.6.5p3, 7.21.6.6p3) | Undefined behavior | Not trapped, in either mode: the bytes are written or stored, and the call gives -1 with `errno` `EOVERFLOW` (75) where the program links `errno`, as glibc 2.43 gives (`printfRes`). A width or precision past 16 MiB, or a call's output past 16 MiB, ends the run at the memory limit first (§5.21) |
| `%#g` or `%#G` of a value below 10^P, P the precision, that rounds to 10^P (`printf("%#g", 999999.5)`; 7.21.6.1p6, p8) | The zeros are kept: `1.00000e+06` | They are removed and the point kept, `1.e+06`, in both modes, as glibc 2.43 prints it; every other `#` result keeps its zeros (§5.21) |
| A converted value that the object a scanf conversion stores to cannot represent (`sscanf("99999999999", "%d", &i)`, `%u` of `-1`, `%hhd` of 300; 7.21.6.2p10) | Undefined behavior | Defined mode stores glibc's value, strtol's or strtoul's over 64 bits, saturated, reduced modulo 2^N to the object's width, and, past 64 bits, sets `errno` to `ERANGE` as glibc; detection mode traps `.trapped .scanRange`, J.2 165, on the call (§5.21) |
| A scanf integer conversion into an object of its rank and the other signedness (`%d` into an `unsigned int *`, `%u` into an `int *`, `%hhd` into an `unsigned char *`; 7.21.6.2p12), accepted by the type check as gcc and clang accept it without `-Wformat-signedness` | Undefined behavior | Defined mode stores glibc's value reduced modulo 2^N to the object's width; detection mode traps `.trapped .scanRange`, J.2 165, on the call, whatever the value (§5.21) |
| A scanf floating conversion's input item begun with `n` or `i`, after any sign, and broken before it is whole (`%f` of `nx5`, `infix5` or `nan(a-b)5`; 7.21.6.2p9) | The item is the longest prefix of a matching sequence and the byte after it stays unread: `x5`, `x5` and `-b)5` are left | The byte that breaks it, within the width, is consumed too, in both modes, as glibc 2.43 reads it: `5`, `5` and `b)5` are left. The matching failure is C's, and after a whole `inf`, `infinity`, `nan` or `nan(chars)` the next byte is left (§5.21) |
| A scanf call whose conversion skips white space to the end of the input, or finds the end there (`sscanf("", "%d", &i)`, `sscanf("7 ", "%d%d", &i, &j)`; 7.5p3) | No library function sets `errno` to 0 | `errno` is 0 after it, in both modes, where the program links it, as glibc 2.43 leaves it; a call that had read the end before sets back the value `errno` held then, so `%lf%c` of `1e999` does not leave `ERANGE` (§5.21) |
| `sprintf` or `snprintf` whose destination overlaps a `%s` argument (7.21.6.6p2, 7.21.6.5p2) | Undefined behavior | Not detected: the output is formed from the arguments before any byte is stored, so the call stores that output and does not trap (§5.21) |
| `sscanf` whose string overlaps a `%s`, `%[` or `%c` destination (7.21.6.7p2) | Undefined behavior | Not detected: the string is read to its null before any store, so the stores are of the bytes as they were (§5.21) |
| `abs`, `labs` or `llabs` of its type's minimum (7.22.6.1p2), and `div`, `ldiv` or `lldiv` of the minimum by -1 (7.22.6.2p2) | Undefined behavior | `abs` wraps to the minimum in defined mode, as glibc gives, and is `.trapped .signedOverflow`, J.2 36, in detection mode, from the library's own negation; `div` is `.trapped .divOverflow` in both modes, from its `/`; each at the program's call. J.2's own 7.22.6 entry is not the one reported (§5.22) |
| A ctype.h function's argument neither `EOF` nor representable as `unsigned char` (`isalpha(-2)`, `toupper(-50)`, `isalpha(256)`; 7.4p1) | Undefined behavior | Detection mode traps `.trapped .ctypeArg`, J.2 113, at the program's call. Defined mode gives glibc's table result on -128 to -2, 0 for a class and `c + 256` for `tolower` and `toupper`, and outside -128 to 255 the comparisons' result, 0 and `c` itself, where glibc reads past its table (§5.22) |
| A floating value converted to an integer type that cannot represent its integer part, or an infinity or NaN converted to one (`(int)d` of a `double d` holding 2147483648.0, `(unsigned)d` holding -1.0, `(short)d` holding 1e10; 6.3.1.4p1) | Undefined behavior | Defined mode gives plain gcc's `-O0` value with operands known only at run time, measured natively: the truncating SSE conversion's least value of 32 bits for `int` and narrower, then reduced, of 64 bits for `unsigned int` and wider, an `unsigned long` from 2^63 up converted less 2^63; clang's differs only for `unsigned long` and `unsigned long long` from 2^64 up and +inf (2^63, gcc's 0). Constant operands are folded at translation time: `(int)2147483648.0`, `(unsigned)-1.0` and `(short)1e10` in a function give gcc the same values and clang others, and in a static's initializer, which is `NotConstantInit` here (6.6p4), gcc saturates (`2147483647`). Detection mode traps `.trapped .floatRange`, J.2 17, at the conversion (§5.23). Converting to `_Bool` is never this case (6.3.1.2) |
| `atoi` of a value `int` cannot represent (`atoi("99999999999")`, `atoi("-2147483649")`; 7.22.1p1) | Undefined behavior | Defined mode gives glibc's `(int)strtol`, the value reduced modulo 2^32; detection mode traps `.trapped .convRange`, J.2 119, at the program's call (§5.22) |
| `atol` or `atoll` of a value `long` cannot represent (`atol("99999999999999999999")`, `atoll("-99999999999999999999")`; 7.22.1p1) | Undefined behavior | `strtol`'s `LONG_MAX` or `LONG_MIN`, with `errno` `ERANGE`, in both modes, as glibc; not trapped: a gap in detection mode (§5.22) |
| `atof` of a value outside `double`'s range (`atof("1e999")`, `atof("1e-999")`; 7.22.1p1) | Undefined behavior | `strtod`'s infinity, subnormal or zero, with `errno` `ERANGE`, in both modes, as glibc; not trapped: a gap in detection mode (§5.22) |
| `strtol`, `strtoll`, `strtoul` or `strtoull` with a base other than 0 or 2 to 36 | Not a base 7.22.1.4p3 gives | 0, with `errno` 22, glibc's `EINVAL`, and no end stored, as in glibc (§5.22) |
| A value copied into allocated storage as an array of character type, by a loop or by `strcpy`, `strncpy`, `strcat` or `strncat`, whose stores are character stores | The destination takes the source's effective type (6.5p6) | Each character store leaves the byte it writes with none, the type it had removed, so a later access to those bytes at any type is allowed until a non-character store types them again: a gap in detection mode, which reports no 6.5p7 violation there (§5.15). `memcpy` and `memmove` carry the effective types with the bytes, so they are not in this row (§5.22) |
| A member access on allocated storage through a struct type the bytes were not stored as (`((struct B *)p)->y` over bytes stored as a `struct A`) | Undefined behavior when the struct's type is not one 6.5p7 allows for the object (6.5.2.3p3, 6.5p7) | Only the member's own scalar is checked against the bytes' records; the struct the access goes through is not, since allocated storage has no declared aggregate to check it against: a gap in detection mode (§5.15). A bit-field's own bits are not checked either: its read passes no load to `effTypeOk`, and `Mem.layouts` holds no bit-field for `heapReadOk` to walk, so `((struct bf *)m)->lo` over a stored `long` reads the bits in detection mode too (§5.17) |
| A read of allocated storage through a union member (`((union u *)p)->s` over bytes stored as a `struct pt`) | Undefined behavior when the union's type is not one 6.5p7 allows for the object | Not checked in either mode, as every read through a union member of allocated storage is not (6.5.2.3p3 makes one a reinterpretation of the bytes): a gap in detection mode (§5.15) |
| A whole-union read of allocated storage (`union u t = *(union u *)l` with `union u { int i; short s; }`, over bytes stored as a `long`) | Undefined behavior when no member of the union is a type 6.5p7 allows for the object | Not checked in either mode, since a whole union's active member is not known: a gap in detection mode (§5.15) |
| A struct read whole from allocated storage over a union member's typed bytes (`struct a c = *(struct a *)q` with `struct a { int x; union u v; }`, over a `_Bool` stored at `v`) | Undefined behavior when no member of the union is a type 6.5p7 allows for the object | The struct's other members are checked, the union's region is not: a gap in detection mode (§5.15) |
| A read of allocated storage whose address is arithmetic on a union member's (`*(&p->i + 0)`, `p` a `union u *`, over bytes stored as a `long`) | Undefined behavior: the lvalue is the `int` `*`, not a member access, so 6.5.2.3p3 does not apply | Counted as a read through the union member (`viaUnion` follows the arithmetic to `p->i`), so not checked: a gap in detection mode (§5.15) |
| A plain `char` object accessed through an aggregate or union lvalue whose member is `signed char` or `unsigned char` (`struct { signed char s; }`), plain `char` being the counterpart of neither (6.2.5p15) | Undefined behavior (6.5p7) | Allowed in both modes: a missed report in detection mode, kept because gcc lets every character type alias everything; the reverse, a `struct { char s; }` lvalue over a `signed char` or `unsigned char` object, traps `.aliasViolation` in detection mode (§5.14) |
| A whole-aggregate or union lvalue, read or written, whose member type matches a struct or union member's own subobject at that offset (`*(struct wrap *)&p` with `struct wrap { int x; }` over a `struct pt { int x; int y; }`'s `x`) | Undefined behavior as ADR 0029 reads 6.5p7 for a member access (there is no `struct wrap` object); C11's text does not settle it | Allowed in both modes: a missed report in detection mode, which gcc `-O2` acts on and clang's type sanitizer reports for the read; the same access by member, `w->x`, traps `.aliasViolation` in detection mode (§5.14) |
| A never-written byte (a struct's padding, an uninitialized object's) read through a character type | Not undefined: padding takes unspecified values (6.2.6.1p6), and a read at a character type is defined whatever the representation (p5) | An indeterminate value, which traps `.indetUse` where it is used, as clang's memory sanitizer reports (§5.2, §5.12) |
| Read of a never-written struct or union whose address is never taken, copied whole (6.3.2.1p2) | Undefined behavior | Copied, bytes and all; no trap: every struct and union is a memory object, and a struct value is never a trap representation (6.2.6.1p6); a member read from the copy is still an indeterminate value (§5.3) |
| A bit-field store sharing a byte no store has written, or storing an indeterminate value | The other bits of that byte stay indeterminate; an indeterminate value stored stays one | The byte's other bits are taken as 0, and an indeterminate value is stored as 0 bits, in both modes: a gap in detection mode, which reports no `.indetUse` where clang's memory sanitizer reports the use (§5.17) |
| Expression evaluation order | Unspecified | Fixed left-to-right (elaborator makes all side-effecting subexpressions explicit before evaluation) |
| The sign and payload of a NaN a floating operation gives (`0.0 / 0.0`, a NaN plus a NaN, `-` of a NaN) | Unspecified: Annex F does not say which NaN an operation gives, nor its sign | x86-64 SSE's, on the bits: a NaN operand propagates, quieted, of two the left operand's, but the right one's under `x += y` and `x *= y` when `x` already has the operation's type; an invalid operation on no NaN gives the default NaN, negative and quiet (`0xffc00000`, `0xfff8000000000000`); unary `-` flips the sign bit only. Clang's `-O0` agrees but where the right operand of `+` or `-` is a product, as in `a + b * b`; gcc's `-O0` keeps the other operand's NaN of two under `+` or `*` in some operand forms (§5.23). In a static's initializer, which gcc and clang fold at translation time, an invalid operation gives the positive default NaN, as both give it (`0x7fc00000`, `0x7ff8000000000000`; §5.23) |
| The value of a true `isnan`, `isfinite` or `signbit`, and of `isinf` of an infinity (7.12.3) | Nonzero, unspecified which value | 1, and for `isinf` 1 or -1 by the infinity's sign, in both modes, as clang gives them; gcc gives the same but for `signbit` of a negative `float`, -2147483648 (§5.23) |
| `pow` with two constant operands, or with a constant exponent -1, 0 or 1 or a constant base 1 (`pow(19.6, -8.0)`, `pow(x, -1.0)`; 7.12.7.4) | The result's last bit is the implementation's (5.2.4.2.2p6); a pole error or an overflow sets `errno` to `ERANGE` where `math_errhandling` has `MATH_ERRNO` (7.12.1p3, p5), and a result that rounds to 0 may (7.12.1p6) | The library's value and `errno`, constant operands or not, in both modes, as clang's `-O0` gives them. gcc computes these calls at translation time, at `-O0` too: of two constants the correctly rounded value, which may differ in the last bit, and no `ERANGE` for an overflow or a result that rounds to 0; `pow(x, -1.0)` as `1/x`, which may differ in the last bit, and no `ERANGE` for a zero `x` or an overflow; of a signaling NaN 1 for `pow(x, 0.0)` and `pow(1.0, y)` and the NaN unquieted for `pow(x, 1.0)`; and of a negative quiet NaN the NaN of the other sign, for `pow(x, 1.0)` and `pow(x, -1.0)` the negative one, where the library's is positive, and for a constant one to another constant integer power, `pow(-NAN, 3.0)` negative and `pow(-NAN, 2.0)` positive, where the library's are positive and negative. So the oracle may class such an input DISAGREE, plain gcc against clang (§5.23) |
| `expf` with a constant operand (`expf(6.2f)`; 7.12.6.1) | The result's last bit is the implementation's (5.2.4.2.2p6) | The library's value, a constant operand or not, in both modes, as clang's `-O0` gives it. gcc computes the call at translation time, at `-O0` too, where the result is a normal value: the correctly rounded one, which may differ in the last bit, `0x43f65fdd` for `expf(6.2f)` where the library gives `0x43f65fde`. Where the result is subnormal, 0, an infinity or a NaN gcc calls the library, so `errno` is the same. The oracle may class such an input DISAGREE, plain gcc against clang (§5.23) |
| `fma` or `fmaf` with three constant operands whose result is a NaN (`fma(INFINITY, 0.0, 1.0)`; 7.12.13.1) | Unspecified: neither 7.12.13.1 nor Annex F says which NaN, nor its sign | The library's NaN, constant operands or not, in both modes, as gcc's `-O0` gives it: the default one, negative, for an invalid operation, and `y`'s before `x`'s before `z`'s of several. clang computes these calls at translation time, at `-O0` too: the positive default NaN (`0x7ff8000000000000`, `0x7fc00000` for `fmaf`) for an invalid operation, an infinity times zero plus a NaN among them, and `x`'s NaN before `y`'s. So the oracle may class an input that shows such a NaN's sign DISAGREE (§5.23) |
| `malloc(0)`, a `calloc` with a zero factor, and `realloc(p, 0)` | Implementation-defined (7.22.3) | A request of size zero is a unique non-null block of no bytes, out of bounds to dereference and fine to free; `realloc(p, 0)` frees `p` and gives null — as glibc and the address sanitizer settle them (§5.15) |
| A `malloc`, `calloc` or `realloc` request over 16 MiB, or one that takes the live allocated blocks' total over 16 MiB | Defined: any allocation may give a null pointer (7.22.3), and gcc, clang and the address sanitizer give a block | A null pointer (`heapNew`, `maxObj`, `Mem.heapLive`), so the result differs from every native build: a program that checks it takes its own null path, one that does not traps where it uses the null pointer (§5.15) |
| Right-shift of negative signed integer | Implementation-defined | Arithmetic (sign-extending) shift on every signed type, since `x86_64.arithRShift = true` |
| Enum's integer type | Implementation-defined | `unsigned int` when no enumerator is negative, else `int` |
| A value a signed bit-field cannot hold, stored to it (6.3.1.3p3) | Implementation-defined | Wraps to the field's width, as gcc gives, in both modes: no trap (§5.17) |
| The type of a bit-field wider than `int` in an expression (6.3.1.1p2, 6.7.2.1p10) | Implementation-defined | Its declared type, as clang gives; gcc computes at the field's own width, so the two split on a value past it (§5.17) |
| `++` or `--` on a bit-field promoted to `int` (6.3.1.1p2), at a value the `+ 1` or `- 1` takes out of `int` (`unsigned u : 31` at 2³¹ − 1; `++E` is `E += 1`, 6.5.3.1p2) | Undefined behavior (6.5p5) | Wraps as signed integer overflow does above, and the store reduces the result to the field's width. In detection mode (§5.4), `.trapped .signedOverflow`, as for `s.u += 1`; gcc's and clang's undefined behavior sanitizers report `s.u += 1` but not `s.u++` or `s.u--`, so such an input is DEFINED to the oracle and traps here in detection mode (§5.17) |
| Call to undeclared function | Undefined behavior | `.trapped (.unknownFunction name)` |
| The `}` of a non-void function reached, its call's value used (6.9.1p12) | Undefined behavior | `.trapped (.noReturnValue fn)` |

Two related behaviors are standard-compliant, not deviations, and are listed
here only because they are easy to mistake for one: converting an
out-of-range value to an **unsigned** type is well-defined in ISO C (reduced
modulo `2^width`, C11 §6.3.1.3p2) and is exactly what `mkVal`/`convert` do;
converting an out-of-range value to a **signed** type is *implementation-defined*
(not undefined) in ISO C (§6.3.1.3p3), and this semantics picks the same
two's-complement truncation gcc and clang use, via the same `mkVal`/`convert`
wrap — so a narrowing cast's result matches the native oracle byte-for-byte
without itself being a deviation.

The divergence from ISO C is intentional: prefer a precise, testable
specification over undefined behavior that silently produces surprising
values.  The deviations are tested by the
trap-path suite (`runTrapTests` in `tests/GoldenTests.lean`), which asserts
exact trap constructors for division-by-zero, `INT_MIN/-1`, and
modulo-by-zero inputs.

### 5.1 Static type checker

`CSemantics/Types.lean` provides `typeOf (ctx : TyCtx) (enumConsts : List
String) (enumTypes : List CEnumDef) : CExpr → Except TypeError CType`, a
static type-of-expression function over the **surface** grammar (it accepts
`assign`, `incdec`, `ternary`, `comma`, and `call` in expression position; it
does not require `coreNF`).  `TyCtx` is `{ vars : List (String × CType),
funcs : List (String × CFunc) }`.  `enumConsts` is the program's enumerator
member names, flattened from `CProgram.enums` the same way as
`Validate.lean`'s `validate`; `enumTypes` is `CProgram.enums` itself, the
enum definitions.  `resolveIntType` resolves an `.enum tag` `CType` to
`tag`'s own integer type (`enumIntType`, C11 6.7.2.2p4) when `tag` is found
in `enumTypes`, and `.enumConst` looks `name` up in `enumConsts` (always
`int`, C11 6.7.2.2p3).
`typeOf` is a pure function; it does not itself walk a whole `CProgram` or
`CFunc` body — `CSemantics/Run.lean`'s `typeCheckProg` does that (run as
part of `fullPipeline`, §1), calling `typeOf` at every expression position
in every statement (`docs/cli.md`).

Constraint list (`TypeError`, each the exact condition `typeOf` reports it
under):

| Constructor | Condition |
|---|---|
| `UnboundVar name` | a `var` (or `call`) name not in `ctx.vars` / `ctx.funcs` |
| `UnknownEnum name` | an `enumConst` not in `enumConsts`, or an `enum` `CType` whose tag is not in `enumTypes` |
| `NotScalar ty` | a type that is not an integer where one is required, nor floating where an arithmetic type is: an arithmetic operand (a pointer only under `+` and `-`, or `<`, `<=`, `>` and `>=` against a pointer, §5.2), an index, an index base other than an array or a pointer, a switch controlling expression that is not floating (6.8.4.2p1); or an array as an assignment destination (6.5.16p2); or a void expression's value used (6.3.2.2p1, §5.12; beside `==` or `!=` it is `BadOperands`) |
| `NotArithmetic ty` | reserved; not currently produced by any `typeOf` case |
| `NotLvalue e` | the left-hand side of an `assign` is not a `var`, `index`, or `deref`, or the operand of `&` is not a `var`, `index` or `deref` (§5.2) |
| `ArityMismatch callee expected got` | a `call`'s argument count doesn't match the callee's parameter count |
| `BadCast ty` | a `cast` whose target type is an array or a struct, or one whose source is a struct or a void expression and whose target is a pointer (6.3.2.3p5, p6 allow a cast either way between a pointer and any integer type; §5.2) |
| `IncompleteType ty` | an object or parameter of type `void` (6.7p7, 6.7.6.3p4); with `p` a `void *`: `p[i]` (6.5.2.1p1), `sizeof *p` (6.5.3.4p1), `p + n`, `p - n`, `p - q`, `++`, `--`, `+=` and `-=` (6.5.6p2, p3), and `*p` (§5.12) |
| `BadReturn withValue` | `return e;` in a void function (`true`), `return;` in any other (`false`) (6.8.6.4p1) |
| `Unrepresentable v radix suffix` | an integer literal with no candidate type wide enough to hold it (§5) |
| `AssignToConst target` | an `assign` or `incdec` whose target (a `var`, `index`, or `deref`) has `const`-qualified type — see §5.2 |
| `NotPointer ty` | unop `*`'s operand is not a pointer (§5.2) |
| `NotAssignable want got` | a non-array, non-arithmetic, non-pointer-compatible assignment/initialization/argument/return pairing (§5.2) |
| `BadOperands op l r` | `==`/`!=`, or `?:`'s arms, between operand types that are neither both arithmetic nor pointer-compatible; or `-`, `<`, `<=`, `>` or `>=` between two pointers whose pointees are not compatible (§5.2); or a floating operand of `%`, `&`, `|`, `^`, `<<`, `>>`, `~` or their compound assignments (6.5.5p2, 6.5.7p2, 6.5.10p2 to 6.5.12p2, 6.5.3.3p1), a floating `switch` controlling expression (6.8.4.2p1, `switch` with `l` = `r`), or a floating integer side of a pointer's `+`, `-`, `+=`, `-=` or subscript (6.5.6p2, 6.5.2.1p1, `[]`) (§5.23) |
| `DuplicateCase v` | two switch case constants equal after conversion to the switch's own promoted controlling type (6.8.4.2p3) |
| `DuplicateDefault` | a switch with more than one `default` label (6.8.4.2p3) |
| `NotConstant e` | a case label or `_Static_assert` condition that is not an integer constant expression, or whose evaluation traps or overflows (6.6p4, p6; §5) |
| `StaticAssert e` | a `_Static_assert` whose condition is 0 (6.7.10p2) |
| `BitfieldOperand e` | a member access `e` naming a bit-field as the operand of `&` or `sizeof` (6.5.3.2p1, 6.5.3.4p1; §5.17) |

---

## 5.2 Pointers

Pointer syntax and C11's static rules for it are accepted and fully
type-checked (ADR `0002-memory-model.md`, decisions D2, D8, D9), and
pointers to variables run (ADR `0008-pointers-at-run-time.md`, below).

**Accepted syntax.** A pointer declarator for a parameter, local, or return
type, where the pointee is an integer type, an enum, a typedef'd integer
type, another pointer, an array, a struct or union, or `void` (§5.12);
`const` may sit at any level (`const int *`,
`int *const`, `const int *const *`), including through a typedef naming a
pointer type.  `&e` and `*e`; `*e` also as the target of `=`, compound
assignment, and `++`/`--`.  `==`/`!=` between two pointers, or between a
pointer and a null pointer constant (an integer constant expression whose
value is 0, §5 — C11 6.3.2.3p3); `<`, `<=`, `>`, `>=` and `-` between two
pointers.  A pointer as a condition (`if`,
`while`, `for`, `do`, `!`, `&&`, `||`, and the condition of `?:`), and as
either or both arms of `?:` itself.  Casts from one object pointer type to
another (6.3.2.3p7), that turn a null pointer constant into a pointer,
that turn a pointer into `_Bool`, or that go either way between a pointer
and any integer type (6.3.2.3p5, p6, §5.13).  A pointer to a function is
no object pointer: what this section says of object pointers does not
apply to it, and §5.16 gives its rules.

**Static rules** (`CSemantics/Types.lean`'s `typeOf`):

- `&e` (6.5.3.2p1): `e` must be a variable, an element `a[i]`, or a `*e`;
  anything else is `NotLvalue`.  The result is a pointer to `e`'s own type
  with its qualifiers kept, so `&a` for an array points to the whole array
  (6.5.3.2p3).
- `*e` (6.5.3.2p2): `e` must be a pointer, else `NotPointer ty`; the result
  is the pointee type.
- Assignability (6.5.16.1p1), checked identically at assignment, a
  declaration's initializer (6.7.9p11), an argument (6.5.2.2p2), and return
  (6.8.6.4p3): destination `D`, source `S` — both arithmetic; or `D` a
  pointer and the source a null pointer constant; or both pointers whose
  pointees, each with only its own top-level `const` removed, are
  `compatible` (a deeper `const` must match exactly), or one of which is
  `void` (§5.12), and `D`'s pointee is `const` if `S`'s is; or `D` is
  `_Bool` and `S` is a pointer (6.3.1.2,
  6.5.16.1p1 last bullet).  Anything else is `NotAssignable want got`.
  Compound assignment checks its operands as the binary operator would
  (6.5.16.2p1), so `p += 1` stays rejected.  `&=`, `|=`, `^=`, `<<=` and
  `>>=` take integer operands only (6.5.16.2p2): a pointer target is
  `NotScalar`.
- Modifiable lvalue (6.5.16p2, 6.5.2.4p1, 6.5.3.1p1): `=`, compound
  assignment, or `++`/`--` on an lvalue of `const` type — a `const`
  variable, a `const` pointer variable, or `*p` through a pointer to
  `const` — is `AssignToConst target`, for every lvalue form.
- `==`/`!=` (6.5.9p2): both arithmetic; or both pointers whose pointees are
  `compatible` up to their own top-level `const` (no direction, unlike
  assignability), or one of which is `void`; or a pointer and a null
  pointer constant.  Anything else is `BadOperands op l r`.  The result is
  always `int`.
- `!`, `&&`, `||` accept a pointer operand, and `?:`'s condition accepts a
  pointer; result types are unchanged (6.5.3.3p1, 6.5.13p2, 6.5.14p2,
  6.5.15p2).  `?:`'s arms (6.5.15p3, p6): both arithmetic (the usual
  arithmetic conversion, 6.5.15p5); or both pointers whose pointees are
  `compatible` up to their own top-level `const`, giving a pointer to that
  pointee, `const` if either arm's is; or a pointer arm and a null pointer
  constant, `(void *)0` included, giving the pointer arm's type with its
  own `const` dropped; otherwise a `void *` arm and an object pointer arm,
  giving a pointer to `void`, `const` if either arm's pointee is.
  `compatible` (§5) lets an enum pointee match its own integer type, never
  another enum.
  Anything else with a pointer arm is `BadOperands "?:" l r`.
- A cast to a pointer type is valid from any object pointer (6.3.2.3p1,
  p7), from a null pointer constant, or from any integer type (p5); a cast
  from a pointer to any integer type is valid too (p6), `_Bool` comparing
  it with null instead of truncating (6.3.1.2).  A cast whose target is an
  array or a struct, or whose source is a struct or a void expression and
  whose target is a pointer, is `BadCast ty`.
- Arithmetic (6.5.6p2, p8): a pointer plus or minus an integer, or an
  integer plus a pointer, has the pointer's type; `p[i]` is `*(p + i)`
  (6.5.2.1p2); `++`, `--`, `+=` and `-=` move a pointer.  An array operand
  is its first element's address (6.3.2.1p3).
- Relational comparison and subtraction (6.5.8p2, 6.5.6p3, p9): two
  pointers whose pointees are `compatible` up to their own top-level
  `const`; `<`, `<=`, `>` and `>=` give an `int`, and `p - q` a `long`,
  x86-64's `ptrdiff_t`.  Two other pointers are `BadOperands`; a pointer
  against an integer, a null pointer constant included, is `NotScalar`.

**Conversions** (`CSemantics/Elab.lean`'s `castIfNeeded`): at the four
assignability sites above, when the source's type differs from the
destination's up to the destination's own top-level `const` — a null
pointer constant, a pointee gaining `const` or converted to or from `void`,
or a `_Bool` destination with a pointer source — the source is wrapped in
`.cast destTy e`, the same
mechanism §1 describes for arithmetic conversions, so core form stays
type-exact at every site.  `&*e` elaborates to `e` directly (6.5.3.2p3:
neither operator is evaluated).  A null pointer constant compared with a
pointer is cast to that pointer's type (6.5.9p5).  The `?:` temporary
(§1) is typed by calling `typeOf` on the elaborated ternary itself, so this
arm rule is not duplicated in the elaborator.

**Run time.** A pointer value (`Value.ptr`) is an address and a
provenance (the block it points into, or none), with the type its loads
and stores use.  Memory (`Config.mem`, `CSemantics/Memory.lean`) is a
list of blocks of byte cells; a block is allocated at address 2³² + 4096
or above, past every 32-bit value as an x86-64 address is (§5.13), with a
free byte after it, and is never reused, so a dangling
pointer always finds its dead block.

- **Memory objects.** An array, and a variable whose address `&` takes
  anywhere in its function, is a memory object, parameters included (D3);
  every other variable stays in `Env.scalars`.  The elaborator declares an
  object with `obj` instead of `decl`, reads and writes a scalar one as
  `*&x` (6.5.3.2p3), and stores a call result into it through a
  temporary.  An address-taken
  parameter is renamed, and the function body starts by declaring the
  object from it.  Every object here is declared, so it has a name and a
  declared type; storage an allocation returns (7.22.3) has neither, and
  takes its effective type from a store instead (§5.15).
- **Lifetimes** (6.2.4p6).  A statement list that declares an object
  directly is a `block`: entering it allocates one block per such object,
  in order, sized and aligned by the object's type (on x86-64 a scalar's
  alignment is its size, an array's its element's), and binds its name in
  `Env.objs`; `obj` stores
  the initializer, after which a `const` object is read-only.  The blocks
  are freed when the list ends, when a `brk` leaves it, or when the
  function returns (§2).  A selection or iteration statement is a block,
  and so is each of its bodies (6.8.4p3, 6.8.5p5): an `if`, a `switch` or a
  loop whose condition, step or `for` init makes an object is a `block` of
  its own, entered once, and so is an `if`'s arm or a loop's body that
  declares one, entered on each pass, so each pass gets new blocks.  The
  arms the elaborator makes for `?:`, `&&` and `||` are no blocks of C, so
  they stay unwrapped: the block around them allocates their objects, and
  an object made there, a compound literal's (§5.11), lives to that
  block's end.  So does a loop's own list, its condition's and step's: the
  loop's block allocates its objects once, and the loop sets them again on
  each pass, a `const` one too.  An object declared
  directly in a `switch` case's statements is the switch body's, allocated
  when the body is entered, so it exists in every case.  A program that
  takes no address runs exactly as before.
- **Operations.** `&x` is a pointer to x's block.  `*e` loads at e's
  address by e's pointee type, and `*e = v` stores there; `*e op= v` and
  `(*e)++` elaborate to a load and a store through the same pointer.
  `==`/`!=` compare addresses (6.5.9p6); a pointer used as a condition, or
  converted to `_Bool`, is compared with null (6.3.1.2).  `<`, `<=`, `>`
  and `>=` compare the addresses of two pointers into one block, and
  `p - q` gives the number of elements from `q` to `p` (6.5.8p5, 6.5.6p9;
  ADR `0012-pointer-comparison.md`).  A pointer cast keeps address and
  provenance, and in detection mode traps `misaligned` when the address is
  not aligned for the new pointee (§5.12); a null pointer constant cast to
  a pointer type is the null pointer.  A cast to an integer type gives the
  address and exposes the object, and a cast back takes the exposed object
  at that address (§5.13).
- **Traps** (D8).  A load or store at the null pointer is `nullDeref`, in
  a freed block `deadDeref`, outside its block `oobDeref` (nothing reaches
  it before pointer arithmetic); a store to a read-only block is
  `constWrite`.  `<`, `<=`, `>`, `>=` or `-` on pointers into different
  blocks, or on a null pointer, is `crossObjectPtrOp`.  A pointer into a
  freed block may be copied, by assignment, as an argument or as a
  returned value; any other use is `deadPtrUse`: arithmetic, a
  comparison, a subtraction, a condition, `!`, `&&`, `||`, a conversion
  to `_Bool`, also beside an indeterminate operand.  The sanitizer builds
  report pointers into two objects compared or subtracted, a null pointer
  against a non-null one, and a dangling pointer against a live one;
  nothing reports two null pointers, or a dangling pointer's equality or
  truth test (`tests/oracle/arrays.c`).
- **Indeterminate values** (D5, ADR `0009-indeterminate-values.md`).  A
  load of never-written bytes gives an indeterminate value
  (`Value.indet ty`), not a trap.  Assignment, initialization and stores
  copy it, and casts, arithmetic, comparisons and shifts on it give
  another, of the result's type, read from the same storage.  It traps
  `indetUse` where it is used (`mallocIndet` or `reallocIndet` for bytes
  of allocated storage, §5.15):
  as the condition of `if`, `while`, `do`, `for`, `?:` or `switch`, or the
  left operand of `&&` or `||`; to compute the address of a load or store
  (`*p`, an array index); as a divisor; and as a call argument or a
  returned value — the uses clang's memory sanitizer reports
  (`tests/oracle/indet.c`), though the sanitizer tracks single bits, so
  it passes a value no indeterminate bit decides, such as `x & 0`, whose
  use traps here.  A temporary declared and never assigned
  still traps `uninitRead` when read; one assigned an indeterminate value
  holds it.
- **Arrays** (ADR `0011-arrays-as-objects.md`).  Every array is a memory
  object, sized its length times its element's size, with its element's
  alignment (`typeSize`, `typeAlign`).  A subscript `a[i]` whose base has
  array type checks `i` against that type's own length — below it for an
  access, up to it for `&a[i]` (6.5.3.2p3) — and traps `indexOOB`
  otherwise, so `a[1][7]` in `int a[4][5]` traps inside the block (D8,
  Annex J.2); an element that is itself an array is its first element's
  address, and `*p` for a pointer to an array requires the whole array in
  `p`'s live block.  A `const` array is read-only once declared.  `a[i] =
  e` is the `assignIndex` rule.  `p + n`, `n + p` and
  `p - n` move by `n` elements and trap `ptrArithOOB` when the result
  leaves the block (start to one past the end) or `p` is null, and
  `deadPtrUse` when `p` points into a freed block.
- **Out of memory.** An allocation past the largest address, or of an
  object over 16 MiB, ends the run with `.outOfMemory` (§4).  A heap
  request the allocator cannot meet is a null pointer instead, the answer
  C gives one (§5.15).

**Not yet supported**: in a constant expression, `sizeof e` of an operand
holding a call (`RejectUnsupported(sizeof of a call in a constant
expression)` from the front end), and `sizeof e` of a struct or union
object in an enumerator's value, which the importer reads before the
structs (rejected when read); a cast between a pointer and an integer
in a constant expression (`static uintptr_t u = (uintptr_t)&a;` is
`NotConstantInit`, which 6.6p7 and p9 allow, though gcc and clang accept
one as an extension).

## 5.3 Structs and unions

ADR `0014-structs-and-unions.md`.  A struct or union type is
`CType.struct tag size align isConst`: named by its tag, the one tag
namespace of C11 6.2.3, and carrying its size and alignment, fixed when the
document is read, so `typeSize` and `typeAlign` need no table.  Its members
are in `CProgram.structs`, in definition order.  `layoutOf` gives each
member's offset (the x86-64 System V ABI 3.1.2, C11 6.7.2.1p15-17): a struct
places each member at the next offset its alignment allows, a union every
member at 0; both are as aligned as their most aligned member and padded at
the end to a multiple of that.  A member may point to a struct defined
later or to its own; its own type must be complete.  Bit-fields, a
definition under `#pragma pack` and a flexible array member change that
layout as the ABI and gcc and clang give it, and a bit-field is read and
stored by its own rules, not as `*` of an address: §5.17.

- **Member access** (6.5.2.3).  `e.f` and `e->f` are the surface
  `CExpr.member`; the type checker gives the member's type, `const` when
  the struct or union is (`NoMember` for a missing member, `NotPointer`
  for `->` on a non-pointer).  The elaborator turns each into
  `*(member address)`, the core `CExpr.field p f off ty`: the address `off`
  bytes into the struct or union `p` points to, which must lie whole in
  `p`'s live block (`nullDeref`, `deadDeref`, `oobDeref` otherwise).  A
  member is then read, written, incremented and subscripted by the rules
  for `*p`, so no step rule is new.  A member of a struct value with no
  object, such as a call's result, is read after storing the value in one.
- **Objects and values.**  Every struct and union variable and parameter is
  a memory object (D3).  A struct or union value is `Value.agg ty bytes`:
  its object's bytes, padding and never-written bytes included.  Loading
  one copies its bytes and storing one writes them, so assignment,
  initialization, arguments and returned values copy whole structs
  (6.5.16.1p1, 6.2.6.1p6), and reading a union member another member wrote
  reads those bytes as its own type (6.5.2.3p3), which the effective-type
  rule allows at any member's type (§5.14).
- **Static rules.**  Assignment needs the same struct or union type on
  both sides; a struct or union with a `const` member, at any depth, is not
  assignable whole (6.3.2.1p1, `AssignToConst`); a condition must be a
  scalar (6.8.4.1p1, 6.8.5p2, `NotScalar`).
- **Results.**  `crun` prints a struct result as `{x = 1, a = {2, 3}}`,
  members in order; a union as its first member, the one an initializer
  sets (6.7.9p17); a member never written as `INDET`.  The oracle harness
  prints a struct result the same way, so the differential gate compares
  them.

- **Block scope** (ADR `0050-lib-coverage.md`).  A tag declared in a
  block has that block's scope (6.2.1p4).  Lean knows a struct or union by
  its tag alone, so the front end keeps the scopes: beside the scopes of
  names it enters and leaves a scope of tags at the function's body, whose
  scope the parameters share, a compound statement, a switch's body, an
  `if`, `while`, `do`, `for` or `switch` statement and each one's
  substatement (6.8.4p3, 6.8.5p5), so a tag a `while`'s condition declares
  is seen in its body and gone after the loop.
  A definition and a lone `struct T;` name the `T` of their own scope, new
  there and hiding an outer one, or completed (6.7.2.3p4, p7); any other
  mention, in an object, a static, a cast, `sizeof`, `offsetof`, a
  compound literal, an assertion or a function's type, names the visible
  `T`, or declares one, incomplete, where none is (p8), so a pointer to it
  is not one to a `T` the file defines later.  A tag is in scope in its
  own members.  A type is read in the order of the text where an array
  length, an arm of `?:` or an `offsetof` declares a tag.
  Enumerations have no scopes: a tag and constants a block defines are the
  whole file's, so a second one is rejected (below), never read as the first.
- **What is emitted.**  A named tag a block declares is always emitted
  under a fresh name, `T_1` and so on, no name or tag of any unit, and
  `names` maps it to the source's (§5.19), so `structs` holds every type of
  the program, two types never under one tag.  An untagged type is
  `__anon_s<n>`, as at file scope, and `#pragma pack` applies as there
  (§5.17), the pragma itself outside functions.  The schema is unchanged.
- **One declaration, several declarators.**  `struct S { int x; } a, b;`
  defines one type, tagged or not, at file scope, in a typedef and in a
  block, so `a = b` is accepted.
- **Rejected** by the front end, at the tag: two definitions of a tag in
  one scope (`struct or union T defined twice`, 6.7.2.3p1); a tag that is a
  struct and a union (`T both a struct and a union`, p3), at file scope
  too; one first declared, or defined, in a parameter list (`first declared
  in a parameter list`), whose scope ends there.  A value of one block's
  type given to another's of the same tag and members is `NotAssignable`,
  as gcc and clang have it (p5), and an object of a tag its scope never
  completes, or used past its block, is of an incomplete type
  (`IncompleteType`, or the importer's error, which gives the emitted name).
  A second definition of an enumeration's tag anywhere in the file is
  `enumeration K defined twice`, and an enumeration constant named as
  another, or as an object or a parameter visible there, is `X declared as
  an enumeration constant`.

Tests: `tests/locations/block_tags.c` (`runBlockTags`): 13 cases with gcc's
and clang's values at `-O0` and `-O2`, in both modes, by the source and by
the elaborated render read back, and 13 programs C rejects, each for its
reason; `tests/test_frontend.py::test_block_tags`, the tags emitted, and
`::test_block_tag_rejects`, each rejection at its place, and
`::test_block_enums`, a block's enumeration of several declarators and a
later object that hides its constant.  The corpus
program `block_tags`, on 105 inputs: a `struct pair` of other members in
each of two sibling blocks, a `struct cell` that hides the file's, whose
size and members are back after the block, an untagged union over an
`unsigned int`'s bytes, a list node that points to its own type, a type of
a loop's body, one of a `switch`'s body beside another in one of its arms,
and a static of a block's type that counts calls.

**Not yet supported**: a typedef in a block (`RejectUnsupported(Typedef)`);
a tag alone in a `for`'s first clause (`RejectUnsupported(Struct)`,
6.8.5p3), where one declared with an object is accepted, as gcc and clang
do; a tag alone with a qualifier or a storage class in a block, on whose
meaning gcc and clang differ (`const struct T;`); in a block, a struct's
member or not, an enumeration whose tag another in the file has, or with a
constant that hides or repeats a name (6.2.1p4), which C allows; `_Alignas`
(6.7.5), on a member or an object, in a block or not
(`RejectUnsupported(_Alignas)`).  Not checked: C rejects an
object or a `sizeof` of a tag completed only later in the scope, which is
read here as the finished type.  Also not yet supported: anonymous
members (rejected by the front end),
`c ? s : t` on structs, a pointer to a tag never
defined; in the oracle harness, a struct result holding a pointer or an
array whose length is not a literal.

---

## 5.4 Detection mode

A run is in one of two modes (ADR 0017), chosen when it starts
(`initConfig`'s `detect`, `crun --detect`) and kept by every call
(`Env.detect`):

- **defined mode**, the default: signed arithmetic wraps, as the deviation
  table says, so a run reproduces what gcc and clang print;
- **detection mode**: a signed `+`, `-`, `*` or unary `-` whose
  mathematical result lies outside its type traps with `.signedOverflow`
  (C11 6.5p5), and a signed `<<` of a negative value, or whose result lies
  outside its type, traps with `.badLeftShift` (6.5.7p4). `++`, `--` and compound assignment are these
  operators after elaboration, so they are covered. A pointer cast, or an
  integer cast to a pointer type, whose address is not aligned for that
  pointee traps with `.misaligned` (6.3.2.3p7 for a pointer source, p5 for
  an integer source; §5.12, §5.13), and a
  pointer cast to an integer type that cannot hold its address traps with
  `.addrTruncated` (6.3.2.3p6, §5.13). An access to an object through an
  lvalue type 6.5p7 does not allow for its effective type (6.5p6) traps
  with `.aliasViolation` (§5.14). The address of a member of a struct
  under `#pragma pack` that is not aligned for the member's type traps
  with `.misaligned` at the `&`, as a pointer cast does (§5.17), the one
  trap the layout work adds to this mode; no bit-field store's value traps
  in either mode, since a value a field cannot hold wraps to its width,
  but the `+`, `-` or other operator of a `++`, `--` or compound
  assignment on a field promoted to `int` traps `.signedOverflow` as any
  `int` operation does (§5.17). Every other trap is
  the same in both modes, and on an input with none of these the two
  modes give the same result. The two free traps are among those: a free
  of a pointer no allocation returned is `.invalidFree` and a second free
  of a block is `.doubleFree` in either mode (§5.15). So are the two call
traps: a call through a pointer to no function, or to one of a type not
compatible with the function's, is `.badFnCall`, and through a null one
`.nullDeref`, in either mode (§5.16). What detection mode
  adds beyond traps is one report per block a run leaves allocated, with
  the location of the call that made it; a leak is not undefined behavior,
  so that is a note and not a trap, and it changes neither the outcome nor
  the exit status (§5.15).

The test that pins the traps is `runDetectOracle`: on every input of every
corpus program the baselines record as defined, both modes agree; on every
input a sanitizer build flags (`bench/baseline/<name>.ub.txt`), detection
mode traps.

---

## 5.5 Undefined behavior table

Every trap a run can end with but `aborted` is undefined behavior in C11, and
names the entries of Annex J.2 it is (`Trap.j2`, `CSemantics/Runtime.lean`; ADR
0018).  `aborted` is a call of `abort` (7.22.4.1), which is defined, so it has no
entry and no row here (§5.20, ADR 0050).
J.2 is an unnumbered list; entry n is its n-th bullet, counted in order in
the C11 text (203 in all). The clauses are the ones J.2 cites for the
entry. The test column is the input of `f` in
`tests/locations/trap_classes.c` that reaches the trap (`runTrapClasses`);
`runUbTable` checks this table against `Trap.j2` and `j2Clause`. The four
traps of allocated storage name a suite instead: that file cannot declare
the allocation functions without moving the lines `tests/crun_test.sh`
pins, so `runHeapOps` is what reaches them (§5.15); `badFnCall` is reached
by `runFnPtrs` (§5.16), and `argCount` and `argType`, a call through a
declaration without a prototype that does not match the definition, by
`runNoProto` (§5.19), and `badStream`, a stream argument not one of the
three standard streams, by `runIo`, and `fmtArg`, an argument for a
conversion's counterpart not representable in both, by `runPrintf`,
and `scanRange`, a formatted input conversion's result its object cannot
represent or an object of the conversion's other signedness, by
`runScanf` (§5.21), and `nullArg`, a null pointer argument
to a string.h or stdio.h function in detection mode, by `runStrSearch`,
and `arrayArg`, an access past the array a pointer argument of a
library function points into, in detection mode, by `runStrCopy` and
`runStrSearch`, and
`overlap`, a copy between overlapping objects, by `runStrCopy`, and
`ctypeArg`, a character handling function's argument neither `EOF` nor
an `unsigned char` value in detection mode, by `runCtype`, and
`convRange`, an `atoi` value `int` cannot represent in detection mode, by
`runStrto` (§5.22), and `floatRange`, a floating value converted to an
integer type that cannot represent it in detection mode, by `runFltConv`
(§5.23). `indetUse`, `mallocIndet` and `reallocIndet` are
one use of an indeterminate value, named by the storage its never-written
bytes were read from: a declared object's (entry 11), a block `malloc` gave
(180), or the bytes `realloc` added past the old block (181) (§5.15).

| Trap | J.2 | Clauses | Policy | Test |
|---|---|---|---|---|
| `divByZero` | 45 | 6.5.5 | trap | f(1) |
| `modByZero` | 45 | 6.5.5 | trap | f(2) |
| `shiftOverflow` | 51 | 6.5.7 | trap | f(3) |
| `divOverflow` | 36 | 6.5 | trap | f(4) |
| `indexOOB` | 49 | 6.5.6 | trap | f(5) |
| `uninitRead` | 11 | 6.2.4, 6.7.9, 6.8 | trap | f(6) |
| `nullDeref` | 43 | 6.5.3.2 | trap | f(7) |
| `deadDeref` | 9 | 6.2.4 | trap | f(8) |
| `oobDeref` | 47 | 6.5.6 | trap | f(9) |
| `constWrite` | 64 | 6.7.3 | trap | f(10) |
| `indetUse` | 11 | 6.2.4, 6.7.9, 6.8 | trap | f(11) |
| `ptrArithOOB` | 46 | 6.5.6 | trap | f(12) |
| `deadPtrUse` | 10 | 6.2.4 | trap | f(13) |
| `crossObjectPtrOp` | 48, 53 | 6.5.6; 6.5.8 | trap (48: subtraction, 53: relational) | f(14) |
| `noReturnValue` | 88 | 6.9.1 | trap | f(15) |
| `signedOverflow` | 36 | 6.5 | trap in detection mode; wraps in defined mode | f(16) |
| `badLeftShift` | 52 | 6.5.7 | trap in detection mode; wraps in defined mode | f(17), f(18) |
| `unsequenced` | 35 | 6.5 | trap (§5.6) | f(20); `tests/locations/unsequenced.c` |
| `literalWrite` | 33 | 6.4.5 | trap (§5.10) | f(21) |
| `misaligned` | 25 | 6.3.2.3 | trap in detection mode; kept in defined mode (§5.12) | f(22) |
| `invalidBool` | 12 | 6.2.6.1 | trap | f(23) |
| `addrTruncated` | 24 | 6.3.2.3 | trap in detection mode; truncates in defined mode | f(24) |
| `aliasViolation` | 37 | 6.5 | trap in detection mode; reads or writes the bytes in defined mode | f(25) |
| `doubleFree` | 179 | 7.22.3.3, 7.22.3.5 | trap | `runHeapOps` |
| `invalidFree` | 179 | 7.22.3.3, 7.22.3.5 | trap | `runHeapOps` |
| `mallocIndet` | 180 | 7.22.3.4 | trap | `runHeapOps` |
| `reallocIndet` | 181 | 7.22.3.5 | trap | `runHeapOps` |
| `badFnCall` | 26 | 6.3.2.3 | trap (§5.16) | `runFnPtrs` |
| `argCount` | 38 | 6.5.2.2 | trap (§5.19) | `runNoProto` |
| `argType` | 39 | 6.5.2.2 | trap (§5.19) | `runNoProto` |
| `badStream` | 108 | 7.1.4 | trap (§5.20) | `runIo` |
| `fmtArg` | 153 | 7.21.6.1, 7.21.6.2, 7.29.2.1, 7.29.2.2 | trap in detection mode; glibc's output in defined mode (§5.21) | `runPrintf` |
| `scanRange` | 165 | 7.21.6.2, 7.29.2.2 | trap in detection mode; glibc's stored value in defined mode (§5.21) | `runScanf` |
| `nullArg` | 108 | 7.1.4 | trap in detection mode, for string.h's and stdio.h's functions; an access's own trap, or nothing for a size of 0, in defined mode (§5.20, §5.21, §5.22) | `runStrSearch` |
| `arrayArg` | 109 | 7.1.4 | trap in detection mode, for every library function, those written in C too; the access's own trap in defined mode (§5.20, §5.21, §5.22) | `runStrCopy`, `runStrSearch` |
| `overlap` | 100 | 7 | trap in both modes (§5.22) | `runStrCopy` |
| `ctypeArg` | 113 | 7.4 | trap in detection mode; glibc's table result in defined mode (§5.22) | `runCtype` |
| `convRange` | 119 | 7.8.2.1, 7.8.2.2, 7.8.2.3, 7.8.2.4, 7.22.6.1, 7.22.6.2, 7.22.1 | trap in detection mode; glibc's value in defined mode (§5.22) | `runStrto` |
| `floatRange` | 17 | 6.3.1.4 | trap in detection mode; plain gcc's `-O0` value in defined mode (§5.23) | `runFltConv` |

The other `Trap` constructors (`unboundVar`, `unknownFunction`,
`unknownLabel`, `notCore`, `unrepresentableLiteral`) are constraint
violations or surface forms, not undefined behavior, and are rejected
before a run; no validated program reaches them (`unknownLabel`: §5.18).
`aborted` a program does reach, by `runAbort`, and it is defined behavior
(§5.20). A trap in a static's
initializer would happen in every run before it starts, and is rejected
too (§5.8). The remaining J.2
entries concern constructs the supported fragment does not accept
(the library other than 7.22.3's allocation functions,
7.21.7's character input and output, 7.21.6's formatted output,
7.22.1's `strtod`, `strtof` and `atof`, 7.12's exact functions, in
`double` and in `float`, `pow` and `expf` (§5.23), `exit` and `abort`, the preprocessor,
threads, variable length arrays, among others) and are out of
scope until it does.

A run ends with a resource outcome instead (`outOfFuel`, `outOfMemory`,
§4) when a budget the runner sets runs out: the step budget, which bounds
loops and recursion alike, or the 16 MiB object limit, which also bounds
a printf conversion's width and an integer conversion's precision
(§5.21). These are never
undefined behavior and never a result; the differential gate counts a
defined input that exhausts fuel as a failure, because the budget is ours.

---

## 5.6 Unsequenced accesses

C11 6.5p2 makes it undefined for an evaluation to write a scalar object
that another evaluation, with no order between the two, reads or writes:
`i = i++ + 1`, `a[i] = i++`, or `*p = (*q)++` when `p` and `q` point to
the same object (ADR 0019). The run detects it, per input:

- **What has no order.** The operands of a binary operator other than
  `&&`, `||` and `,`; the base and index of `a[i]`; a call's arguments
  (6.5.2.2p10); and, in an assignment, the side effects inside its two
  operands, among themselves and against its store, while the store
  follows both operands' values (6.5.16p3). A side effect that precedes
  an operand's value precedes the store too: one inside a call's
  arguments, which precede the call (`x = f(x++)` is defined), or before
  a `,`, `&&`, `||` or `?:` sequence point (`x = (x++, 5)`). `++` and
  `--` store as `+= 1` does. Reading a value has no order with the side
  effects inside its own address: `a[a[0]++]` reads the element while
  `a[0]` is stored (6.5.2.4p2). An assignment's or `++E`'s value is the
  value stored, not a read, and so is a member of it (`(s = t).x`). `&&`, `||`, `,` and `?:` order their first
  operand before the rest. A called function's own body is
  indeterminately sequenced with the caller's expression (6.5.2.2p10), not
  unsequenced, so its accesses do not count here; they are compared for
  call order (§5.7).
- **The check.** For each such pair the elaborator lists the accesses
  each side makes, as lvalues (writes from assignments and `++`/`--`,
  reads of every value used), and adds `unseq a b`, an expression
  statement, after both sides have run. It evaluates each lvalue to its
  object, a variable outside memory by its name and a memory object by
  its bytes, and traps with `.unsequenced` when a write on one side and
  an access on the other share a byte. The bytes are counted in bits, so
  a bit-field is its own bits and two fields of one byte do not clash
  (§5.17). An access in the unused operand of
  `&&`, `||` or `?:` carries a guard, the condition that decides it, and
  counts only when its guard is nonzero.
- **When the objects are taken.** An access's object is the one it has
  when it happens, not when the check runs: later code of the same
  expression may change an index, a pointer or a condition (`(a[i] && (i
  = 1)) + (a[1] = 5)` reads `a[0]`). Where an operand's value is used by a
  statement before the check (a call, the condition of `&&`, `||` or `?:`,
  a `,`, a store, an increment), the elaborator keeps each guard and
  address in a snapshot temporary, `__cs<n>`, the address set only when
  the guard holds. A snapshot is taken with `quiet`, a core expression
  whose value is 0 where its operand would trap, so it never traps
  before the program does; a snapshot made inside an arm is declared
  before it. Snapshots no check reads are dropped after elaboration.
- **What it finds.** Every such access the expression makes on the run,
  whichever order the elaborated program runs them in, since it compares
  the objects each side touches rather than the order. An access whose
  object cannot be found (a dangling or one-past-the-end pointer, an
  index out of range) is left out: the program traps there itself. An
  address the same statement rebuilds from an integer does find its
  object, since the check, a statement of its own, sees the exposures of
  the expressions it evaluates (§5.13). Not
  found: a conflict whose object depends on the order of a call, which
  is indeterminately sequenced with the rest (in
  `a[j] + (g(&j) + (a[0] = 7))` the run calls `g` first, so `a[j]` is
  not `a[0]`, though in the other order it is); the run reports that
  expression as order-dependent instead (§5.7).
- **What it costs.** A pair whose accesses can never be one object gets
  no check: two different variables, a variable and a memory object, or
  two memory objects with different names. In the corpus, seven
  statements adapted from upstream libraries need snapshots, and their
  checks are the only ones without a call entry (§5.7; `runUnseq`
  counts both per program): `p->to = *--tr->idxptr`,
  `p->to = tr->idxmax++` and `*tr->idxptr++ = p->to` in `char_trie`,
  `data[length++] = val` and `data[--length]` in `vec_ops`, and the two
  `x = y = e` in `buffer_grow`; no other program's elaboration has
  either. A check is a statement and takes steps, so a run close to
  its step budget runs out sooner.

## 5.7 Call order

A called function's body is indeterminately sequenced with the rest of
its expression (C11 6.5.2.2p10): it runs entirely before or entirely
after each other evaluation, in an order C leaves unspecified. The run
takes one order, left to right (calls before the operands that read
their results), which C allows; where the body writes an object another
part of the expression reads or writes, another order can give another
result (`f(p) + g(p)` with both writing `*p`, `x + f(&x)`). The run
reports those, and still gives its result (ADR 0021):

- **The check.** The elaborator lists a call among the accesses of its
  operand as a call entry, `(guard, true, f(t))`, `t` the variable that
  takes its result, and the checks of §5.6 include it: a call entry
  pairs with any memory object, and with any other call. `evalExpr`
  skips call entries, so the semantics is unchanged. A call that is a
  whole assignment's right operand is checked against the target's own
  accesses (`a[i] = f(&i)`).  A call through a pointer is listed the same
  way, but its function is known only at run time, when the resolve step
  (§3) finds it, so its entry names the callee's own spelling when the
  callee is a variable (`fp`) and `(*)` otherwise (`tab[i](x)`),
  `calleeName` (§5.16).
- **Footprints.** `runObs` runs `step?` with an observer: for each active
  call, the bytes its statements read and write, its own calls'
  included, recorded under the result variable when it returns; a step's
  bytes, and a check's, are found in the memory the step evaluates in,
  with its own exposures (`seen`, §5.13). At a
  check, a call entry whose guard holds is compared with the other side:
  a memory access, or another call's footprint; when one of the two
  writes a byte the other touches, the run notes the check's location
  and the calls. `runObs_run` proves its result is `run`'s.
- **What it reports.** `crun` prints each note to stderr
  (`file:line:col: order-dependent: f, g`); `--report` lists them under
  `order`. A note says another order can change the result, not that it
  does: two calls storing the same value are noted too. Reads alone are
  never noted. In the corpus only `stored_values` has notes, three, on
  every input (`runCallOrder`).
- **A call that frees.** A read the run orders after a call that frees
  its block traps `deadDeref` even where gcc and clang read first;
  6.5.2.2p10 allows either order. So `*p + rel(p)`, `rel` freeing `p`,
  is undefined here, in both modes and with no note (notes are printed
  for defined runs only), where every native build, the address
  sanitizer's included, gives `*p` (`runHeapOps`).
- **Output is noted.**  An I/O call (§5.20) pushes no frame (§3), so
  `ioFoot` gives its own footprint at its step: a write of its stream, a
  byte below every block (`Mem.empty`) at 1 for stdin, whose position
  every read shares, 2 for stdout and 3 for stderr; for `fgets`,
  `sprintf` and `snprintf` the bytes they store, and for `fread` from
  stdin the bytes it stores, the request's or all stdin has, the lesser, and for `puts`, `fputs`
  and printf's family each string they read, a `%s` string with its null
  or its precision's bytes, as `printfOut` reads them (§5.21); for scanf's
  family each object it stores, `errno`'s bytes when the call sets it, and
  for `sscanf` its string with its null, as `scanIn` scans them (§5.21);
  for `strtod`, `strtof` and `atof` their string with its null, as
  `strtodIn` reads it, the 8 bytes of a non-null end they store, and
  `errno`'s when the value is out of range (§5.22); for `sqrt`, `fmod`,
  `sqrtf` and `fmodf` `errno`'s on a domain error, and nothing otherwise, as for `math.h`'s
  other functions (§5.23); `exit` has none.  The
  step adds it to its frame's, and a call in a declaration, or assigned to a variable, as the `switch`
  lowering leaves a case's declaration (§1), records it under that
  variable, as a returning call's.  So two calls that write one stream or both read
  stdin (`f() + g()`, each printing; `two(putchar('a'), putchar('b'))`,
  gcc `ba` and clang `ab`) are noted, and so is a call whose `fgets` or
  `fread` stores what the expression reads beside it.  Calls on two streams are
  not: stdout and stderr are compared apart.  The run writes in its own
  order, left to right (§5.20).

---

## 5.8 Static storage

ADR `0022-static-storage.md`.  An object with static storage duration
(C11 6.2.4p3) lives for the whole run: a file-scope object, or a
block-scope one declared `static`.  Each is a `CStatic` in
`CProgram.statics`, with its type, its initializer if any, and its
location.

- **Names.**  One name means one static in every function: the front end
  gives each block-scope static, and each file-scope object named like a
  declaration inside a function, a name nothing else in the file has (`c`
  becomes `c_1`); locals and parameters keep theirs.  A file-scope
  object's declarations are one object (6.9.2): at most one with an
  initializer and one linkage (`static` after an external one, or the
  reverse, is rejected, 6.2.2p7); `validate` checks their types are
  compatible (6.7p4, `ConflictingTypes`), typedefs and constant lengths
  resolved.  A block-scope `extern` names the file-scope object, declared
  before or after it.  An object only declared `extern` is rejected when an
  expression evaluates it, since another file would define it, and kept as
  zero when only `sizeof` reads it (6.9p5).  A file-scope object used
  before its declaration is rejected (6.2.1p7).  `register` objects and
  parameters have no address (6.5.3.2p1), and a `register` array is
  rejected; `auto` and `register` at file scope, more than one storage
  class, and `_Thread_local` are rejected.
- **Initializers.**  A static's initializer is a constant expression
  (6.7.9p4): an integer constant expression for an integer type, or an
  arithmetic constant expression for an arithmetic one (§5.23), and a null
  pointer constant or an address constant for a pointer: the address of a
  static object or of a part of one, by `&` or an array's decay, plus or
  minus an integer constant expression, through pointer casts (6.6p9).
  Anything else is `NotConstantInit`; an integer one that overflows too
  (6.6p4).  The importer replaces a `sizeof e` in an initializer by its
  value, as it does `sizeof(T)`, typing `e` among the statics and, for a
  block-scope static, its function's objects.  Without an initializer a
  static is zero (6.7.9p10).  The elaborator replaces an integer
  initializer by its value and lowers a pointer one to core form.
- **Setup.**  `initStatics` gives every static a block, then writes zero to
  all its bytes, then each initializer's value; a `const` one is read-only
  after.  It runs before the entry function, outside `Step`: initializers
  are constants, so this is the same for every run.  An initializer that
  traps (`&a[5]` for `int a[3]`) would trap in every run before it starts,
  so `fullPipeline` rejects the program (`StaticInitTrap`, located at the
  static).  A static past the 16 MiB object limit, like a block that cannot
  be placed for an array argument, makes the run the memory outcome
  (`outOfMemory`, §4): the runner's limit, not C's.
- **Runs.**  `Config.statics` maps each static to its block, and every
  function starts with them among its objects (`Env.objs`), so the
  elaborator reads and writes a static as `*&x` like any memory object, and
  its address stays valid after the function that took it returns.
  `statics_unchanged`: no step changes the table.

Several translation units, and an object's linkage across them: §5.19.

## 5.9 Initializer lists

ADRs `0023-initializer-lists.md` and `0026-initializer-order.md`.  An
array, struct or union is initialized by a list in braces (C11 6.7.9),
local or static.

- **Front end.**  A list is `{"kind": "initlist", "items": [...]}`, each
  item its designators, `.f` or `[e]`, and its initializer, an expression
  or a list.  pycparser gives `.f` and `[f]` the same node, so the front end
  looks at the source before the name.  An array of unknown size with a
  list is `{"array": T, "open": true}`.
- **Resolution.**  `resolveInit` gives the subobjects a list sets, in
  order, each with its designators from the object, type, byte offset and
  expression (p17-20).  An item takes the next subobject; a designator names
  one, the items after it following on from there.  An expression meets the
  first scalar, or a whole struct or union of its own type (p13); a list
  without braces for an aggregate takes as many items as it needs (p20).
  A union takes one member, its first unless designated.  A later item
  overrides an earlier one for the same subobject (p19).  A list in braces
  sets its whole subobject, the rest zero (p21), and so overrides what
  earlier items set in it; so does a designator naming another member of a
  union than the one set so far.  A designator into a subobject that an
  expression set overrides only what it names; gcc zeroes the rest there,
  clang and this semantics keep it.  The importer gives an open array the
  length one past the highest index its list sets (p22), before any
  `sizeof` reads it.
- **Static rules.**  `BadInitializer` for a list C rejects: more items than
  the object has, an empty list, a designator outside the array or naming
  no member, an index for a struct or a member for an array, a scalar in
  more than one pair of braces or with a designator.  A designator's index
  that is not an integer constant expression or is negative, an open array
  past the size limit, and a `sizeof` of an open array inside its own list
  (its type is still incomplete, 6.5.3.4p1) are rejected when the program
  is read.  A declaration with a length and a definition with a list may
  name one object: an array of unknown size is compatible with any length
  (6.7.6.2p6).  Each item is checked against its subobject's type as any
  initialization is (`NotAssignable`, §5.2), and a static's items must be
  constants (§5.8).
- **Core.**  The elaborator lowers a list to `CExpr.agg ty items`: the
  items `settle` keeps, each with its designators, offset, type and
  expression, made pure in turn (Order, below).  `evalExpr` gives it as a
  value: zero bytes, then each item's bytes at its offset.  A declaration
  stores it with the `obj` rule, and `initStatics` a static's, so no step
  rule is new.  A scalar's list, `int x = {3}`, is its expression.
- **Order.**  C leaves the order of a list's expressions unspecified
  (6.7.9p23), and lets an item that a later one overrides go unevaluated
  (p19 and its footnote).  The run takes gcc's and clang's choices
  (`settle`): an item that a later item sets again, or sets a subobject
  around (a list in braces, another member of a union), is not evaluated,
  so in `{[0] = f(), [0] = 2}` `f` is not called; the rest run in the
  order of their subobjects, a subobject before the ones in it, each
  item's side effects and value before the next item's, so in
  `{[1] = f(), [0] = g()}` `g` runs first, bit-fields of one byte by their
  bits, so in `{.b = f(), .a = g()}` for `unsigned a : 4, b : 4` `g` runs
  first too, and in `{x, x++}` the first item
  reads `x` before the increment.  An item's value is kept in a temporary
  only when a later item has side effects.  Where the two differ, an
  expression for a struct whose members later items set (Resolution,
  above), the run is clang's: the expression is evaluated.  An item that
  is not evaluated cannot trap: in `{[0] = 1 / z, [0] = 3}` with `z` zero
  the run gives 3, as gcc and clang do, where an implementation that
  evaluates the item would meet the division by zero.  An item that reads
  the object it initializes reads it uninitialized (`indetUse` when used,
  §5.2), where gcc happens to read an item already written.  Unlike
  operands and calls (§5.6, §5.7), the run does not report a list whose
  result another order could change.
- **Rendered C.**  `agg` renders as a list with a designator for every
  item, `{0}` for an item that zeroes a subobject; one that zeroes the
  whole object (a union given another member) comes first, `settle`
  having dropped the items before it, and renders as nothing.
- **Cost.**  Resolving, elaborating and evaluating a list whose items go
  forward take time linear in its items, a compound literal's too, apart
  from one sort of the items when it is elaborated (n log n): a table of
  16384 entries runs in under two seconds.

## 5.10 String literals

ADR `0024-string-literals.md`.  A string literal is an array of `char`
with static storage, its bytes and a null (C11 6.4.5p6); a write to it is
undefined behavior (p7, J.2 entry 33).

- **Front end.**  A literal is `{"kind": "strlit", "bytes": [...]}`, its
  bytes without the null: each escape's value (6.4.4.4), and a source
  character's or a universal character name's UTF-8 bytes (6.4.3).
  pycparser joins adjacent literals as text, which can run an escape across
  the join (`"\x1" "2"` is two bytes, not one), so each piece is read on
  its own from the preprocessed text pycparser parsed (§5.19), a piece a
  macro gave included.  Rejected: wide and UTF literals (`L`, `u`, `U`,
  `u8`), an escape past 255, an escape C does not define, a universal
  character name 6.4.3p2 forbids, and a source that is not UTF-8.  A
  trigraph is replaced before anything else is read (5.2.1.1), by
  `gcc -E -std=c11`, whose output the front end reads: `"a??!"` is the
  bytes of `a|`, and `??/` ending a `//` comment joins the next line to
  it.
- **Objects.**  The importer makes each literal an object: a static
  `char[n + 1]` under a name no other name in the program has (`__lit0`,
  ...), flagged `lit`, and puts a reference to it where the literal was.
  Identical literals share one object, which C allows: whether they are
  distinct is unspecified (p7).  So a literal is read, indexed, decays and
  is measured by `sizeof` like any static array.
- **Read-only.**  `initStatics` writes a literal's bytes, then marks its
  block read-only as a literal: a store into it traps `literalWrite`, at the
  store's location.  A `const` object's block traps `constWrite`, J.2 entry
  64, as before.
- **Character arrays.**  An array of a character type initialized by a
  literal, in braces or not, at any level of a list, takes its bytes in
  order and the null if there is room (6.7.9p14); an array of unknown size
  takes the literal's length with the null.  More bytes than the array
  holds is rejected (`initializer-string for array is too long`, p2), and so
  is a literal for an array of another type.  The resolver makes each byte
  an item, so no object for the literal is read.
- **Rendered C.**  A reference to a literal's object renders as the literal
  itself, every byte outside the printable characters in three octal
  digits, and the quote, backslash and question mark escaped; the object has
  no declaration of its own.

**Not yet supported**: wide and UTF literals.

## 5.11 Compound literals

ADR `0025-compound-literals.md`.  `(T){ list }` is an unnamed object of
type `T`, set by its list as a declaration's is, and an lvalue (C11
6.5.2.5p4); outside a function it has static storage, inside one it is an
object of the enclosing block (p5).

- **Front end.**  A compound literal is `{"kind": "compound", "type": T,
  "items": [...]}`, its type as a declared object's (an array of unknown
  size open) and its list's items as an initializer list's (§5.9).
  pycparser 3.00 ends a postfix expression at a compound literal, reads
  `sizeof (T){...}` as `sizeof (T)` and gives a compound literal no
  location, so the front end's parser takes the postfix operators after one
  (6.5.2p1), gives it to `sizeof` whole, and locates it at its `(`.
  A struct or union defined in the type has the scope of the block the
  literal is in (§5.3).  Rejected: a variable length array type (p1).
- **Types.**  The importer gives an open array its list's length.  The
  type checker checks each compound literal's list, nested ones and those
  under `sizeof` included, as a declaration's of its type (p2, 6.7.9); the
  importer folds a static initializer's `sizeof` only when its operand's
  lists check, and leaves the rest for the type checker to reject.
- **Objects.**  The elaborator makes one in a function an object of its
  own name, declared where the literal is evaluated and set there by its
  list, `obj t T (agg ...)`, and puts the object in the literal's place.
  Its block allocates it on entry (6.2.4p6), so it lives to that block's
  end, an arm of `?:`, `&&` or `||` included (§5.2's lifetimes); a loop's
  body makes a new one each pass, while one in a loop's condition or step
  is the loop's, set again on each pass (p15), and one in an `if`'s
  condition ends with the `if`.  A `const` one is read-only once set.
  The list's expressions are indeterminately sequenced (6.7.9p23), so no
  check runs between them, but they are unsequenced with the operands
  around the literal (§5.6).
- **Static ones.**  The importer makes one outside a function a static
  of its type, set by its list, under a name no other name has (`__cl0`,
  ...), apart from the enumerators too: its items must be constants (p2,
  6.7.9p4, §5.8), and its address is one.
  One in a block-scope static's initializer is automatic, so not a
  constant: `NotConstantInit`.  So is a file-scope one whose value, not
  address, initializes (`int x = (int){3};`), which gcc rejects under
  `-pedantic-errors` and clang accepts.
- **Rendered C.**  Read, a compound literal renders as itself.  In an
  elaborated program, an object an arm declares renders before the `if`,
  since C would end it with the arm, and is set by a copy
  (`__builtin_memcpy` from a compound literal of its value) where the arm
  set it; an object of a loop's condition or step renders so before the
  loop.  A render with such a copy declares `__builtin_memcpy` at file
  scope, since the front end rejects a call with no declaration in scope
  and the differential harness reads the render again.
- **Order.**  As a declaration's list (§5.9): the items in the order of
  their subobjects, each one's side effects and value before the next,
  and one a later item overrides not evaluated, as gcc and clang do.
  Identical `const` ones are distinct objects here, which C allows
  (6.5.2.5p7).

**Not yet supported**: `sizeof e` of one in a constant expression (§5.2).

## 5.12 Void

ADR `0027-void.md`.  `void` is the type with no values (C11 6.2.5p19):
a function's result, a pointer's pointee, or a cast's type, never an
object's.

- **Types.**  The front end gives `void` as `"void"`, or `{"const": true,
  "type": "void"}`; it is `CType.void`.  The importer rejects an array of
  `void` (6.7.6.2p1), a member of type `void` (6.7.2.1p3), and `sizeof` or
  `_Alignof` of `void` (6.5.3.4p1).  The type checker rejects an object or
  parameter of type `void` (6.7p7, 6.7.6.3p4), a void expression whose
  value is used (6.3.2.2p1), `return e;` in a void function and `return;`
  in any other (6.8.6.4p1).
- **Void expressions.**  `(void)e` (6.5.4p2), a call to a void function,
  and `c ? a : b` with both arms void (6.5.15p3, p5).  The elaborator
  evaluates one for its effects, as an expression statement and a comma's
  left operand are (6.3.2.2p1, 6.8.3p2, 6.5.17p2): its statements, then
  the expression itself unless it is a temporary or a constant, so
  `(void)u` of an uninitialized `u` traps `uninitRead` as `u;` does.  A
  void call becomes a call statement, followed by an `int` temporary
  (`__cv`) that keys its footprint for the call-order notes (§5.7), and a
  `?:` with void arms an `if`.
- **`void *`.**  Converted to and from any object pointer at the four
  conversion sites, keeping the pointee's `const` (6.3.2.3p1, 6.5.16.1p1);
  compared with `==` and `!=` against one (6.5.9p2), and with `<`, `<=`,
  `>`, `>=` against another `void *` (6.5.8p2); a `?:` with a `void *` arm
  and an object pointer arm is a `void *` (6.5.15p6).  `(void *)0` is a
  null pointer constant (6.3.2.3p3), so `c ? p : (void *)0` has `p`'s
  type (p6).  `p[i]`, `p + n`, `p - n`, `p - q`, `++`, `--`, `+=`, `-=`
  and `sizeof *p` are rejected (6.5.2.1p1, 6.5.6p2, p3, 6.5.3.4p1), and so
  is `*p`, which gcc and clang reject under `-Werror`, though C allows
  `*p;` alone as a void expression; `&*p` is `p` (6.5.3.2p3), which C and
  clang accept and gcc warns on.
- **Pointer casts.**  Any object pointer converts to any other (6.3.2.3p7),
  keeping its address and provenance.  A result not aligned for its
  pointee is undefined; in detection mode it traps `misaligned` at the
  cast (J.2 entry 25).  In defined mode it is kept, and a load or store
  through it reads or writes the bytes at its address, as gcc and clang
  do on x86-64 (the deviation table); their sanitizers report the access,
  never the cast.  Whether an address is aligned beyond its object's own
  alignment depends on where the object sits, which C leaves to the
  implementation: `(long *)((char *)w + 4)` for an `int w[4]` traps here
  only if this allocator put `w` at an address that is 4 modulo 8, so it
  can differ from a native run.
- **Bytes.**  A character pointer reads and writes any object's bytes
  (6.2.6.1p4, 6.5p7).  A byte of a stored pointer read at an integer type
  is that byte of its address (ADR 0002 D1), and exposes the pointer's
  object (TS 6010), as a cast of it to an integer type does (§5.13, which
  also gives when a statement's own exposures take effect).  A pointer
  loaded from bytes that are not one stored pointer's, as a byte-by-byte
  copy leaves them, gets the provenance of
  the live exposed object its address falls in or just past, or none;
  this is synthesis (TS 6010), and the allocator's gap (D2) leaves at most
  one such object.  So a hand-written copy or swap of pointers gives
  pointers that work, as gcc and clang give; one whose object was never
  exposed has none, so an access through it traps `oobDeref` and
  arithmetic on it `ptrArithOOB`.  A pointer stored whole keeps its own
  provenance, and so does one in a struct copied whole (TS 6010).
  Freeing a block drops it from the exposed set; reading a dangling
  pointer's bytes can add it back, and synthesis still skips it.  A byte never written, a struct's padding included,
  reads as an indeterminate value (§5.2), which traps where it is used, as
  clang's memory sanitizer reports, though C defines such a read (the
  deviation table).
- **Rendered C.**  `void` renders as itself; an expression statement
  other than a call renders as `(void)e;`.

Tests: `tests/locations/voids.c` (`runVoids`): void functions, `(void)`
and void `?:`, `void *` round trips, `?:` with `(void *)0`, `&*p`,
generic byte swaps of ints, structs and pointers, a union's bytes copied,
a one-past pointer rebuilt, character reads, misaligned reads in both
modes, an implicit conversion's included, each value checked against gcc
and clang at `-O0` and `-O2`; exposure (an operand `&&` skips, a
statement's own exposures, an ended object); the rejections; 40
accept/reject oracle cases; `call_order.c` f(12), a void call's note;
`trap_classes.c` f(22), `misaligned`, and f(23), `invalidBool`, reachable
now that a `_Bool`'s byte can be written; the corpus program
`byte_swap`.

## 5.13 Pointers and integers

ADR `0028-pointers-and-integers.md`.  A pointer casts to any integer type
and an integer to any pointer type (C11 6.3.2.3p5, p6), through the address
types a program declares itself.  An integer carries no object, so the
object a pointer cast back from one points into comes from the memory's
exposed set (ISO/IEC TS 6010), as §5.12's byte copies do.

- **Pointer to integer.**  `(uintptr_t)p` is `p`'s address, converted to
  the cast's type as any integer conversion is, and exposes `p`'s object
  (TS 6010 4.2.5): its block joins the exposed set, where `synth` can find
  it again.  `(_Bool)p` compares the pointer with null instead and exposes
  nothing (6.3.1.2).  A pointer into a block whose lifetime ended is used,
  not copied, so the cast traps `deadPtrUse` (§5.2).  An address the
  integer type cannot hold (6.3.2.3p6) is truncated by `convert`, as gcc
  and clang truncate it, and traps `addrTruncated` in detection mode
  (§5.4, the deviation table).  For a destination narrower than 64 bits
  the address decides it, not the destination's width: the allocator
  starts above 2³² (§5.2), as an x86-64 address is, so no such type holds
  an object's address.  A 64-bit destination holds every address, so
  `(intptr_t)(void *)(intptr_t)-1` is -1 in both modes, as gcc and clang
  give it.  `(int)p` and `(unsigned)p` trap in detection mode, and in
  defined mode keep the low half of the address, so a round trip back
  through a pointer finds no object and the access traps `oobDeref`, as
  the same program on a native run crashes.  The same holds of a round
  trip through `uintptr_t` and then `int`, whose second conversion is
  between integers (6.3.1.3p3), so in both modes no cast traps and the
  access does.  A pointer with no object may hold a small
  address (`(int *)((uintptr_t)1 << 20)`), and its cast to `int` fits.
- **Integer to pointer.**  `(int *)u` is the pointer at the address `u`
  reduces to as a `uintptr_t`, with the provenance `synth` gives it: the
  live exposed object whose range or one past its end holds the address, or
  none (TS 6010 4.3.1), and the allocator's gap between blocks leaves at
  most one such object (§5.2).  An integer of value 0, a constant or not,
  is the null pointer (6.3.2.3p3).  A pointer with no provenance may be
  copied and compared; an access through it traps `oobDeref` and
  arithmetic on it `ptrArithOOB`.  In detection mode an address not
  aligned for the new pointee traps `misaligned` at the cast, as a pointer
  cast does (§5.12), though for an integer source C leaves the conversion
  to the implementation and makes only the access undefined — the stricter
  direction, in the deviation table.  No sanitizer build flags a cast on
  its own, so the whole of that direction is a report on a program every
  oracle calls defined: a tagged pointer whose tag is cleared on the
  pointer side — `(int *)(u | 1)`, then `(uintptr_t)p & ~(uintptr_t)1`,
  with no access while the tag is set — returns its value under gcc,
  clang and both sanitizer builds, and detection mode reports it.  So the
  two modes agreeing on every defined input (`runDetectOracle`, §5.4)
  holds of the corpus, which clears a tag on the integer side before every
  cast (`tag_ptrs`), and not of every program C defines; `runPtrInts` pins
  the pointer-side program in both modes.
- **Within the statement.**  A statement is evaluated on the memory its
  own expressions expose (`seen`, `CSemantics/Step.lean`), so
  `*(int *)(uintptr_t)&x`, and a pointer read byte by byte and rebuilt in
  one statement, keep their object, as gcc and clang give them.  The
  exposures are taken to a fixed point — exposed, then looked for again on
  the result, until a pass exposes nothing new — because one exposure can
  be found only once another is taken: where one statement rebuilds `p`
  from `p`'s own address and reads its bytes through
  `((unsigned char *)(uintptr_t)&p)[i]`, the character read that exposes
  what `p` points to is itself through a pointer that statement
  synthesizes, so the first pass finds the exposure of `p` alone.  The
  same shape written as `*(int *)*(uintptr_t *)(uintptr_t)&p` takes its
  two passes the same way, and its inner read is a 6.5p7 violation — an
  `int *` object read through an `unsigned long` lvalue — so detection
  mode reports it (`aliasViolation`, §5.14), while defined mode still
  gives the value gcc and clang give; what C defines there is the
  exposure, not the punned read.  Each further pass takes a block, so the
  number of
  blocks bounds them, and a statement that exposes nothing new costs one
  pass.  An unsequenced check (§5.6) is a statement of its own, and its
  accesses' addresses are expressions like any other, so `exposes` takes
  them too: `x++ + *(int *)(uintptr_t)&x` traps `unsequenced`, as
  `x++ + *(int *)&x` does, instead of the check losing the access.  The
  call-order observer (§5.7) reads a step's footprint and a check's
  accesses in that same memory, so `*(int *)(uintptr_t)&x * 10 + g()`,
  with `g` writing `x`, is noted as `*&x * 10 + g()` is (`runCallOrder`),
  and so is a call whose own store reaches `x` through an integer.  An
  object a later statement exposes is not exposed for this one,
  and one whose lifetime ended is skipped (§5.12).  A synthesis before the
  cast that exposes, inside one statement, succeeds here too, where TS 6010
  gives no provenance: a report this semantics misses, never a trap on a
  program C defines (the ADR).
- **Address types.**  `Target` names them (`CSemantics/Runtime.lean`):
  `size`, `uintptr`, `ptrdiff` and `intptr`, on x86-64 `unsigned long`,
  `unsigned long`, `long` and `long`.  `sizeof` gives `size` (§5) and
  `p - q` gives `ptrdiff` (§5.2), the two places that wrote the type by
  hand before.  There are no built-in typedef names: a program declares
  `typedef unsigned long size_t;` itself, which C11 6.7p3 allows beside a
  header's identical definition, so a program the oracle harness compiles
  with `stdio.h` still reads here.
- **Object alignment.**  The x86-64 System V ABI (3.1.2) gives an array
  variable of 16 bytes or more at least 16-byte alignment, so `objAlign`
  (`CSemantics/Eval.lean`) places such an array's block that way —
  `(uintptr_t)a % 16` is 0 for an `int[4]`, a file-scope `int[8]`, a
  `char[16]` and an array argument's placed block, as it is under gcc and
  clang.  Below 16 bytes the ABI fixes nothing and the native builds
  disagree among themselves, so a smaller array keeps its element's
  alignment, and so does every other object.  `_Alignof` keeps the type's
  own alignment (`_Alignof(int[8])` is 4, as gcc gives it) and so does a
  member's offset inside a struct (§5.3).  A string literal's array
  (§5.10) is a static here, so the same rule places it, and that is not
  where gcc and clang place one: both emit a literal into a read-only
  section with no alignment beyond a byte, so
  `(uintptr_t)"0123456789abcdef" % 16` is 0 here and has no one value
  there: it differs between gcc and clang, and with the other literals in
  the file.  A literal's address residue is therefore not
  address-independent, and no corpus program or oracle case reads one.
- **Addresses are not observed.**  An address value is this allocator's (a
  block at 2³² + 4096 or above, §5.2), not a native run's, so no corpus program
  and no oracle case prints, returns or branches on one.  What they test is
  address-independent: a round trip, the difference between two element
  addresses, an array variable's alignment residue, and tag bits set and
  cleared in the low bits (`p | 1`, then `& ~1`).

Tests: `tests/locations/ptrints.c` (`runPtrInts`): round trips through
`uintptr_t`, `intptr_t` and `size_t`, a tag bit, two element addresses
subtracted, a non-constant 0, an address no exposed object holds copied and
compared and then dereferenced (`oobDeref`), `(_Bool)p`, an object's own
alignment, a member's address, a one-past-the-end address rebuilt — each
value the one gcc and clang give at `-O0` and `-O2`, and none of them
changed by detection mode — then a narrowing cast's truncation and its
`addrTruncated`, the same for an `unsigned` destination, a `-1` sentinel
through `intptr_t` and `void *` in both modes, an unaligned
address cast to `int *` and its `misaligned`, the same
cast inside a program every oracle defines, whose tag is cleared on the
pointer side, an address through an `int` and back to a pointer, which
traps `oobDeref` as a native run crashes (and `addrTruncated` first in
detection mode for a direct `(int)p`), a dangling
pointer's `deadPtrUse`, the elaborated program compiled by gcc, and the
four casts C rejects, each for its reason; `runExposure`, twenty-one programs for
a statement's own exposures, a round trip in each statement kind that
evaluates (a return, an object's initializer, a scalar's initializer, a
scalar assignment, a store to an element, a store through a pointer, an
`if`'s condition, a `while`'s condition, a loop's retest, and a call's
argument where the call initializes a scalar, is assigned to one or is
the statement), each round trip the first exposure of its object, so
each fails if its rule evaluated without `seen`; two round trips nested in one
statement, the same nested shape through a punned lvalue — the one program
here whose read 6.5p7 refuses, so it traps in detection mode and keeps its
value without it (§5.14) — an object exposed only after it ends, a
synthesis before the exposure, two unsequenced checks whose accesses are
reached through an integer, and a cast to `_Bool`, which exposes nothing;
`runObjAlign`, `objAlign`'s threshold
and the alignment residues against gcc and clang at `-O0` and `-O2`;
`trap_classes.c` f(24), `addrTruncated`, with `tests/crun_test.sh`'s
detection-mode check of it; the corpus program `tag_ptrs`.

## 5.14 Effective types

ADR `0029-effective-types.md`.  Every object has an effective type (C11
6.5p6), and an access to its stored value may use only the lvalue types
6.5p7 allows for it.  Detection mode reports an access that does not;
defined mode reads or writes the bytes, as gcc and clang do at `-O0`.

- **What is recorded.**  A declared object's effective type is its declared
  type, and never changes, whatever is stored into it.  It is recorded at
  offset 0 of the object's block when the block is allocated (`setEffTy`,
  in `allocObjs`), so every local, every compound literal's object (§5.11)
  and, through the same `allocObjs`, every static and every string literal
  (§5.8, §5.10) has one, and an array argument's placed block records its
  array type (`placeArray`, `CSemantics/Validate.lean`).  `Mem.effTys`
  holds them per block as offset-and-type pairs, newest first — a list, not
  one type, so the record is per byte range: a store's type is the effective
  type of the bytes it covers, and the bytes it does not cover keep what an
  older record gave them, or none.  A declared object's one pair covers
  its whole block; storage with no declared type (the heap) keeps a record
  per byte of its own instead, and is checked by its own model (§5.15),
  not by the rules of this section.  `Mem.layouts`, which `initConfig` fills from `layoutOf` for
  every tag, holds each struct's and union's members with their offsets
  (§5.3).
- **At an offset.**  The effective types at an offset (`effTypesAt`) are
  what the newest recorded type covering that byte gives there: the type
  itself at its own offset, a struct's members that cover the offset, every
  member of a union at 0, and an array's element at the offset reduced
  modulo the element's size, recursively.  A struct's padding has none, so
  an `int` lvalue over the four padding bytes of a `struct { char c; long
  l; }` is refused, and bytes no record covers have none at all.  A
  declared object has one recorded type.
- **Layout (§5.17).**  A bit-field is no object of 6.5p6, so its store
  records no effective type and `Mem.layouts` leaves it out, as it does
  an unnamed member.  Nor is it a member of its unit's type for 6.5p7's
  aggregate bullet, since 6.7.2.1p10 gives it an integer type of its own
  width: `aliasMember` walks `Mem.layouts`, and `overArray` keeps a struct
  with a named bit-field (`Mem.bitTags`, which `initConfig` fills beside
  `Mem.layouts`) whole, so a struct of `unsigned` bit-fields is refused
  over an `unsigned` object or array as over a `long` one, though
  `struct { unsigned all; }` is allowed there.  Its read and store check
  the struct its pointer
  points to, and each struct that pointer goes through, as `designOk`
  checks a member access (below).  A flexible array member's elements
  are the struct's subobjects past `sizeof` too: `subTypesAt` takes its
  `.array T 0` as covering every offset from its own, each its element
  at the distance reduced modulo T's size.
- **The lvalue types allowed.**  6.5p7's own list, not 6.2.7 compatibility
  (`compatible`, §5): a type compatible with an effective type at that
  offset, qualified or not, so a `const` cast away changes nothing; its
  signed or unsigned counterpart, so an `int` object reads through
  `unsigned *`; an aggregate or union type with such a type among its
  members at any depth, which allows a whole-struct copy and a struct
  lvalue over one member's own object; and any character type (`char`,
  `signed char`, `unsigned char`), whatever the object holds (6.2.6.1p5).
  Plain `char` is the signed or unsigned counterpart of neither `signed
  char` nor `unsigned char` (6.2.5p15), so p7's aggregate bullet allows a
  `struct { signed char s; }` or `struct { unsigned char s; }` lvalue over
  a plain `char` object in neither direction; this semantics allows that
  direction and refuses the reverse, `struct { char s; }` over a `signed
  char` object (`aliasBase`).  The allowed direction is a missed report,
  kept because gcc lets every character type alias everything and
  detection mode must not trap a program in doubt (the deviation table).
  Only an effective type whose own extent covers the whole access counts,
  since p7 is about the object accessed: `struct A { int x; int y; }` read
  or written through a `struct B` of the same members is refused, because
  the only object covering those eight bytes is the `struct A`, while an
  `int` object read through `struct wrap { int i; }` is allowed, since the
  `int` covers the access and `wrap` holds an `int` member.  That rule is
  not that one object must cover the access: an array object of scalars
  counts as its consecutive elements (`overArray`), so an aggregate lvalue
  over one is allowed when each of its scalar leaves is a character type or
  one the element type allows, at an element's start.  `struct pt { int x;
  int y; }` over `int a[2]` is allowed, read or written whole or by member,
  since each `int` member reads or writes an `int` element and gcc and
  clang do not optimize on it; `struct { int x; short y; }` there is
  refused.  The array must be the object itself or an element of an
  enclosing array, not an array member of another struct, so a struct over
  an object of another struct type stays refused (the ADR).  An enum is its
  compatible integer type (6.7.2.2p4), which the elaborator has already
  resolved to.  Pointer types are compatible only as 6.7.6.1 says —
  identically qualified pointers to compatible types — and p7 gives no
  counterpart rule inside a pointee, so an `int *` object read through
  `void **` is refused, and so is a `char *` object read through `const
  char **`, since the pointees' qualifiers must match too (6.7.6.1p2,
  6.7.3p10): both are shapes real code writes (the ADR).
- **Unions.**  A member read after another member was written reinterprets
  the bytes and never traps (6.5.2.3p3, footnote 95), with no case of its
  own: every member of the union is an effective type at its offset, so an
  access through any of them is allowed, through the member syntax or
  through a pointer into the union — `*(int *)&u`, `(short *)&u` and
  `(unsigned char *)&u` all read the same union's bytes.
- **Where it is checked.**  `effTypeOk` (`CSemantics/Eval.lean`), inside
  `loadVal` and before the two stores (`storeAt`, `storeIndex`,
  `CSemantics/Step.lean`), for a declared object; on allocated storage it
  checks a load alone, by §5.15's model.  An access through a member
  designates a member
  of an object of the pointer's own type (6.5.2.3p3, p4), so at those same
  loads and stores `designOk` checks that type too, for the object the
  pointer points to: `pb->y` read or written through a `struct B *` that
  holds a `struct A`'s address is refused even though the member's own type
  matches at the member's offset, since there is no `struct B` object
  there; on allocated storage it checks nothing (§5.15).  `designOk` walks the address the access goes through — a member
  of a member, an array member's element, an array's decay, and `+` or `-`
  on it (6.5.2.1p2), but not a cast — so `pb->in.x`, `pb->arr[1]`, `pb->arr[1]
  = v` and `*(pb->arr + 1)` are refused as `pb->y` is.  Over an array of
  scalars the pointer's type counts by the member designated at each level
  alone, its leaves against the elements: `q->arr[1]`, `q->arr[1] = v` and
  `*(q->arr + 1)` through a `struct outer { struct inner in; int arr[2]; }`
  over `int a[4]` are allowed, while `q->in.x` is refused, since
  `struct inner`'s `short` leaf lies over an `int` element.  For the pointer's
  type, the aggregate bullet counts only an object no struct or union
  member holds, the recorded type or an array's element there, so `w->x`
  through `struct wrap { int x; }` over a `struct pt`'s `x` is refused,
  since `pt`'s member holds that `int`, while over an `int` object or an
  `int` element it is allowed (the ADR).  The member's own type does not
  change this: a character-typed member access through a pointer to
  another struct or union tag — `p->b[1]`, `p->b[0] = 9` and `(*p).b[3]`
  over an `unsigned char b[4]` member, `ph->len` over an `unsigned char`
  member, `ub->b[0]` through a `union bits *` over a `struct pt` — is
  refused like any member access through the wrong tag, since the access
  designates a member of an object of the pointer's type and there is
  none.  gcc 13.3 optimizes on these at `-O2` (write-then-read functions
  over them give `3 1 1` at `-O2` against `9 2 0` at `-O0`, and
  `-fno-strict-aliasing` gives the `-O0` values back), so they are not
  programs in doubt.  Through a plain character pointer the same bytes stay
  allowed: `unsigned char *q = p->b; q[2]` is a character lvalue no member
  access designates.  The walk goes through an element of an element too,
  so `pb->a[1][0]` over a two-dimensional `int a[2][2]` member, read or
  written, is refused as `pb->arr[1]` is.  Forming a member's
  address (`.field`) accesses nothing, and 6.5p7 governs accesses, so
  `&pb->y` alone is no violation, and an `int` read through the `int *` it
  gives is p7's first bullet.  In defined mode it returns at once, so
  nothing is checked and no result changes; a pointer with no provenance,
  one into a dead block, or one whose access does not lie whole in its block
  is left to the access's own trap (§5.2), which names the lifetime or the
  range (6.2.4p2) and not the type.  That range covers the whole extent of
  the access, as `load` and `store` take it (`inRange`), and not its first
  byte alone, so a `long` read at the last element of an `int[5]` keeps
  `oobDeref` in both modes.
  For a block that is live and in range the check comes first, so a punned
  write to a `const` object or a string literal reports `aliasViolation` and
  not `constWrite` or `literalWrite`, and a punned read of bytes never
  written reports it and not `indetUse`: the type is the first thing wrong
  with such an access.  No transition family is new.
- **The trap.**  `aliasViolation` in detection mode (§5.4), at the access,
  J.2 entry 37, clause 6.5 (§5.5, the deviation table).
- **Gaps.**  A value copied into an object as an array of character type
  does not give the destination the source's effective type (6.5p6's third
  sentence); `memcpy` and `memmove` are modeled and do (`copyTys`, §5.22),
  so of 6.5p6's two ways for storage with no declared type to acquire one
  the store and those two copies are implemented, and a copy by a
  character loop is not (§5.15).  Bytes no record covers refuse no lvalue type at all; every
  block `allocObjs` and `placeArray` make records its declared type over
  the whole block, so no declared object is ever in that state.  On
  allocated storage a read is checked at every byte it covers (§5.15), so
  a four-byte read at the start of an `int` two of whose bytes a later
  `short` store took is refused.  A whole-aggregate or union access counts
  every effective type at its offset for the aggregate bullet, members' too, so
  `*w` read or written through `struct wrap { int x; }` over a `struct pt`'s
  `x`, or a `union bits` lvalue there, is allowed, though `w->x` is refused
  (`designOk`'s narrower reading): a missed report, which gcc `-O2` acts on
  for the write and clang's type sanitizer reports for the read (the
  deviation table).

Tests: `tests/locations/aliasing.c` (`runAliasing`): one case per access of
6.5p7, the 30 it allows — the same type, a `const` cast away, the unsigned
counterpart, each of the three character types, a union read through each
member and through a pointer into it, a whole-struct copy, a struct lvalue
over one member's object, a member of a struct inside a struct, an array
element, an enum object through `int *`, a union lvalue over a struct's
leading `int`, a member's address through a pointer to another tag and an
`int` read through it, a member through `struct wrap` over an `int`
and over an `int` element, an array member's element over an `int` array
read, written and read through `+`, and `struct pt` over `int a[2]` read
by member, assigned, copied, and written by member and whole, and a
character array member's byte through an `unsigned char *` taken from a
pointer to another tag (f(57)) — each the
value gcc and clang give at `-O0` and `-O2` and the same in both modes,
then the 30 it refuses, among them an
indexed store through a cast array pointer that no member access
designates (f(47), `storeIndex`'s own check), a whole
struct read and written through another tag and through another layout, a
member read and written through a pointer to another tag, a member of a
member, an array member's element through a pointer to another tag read,
written and read through `+` and through `&` and `*` (f(48) to f(51),
`designOk`'s walk through the decay, the element, `+` and an element's
address), character members through a pointer to another struct or union
tag, read, written and through `(*p).b` (f(52) to f(56)), a
two-dimensional array member's element through a pointer to another tag,
read and written (f(58), f(59), the walk's element of an element), a
member read and written through `struct wrap` over a `struct
pt`'s `int` (the `designOk` check), a struct with a `short` member over an
`int` array, a member of a member over an `int` array, an aggregate
with no member of the object's type, and a `char *` object read through
`const char **`, each trapping `aliasViolation` on its own line in
detection mode while defined mode reads or writes the bytes;
`runEffTypes`, `effTypesAt` and the allowed lvalue types directly, over a
struct, a struct in a struct, a union, an array, a pointer object, a
character array and a block with nothing recorded, the per-byte records a
block with no declared type takes from stores at an offset, the
pipeline's own read and write of an `int` through `short *`, an array
argument's first `int` read through `short *` (`placeArray`'s record),
trapping in detection mode, and a whole
`struct wrap` read and written over a `struct pt`'s `int`, the same in both
modes (a missed report, the gaps above);
`trap_classes.c` f(25),
`aliasViolation`, with `tests/crun_test.sh`'s two checks of it, the trap in
detection mode and the bytes without it, and f(26) to f(29), a read one
past an array's end, a read of a dead object through `short *`, and a `long`
read and a `long` write at the last element of an `int[5]`, each keeping its
own trap (`oobDeref`, `deadDeref`) in both modes;
`runExposure`'s nested round trip through a punned lvalue, whose inner read
6.5p7 refuses (§5.13);
the corpus program `alias_views`, the allowed views only.

---

## 5.15 Allocated storage

ADR `0030-heap.md`.  C11 7.22.3's four functions, `malloc`, `calloc`,
`realloc` and `free`, are known by name once the program declares them at
file scope, as corpus programs declare everything they call.  A call to one
of them is a step of its own: it takes no frame and no body, `heapCall`
(`CSemantics/Step.lean`) gives the memory it leaves and the value it
returns, and the three call branches of `step?` and `Step` carry it
(`heapDecl`, `heapAssign`, `heapExprstmt` and their trap and no-value
cases).  The storage they give has no declared type and no name, the one
kind of object §5.2's rules reach through a pointer only.

- **The declaration.**  The front end reads a file-scope function
  declaration (`_lib_decl`) and accepts it only when the name is one of the
  four and its result and parameter types are the standard's own prototype
  over `unsigned long` (`size_t` on x86-64, a typedef for it included):
  `void *malloc(unsigned long)`, `void *calloc(unsigned long, unsigned
  long)`, `void *realloc(void *, unsigned long)`, `void free(void *)`.  A
  prototype need name no parameter (6.7.6.3p1), a parameter's own
  qualifier is not part of its type (`void free(void *const p)`,
  6.7.6.3p15), and a repeated identical
  declaration is one declaration (6.7p3).  Any other name, or one of the
  four at another type, is rejected there.  The names reach Lean as the
  top-level `"libs"` array, `CProgram.libs`, in declaration order, less
  any of them called before its declaration: there the name is not yet
  declared (6.5.1p2; C11 has no implicit declarations), so `validate`
  rejects the call as it rejects any undeclared callee (`UnknownFunction`).
- **The name is reserved.**  A program that defines one of the four is
  rejected: by the front end, and, for a document that names one anyway, by
  `validate` with `ReservedFunction` (7.1.3).  A `static` definition with no
  header declaring the name is the program's own function instead (§5.20).
  Rejected too is an object or parameter
  named after one, by the front end: one with external linkage (a
  file-scope object not `static`, or a block-scope `extern`) as a reserved
  name (7.1.3).  With internal linkage (a file-scope `static`, and a later
  file-scope `extern` of it, 6.2.2p4) the name is reserved only where one of
  the function's headers is included (7.1.3p1), and every `#include <...>`
  is rejected (§5.19), so it is accepted (`static int calloc = 3;` reads as 3, as gcc
  and clang give), unless the function is declared in the file too, before
  or after it, which is one name for an object and a function (6.7p3).  One
  without linkage is rejected where one of the four is declared before it,
  as hiding the function, since a call in its scope would name the object
  (6.2.1p4).  Before any declaration such a name is not reserved and hides
  nothing, so it is accepted, and a call in its scope calls the object,
  which is no pointer to a function (`NotPointer`, 6.5.2.2p1; §5.16).  An
  enumeration constant named after one is rejected wherever the function is
  also declared, in either order: at file scope it is one name for a
  constant and a function (6.7p3); one in a block is rejected the same way,
  since the front end keeps enumeration constants file-wide (after the
  declaration it would hide the function, 6.2.1p4).  With no declaration it
  is accepted.
- **Typing a call.**  `calleeSig` (`CSemantics/Types.lean`) gives a callee's
  result type and parameters: a function the program defines, else one of
  the four when `TyCtx.libs` holds its name, from `heapSig`.  `typeOf`,
  `validate`'s own call check and the elaborator all go through it, so a
  call's arity and its arguments are checked exactly as a defined
  function's: each argument is converted to its parameter's type
  (6.5.2.2p7), and a `void *` result assigns to any object pointer
  (6.3.2.3p1).  `int *p = malloc(sizeof(int))` elaborates to a `void *`
  temporary holding the call and a cast from it, the shape the elaborator
  already builds whenever a callee's result type differs from the
  destination's; `free(p)` keeps the void-call path.
- **Rendering.**  `render` prints one prototype per declared name before
  everything else, so the identity render and the elaborated render of a
  program that allocates both compile.
- **Where a block comes from.**  The allocator is §5.2's own: `heapAlloc`
  (`CSemantics/Memory.lean`) takes a block of the requested size from it,
  aligned to 16 — glibc's alignment on x86-64, so a block is aligned for
  any type that fits in it — and records it in `Mem.heaps` under the
  location of the call that made it.  `heaps` keeps a block after it is
  freed, so a freed block is still known to have come from an allocation,
  which is what tells a second free of it from a free of a declared object
  (below); the block itself is dead like any other, and is never reused
  (§5.2), so a pointer into it still finds it.
- **The block a call gives.**  `malloc(n)` is a block of n bytes, its bytes
  indeterminate, so a read of one before it is written is an indeterminate
  value and traps `mallocIndet` where it is used (§5.2), the use clang's
  memory sanitizer reports, J.2's entry for 7.22.3.4 and not the one for an
  automatic object's (`indetUse`): the value remembers the storage its
  bytes were read from (`Indet`, `indetAt`), through copies into variables
  and arithmetic on it, while bytes it is stored into are that object's own
  never-written bytes again; the value is the block's address as a `void *`.
  `calloc(n, s)` is n*s bytes, all zero.  A size of zero is a block of no
  bytes at its own address: not null, and the bounds check makes it a trap
  to dereference, while freeing it is fine.
- **The null results.**  A request this allocator cannot meet is a null
  pointer, which C lets any allocation be (7.22.3): one over the 16 MiB
  object limit (`maxObj`, the limit a declared object has too), one that
  would take the live blocks' total over it (`heapNew`, over the running
  total `Mem.heapLive`, which `heapAlloc` and `heapFree` keep, so a run's
  allocations cost no more than their own),
  a `calloc` whose product leaves `unsigned long` (7.22.3.2), and one the
  allocator has no addresses left for.  A program checks the result; this
  is never a resource outcome, unlike a static or an array argument over
  the same limit, which is `outOfMemory` (§5.8): a heap request has an
  answer in C, so the run goes on with the program's own null path.
- **`realloc`.**  `realloc(p, n)` is a new block of n bytes whose first
  min(old, n) bytes are the old block's own cells, so a pointer fragment
  keeps its provenance and a never-written byte stays indeterminate, with
  the effective types of the bytes it kept; the old block is freed, so
  the old pointer is dangling.  A never-written byte past the old block's
  size traps `reallocIndet` where its value is used, J.2's entry for
  7.22.3.5: `Mem.grown` holds the ranges each block realloc made added,
  and a later `realloc` keeps the part of them it copies, so a byte added
  by one `realloc` and copied by the next is still the first's; a
  never-written byte the old block had is `mallocIndet`.  Its bytes leave
  the live total before the
  new block is asked for, so the limit is over the
  new block alone: a 1 MiB block grows to 16 MiB though the two together
  are over it.  `realloc(0, n)` is `malloc(n)`;
  `realloc(p, 0)` frees p and is null.  A request the allocator cannot meet
  leaves the old block alone, live and in the total.
- **Effective types.**  Allocated storage is checked by one model of its
  own (ADR 0030), not by §5.14's rules for declared objects, which need a
  declared type it does not have.  Each byte of an allocated block is
  untyped or belongs to one record, the start and type of the scalar stored
  over it (`Mem.heapTys`).  Only detection mode records them, the one mode
  that reads them, and `heapFree` drops a freed block's, so a run that
  allocates and frees costs no more than its live blocks: a 16-byte node
  allocated, stored and freed 8000 times takes 0.6 s through `crun
  --detect`, an `int` buffer grown by one element 2000 times by `realloc`
  1.5 s.  Stores into one large live block are still quadratic in
  detection mode, since each store copies the records: filling a
  32000-element `int` block takes 24.2 s there, 4.1 s in defined mode.
  A store is never refused, since it is what gives the bytes their type
  (6.5p6's second sentence).  It takes the records off the bytes it
  writes, then each scalar of the stored type (`leavesAt`, through arrays
  and nested structs) gives each of its bytes its start and type
  (`recordEffTy`); a character type, a union, and a struct's padding leave
  their bytes untyped, since a character store gives no type and a whole
  union's active member is not known.  The bytes a store does not reach
  keep their records: after `*p = i; *(short *)p = 1` the `int`'s last two
  bytes are still the `int`'s, and `*p = j` makes all four the `int`'s
  again.  `calloc`'s bytes are untyped; `realloc` keeps the records lying
  wholly inside the bytes it keeps, and one across the cut leaves its kept
  bytes untyped.  `memcpy` and `memmove` into a block give its bytes the
  source's records the same way, those of a declared source taken from its
  declared type's scalars (§5.22); `memset` stores characters, so the
  bytes it writes are untyped.
  A read checks each scalar of its type (`heapReadOk`): a character type
  always passes, and otherwise every byte the scalar covers must be untyped
  or belong to a record that starts where the scalar does, has its size,
  and has a type it may read (6.5p7's list, `aliasBase`).  So untyped bytes
  are read at any type whatever else in the block is typed (6.5p6's last
  sentence) — a `calloc`'d array one element of which is typed is read at
  every other element — and a struct stored member by member, some members
  untyped or `char`, is copied whole, member by member with padding
  skipped.  A stored `int` read through `short *` at either half, read
  whole after a `short` store over part of it, or read with untyped bytes
  through `long *` is refused, and so is a stored `long` read through
  `long long *`.  A union subobject is a region a read does not check, a
  whole-union read is not checked, and a read whose lvalue goes through a
  union member (`p->s`, `p->st.x`, `p->a[0]`; `viaUnion` walks the address
  as `designOk` does) is not checked, since 6.5.2.3p3 makes it a
  reinterpretation of the bytes.  A store through a union member records
  the member's type like any store, so `p->i = 1` then a read through
  `(short *)p` is refused.  `initConfig` gives run time the union tags
  (`Mem.unions`, from `CStructDef.isUnion`).
  Six gaps, each in the deviation table (§5): a copy into a block through
  a character type, a loop's or a str copy's, gives it no type at all,
  where 6.5p6 gives it the source's, as `memcpy` and `memmove` now do; an access path is not checked, so `((struct B *)p)->y` over
  bytes stored as a `struct A` checks only `y`'s own scalar (`designOk`
  checks the struct for a declared object only); a read through a union
  member is not checked whatever the bytes hold, so `((union u *)p)->s`
  over bytes stored as a `struct pt` is not reported; a whole-union read
  is not, so `union u t = *(union u *)l` over a stored `long` is not,
  though no member of `union u` is a `long`; a union region inside a
  struct read whole is not, so `struct a c = *(struct a *)q` over a
  `_Bool` stored at its union member is not; and arithmetic on a union
  member's address keeps the read a union path, so `*(&p->i + 0)` over a
  stored `long` is not.
- **`free`.**  `free(0)` does nothing (7.22.3.3p2).  A pointer to the base
  of a live block an allocation returned frees it, and the block stays
  recorded, which is what tells a second free from a free of something no
  allocation returned: the first is `doubleFree`, the second `invalidFree`
  (a declared object, a string literal, an interior pointer, a pointer with
  no provenance).  A pointer with no provenance whose address is a freed
  block's base is `doubleFree`: a freed block is no longer exposed, so an
  address rebuilt from an integer after the free finds no block to take
  provenance from, and `heapBlock` looks it up among the recorded
  allocations instead.  `heapBlock` is the one check behind both, so
  `realloc` tells them apart the same way.  Both are J.2's entry for
  7.22.3.3 and 7.22.3.5 (§5.5),
  and both trap in either mode; the address sanitizer reports them as a
  double free and as a free on an address no allocation returned.  A use
  after free and an access past a block's end keep the traps any object
  has: `deadDeref`, `deadPtrUse`, `oobDeref`, `ptrArithOOB`.  A read the
  run orders after a call that frees its block traps `deadDeref` even
  where gcc and clang read first; 6.5.2.2p10 allows either order (§5.7).
- **Leaks.**  A block still allocated when the run ends is a note, not a
  trap: a leak is not undefined behavior, and the run's outcome and exit
  status are the same either way.  `leaksOf` (`CSemantics/Run.lean`) reads
  them off the final memory, each with the location of the call that made
  it and its size, in block order; `ending` collects them into `Obs.leaks`
  at whatever step ends the run, in detection mode only, and `runObs`
  carries them out.  `crun --detect` prints one `file:line:col: leak: <n>
  bytes` line per block on stderr, before the result; `crun --report` puts
  them in a `leaks` array of `{loc, bytes}` (`docs/cli.md`).  Both print
  them for a defined run, where the leak is the whole report; a trapped run
  has its trap to report, and what it was holding where it stopped is not
  one.  The report lists every block still allocated, a block a static
  still points to included; the sanitizer's leak checker reports only the
  blocks no pointer reaches when the run ends, so a block a static holds
  at exit is a leak here and none there.  The oracle's gcc+ubsan+asan
  build has its leak checker on, which
  fails a leaking input, so every corpus program and oracle case frees what
  it allocates, and the leak report is checked by the fixture and by `crun`
  rather than by the corpus.

Tests: `tests/locations/heap.c` (`runHeap`), one case per behavior of
7.22.3 — a block written and read, `calloc`'s zeros, a `realloc` that keeps
the elements it had and grows, a buffer grown in a loop as a growable array
grows, `realloc` of a null pointer, a zero size, `free(0)`, a block's bytes
read through `unsigned char *`, a struct in a block with one member written
through a pointer to it, a block's pointer through `unsigned long` and back
— each the value gcc and clang give at `-O0` and `-O2` and the same in both
modes, then `realloc(p, 0)`, which C leaves to the implementation and no
native build is compared on, then the cases C leaves undefined, each
trapping on its own line (`deadDeref`, `doubleFree`, two `invalidFree`,
`oobDeref`, and `aliasViolation` for a punned read of allocated storage,
which defined mode gives its value instead), then the effective types of
allocated storage: a `short` copied byte by byte over a stored `int`,
structs stored member by member and copied, union members read after
another was stored, untyped bytes beside typed ones, a block reused at
another struct type, a stored `long` cut by `realloc`, each compared with
the native builds and the same in both modes, then three reads 6.5p7
refuses, trapping on their lines, then a union's array member read through
arithmetic on its elements and through a second subscript, compared with
the native builds, and the elaborated program
compiled by gcc; the one case that keeps its block, its leak reported with
the location of its `malloc` and its size in detection mode and not without
it, and a case that frees what it allocated leaving none.  `runHeapOps`,
what each call gives and every trap of allocated storage in both modes, the
null over the object limit, the null a second live request over it gives
with the third fitting again once the first is freed, a `realloc` that
grows a block though the old and new together are over the limit, a second
free through an address rebuilt from an integer and one after
`realloc(p, 0)` freed the block, the 16-aligned
address, a `calloc`'d block read at the elements no store has typed, the
bytes a later store types back read at the type they had again, and the
five punned reads — through `*p`, through `p[i]`, after a second store
retypes the bytes, of a byte inside a stored `int`, and from untyped bytes
into typed ones — and the other shapes of the fixture's effective-type
cases, included, and a value of never-written bytes used: `malloc`'s, also
copied by `realloc` (`mallocIndet`), bytes `realloc` added, also kept by a
second `realloc` (`reallocIndet`), and a local's beside a block
(`indetUse`); `runEffTypes`, the per-byte records a store leaves and
the reads `heapReadOk` allows over them;
`runHeapDecls`, the four declared and each call shape elaborated and
rendered, then the programs C or 7.1.3 rejects, objects and parameters
named after the four among them, and those named so before any
declaration, with internal linkage, or as an enumeration constant with no
declaration, run to their values; `oracleCases`, the accepted
and rejected declarations against gcc and clang;
`tests/test_frontend.py::test_heap_decls`, `::test_heap_decl_qualified_params`,
`::test_heap_call_before_decl` and `::test_heap_decl_rejects`;
`tests/crun_test.sh`, the leak line and the `leaks` array under `--report`,
no leak line without `--detect`, and a second free's trap.  Corpus:
`heap_buffer`, a growable array whose capacity `realloc` doubles,
`heap_hist`, counters in one `calloc`'d block with half the elements left
untyped and the first element's bytes typed back by a second store, and
`heap_list`, a sorted linked list freed in order and walked into
`calloc`'d counters, all leak-free under the sanitizer build (a leak there
stops the baseline generator, `LEAK`, rather than being recorded as
undefined behavior); `heap_faults`, one path per fault, whose flagged inputs
`runDetectOracle` checks trap with a trap the sanitizer's label allows
(`bench/baseline/heap_faults.ub.txt`: `heap-use-after-free`,
`double-free`, `bad-free`, `heap-buffer-overflow`).

---

## 5.16 Function pointers

A function type names its result and its parameters' types (C11 6.2.5p20).
No object has one, so it stands only as a pointer's pointee and as a
function designator's type; what a program names is the pointer.  C allows
no array of functions (6.7.6.2p1), no member of function type (6.7.2.1p3)
and no cast to one (6.5.4p2), and a typedef naming one, which C allows, is
not supported here; each is rejected (below).

- **The type.**  `CType.fn ret params`, beside `void`
  (`CSemantics/Ast.lean`).  It carries no qualifier (6.7.3p9), so
  `topConst` gives it `false` and `addConst` leaves it alone, and
  `resolveIntType` gives it `NotScalar`.  Two function types are
  compatible when their results are and their parameter lists are of one
  length and pairwise compatible (6.7.6.3p15, `compatible` with
  `compatibleAll`); a parameter is read at the unqualified version of its
  type and an array parameter as the pointer it is adjusted to
  (6.7.6.3p7, p15, `parseParamType?`), so `int (*)(const int)` and
  `int (*)(int)` are one `CType`.  `chunkOfType` gives a function type one
  character byte, as `void` has; it is never loaded or stored.
- **Decay.**  6.3.2.1p4: a function designator is a pointer to the
  function, so `decay` takes `.fn r ps` to `.ptr (.fn r ps) false` at
  every site that already decays an array, which is what will make `f`,
  `&f`, `*f` and `**f` one pointer.
- **The conversions C gives.**  A null pointer constant assigns to a
  function pointer (6.3.2.3p3).  Two function pointers assign, compare
  with `==` and `!=`, and stand as a `?:`'s arms when their pointees are
  compatible (6.5.16.1p1, 6.5.9p2, 6.5.15p6).  A cast converts a pointer
  to a function to a pointer to any function type (6.3.2.3p8), compatible
  or not; gcc and clang refuse an incompatible one under
  `-Wcast-function-type`, so that cast is no oracle case.
- **The conversions it does not.**  6.3.2.3p1 is about object pointers, so
  a `void *` neither assigns to nor from a function pointer, and neither
  compares with one nor shares a `?:` with one; `voidMix`
  (`CSemantics/Types.lean`) is where the three sites agree on that.  The
  null pointer constant `(void *)0` is the exception at all three
  (6.3.2.3p3): it assigns to, compares with and shares a `?:` with any
  function pointer, on either side of `==` and `!=`.  A
  cast between a function pointer and an object pointer is `BadCast`.  So
  is one between a function pointer and an integer, which 6.3.2.3p5 and p6
  leave to the implementation and gcc and clang accept: it is not
  supported here, and so is no oracle case either.  `_Bool` is the
  exception: a function pointer converts to it as an object pointer does,
  compared with null (6.3.1.2, 6.5.16.1p1), by a cast, an initializer or
  an assignment, exposing nothing.
- **What needs an object.**  `p + n`, `p - n`, `p - q`, `p[i]`, `p++`,
  `p--`, `p += n`, `p -= n`, `<`, `<=`, `>`, `>=` and `sizeof *p` need a
  complete object pointee, which a function type is not (6.5.6p2, p3,
  6.5.8p2, 6.5.2.1p1, 6.5.2.4p2, 6.5.3.4p1): `noObject` beside `isVoid`
  marks void and a function type alike, and each is `IncompleteType`.
  `*p` is the function type itself, so `**p` and `(*p)` decay to the same
  pointer.
- **The front end.**  `_fn_type` reads a `FuncDecl` to `{"fn": <result>,
  "params": [<type>, ...]}`, the result as a function definition's is and
  each parameter by `_param_type`, naming none (a prototype need name no
  parameter, 6.7.6.3p1), with `(void)` and `()` both no parameters
  (6.7.6.3p10).  A pointer's pointee reaches it (`_ptr_type`), which gives
  declarations, parameters, members, array elements, casts and typedefs at
  once.  An ellipsis parameter and a qualifier on the function type are
  rejected there; a typedef of a bare function type, an object declared
  with function type and a cast whose destination is one are rejected
  where they are read.  The importer rejects a `"const"` beside `"fn"`
  (6.7.3p9), and a member, an array element or a declared object of
  function type (`complete`); `checkCType` walks a function type's result
  and parameters.
- **Rendered C.**  `renderDecl` puts a function type's parameters after
  the declarator and parenthesizes a pointer to one as it does a pointer
  to an array, so `int (*fp)(int, int)`, `int (*const tab[4])(int)`, the
  cast `(int (*)(int))` and a function returning a function pointer,
  `int (*g(int))(int)`, all print as C reads them.  An empty parameter
  list prints as `(void)`, a prototype (6.7.6.3p10), since the front end
  reads `()` and `(void)` alike.

A function designator's value is a pointer to the function (6.3.2.1p4):

- **The function's object.**  A function whose address the program takes
  has a block of its own, named `fnObj f`, `__fn_f`, as a string literal's
  object is named `__litK`, at its type `fnType f` (its result and its
  parameters' unqualified types, as the front end reads a pointer's
  function type).  `initStatics` allocates the blocks after the statics',
  so no static's address moves, and puts them in the one map
  `Config.statics` holds, which seeds every callee's `Env.objs`, before
  any static's initializer runs, so one may take a function's address.  A
  block is one byte at its type's alignment: nothing C defines reads a
  function's bytes, and a size keeps every two functions' addresses
  apart.  It is read-only, so a store into it traps `constWrite` where a
  native run faults on writing code.  A function no expression names gets
  none, so a program without a designator starts in the memory it started
  in before.
- **Typing.**  `typeOf` types a name no variable has as the function's
  `fnType` when a function has it, so a local or a parameter of the same
  name still hides the function; `decay` makes it the pointer.  A local
  hides it only to its block's end (6.2.1p4), so the front end's
  `_declare` gives a local named like a function, a defined one or one of
  7.22.3's, a fresh name (`g` becomes `g_1`), as it does a local hiding
  another local; a parameter, in scope for the whole body, keeps its
  name.  `validate`
  takes every function's name, and its object's, as in scope in every
  function, and a declaration named like a function's object
  (`__fn_g` beside `g`) is `Redeclaration`.  Assigning to a designator,
  `sizeof g`, `g + 1` and `&g + 1` are rejected as for any function type
  (`NotScalar`, `IncompleteType`), and a designator meets the
  assignability rules as a pointer: to an `int` or to a pointer to an
  incompatible function type it is `NotAssignable`.
- **Elaboration.**  `f` and `&f` both become `&__fn_f`, `.addrOf (.var
  "__fn_f")`, which `evalExpr` already gives as the block's address with
  the block as provenance; `*e` whose operand is a pointer to a function
  is the operand itself (6.3.2.1p4: `*f` designates the function again),
  so `*f`, `**f` and `&*f` are `&__fn_f` too and `*fp` is `fp`.  `==` and
  `!=` compare the addresses (6.5.9p6).
- **Address constants.**  A function designator, `&f`, `*f`, and a cast
  of one, initialize a static (6.6p9): `addrConst` takes the functions'
  names and their objects' as static names, so a file-scope table
  `static int (*const tab[3])(int) = {g, &h, *g};` is a list of `&__fn_g`,
  `&__fn_h`, `&__fn_g`.
- **Exposure.**  A function's block is a block like any other to TS 6010's
  rules here: a byte-by-byte copy of a stored function pointer keeps its
  fragments and so its provenance, and a read of those bytes at an integer
  type exposes the block, so a pointer later rebuilt from bytes no
  pointer store wrote takes it by synthesis and calls the function, as
  gcc and clang do.  Without that read the rebuilt pointer has no
  provenance.  No conversion between a function
  pointer and an integer exists here (`BadCast`), and `==` compares
  addresses alone, so only a call depends on the difference: through the
  pointer with provenance it calls the function, through the one without
  it traps `badFnCall` (below).
- **Rendered C.**  `renderExpr` prints `__fn_f` as `f`, and `render`
  defines the statics after the functions, each still declared `extern`
  before them, as each function is by its prototype (§5.19), so both
  renders of a program that names a function compile.
- **A library function the semantics runs as a step.**  `memcpy`,
  `memmove`, `memset`, `strcpy`, `strncpy`, `strcat`, `strncat`, 7.22.3's
  four, `exit` and 7.21.7's functions, declared, are designators too:
  `libFnType?` (`CSemantics/Types.lean`) gives the type of each one's
  prototype, as `fnType` gives a defined function's, `typeOf` types the
  name by it when no variable or defined function has it, `designates`
  makes the elaborator take `&__fn_memcpy` for it, and `libObjs` adds its
  object wherever a defined function's is (`validate`'s scope and
  address constants, `checkConversions`, `elabProg`, `initStatics`), so a
  program without one starts in the memory it started in before.
  `initConfig` maps the block to the name, `fnOf` checks the pointee
  against `libFnType?` where the program defines no function of the name,
  and the call by name the resolve step leaves takes the step a direct
  call takes, so a trap there is at the program's call.  7.21.6's
  functions have no such type, their prototypes ending in an ellipsis no
  pointer type here has: the front end rejects one's address,
  `RejectUnsupported(address of printf)`, and a library function's name
  used as a designator with no declaration visible,
  `RejectUnsupported(memcpy undeclared)` (6.5.1p2).  Tests:
  `tests/locations/libptrs.c` (`runFnPtrs`), f(0) to f(11) each of them
  called through a pointer, a file-scope one among them, and compared
  with its designator, and f(12) `exit`, each against gcc and clang at
  -O0 and -O2, stdout and exit code too, and unchanged in detection mode;
  f(13) an overlapping copy (`overlap`), f(14) a second free
  (`doubleFree`), f(15) and f(16) a call through another function type
  (`badFnCall`), each on its line in both modes; the elaborated render
  compiled by gcc.

A call through a pointer calls the function it points to (6.5.2.2p1):

- **The document.**  `{"kind": "callptr", "fn": <expr>, "args": [...]}`,
  `CExpr.callPtr fn args` (schema 16).  The front end reads a call whose
  callee is a name no object in scope has as a call by name, as before,
  and any other as `callptr` with the callee as its expression: a
  variable or parameter, `(*fp)`, `tab[i]`, `o.fn`, `(c ? f : g)` and a
  call's result alike.  A name no declaration or function has stays a
  call, so validate still reports `UnknownFunction` for it.
- **Typing.**  The callee's type, decayed, must be `.ptr (.fn ret ps)`
  (else `NotPointer`); the arguments must be as many as `ps`
  (`ArityMismatch`, the callee named by `calleeName`: a variable's own
  name, else `(*)`), each assignable to its parameter's type, as a
  direct call's (6.5.2.2p2); the result is `ret`.  `fnSig` gives the same
  result and parameters to the elaborator and the conversion check.
- **Elaboration.**  The callee is elaborated first and then the arguments
  left to right (6.5.2.2p10 leaves the order open; this elaborator fixes
  it), with no order between any two of them (§5.6), each argument cast
  to its parameter's type and the call kept in statement position or
  lifted to a temporary of the result's type exactly as a direct call is;
  its call-order entry is `callAcc (calleeName fe) t` (§5.7).  A callee
  that the arguments' statements could change (one read from memory, not
  a plain local, a temporary or a function's address) is read into a
  temporary before those statements (`calleeFirst`), as gcc and clang
  read it: with `gp` a global and `s` storing to it, `gp(s(5))` calls the
  function `gp` held before `s` ran.  The order stays unspecified, so the
  run still notes it (`order-dependent`).
- **The resolve step.**  A call through a pointer in one of the three call
  positions (an initializer, an assignment to a variable, an expression
  statement) steps to the same statement over the name of the function
  the callee points to, in the memory the callee is evaluated in (`seen`),
  and the existing call rules enter the frame on the next step, so no
  frame logic exists twice.  `Step` has seven constructors for it,
  `ptrDecl`, `ptrDeclTrap`, `ptrAssignUnbound`, `ptrAssign`,
  `ptrAssignTrap`, `ptrExprstmt` and `ptrExprstmtTrap`, each keyed on
  `fnOf`'s result (and, for an assignment, on whether the variable is
  bound, as `callAssignUnbound` is); `step_iff` covers them, and
  `fns_unchanged` (`CSemantics/Frame.lean`) says no step changes
  `Config.fns`, the function each function's block holds, which
  `initConfig` fills from the blocks `initStatics` allocates.
- **`fnOf`'s checks, in order.**  The callee's value by `evalDet` (an
  indeterminate one is `indetUse`, D5); address 0 is `nullDeref`, J.2 43,
  since `fp(x)` is `(*fp)(x)` (6.5.3.2p4); no provenance, a block
  `Config.fns` does not hold, or an address past that block's own base is
  `badFnCall`; a function the program does not have is `unknownFunction`
  (unreachable from a validated program); a pointee type `compatible`
  refuses beside the function's `fnType` is `badFnCall`, J.2 26 (6.3.2.3p8:
  a pointer used to call a function whose type is not compatible with the
  pointed-to type).  Both traps are the same in both modes.  Enums are
  resolved to their integer types before the run, so a call through a
  type that differs from the function's only in which enum (of one integer
  type) stands where is not trapped (a deviation row).  So a pointer
  cast to another function type and back calls the function, a byte copy
  keeps the provenance and calls it too, and a pointer whose bytes an
  integer wrote has none unless the block was exposed (§5.13).
- **Rendered C.**  `renderExpr` prints the parenthesized callee applied to
  its arguments, `(fp)(x)`, in an expression and as a statement.

Tests: `tests/locations/fnptrs.c` (`runFnPtrs`), f(0) to f(9) for
designators: `g`, `&g`, `*g` and `**g` compared, two functions' pointers,
null pointers, a const pointer, a local table, a member, a byte copy, the
static table, a round trip through `void (*)(void)` and `?:`; f(10) to
f(19) for calls: through a pointer, through `*fp` and `**fp`, through
table elements, through a struct member by `.` and `->`, through a `?:`,
through a parameter (a callback), a callback that takes a callback, a
pointer copied byte by byte, a void function through a pointer, and a call
whose callee and arguments both have side effects; f(20), `(void *)0`
compared with function pointers on either side; f(21), a local hiding a
function to its block's end only; f(26), an enum in a function's type;
f(27), the callee read before an argument's call changes it, in each call
position; f(28), a function pointer converted to `_Bool` by a cast, an
initializer and an assignment; f(29), a pointer rebuilt from bytes a
`long` read exposed — each against gcc and clang at -O0 and -O2 and
unchanged in detection mode, the elaborated render compiled by gcc; then
f(22) to f(25), a call through a pointer cast to an incompatible type
(`badFnCall`), through a pointer a union's `long` member wrote
(`badFnCall`), through a null pointer (`nullDeref`), and a store into a
function through a union's `unsigned char *` member (`constWrite`), and
f(31), a call through a pointer one byte past a function's own address
(`badFnCall`), and f(32) to f(34), calls through a pointer cast to a type
of the function's arity with another parameter type, result type or both
(`badFnCall`), each on its line in both modes; f(30), a call through
another enum's function type, which C leaves undefined and this
semantics runs, giving 1 in both modes (a deviation row); the native build turning off only
`-Wcast-function-type` (gcc) and `-Wcast-function-type-mismatch` (clang)
for f(22)'s cast; the elaborated shape of the designators and of one
indirect call, its argument cast and its result through a temporary; and
`t[i++](i)` and `q((q = h, 5))`, a callee and an argument unsequenced
(6.5p2), each returned and as an initializer, trapping `unsequenced` on
the call's line in both modes.
`runFnTypes`, a null function pointer declared, cast, compared and run,
its elaborated render compiled, the two conversions 6.3.2.3p8 gives, the
ones C or this semantics refuses each for its reason (a function pointer
and a `void *` compared or as `?:` arms are the type checker's
`BadOperands`), and a document whose
function type is `const`; `oracleCases`, 42 programs against gcc and
clang, 19 accepted and 23 rejected — the types, the designators, the
conversions to and from `void *` both compilers refuse, a function pointer
and a `void *` compared by `==` or `!=` or as the arms of a `?:`
(`voidMix`), and a designator
assigned to a pointer whose type differs from the function's only in a
result or a parameter type, and a call through one with an argument too
many, too few or not assignable to its parameter (6.5.2.2p2);
`tests/test_frontend.py::test_fn_pointer_types`,
`::test_fn_pointer_rejects` (a tag first declared in a parameter list
among them), `::test_fn_tag_declared_first` and `::test_fn_calls`; the type fixture
`tests/types/fn_pointers.c`, a typedef'd function-pointer type, a
function-pointer parameter, a pointer to one, a const function pointer, an
array of them, a struct member, a cast between two spellings of one
function type and a function returning a function pointer, round-tripped
and rendered under gcc and clang (`runTypeFixtureTests`,
`runRenderCheck`).  Corpus: `fn_dispatch`, an interpreter's dispatch
table, a const file-scope array of pointers indexed by an opcode;
`fn_sort`, an insertion sort taking its comparator through a parameter;
and `fn_apply`, reduce and filter helpers whose step and predicate come
through pointers, the predicate passed on through two frames — all
well-typed, since no build in the oracle checks an indirect call's types
(clang's function sanitizer is in none of the five), so the traps are the
fixture's alone.  ADR `0031-function-pointers.md`.

**Not supported**: a conversion between a function pointer and an object
pointer or an integer other than `_Bool` (`NotAssignable`, `BadCast`),
which gcc and clang accept as a cast to an integer and clang to `void *`;
a variadic function type, which the front end rejects, while the ellipsis
of a library prototype, 7.21.6's seven (§5.21), is read; a typedef naming a
function type, `typedef int F(int);`, which the front end rejects (`typedef
to non-scalar`); an unprototyped function type: `()` is read as `(void)`,
so `int (*fp)() = g;` with `g` taking an `int` is `NotAssignable` at the
initializer, and a call through such a pointer with arguments is
`ArityMismatch`; a struct or union tag first declared in a parameter list,
whose scope ends with the list or the function (6.2.1p4), so no type
outside is compatible with it, which the front end rejects (`first
declared in a parameter list`); a parameter declared with a function
type, `int apply(int fn(int), int x)`, which C adjusts to a pointer to
the function (6.7.6.3p8) and the front end rejects
(`RejectUnsupported(FuncDecl)`), so such a parameter is written
`int (*fn)(int)`; a pointer to a function declared and never defined,
whose designator `validate` rejects (`UnboundVar`, §5.19); and an enumeration
constant named like a function the program defines, which the front end
rejects (`declared as an enumeration constant`): at file scope C forbids
it (6.7p3); in a block C lets it hide the function to the block's end
(6.2.1p4), but the front end keeps enumeration constants for the whole
file.

---

## 5.17 Layout

A struct or union member may be a bit-field (C11 6.7.2.1p9-p12): a member
with a width, laid out as the x86-64 System V ABI 3.1.2 lays it out, which
gcc and clang follow.  A definition may be packed by `#pragma pack` (below).

- **The definition.**  `CStructDef.widths` holds each bit-field's member
  position and width (p9).  An unnamed bit-field is the member named `""`
  (p12), which no expression names.
- **Placement.**  `place` (`CSemantics/Types.lean`) places every member in
  bits.  A bit-field of declared type T takes the next bits of the unit of
  T's size it lies in, from the least significant (little-endian), or
  starts the next such unit when fewer bits are left than its width, so it
  never straddles one (ABI 3.1.2, p11); a width of 0 moves to the next
  multiple of T's alignment and takes no bits (p12); any other member
  starts at the next byte its alignment allows after the last bit used.  A
  named bit-field's type counts toward the struct's alignment and an
  unnamed one's does not (ABI 3.1.2).  A union puts every member at bit 0
  and is as large as the most bytes any member reaches, then padded to its
  alignment (p16).  `layoutOf` is defined from `place`: a bit-field's
  offset is the byte its first bit lies in, and `bitAt` gives its bit
  within that byte and its width.  So `sizeof` and `_Alignof` of a struct
  with bit-fields are what gcc and clang give.
- **The importer's checks.**  A member's `"bits"` is an integer constant
  expression, evaluated as an array length is; the importer rejects, each
  with its own message, a declared type that is not an integer or enum
  type, a negative width, a width above the type's (`_Bool` 1, an enum its
  compatible type's), a width of 0 with a name (p4), a member named `""`
  without a width, and a struct or union with no named member (p8).  The
  front end rejects a bit-field whose declared type, directly or through a
  typedef, is a pointer, an array or a struct or union (`RejectBitfield`);
  declared types other than `_Bool`, `int`, `signed int` and `unsigned int`
  are accepted as gcc and clang accept them (p5's implementation-defined
  types).
- **Initializers.**  An unnamed bit-field takes no item of a list (6.7.9p9):
  a list's positions and its designators count named members only.  A
  bit-field's item carries its bit within the byte and its width beside its
  offset (`CExpr.agg`); `evalExpr` writes its value into those bits only,
  leaving the other bits of those bytes as they are: 0 or 1 for `_Bool`,
  by comparing with 0 (6.3.1.2), any other value reduced modulo 2^width, as
  gcc and clang do (6.3.1.3p3), and an indeterminate value as 0 bits.  The
  bytes a bit-field's bits lie in are its extent where the list resolver
  asks which items overlap.  The bits no member holds are 0, which a
  static object needs (6.7.9p10) and an automatic one allows (6.2.6.1p6).
- **Effective types.**  A bit-field is no object (6.5p6), so `Mem.layouts`
  leaves bit-fields and unnamed members out, and a bit-field is no member
  of its unit's type for 6.5p7's aggregate bullet (§5.15).
- **Results.**  `crun` prints a bit-field member's value from its bits,
  sign-extended for a signed declared type (a plain `int` or `char` field
  is signed, as gcc and clang give on x86-64), and leaves out an unnamed
  member; the oracle harness leaves it out too.  The renderer prints a
  bit-field as `T n : w;` and an unnamed one as `T : w;`.
- **The lvalue.**  The elaborator turns `e.f` or `e->f` naming a bit-field
  into the core expression `CExpr.bitfield p f off shift width ty`, where
  it gives `*(member address)` for any other member: `p` points to the
  struct or union, the field's `width` bits start at bit `shift` of the
  byte `off` bytes in (`bitAt`), and `ty` is its declared type.  A
  bit-field has no address, so it is no `*` of one: a read of whole bytes
  at a type would read its neighbours' bits too.
- **Its type.**  `bitType` (`CSemantics/Eval.lean`) is the type a
  bit-field has in an expression, 6.3.1.1p2 as clang applies it to every
  integer type: below int's width `int`; at int's width `int` for a signed
  declared type and `unsigned int` otherwise; wider, which only a `long` or
  `long long` field can be, the declared type itself.  So `s.u - 8 < 0` is
  1 for `unsigned u : 3` and 0 for `unsigned u : 32`.  For a field wider
  than int gcc computes at the field's own width, so `x + 1` for
  `unsigned long long x : 40` at its largest value is 0 under gcc and
  2^40 under clang; this follows clang, as ADR 0023 settles a split
  (deviation table).  `typeOf` gives a bit-field member `bitType`, `const`
  when the struct or the member is, so a store to it is `AssignToConst`
  (6.5.16p2); `&` and `sizeof` of one stay `BitfieldOperand` (6.5.3.2p1,
  6.5.3.4p1).
- **The read.**  `evalExpr` checks `p` as a member address's is checked
  (the whole struct in a live block, and in detection mode 6.5p7 allows the
  struct's own type there), then loads the `(shift + width + 7) / 8` bytes
  the field lies in: a never-written byte among them gives an
  indeterminate value of `bitType`, which traps `.indetUse` where it is
  used, as any other does; otherwise the field's bits, sign-extended for a
  signed declared type (6.7.2.1p10).  Those bytes, where a stored
  pointer's, expose its object as any integer read of them does
  (`exposes`, §5.12).
- **The store.**  `p->f = e` is `storeBits` (`CSemantics/Step.lean`) and
  the `Step` constructors `assignBits` and `assignBitsTrap`, `=` only: `p`
  checked as the read checks it, then `e`'s value, 0 or 1 for `_Bool` by
  comparing with 0, any other value reduced modulo 2^width, so a value a
  signed field cannot hold wraps as gcc gives (6.3.1.3p3, in both modes);
  the field's bits replaced in its bytes, a never-written byte's other bits
  taken as 0 and an indeterminate value stored as 0 bits (deviation table),
  and the bytes stored whole, so a `const` object's block traps
  `.constWrite` and a literal's `.literalWrite`.  No effective type is
  recorded: a bit-field is no object (6.5p6).  The elaborator converts the
  right operand to the field's declared type, not its promoted one
  (6.5.16.1p2: `_Bool b : 1` set from `1L << 32` is 1), and an
  assignment's value is the field's after the store (6.5.16p3): the
  struct's address is kept in a temporary, the store made through it and
  the field read back.  `++`, `--` and compound assignment compute at the
  field's promoted type (6.3.1.1p2; `++E` is `E += 1`, 6.5.3.1p2) and store
  the result as `=` does, so the store wraps at the width, but the
  operation itself can overflow: `++` on `unsigned u : 31` at 2^31 - 1 is
  an `int` overflow, `.signedOverflow` in detection mode, where gcc's and
  clang's undefined behavior sanitizers report `s.u += 1` and not `s.u++`
  (deviation table).
- **Unsequenced accesses.**  A check's locations are in bits (§5.6): a
  byte range is 8 times its address and size, a bit-field its own bits, so
  two bit-fields of one byte are two objects and `(s.a = k) + (s.b = k)` is
  defined, as C makes it (6.5p2).

Tests: `runBitfields` (`tests/GoldenTests.lean`) runs
`tests/locations/bitfields.c`, sixteen cases each returning a size, an
alignment, an offset after bit-fields or the bits a list or designated
list set from its argument, read through `unsigned char *` with every bit
no named member holds masked off: adjacent fields sharing a unit, a field
that would straddle moved to the next unit, `int : 0`, an unnamed field
padding, a `char` member before an `int` field, `_Bool`, `char`, `short`,
`long long` and enum fields, a union of bit-fields, a static struct, a
list passing over an unnamed field, a nested list and a value too wide for
its field wrapping; then seventeen cases reading and storing fields: a read
after a list, stores read back, `s.u - 8 < 0` for a 3-bit and a 32-bit
unsigned field, a signed field wrapping, a `_Bool` field from a wide
value, compound assignments, `++` and `--` wrapping at the width and their
values, an assignment's value, two fields of one byte stored in one
expression, a field through a pointer, of an array element, of a struct a
call returns and of a const struct, `unsigned long long x : 40` at its
largest value plus 1 (clang's value; gcc's is 0), and a pointer's bytes
read through a bit-field of a union, `unsigned long a : 64` cast back to
`int *` and `lo = lo` on an 8-bit field before a read through the
pointer, so the read exposes the pointer's block and the pointer rebuilt
from it reads the object (TS 6010 4.2.5) — each against gcc and clang at
-O0 and -O2 and unchanged in detection mode, the elaborated render
compiled by gcc; then the undefined cases, each trapping on its line in both modes:
a field no store reached read as a condition (`.indetUse`), a store
through a pointer casting a const struct's `const` away (`.constWrite`)
and one field stored twice unordered (`.unsequenced`); and `++` on
`unsigned u : 31` at 2^31 - 1, `.signedOverflow` in detection mode and 0
in defined mode.  It checks that a store elaborates to a `.bitfield`
target and a cast to the declared type, and rejects each width C forbids,
a struct with no named member, `&s.b`, `sizeof s.b` and `int *q = &s.b;`,
each for its reason, and a store and `++` to a `const int a : 3` member,
`AssignToConst`.  `oracleCases` adds 20 programs over `_Bool`, `int`,
`signed int` and `unsigned int` fields, the only ones `-pedantic-errors`
takes: 6 accepted size and alignment assertions and 6 rejected, then 5
accepted reads and stores (`s.b = k`, `s.b++`, `s.b += k`, `p->b = k` and
a field read in a condition) and 3 rejected (`&s.b`, `sizeof s.b`, `s.b`
passed for an `int *`).  `tests/test_frontend.py::test_bitfields` and
`::test_bitfield_rejects`, `tests/test_oracle.py::test_struct_view_bitfields`,
and the type fixture `tests/types/bitfields.c`, round-tripped and rendered
under gcc and clang.

A struct or union may be packed by `#pragma pack`, which gcc and clang
honor alike on x86-64 (C leaves a pragma to the implementation, 6.10.6):

- **The pragmas.**  `gcc -E` leaves a `#pragma` line in its output, and
  makes `_Pragma("...")` one (§5.19).  The front end reads a pragma
  `pack(N)`, `pack()`, `pack(push)`, `pack(push, N)` or `pack(pop)` and
  rejects any other (`RejectUnsupported(Pragma)`).  At file scope it keeps the value
  in effect and a stack: `pack(N)` sets it, `pack()` clears it, `push`
  saves it and sets N if given, `pop` restores it.  N other than 1, 2, 4, 8
  and 16 is `RejectUnsupported(pragma pack N)`, a pop with nothing pushed
  `RejectUnsupported(pragma pack pop without push)` (gcc and clang warn),
  and a pragma in a function or a member list
  `RejectUnsupported(pragma here)`.  A definition made while a value is in
  effect carries it as `"pack"`, which the importer reads into
  `CStructDef.pack` (one of the five values).
- **Placement.**  Under a pack value N, `place` aligns each member to the
  smaller of N and its type's alignment, so the struct is aligned to at
  most N, and a bit-field takes the next bits after the last one used,
  straddling a unit of its type or not, as gcc and clang lay it out (both
  drop the no-straddle rule under any pack value, 8 and 16 too); a width of
  0 still moves to the next multiple of its type's whole alignment, and a
  named bit-field counts toward the struct's alignment at the smaller of N
  and its type's.  A struct of such a type inside an unpacked one is placed
  at its own alignment.
- **Reads and writes.**  A packed member is read and written as its bytes:
  a load or store checks no alignment, so a misaligned `int` member reads,
  stores and increments as gcc and clang give, and a copy or a struct
  passed by value copies its bytes.
- **Its address.**  `&e` for a member of a struct whose pack value, or an
  enclosing member's struct's, is below the member type's alignment
  elaborates to `(T *)` of the member's address, so in detection mode a
  `&` whose address is not aligned for T traps `.misaligned` there, as a
  pointer cast does (6.3.2.3p7); defined mode keeps the pointer and reads
  its bytes (deviation table).  The renderer prints a packed definition
  between `#pragma pack(push, N)` and `#pragma pack(pop)`.

Tests: `runPacked` (`tests/GoldenTests.lean`) runs
`tests/locations/packed.c`, eleven cases: sizes, alignments and offsets
read through `unsigned char *` under `pack(1)`, `pack(2)` and `pack(4)`,
push and pop nested, a packed struct inside an unpacked one and an array
of packed structs, a misaligned `int` member read, stored and incremented,
a copy and a struct passed by value, bit-fields under `pack(1)` and
`pack(2)` with one that would straddle an `int` unit, and `pack()`
resetting — each against gcc and clang at -O0 and -O2 and unchanged in
detection mode — and last a misaligned member's address read through,
the compilers' value in defined mode and `.misaligned` on its line in
detection mode; the elaborated render compiled by gcc.  `oracleCases` adds
3 accepted size and alignment assertions, under `pack(1)`, `pack(2)` and
`pack(push, 1)` with `pack(pop)`, each with a packed struct inside an
unpacked one, and the same 3 with the unpacked sizes rejected; none takes
a packed member's address.  gcc and clang accept such an `&` under
`-Werror` (`-Waddress-of-packed-member` fires for `__attribute__((packed))`
only), and their sanitizers report only an access through it, so an input
that takes the address and accesses nothing through it is DEFINED to the
oracle and traps `.misaligned` here in detection mode (deviation table).
`tests/test_frontend.py::test_pragma_pack` and
`::test_pragma_pack_rejects`, and the type fixture `tests/types/packed.c`,
round-tripped and rendered under gcc and clang.

The last member of a struct may be a flexible array member, `T a[];`
(C11 6.7.2.1p18):

- **The front end.**  It emits the last member `T a[];` of a struct with
  another named member as `{"name": "a", "type": T, "flex": true}`, the
  element's type, and rejects one that is not last
  (`RejectUnsupported(flexible array member not last)`), one in a union
  (`RejectUnsupported(flexible array member in a union)`) and one with no
  other named member, an unnamed bit-field not counting
  (`RejectUnsupported(flexible array member alone)`), p3 and p18.
- **The importer.**  It accepts `"flex"` only on the last member of a
  struct with another named member, named and no bit-field, its element
  complete; the member's type is `.array T 0`, the one array of length 0
  once every array of unknown size is given its initializer's length, and
  `CStructDef.flex` is set.  `layoutOf` needs no case of its own: the
  member's size is 0 and its alignment T's, so it sits at the next offset
  T's alignment allows and `sizeof` leaves the array out, with the padding
  the ABI puts after it (`{long n; char c; int a[];}` is 16 bytes, `a` at
  12), as gcc and clang give.
- **The member.**  The elaborator gives `e->a` or `e.a` as `.field p a off
  (.array T 0)`, which `typeOf` and `evalExpr` take as its first element's
  address, a `T *`, where any other array member is `*` of its address.  So
  `p->a[i]` is the pointer subscript, bounded by the block the struct lies
  in (`ptrAdd`'s D8 check and the access's range), not by a length: an
  allocation of `sizeof(struct S) + n * sizeof(T)` bytes has room for n
  elements, and `realloc` grows it.  A declared object of the type has no
  room past its size, so an element there traps `.oobDeref` as any access
  past a block does, while one inside the padding after the member's
  offset is defined (p18: the array is the longest that fits the object).
  A copy or a struct passed by value copies `sizeof` bytes, so it leaves
  the array out.  The renderer prints the member as `T a[];` and the
  expression as `p->a`.
- **Effective types.**  `subTypesAt` takes a member `.array T 0` as
  covering every offset from its own, its element at the distance reduced
  modulo T's size, so in detection mode an element covered by a struct's
  effective type (a declared object's padding, a copied struct's bytes) is
  one of its subobjects.
- **Rejected uses.**  `sizeof p->a` and `&p->a` are `IncompleteType`
  (6.5.3.4p1; a pointer to an array of unknown length has no `CType`); a
  list item that reaches the array, positionally or by a designator, is
  `BadInitializer "initialization of a flexible array member"` (a gcc
  extension); and `validate` rejects such a struct, or a union holding one
  at any depth, as an array's element or a struct member's type
  (`FlexibleMember`, p3), over every member, static, parameter, result,
  declared, cast and compound literal type.  A union may hold one, as C
  allows.
- **Results.**  `crun` and the oracle harness leave a flexible array
  member out of a struct result.

Tests: `runFlex` (`tests/GoldenTests.lean`) runs `tests/locations/flex.c`,
seven defined cases: `sizeof`, the member's offset through `unsigned char *`
and `_Alignof` for `{int n; char a[];}`, `{char c; int a[];}` and `{long n;
char c; int a[];}`; an allocation with room for 5 elements filled and summed
through `p->a[i]`; a copy leaving the array out; `realloc` growing one; an
element in a declared object's padding after the member's offset — each in
both modes and against gcc and clang at -O0 and -O2; then two undefined
cases, `.oobDeref` on its line in both modes: an element past an allocation
and one past a declared object's block.  The elaborated render is compiled
by gcc, and nine programs are rejected, each for its reason: `sizeof p->a`,
`&p->a`, an array of the struct at file scope and in a block, the struct as
a member, a union holding it as a member, and three lists setting the
array.  `oracleCases` adds the three shapes' `sizeof` and `_Alignof`
assertions and an allocation's `p->a[3] = 1` accepted, and the same
assertions counting one element, `sizeof p->a`, a flexible array member not
last, alone or in a union, an array of the struct and a list setting the
array rejected.  `tests/test_frontend.py::test_flexible_member` and
`::test_flexible_rejects`, `tests/test_oracle.py::test_struct_view_flex`,
and the type fixture `tests/types/flex.c`, round-tripped and rendered under
gcc and clang.

Across the three, the type fixtures `tests/types/bitfields.c`, `packed.c`
and `flex.c` are round-tripped (`runTypeFixtureTests`) and their renders
compiled by gcc and clang (`runRenderCheck`); `runBitfields`, `runPacked`
and `runFlex` compile each location fixture's elaborated render by gcc;
and `oracleCases`' layout groups, for bit-fields, `#pragma pack` and
flexible array members, are accepted and rejected as gcc and clang accept
and reject them under `-pedantic-errors`.  Corpus: `bitfield_flags`, the
status word a driver or a protocol decoder keeps, one-bit flags, small
counters, a signed delta and level, an unnamed pad and a zero-width field
closing the first unit, updated by ors, increments and compound
assignments that wrap at the fields' widths and copied whole, on 125
inputs; `packed_records`, fixed records under `#pragma pack(push, 1)`,
an array of them filled through `->` and summed member by member and
byte by byte through `unsigned char *`, with the `sizeof` of the record
and of its unpacked twin, no packed member's address taken, on 125
inputs; and `flex_buffer`, a length-prefixed buffer allocated for its
length, filled, hashed and freed, which at the top of its sampling domain
reads one element past the allocation, `heap-buffer-overflow` to the
sanitizer builds and `.oobDeref` to detection mode on 14 of its 101
inputs — each at zero divergence against the five builds.  The corpus's
bit-fields are of the four types p5 names, the only ones
`-pedantic-errors` takes; `char`, `short`, `long long` and enum fields
are checked by `tests/locations/bitfields.c` alone.  ADR
`0032-layout.md`.

**Not yet supported**: assigning a pointer to a `_Bool` bit-field, which
C allows (6.5.16.1p1) and the type checker rejects, since it checks the
assignment at the field's promoted type, `int`.  `__attribute__((packed))`,
which the parser does not read (`RejectUnsupported(ParseError)`).  A
`#pragma pack` in a function or a member list
(`RejectUnsupported(pragma here)`).  A
packed array member's decay is not checked: `s.a` for `int a[2]` at a
misaligned offset gives an `int *` unchecked, and a load through it is not
checked either, which the undefined behavior sanitizer reports.  A
later conversion of it to another pointer type, a `const`-adding one at a
call, an assignment or a return too (`first(s.a)` for a `const int *`
parameter), is a cast and traps `.misaligned` in detection mode, as any
cast does, where the sanitizers report nothing without an access.
`&p->a` for a flexible array member, which C allows, since no `CType` is
a pointer to an array of unknown length.  A bit-field of a declared type
other than `_Bool`, `int`, `signed int` and `unsigned int` is laid out,
read and stored as gcc and clang give, but no corpus program has one, so
the fixtures are its only check.

## 5.18 Jumps

A label names a position in its function (C11 6.8.1), with function scope
(6.2.1p3) and a name space of its own (6.2.3), and `goto` jumps to it
(6.8.6.1); `continue` is a goto (6.8.6.2p2).  The jump is a step of the
core, not a rewrite of the control flow, so the blocks of the source stay
the blocks of the run and the lifetimes are the ones 6.2.4p6 gives.

- **The front end.**  A labeled statement is its marker, `{"kind":
  "label", "name": l}`, then its statement in the same list; `goto l` is
  `{"kind": "goto", "label": l}` and `continue` `{"kind": "continue"}`.
  The null statement (6.8.3) emits nothing, so `out: ;` is the marker
  alone and `for (...) ;` has an empty body.  A label on a declaration
  (`RejectUnsupported(label on a declaration)`) and at the end of a block
  (`RejectUnsupported(label at the end of a block)`) are rejected, since
  C11's labeled statement labels a statement (6.8.1); gcc's computed goto
  and labels as values do not parse (`RejectUnsupported(ParseError)`).
- **Validation.**  `validate` rejects the three constraint violations: a
  label name twice in a function (`DuplicateLabel`, 6.8.1p3), a goto to a
  label its function does not have (`UnknownLabel`, 6.8.6.1p1), and a
  `continue` in no loop body, a switch not counting (`ContinueOutsideLoop`,
  6.8.6.2p1), each at its line, a repeated label at its second occurrence.
  A label may share its name with a variable.
- **The elaborator.**  A `continue` becomes `goto` to a fresh label after
  its innermost loop's body: in a `while`, at the body's end; in a `for`,
  before the step; in a `do`, before the test.  The label is added only to
  a loop whose body has a `continue`, and the switch lowering's one-pass
  `while (1)` is not a loop to it, so a `continue` in a switch reaches the
  switch's loop.  Every label a goto names is kept through the `for`, `do`
  and `switch` lowerings.  In case i of a lowered switch such a label is
  followed by `k = i`, for that switch's selector and every enclosing
  switch's, so a jump into a case, from outside the switch or from another
  case, runs the later cases as a fall-through does (the `k <= i` guards,
  §1).  A block or a lowered switch holding such a label stays a block,
  where another without a memory object is spliced into its list, so a
  jump into it enters it: a jump into a switch body binds the scrutinee's
  `t`, the selector `k` and the hoisted scalars with no value, and the
  label's `k = i` then sets `k`.  A label no goto names is dropped, as gcc's `-Wunused-label`
  would fail the render under `-Werror`.  Last, `elabFuncs` numbers the
  function's gotos 0, 1, ... in statement order (`numL`): `CStmt.goto l n`.
- **The search.**  `pathTo p ss` is the position of the first statement
  `p` holds of in a statement list: at each level the index of the
  statement holding it and whether through an `if`'s else arm, through
  `block`, `whl` and both arms of `ite`, a `codeLoc` adding no level.
  `jump c l n k` takes the running function's body (`curFn`: the head call
  frame's callee, else `Config.entry`) and finds two paths in it, `pl` to
  `label l` and `pg` to `goto l n`.  The number is what makes `pg` the
  goto's own position: two `goto l` with the same statements after them
  leave the same continuation, and so would be one position to a search
  over the continuation.  The paths' common prefix, d levels, is what
  encloses both ends.
- **What each block becomes.**  Of the scope frames of `k`, the outer ones
  belonging to the blocks among the first d levels are kept, with their
  objects' addresses and values; the inner ones are the blocks the jump
  leaves, freed (`freeAll`) as `brk` frees them.  Each block on the
  label's path from level d on is one the jump enters: its objects are
  allocated (`allocObjs`), their bytes indeterminate, and no initializer
  the jump passes runs (6.8p3).  An allocation the 16 MiB limit refuses
  ends the run `outOfMemory`, as a block's entry does.
- **The passed declarations.**  At every level deeper than d, the lists
  the jump enters, new instances, each scalar declaration before the
  label's position is bound with no value.  At level d, a list both ends
  share, a declaration strictly between the goto's statement and the
  label's, when the goto is before it, keeps its scalar's binding, since
  execution may have reached it in this instance after a backward jump and
  C keeps that value (6.2.4p6); a scalar not bound yet is bound with no
  value.  A `const` memory object whose declaration the jump passes, at
  level d or in a list it enters, is made read-only as its declaration
  would leave it, so a store through a pointer casting `const` away traps
  `constWrite`.  Levels above d hold no passed declaration.  A read of a scalar
  with no value is the `uninitRead` trap, never `unboundVar` and never
  stuck.  A backward jump at level d binds nothing: execution reaches
  those declarations again, and each binds its scalar as its step does, to
  its initializer's value or to none (6.2.4p6), but a scalar declared
  directly in a switch body: the lowering hoists its declaration ahead of
  the dispatch and leaves in its place only its initializer, as an
  assignment, so one without an initializer, reached again, keeps its
  value (deviation table).  A forward jump at level d
  in a list entered anew since the scalar was last set, the next pass of a
  loop body, keeps the earlier pass's value where C makes it indeterminate
  (deviation table).
- **The frames.**  `kontAt` builds the continuation a run that reached the
  label would have, down the label's path from `.stop`: a block's level
  pushes a scope frame with its blocks (the kept ones, outermost first,
  then the new ones), a loop's level a loop frame at the location of the
  nearest `codeLoc` above it, so a loop entered by a jump tests its
  condition at the end of its body, an `if`'s level the statements after
  it; the last level is the list from the label on.  `Step`'s `gotoJump`
  and `gotoHalt` take `jump`'s result, as `step?` does, so the two share
  it as they share `evalExpr`; `labelSkip` steps past a label.
- **`initObj`'s reset.**  A memory object's declaration without an
  initializer sets its bytes indeterminate (`setUndef`), as `alloc` gave
  them, so an object reached again after a backward jump is indeterminate
  again, and one with an initializer stores it again.  On a first arrival
  the bytes are already indeterminate, so a program with no jump runs as
  before.
- **`unknownLabel`.**  A label or goto the search does not find, or a path
  `kontAt` cannot follow, traps `unknownLabel l`, a trap of no J.2 entry
  (§5.5).  `validate` rejects a goto to a label its function does not
  have, and the elaborator keeps every label a goto names and numbers
  every goto, so no validated program reaches it.

Tests: `runLabelChecks` (`tests/GoldenTests.lean`) reads labels, a goto, a
`continue` and null statements from the front end and checks the three
rejections, each for its reason on its line.  `runGotoSteps` runs jumps
forward over a declaration with and without an initializer, back in a
retry, out of two loops (and a pointer into the block left, `deadDeref`),
into a loop body, into a block past an array's initializer (`indetUse`),
into a block and into a loop body past a scalar's initializer
(`uninitRead`), back over an object with and without an initializer, within a block that
keeps its object's address and value, and from an `if`'s then arm into its
else arm, each in both modes, and steps a body without the label to
`unknownLabel`.  `runJumpElab` checks the elaboration of `continue` in a
`for`, a `while`, a `do`, a switch and nested loops, of labels in a `for`,
a `do` and a switch's cases (with `k` set, a jump in from before the switch
and from a later case), an unused label, a labeled block and the gotos'
numbering, runs each against C's values in both modes, and compiles each
render.  `runGoto` runs `tests/locations/goto.c`: f(0) to f(14), the
jumps C defines (a cleanup ladder, leaving nested loops, a retry, a state
machine, `continue` in each loop and in a switch, jumps into a loop, into a
case and back to an earlier one, back over declarations, a block enclosing
both ends, an else arm, null statements) and f(21) and f(22), a forward
jump past a scalar declaration and an object's that the block instance
already reached, keeping their values, each at gcc's and clang's value at
`-O0` and `-O2` in both modes; f(15) to f(20), the ones it leaves
undefined, each trapping on its line in both modes (`uninitRead`,
`deadDeref`, `deadPtrUse`, and `indetUse` three times), and f(24), a jump
into a switch body entered again past a case's initializer
(`uninitRead`); f(23) and f(25), the deviation table's missed reports,
the earlier pass's value and the value a backward jump in a case keeps
pinned; and its
render, compiled by gcc.  Corpus: `goto_cleanup`, a constructor's error path
freeing in reverse what it acquired; `goto_nested`, a search leaving two
loops by one goto and resuming a row scan by a jump into it; `goto_retry`,
a retry loop and a jump back over a declaration with an initializer;
`goto_states`, a scanner whose states are labels; `continue_forms`, the
four `continue`s, the last through a switch; and `goto_scope`, a pointer
kept across four jumps out of a block (backward, forward, out of a loop
body, to an enclosing block), read through on 48 of its inputs before the
block is entered again: the sanitizer builds report
`stack-use-after-scope` there (`bench/baseline/goto_scope.ub.txt`), and
`runDetectOracle` checks that detection mode traps `deadDeref` or
`deadPtrUse` on each and on no other.  Each is at zero divergence against
the five builds.  ADR `0033-goto.md`.

**Not yet supported**: a label on a declaration or at the end of a block,
which C23 allows; a computed goto.

## 5.19 Linkage

ADR `0034-linkage.md`.  A program may declare a function before it defines
it, keep a helper `static`, include its own headers, and come in several
translation units, which the front end links by name into one program
(C11 5.1.1.1, 6.2.2).  Lean receives one `CProgram`, as before.

- **Declarations.**  A prototype at file or block scope declares a
  function (6.7.6.3), and a call may come before the definition; parameter
  names may differ from the definition's or be missing (p1).  A
  definition carries every other declaration's type, in every unit, in
  source order (`CFunc.redecls`, the document's `redecls`), each parameter
  unqualified and an array parameter a pointer (p7, p15), and `validate`
  rejects one not compatible with it (`ConflictingTypes`, 6.7p4, 6.2.7p2).
  A block-scope declaration hides an outer local of its name to the end of
  the block (6.2.1p4), and the call by the name calls the function.  A
  declaration alone emits nothing; a function declared but defined in no
  unit is accepted until it is used, and a use is rejected as an
  undeclared name's is: a call `UnknownFunction`, a designator
  `UnboundVar` (6.9p5).  A function of internal linkage its unit does not
  define is rejected by the front end at each use, a call or a designator,
  named as the source names it, though it is renamed apart from another
  unit's (`RejectUnsupported(h not defined here)`, 6.9p3); a use in
  `sizeof`'s operand, which 6.9p3 allows, is rejected too (not
  supported).  Calls are checked and converted against the
  definition's type, and no composite type (6.2.7p3) is built: every
  declaration is compatible with the definition, so a conversion to its
  parameter type gives the value a conversion to the composite's would.
  The allocation functions keep §5.15's rule.
- **Storage classes and linkage.**  A function declared `static` has
  internal linkage (6.2.2p3); one with no storage class or `extern` has
  external linkage (p5), or, with an earlier declaration visible, that
  declaration's (p4).  A block-scope function declaration takes `extern`
  or nothing (6.7.1p7).  `inline` is accepted on a function of internal
  linkage, a `static inline` function among them, which is a static
  function.
- **Rejected.**  The front end rejects, each at its declaration: one name
  with both linkages in a unit (`linkage of g changes`, 6.2.2p7); one name
  for a function and an object (`g declared as an object`, 6.7p3), in
  either order and in a block too; another storage class on a function,
  `static` in a block among them (`storage static on g`); `inline` on a
  function of external linkage, plain `inline` and `extern inline`
  (`inline function`), whose inline definitions (6.7.4p7) are not
  modelled; and an identifier list, in a definition or a declaration
  (`identifier list`, 6.9.1p13, 6.11.7).  A definition of one function
  twice in one unit is `validate`'s `DuplicateFunction`.
- **Declarations without a prototype.**  `int g();` declares `g` with no
  information on its parameters (6.7.6.3p14), and is accepted.  Its result
  type goes to the definition (`CFunc.npRets`, `np_rets`); `validate`
  rejects a definition whose result is not compatible with it, or one
  with a parameter the default argument promotions change, a `char`, a
  `short` or a `float` (`ConflictingTypes`, 6.7.6.3p15).  A definition `T g() {...}` has
  no parameters, and is a declaration without a prototype (6.9.1p7).  The
  front end marks a direct call `"noproto": true` when the declaration of
  the callee visible at it has no prototype, its composite type with the
  declarations visible before it included (6.2.7p3): a block's declaration
  takes the prototype of the prior declaration visible where it is made,
  but none past an object of its name hiding that one, since a composite
  is formed only with a visible prior declaration (6.2.7p4); the importer
  reads it as the surface
  `CExpr.callNp`.  A direct call with no declaration of the callee
  visible, the definition later in the unit or only in another unit, or a
  block's declaration out of scope, is rejected (`RejectUnsupported(g
  undeclared)`, 6.5.1p2), as gcc rejects it at `-std=c11`, and so is a
  designator used as a value (`int (*p)(int) = g;`, `(*g)(k)`) with none
  visible; the allocation functions keep §5.15's rule.
- **The mismatch traps.**  A call through such a declaration passes its
  arguments with the default argument promotions (6.5.2.2p6): an integer
  type's promotion, a `float` a `double`, an array or function decayed
  (`argPromote`).  The
  elaborator compares them with the definition's parameters before the
  run (`matchNp`): a call that matches in number and in every type is a
  `call`, its arguments converted as through the prototype, which changes
  no value; any other is lowered to the core statement `badCall f byCount
  args` (§1).  Its step evaluates the arguments left to right by
  `evalDet`, as a call's are, and halts with an argument's own trap if one
  traps, else with `argCount f` (J.2 entry 38) when the number differs or
  `argType f` (entry 39) when a type does (§2, §5.5).  The behavior is
  undefined only when the call runs, so a program with a mismatched call on
  a path its input does not take runs as gcc's and clang's builds do.  gcc
  does not warn of a mismatch across units, and none of the oracle's five
  builds checks it, so the traps are the fixture's alone.
- **Preprocessing.**  The front end runs the oracle's pinned gcc as the
  preprocessor on each unit, `gcc -E -std=c11 -nostdinc [-I <dir>]...
  -isystem frontend/include <the unit>` (`VERSIONS.md`), with
  `LC_ALL=C` so its messages are matched in English, and parses its
  output.  `#include "x.h"` of the program's own headers, `#define`,
  conditionals and include guards work; a trigraph is gcc's (§5.10);
  `#pragma pack` survives as a pragma line, `_Pragma` too (§5.17).  A
  quote include is searched for first in the including file's own
  directory, as the native builds search, so a nested header's `"t.h"`
  that only the unit's directory holds is not found, by gcc and clang
  either.  Each `-I <dir>` given to `c_to_json.py` before its units, or
  to `crun` among its options, is searched next, for quote and `<name>`
  includes alike, before the repo's headers, as a native build given
  `-I` searches it; the library's own units in `frontend/lib` get none.
  `#include <name>` reads the repo's own header of that name (§5.20); one
  the repo has none of is rejected (`RejectUnsupported(include <name>)`)
  at gcc's location; any other failure of gcc is
  `RejectUnsupported(preprocessor: <gcc's message>)`, at gcc's location or,
  when it gives none, at the unit's path.  A rejection inside a header is
  located in the header.
- **Locations.**  Line markers give each location its file and line, so a
  trap or a rejection in a header names the header (§8).  Columns are the
  source's, a tab one column.  gcc's output keeps each source line's
  tokens on a line of their own, padded to the first token's column, but
  turns a comment and every run of white space into one space and
  expands macros; so the front end maps each column of a line gcc changed
  back: the tokens are matched in order against the source line from that
  first column, a token of a macro's expansion takes the column of the
  macro's name, and tokens of an invocation an earlier line began are
  skipped.  On a line it cannot match (a trigraph, a token a splice
  divides), a column is that of the line's first token.  Where the front
  end reads text by a coordinate (a string
  literal's pieces, §5.10, and a designator's `.`), it reads the
  preprocessed text pycparser parsed.  A line gcc splits, around a macro
  of a header under `-isystem` or after the last `#include`, is one line
  in pieces.  gcc pads each near its column, but the pieces after a
  header's macro that is another macro's argument (`ROW("top", INFINITY,
  "kg")`) near the outer macro's, before the end of the piece before.  So
  the front end pads such a piece on to that end before it parses, and no
  two pieces share a column: it reads the last piece starting at or before
  the coordinate's column, and maps its columns, less that padding.  A
  token of such a later piece it cannot match has the column of the
  piece's start as gcc gave it, beside the outer macro's name.  A line gcc's
  output holds twice otherwise, a header included twice without a guard,
  is rejected there (`RejectUnsupported(source line read twice)`).
- **Several units.**  The front end takes the program's files in order:
  for a corpus program `prog.c`, or `main.c` for a program-level one
  (§5.20), then its other `.c` files by name.  Each
  unit is preprocessed and parsed on its own, and the program's `file` is
  the first unit's.  A name with external linkage is one function or
  object in every unit; a name with internal linkage is its unit's own.
  The rejections, each at the later unit's declaration: a name that is a
  function in one unit and an object in another (`g declared as an
  object`, 6.2.2p2), two external definitions (`g defined twice`, 6.9p5), a
  tentative definition in each of two units counting as two (6.9.2p2, as
  gcc 10 and later link with `-fno-common`), and an external object an
  expression evaluates and no unit defines (`extern g not defined here`).
  Declarations of one external name in several units not compatible are
  `validate`'s `ConflictingTypes`, through the function's `redecls` or the
  object's (§5.8).
- **Naming.**  As §5.8 names statics: the first unit keeps its names; a
  later unit's internal name is renamed `name_k` when an earlier unit has
  it, and any unit's when another unit gives the name external linkage; an
  external object named like a declaration inside any unit's function gets
  one program-wide fresh name.  A program of one file exports as before,
  but for its own `static` function with a library function's name, renamed
  in any unit (§5.20).
  A name emitted in place of a source name (a renamed internal function or
  object, a hoisted block static, a renamed tag or enumeration constant, or
  a local renamed apart from another in its function) is `name_k`, no
  name any unit's source has; the document's `names` object maps each such
  name to its source name (`CProgram.names`), and is absent when nothing is
  renamed.  Front-end rejections, traps, and `validate`'s and the type
  checker's messages name the source's names: `crun` prints the result line
  and those messages with each quoted emitted name replaced by its source
  name (`srcNames`), so a trap in a renamed `h` reads `Trap.argType "h"`.
- **Tags and enumerations.**  Tags, typedefs and enumeration constants are
  per unit.  A struct, union or enumeration a later unit defines as an
  earlier one did, the same members, names and order and the same types
  after the renames so far (6.2.7p1), is the same tag, an anonymous one
  matched by its definition; any other is renamed `tag_k`, its enumeration
  constants with it.  The definitions are compared with typedef names read
  as the types they name, a length, width or value that is an integer
  literal by its value, and an enumeration by its constants' names and
  values, an implicit value the previous plus one (6.7.2.2p3), when each
  given value is an integer literal; any other constant expression is
  compared as spelled, so `int b[1 + 2]` and `int b[3]` make two tags (not
  supported).  The renaming repeats until nothing changes.
  Enumerations are compared before the structs whose members they are, and
  apart from them: a block's `enum T` and the file's `struct T` are two tags.
  A tag declared in a block (§5.3) has its `tag_k` before the units are
  merged, given by its place in its file, so a function in a header two
  units include has one name for its type in both, and the merge finds the
  definitions alike; where a macro makes them differ, the later one is
  renamed as any other, `names` still giving the source's tag.  A tag of a
  later unit defined as an earlier unit's of the same source tag, in a block
  or at file scope in either, is that type too, a pointer to itself read as
  one to it, so an access through the other's type is allowed (6.5p7).  An
  untagged type is matched the same way, first with the one declared at its
  place in its file, so a header's two alike are the same two in every unit.
  Two types of one unit are never one (6.7.2.3p5), so where a unit has two
  of one source tag, or two untagged, with the same members, the other
  unit's is one with only one of them, though C has it compatible with both
  (below).
  `compatible` compares tags by name, so a header's types shared by two
  units are compatible and two units' different `struct s` are not: an
  external object declared through each is `ConflictingTypes`.
- **Rendered C.**  The elaborated render is one file, since internal names
  are already unique.  It prints every function's prototype after the
  statics' `extern` declarations, so a forward call and a call between
  units compile, and `(void)` for an empty parameter list, in definitions
  too (clang with `-Werror` rejects a `()` definition after a `(void)`
  prototype).  A `badCall` renders as the call through a pointer to the
  function's type without a prototype, its value kept in the temporary
  that follows it, so gcc compiles the call the source made.  The front
  end reads `T (*)()` as a pointer to a function with no parameters, since
  the schema's function type always carries its parameters, so a render
  with a `badCall` compiles with gcc but cannot be read back, and
  translation validation does not cover a program with a mismatched call.
- **Behavior.**  The deviation table gains one row, the mismatched call
  through a declaration without a prototype: it is undefined (6.5.2.2p6)
  and traps `argCount` or `argType` in both modes, where no native build
  reports it.  A matching call gives the values the prototype's
  conversions give.

Tests: `runFnDecls` runs a call before the definition through a
prototype, mutual recursion, a block-scope prototype hiding a local,
static and static inline functions, and parameters named apart, in both
modes; rejects incompatible declarations, at file and block scope, as
`ConflictingTypes` and accepts a parameter's qualifier and an array
parameter's adjustment; rejects a call to and a designator of a function
never defined; and compiles both renders of a forward call.  `runNoProto`
runs `tests/locations/noproto.c`: f(0) to f(5), the calls C defines (an
`int`, a `char` promoted, none to a `()` definition, a prototype declared
after the first declaration, a block-scope declaration, a mismatch on a
path not taken), each at gcc's and clang's value at `-O0` and `-O2` in both
modes, clang's builds with `-Wno-deprecated-non-prototype` since its
`-Werror` rejects passing arguments through a declaration without a
prototype; f(6) to f(9), too many arguments, too few, a `long` and a
pointer for an `int`, trapping `argCount`, `argCount`, `argType` and
`argType` on their lines in both modes, and f(10) an argument's
`divByZero` first; the elaborated render, compiled by gcc; a matching call
elaborating to a call with its argument cast and a mismatched one to
`badCall`; the two definitions 6.7.6.3p15 refuses; and the `badCall` step.
`runLink` runs a program over two units and a header, each unit's static
helper and enumeration its own and an object one unit writes and the
other reads, in both modes; a trap in the header's function located in
the header; a tag spelled two compatible ways in two units as one type
(an enumerator's value given or implicit, a member through a typedef, a
length's radix and suffix); and rejects declarations incompatible across
units, through a function's type and a struct tag's, two definitions, a
call only another unit declares, and `int b[1 + 2]` against `int b[3]`;
and reads one unit's object through the other's block or file-scope `T`,
alike and allowed in both modes, or of other members and `aliasViolation`,
and where one unit has two alike, in either unit, the value and the false
`aliasViolation` of the list below; and calls and reads through a header's
two untagged structs alike, with one more alike in either unit or in a
third, at gcc's and clang's values in both modes, two of one unit still
`aliasViolation` and `NotAssignable` whatever an earlier unit has; and a
header's struct with a member of an untagged enumeration, and a block's
`enum T` beside a `struct T` where the other unit has either, at those values.
`oracleCases`
gains 12 programs against gcc and clang, 6 accepted (a forward call,
mutual recursion, a block-scope prototype, static and static inline
functions, `extern`, unnamed parameters) and 6 rejected (incompatible
declarations, both linkages, `static` in a block, an identifier list, and
the two definitions 6.7.6.3p15 refuses).
`tests/test_frontend.py::test_fn_decls`, `::test_fn_decl_rejects`,
`::test_noproto_decls`, `::test_trigraphs_as_gcc`, `::test_preprocess` (a
unit read as its hand-expanded text is, with a guarded header included
twice, macros, `#if`, a literal and a designator from macros, both pragma
forms and a trigraph directive), `::test_preprocess_rejects`,
`::test_link_units`, `::test_block_tags_alike` (the tags two units' types
are given), `::test_link_rejects` and `::test_link_source_names`
(the `names` object), and
`tests/test_oracle.py::test_harness_several_units`, the native harness
building a program of two units, and `::test_crun_source_names`, a trap
and a `validate` message in a renamed name printed by its source name.  Corpus: `fwd_decls`, one file's forward
declarations, mutual recursion through a prototype, a block-scope
prototype, a function declared with unnamed parameters and again as
`extern`, and static and static inline helpers; `link_module`, a hash
table module in its own unit behind a shared header, both units with an
internal `hash` and `probes`, and the module's version through a
declaration without a prototype, called with no arguments since clang's
`-Werror` builds reject passing any; and `link_state`, state shared through
`extern` declarations in a header and defined in the other unit, one by a
tentative definition, an internal `last` in each unit and the header's
macros and conditionals.  Each is at zero divergence against the five
builds, which compile every `.c` file of the program together.

**Not yet supported**: plain and `extern` inline functions of external
linkage; identifier lists; `#include <...>` of a standard header the
repo has none of (§5.20).  A pointer parameter's array length is judged by the
definition's type, where the composite type could take a length a later
declaration completes.  Two units with one file name in different
directories read their locations as one file's.  A tag's length, width or
enumeration value that is a constant expression other than an integer
literal is compared across units as spelled, so two compatible definitions
spelled apart are two types.  So are two units' block tags whose members
point to a type defined after them, as two structs that point to each other;
one read before a file-scope tag of its name that is another type; one
whose source tag some unit leaves incomplete; and, where one unit has two
block or file-scope types of one tag, or untagged, and the same members,
all but one of them.  Detection mode then gives
`aliasViolation` where one unit reads the other's object, which C allows
(6.2.7p1), and a function or object the units declare through two such
types is `ConflictingTypes`.  A function of internal linkage its unit does
not define, used in `sizeof`'s operand, which 6.9p3 allows, is rejected
(`h not defined here`).

---

## 5.20 Program entry and observable behavior

ADR `0035-program-entry.md`.  A program may be a whole command-line
program: it starts at `main` with its arguments as strings, reads stdin,
writes stdout and stderr through the repo's own `stdio.h`, and ends with
an exit status, by a return from `main`, its closing `}`, or `exit` from
any call depth (C11 5.1.2.2).

- **Observable behavior** (5.1.2.3p6).  The bytes written to stdout, the
  bytes written to stderr, each in order, and the exit status, compared as
  `status & 255`, the exit code a native run's parent sees.  `Config.io`
  (`IOState`, `CSemantics/Runtime.lean`) holds stdin's unread bytes and
  the two outputs, each newest byte first (`outRev`, `errRev`), so a read
  and a write take time in the bytes they move, not in those before;
  `IOState.out` and `IOState.err` are their reversals, the bytes in
  order.  A call of one of 7.21.7's functions the repo's
  `stdio.h` declares, of `fread` (7.21.8.1), or of `exit`, is a step (`ioCall`,
  `CSemantics/Step.lean`; `Step`'s `io` constructors, §2), as a call of an
  allocation function is (§5.15).
- **stdin.**  A byte string given when the run starts (`initConfig`'s
  `stdin`: a vector's `stdin` as UTF-8, or the bytes of `crun --stdin
  <file>`, none without it), consumed by reads: `getchar`, `getc`, `fgetc`,
  `fgets` and `fread` share one position, so a `getchar` after an `fgets`
  reads the byte after its line.
- **Buffering** is not modeled: output is recorded when the call writes
  it.  A buffer is observable only when a process ends without flushing
  it (a signal, `_exit`), which a program of the fragment reaches only
  through undefined behavior, whose output is never compared, or by `abort`,
  below; and stdout
  and stderr are compared apart, never their interleaving, which
  buffering changes.  So for a defined program that does not call `abort` the
  unbuffered trace is a native run's.
- **Entry** (5.1.2.2.1).  `main` is `int main(void)`, `int main()` or
  `int main(int argc, char *argv[])`, `char **argv`, a typedef name and a
  parameter's top-level `const` included; `validate` rejects any other
  function named `main`, `void main(void)`, `long main(void)`, one
  parameter, `char *b` or `const char **b` among them (`BadMain`).  For a
  `main` with parameters, `mainArgs` gives `argc` and the strings
  `./driver`, then the run's arguments as UTF-8, so `argv[0]` is
  `./driver` in every run, the semantics' and each native build's, run as
  `./driver` from its build directory.  `initConfig` places each string
  as a modifiable `char` array holding its bytes and a null, then the
  array of their addresses and a null pointer, `argv[argc]`, its array
  type its effective type (`placeStrings`, `CSemantics/Validate.lean`):
  ordinary blocks alive for the whole run, so a read past a string's null
  is `oobDeref` and a store into an argument or a swap of two pointers is
  defined (p2).
- **Termination.**  A return from the first call of `main` ends the run
  with its value as the status (5.1.2.2.3), the runner's `.done`, read by
  `exitStatus` (§4).  Reaching `main`'s closing `}` returns 0 from every
  call of `main` (5.1.2.2.3p1), a recursive one included: the elaborator
  ends `main`'s body with `return 0;` (`elabFuncs`), as gcc and clang do,
  so a recursive call's value is 0, not `noReturnValue`, and only the
  first call's return ends the run.
  `exit(status)` (7.22.4.4) evaluates its argument and halts with the
  outcome `exit`, the runner's `.exited status`, from any call depth,
  every caller's frame left unreturned: its own outcome, apart from a
  trap, fuel, the memory limit and validation failure.  The status is kept
  as given (`exit(300)` is 300, its exit code 44).  `EXIT_SUCCESS` is 0 and
  `EXIT_FAILURE` 1, as in glibc.  Blocks left allocated at `exit` are leak
  notes in detection mode, as at a return.  `atexit`, `_Exit` and
  `quick_exit` are not declared, so a call of one is the undeclared-name
  rejection.
  `abort()` (7.22.4.1) halts with a trap of its own, `aborted`, at the
  program's call, from any call depth and in both modes.  It is an abnormal
  end but a defined one, so it has no J.2 entry (§5.5), and it has no exit
  status: a native run dies by SIGABRT.  No handler of that signal exists,
  `signal.h` being rejected.  The trace keeps everything written before the
  call.  Whether `abort` flushes open streams is implementation-defined (p2),
  and the native library does not flush them, so a native run may show less
  on stdout, as much as its buffer still held; stderr is not buffered.
- **Standard headers.**  `frontend/include` holds `stdio.h`, `stdlib.h`,
  `string.h`, `stddef.h`, `limits.h`, `float.h`, `stdbool.h`, `stdint.h`, `errno.h`,
  `ctype.h`, `locale.h`, `iso646.h` and `math.h`, written for this repo
  (MIT), nothing copied from a C library, and the front end's preprocessor
  searches it with `-isystem frontend/include` (§5.19, §8).  Their types
  and macro values are glibc's on x86-64 (`size_t` `unsigned long`,
  `ptrdiff_t` and `intptr_t` `long`, `wchar_t` `int`, the fast 16-, 32-
  and 64-bit types `long` and `unsigned long`, `CHAR_MIN` -128,
  `MB_LEN_MAX` 16, `EOF` -1, `EXIT_FAILURE` 1).  `stdio.h` declares `FILE`
  as `typedef struct __file FILE`, `stdin`, `stdout` and `stderr` as
  `extern FILE *` objects, each also a macro naming itself (7.21.1p3
  lists them among the macros, so `#ifdef stdout` holds), `EOF`, `NULL`,
  `size_t`, 7.21.6's `fprintf`, `fscanf`, `printf`, `scanf`, `snprintf`,
  `sprintf` and `sscanf` (§5.21), 7.21.7's `fgetc`, `fgets`, `fputc`,
  `fputs`, `getc`, `getchar`, `putc`, `putchar` and `puts`, and
  7.21.8.1's `fread`; `stdlib.h`
  `NULL`, `size_t`, `EXIT_SUCCESS`, `EXIT_FAILURE`,
  7.22.3's four allocation functions and `exit`, so a program that
  declares the four itself with their prototypes stays valid (6.7p3),
  7.22.1's `atof`, `strtod`, `strtof`, `atoi`, `atol`, `atoll`, `strtol`,
  `strtoll`, `strtoul` and `strtoull`, and 7.22.6's `abs`, `labs`, `llabs`, `div`, `ldiv` and `lldiv` with
  `div_t`, `ldiv_t` and `lldiv_t` (§5.22); `string.h` `NULL`, `size_t`
  and 7.24's `memchr`, `memcmp`, `strchr`, `strcmp`, `strcspn`, `strlen`,
  `strncmp`, `strrchr`, `strspn` and `strstr` (§5.22); `errno.h` `errno`, `EDOM` 33,
  `ERANGE` 34 and `EILSEQ` 84 (§5.22); `ctype.h` 7.4's twelve classification
  functions, `tolower` and `toupper`, and `locale.h` `NULL`, `LC_CTYPE` 0,
  `LC_NUMERIC` 1, `LC_TIME` 2, `LC_COLLATE` 3, `LC_MONETARY` 4, `LC_ALL` 6
  and `setlocale` (§5.22);
  `stddef.h` `size_t`, `ptrdiff_t`, `wchar_t`, `NULL` and `offsetof`
  (7.19p3), a macro the front end reads itself: `{"kind": "offsetof",
  "type": T, "path": [{"field": f} | {"index": E}]}`, the designator's
  steps written as an initializer's designators, which the importer folds
  to the offset from the layout (`layoutOf`), an integer constant of type
  `unsigned long`, as `sizeof`'s, so it may be an array length or an
  assertion's; a member of a type not defined, a bit-field (undefined,
  p3), a member the type lacks, a negative index, or one past the array's
  end but as the last step (`&t.a[n]`, an address constant, 6.6p9) is
  rejected, and `offsetof` in a unit that does not include `stddef.h` is
  `RejectUnsupported(offsetof undeclared)`; `limits.h`
  5.2.4.2.1's macros; `float.h` 5.2.4.2.2's macros but `LDBL_`'s, with
  gcc's x86-64 values (§5.23); `math.h` 7.12's `HUGE_VAL`, `INFINITY`,
  `NAN`, `isnan`, `isinf`, `isfinite` and `signbit`, and its `fabs`,
  `pow`, `sqrt`, `ceil`, `floor`, `round`, `trunc`, `fmod` and `fma`,
  each but `pow` in its `float` form too, and `expf` (§5.23); `stdbool.h` `bool`, `true`, `false` and
  `__bool_true_false_are_defined`; `stdint.h` 7.20's exact-width,
  least-width, fast, pointer and greatest-width types with their limits,
  `PTRDIFF_MIN` to `WCHAR_MAX`, `SIG_ATOMIC_MIN`, `SIG_ATOMIC_MAX`,
  `WINT_MIN` and `WINT_MAX` (7.20.3 requires these limits though no repo
  header declares `sig_atomic_t` or `wint_t`), and the constant macros;
  `iso646.h` 7.9's eleven macros, `and` `&&`, `and_eq` `&=`, `bitand` `&`,
  `bitor` `|`, `compl` `~`, `not` `!`, `not_eq` `!=`, `or` `||`, `or_eq`
  `|=`, `xor` `^` and `xor_eq` `^=`, each read as the operator it
  expands to.
  `tests/oracle/std_headers.c` checks every value and type, that the
  streams, `offsetof` and the eleven are macros, and each of the eleven's
  expansion, spelled by `#`, and each `float.h` floating macro's and
  `math.h` constant's bits,
  read by `memcpy`, against glibc and gcc's and clang's own `iso646.h`
  and `float.h`.  Each declares
  only what the semantics provides, so a call of anything else is the
  undeclared-name rejection.  No function a header declares names a
  parameter, so a program's macro (`#define status 3`) cannot change a
  declaration.  A library function is reserved (7.1.3): one
  declared with another type is `RejectUnsupported(<name> not its <clause>
  prototype)`, a definition of one `RejectUnsupported(definition of
  <name>)`.  Without external linkage the name is reserved only where a
  header declaring it is included (7.1.3p1), so a `static` function of that
  name that a program defines, its first declaration in the unit `static`
  and no such header included before or after it, is the program's own, of
  any type: the front end emits it as `name_k` (§5.19), each use in the
  unit is of it, and another unit's use is the library's.  A `static`
  declaration with no definition is `RejectUnsupported(storage static on
  <name>)`, and a name beginning `__lib_` is always reserved.  A library
  function of no parameters declared with `()` and its prototype's
  result type is compatible with the prototype (6.7.6.3p15) and accepted
  (`int getchar();`), with `stdio.h` or without it, and its calls are
  checked and converted by the prototype; `()` for one with parameters is
  rejected, as clang's `-Werror` build rejects it.  A stream is the library's object: it keeps its name, a local
  of that name is renamed, another file-scope declaration of the name is
  `RejectUnsupported(<name> declared as an object)`, and a block-scope
  `extern` of it `RejectUnsupported(extern <name> in a block)`.  A store
  to a stream (`=`, a compound assignment, `++` or `--`) and `&` of one are
  `RejectUnsupported(store to a standard stream)`: glibc's `puts`,
  `putchar` and `getchar` follow the object's value, these steps write
  the fixed stream, and 7.21.1p3 does not require the names to be lvalues.
- **Streams.**  `initStatics` gives each stream the program names a
  read-only block of one byte, after every other static block, and stores
  its address in the stream's `FILE *` object; `Config.files` maps each
  such block to its stream, 0 stdin, 1 stdout, 2 stderr.  A program that
  names no stream starts as before.
- **Results.**  `putchar`, `fputc` and `putc` write `(unsigned char)c` and
  return it.  `puts` writes the string and a newline to stdout and returns
  its length plus one, at most `INT_MAX`, and `fputs` writes the string and
  returns 1, as glibc does.  A write to stdin returns `EOF` and writes
  nothing, but `fputs` of an empty string to it returns 1, as glibc's,
  which writes all of it.  `getchar`, `getc` and `fgetc` return stdin's next byte as
  `unsigned char` converted to `int`, or `EOF` at the end, and `EOF` on
  stdout or stderr.  `fgets(s, n, f)` reads at most `n - 1` bytes, through a
  newline, stores them and a null, and returns `s`; it returns a null
  pointer, storing nothing, when the end comes before any byte or `f` is
  stdout or stderr (7.21.7.2).  As glibc does, `n <= 0` returns a null
  pointer and `n == 1` stores the null alone.
  `fread(ptr, size, nmemb, f)` takes the stream first, as the other
  stream functions do, a bad one undefined (7.1.4p1), though glibc 2.43's
  `_IO_fread` returns 0 for a request of 0 before it touches the stream;
  then the request, the product `size * nmemb`, 0 only when a factor is
  0, and a product past the array, one of 2^64 or more included, traps
  (below), as no array holds the request (7.1.4p1, 7.21.8.1p2): a
  request of 0 returns 0,
  reading and storing nothing (7.21.8.1p3).  Otherwise it returns 0,
  reading nothing, when `f` is stdout or stderr, and on stdin stores the
  request's first bytes, or all stdin has, at `ptr` as `unsigned char`
  (p2) and drops them from stdin.  It returns `nmemb` when every byte was
  read and otherwise the bytes read divided by `size`: an element the end
  of stdin cuts is stored but not counted, as p3 leaves its value
  indeterminate and glibc stores the bytes it read, so its bytes are the
  ones a native run leaves.  The result is an `unsigned long`.
- **Undefined behavior.**  A stream argument that is not a pointer to one of
  the three streams' blocks at its own address, a null pointer included, is
  `.trapped .badStream` (7.1.4p1, J.2 108), checked before the rest of the
  call except `fputs`'s string, which glibc reads first.  A string is read
  byte by byte as `unsigned char` loads (7.24.1p3), so a null pointer is
  `nullDeref`, a string without a null in its block `oobDeref` and a
  never-written byte `indetUse`; `fgets` stores through the ordinary store,
  so a line past the array is `oobDeref`, and after the stream checks that
  `s` points at a byte of a live, modifiable array before anything
  returns, stored to or not (7.1.4p1): a null `s` is `nullDeref`, a dead
  one `deadDeref`, one past the array `oobDeref` and a literal
  `literalWrite`, at the end of stdin and with `n <= 0` too.  `fread`
  checks `ptr` the same way after the stream when the request is not 0,
  so on stdout too, and as an array of the whole request, as `memset`
  checks its destination, so a request past the array is `oobDeref`
  however few bytes stdin has, a product of 2^64 or more included, which
  is not reduced modulo 2^64; with a request of 0, a null `ptr` is `nullArg` in detection mode
  (7.1.4p1) and nothing in defined mode, as `memcmp`'s with a size of 0.
  These accesses are the library's through its pointer arguments
  (7.1.4p1), so in detection mode `puts`', `fputs`', `fgets`' and
  `fread`'s null pointer is
  `nullArg` (J.2 108) and their access past the array `arrayArg` (J.2
  109), by `argTrap` (`Step.lean`); defined mode keeps the access's own
  trap, and `deadDeref`, `indetUse` and `literalWrite` are the access's
  in both modes.
- **Trace.**  No trap writes output, so a trapped run's trace is the output
  before the trap.  `runObs` returns the trace of the configuration the run
  stops in (`Obs.io`), and `crun` prints stdout's and stderr's bytes before
  its result line.  `out_extends` (`Frame.lean`): no step removes output,
  each step's stdout and stderr extending the ones before it, so the
  trace of the configuration a run stops in is the run's.
  `files_unchanged`: no step changes `Config.files`, so a stream is the
  same block for the whole run.
- **`FILE` and incomplete struct types.**  A struct or union tag the
  program never defines (`struct opaque;`, or `FILE`'s `struct __file`) is
  an incomplete type (6.2.5p22, 6.7.2.3p8), read with size 0: a pointer to
  it may be declared, compared and passed, and an object, array element,
  member or parameter of it, a dereference, pointer arithmetic, an index
  and `sizeof` through a pointer to it are rejected (`IncompleteType`, or
  the importer's error for `sizeof` of the type itself, which it reads as
  a value).  `sizeof(FILE *)` is 8.
- **`crun`'s program mode.**  `lake exe crun <file.c|dir> main --outcome
  <file> [--fuel N] [--detect] [--stdin <file>] <argv>...` runs `main`:
  the options end at the first other token, which starts `argv[1]`, and a
  directory is its `main.c`, else its `prog.c`, then its other `.c` files
  in name order.  The program and the run are kept apart: `crun` writes
  the run's stdout bytes to its stdout and its stderr bytes to its
  stderr, nothing else, and exits with `status & 255` only when the
  program exited.  The outcome file, which the program cannot write,
  gets one JSON object: `"outcome": "exit"` with `status`, `rc` (`status
  & 255`), `steps` and any `order`, `leaks` and `wraps` notes; `"outcome":
  "abort"` with `loc`, `steps` and any `order`, for a run that `abort` ends,
  and never a trap's fields; a trap's or a
  limit's object, as `--report` writes it, for a run that ends otherwise,
  which exits 5 for a trap, `aborted` too, 6 for fuel, 7 for `stuck` and 8 for the
  memory limit; or `"outcome": "rejected"` with the message, for a
  program the front end or the pipeline rejects, exit code 1 to 4.  A
  program's `exit` can give each of those codes, so only the outcome file
  tells the run's outcome.  Without `--outcome` nothing runs, and
  `--steps` and `--report` are refused, as they would write to the
  program's streams (`docs/cli.md`).  Any other entry function runs as
  before; an `exit` there prints `EXIT <status>`.
- **Program-level corpus.**  A directory of `bench/corpus` holding
  `main.c`, with any other `.c` and `.h` files of its own, is a
  program-level program, beside the function-level `prog.c` ones, in the
  one list every gate reads; it may `#include <...>` the repo's headers.
  Its inputs are `vectors/*.json`, each an object with exactly `argv`, a
  list of strings from `argv[1]` on, and `stdin`, a string: inputs only,
  the expected outputs coming from its baseline.  `bench/gen_baselines.py`
  compiles its units together in each of the five builds, runs each as
  `./driver` on each vector, and classifies the vector as a
  function-level input is, over its exit code, stdout and stderr, a
  nonzero exit code a result: DEFINED when all five builds and a second
  plain-gcc run agree on all three.  Its baseline line is `<vector path
  from the repo root>\trc=<status & 255>;out=<stdout>;err=<stderr>`, a
  backslash written as two, and `;` and every byte outside 0x20-0x7e as
  `\x` and two lowercase hex digits, so one result has one spelling.
  `bench/baseline/oracle-env.json` is unchanged: the same builds and
  flags.  Every vector of a program is DEFINED, and the Lean runner must
  give every one's line: `lean_diff` with the entry `main` reads each
  vector, runs `main` on its `argv` and `stdin`, and prints the line
  (`encodeResult`), or the result line for a run with no status, or
  `UNSUPPORTED env` for a vector with `env`.
- **Translation validation.**  The elaborated render includes the real
  `stdio.h` when the program names a 7.21.6 or 7.21.7 function, `fread` or a stream
  and the real `stdlib.h` when it names an allocation function or `exit`,
  its own declaration of it too, prints none of
  the repo headers' declarations, and writes `FILE` for `struct __file`,
  so it compiles and links against glibc.  For a program-level program
  `scripts/translation_validate.sh` writes the render as `main.c`, with no
  header line, and runs each vector through `oracle/run_native.sh`.

Tests: `runStdDecls` reads the repo's headers and finds each 7.21.7 call
checked and converted by its prototype (`putchar`'s `char` argument cast
to `int`), the three streams numbered, and the render including the real
headers and not `__file`, compiled by gcc; it rejects an arity, an
argument type, and every use of `FILE` but through a pointer, and accepts
a pointer to a struct the program never defines.  `runIo` runs
`tests/locations/stdio.c`: f(0) to f(11) and f(18), each defined case,
fed its stdin, gives gcc's and clang's result, stdout and stderr at `-O0`
and `-O2`, in both modes, and so glibc's results for `puts`, `fputs`, a
write to stdin, an empty string to it and a read from stdout; f(12) to f(17), each undefined one, traps
on its line, `badStream` for a pointer that is not a stream and for a
null one, `nullDeref`, `oobDeref` twice and `indetUse` for a bad string or
a line past its array, with its output so far, the first three `nullArg`,
`arrayArg` and `arrayArg` in detection mode; f(19) to f(22), `fgets`
storing nothing into a null `s`, at the end of stdin and with `n == 0`, a
literal and one past an array, trap `nullDeref` twice, `literalWrite` and
`oobDeref`, in detection mode `nullArg` twice, `literalWrite` and
`arrayArg`.  f(23) to f(27), `fread`, against gcc and clang as the
defined cases above: the bytes read, a 4-byte element cut after two
bytes stored and not counted, a request of 0 by either factor, a read
from stdout, and one stdin position for `fread`, `fgets` and `getchar`;
f(28) to f(32) and f(34) to f(36), a request past the array with fewer
bytes on stdin, a null `ptr`, a byte past the array, a stream that is
not one, a literal, a request of `(size_t)-1`, one past 2^64 that wraps
to 2 and one of 2^64 that wraps to 0, trap `oobDeref`, `nullDeref`,
`oobDeref`, `badStream`, `literalWrite` and `oobDeref` three times, in
detection mode `arrayArg`, `nullArg`, `arrayArg`, `badStream`,
`literalWrite` and `arrayArg` three times; f(33), a null `ptr` with a request of 0, `nullArg` in
detection mode and 0 in defined mode, as glibc.
`runStdDecls` also renders a program that declares `exit`
itself and no allocation function, and compiles it, and reads `offsetof`
as a value, an array length and an assertion's, and rejects each
designator C or 7.19p3 rejects.  `runEntry` runs thirteen
programs (`exit` from a nested call, `exit(300)`, `EXIT_FAILURE`, a
return, the closing brace, `int main()`, `argv` read, written and swapped,
a block left at `exit`, a typedef'd `argv`, a literal on the line after
the headers, a usage message on a line with their macros, a recursive
call reaching the closing brace, negative characters written as
`unsigned char`), in both modes
and against gcc and clang at `-O0` and `-O2` run as `./driver`: one
stdout, stderr and `status & 255`; `argv[2][3]`, past a null, traps
`oobDeref`; five other forms of `main` are `BadMain`; two `putchar` calls
with no order between them and a call whose `fgets` or `fread` stores what
is read beside it are order notes (§5.7), calls on two streams none.  `runAbort` runs
eight programs (`abort` from `main`, from a nested call, in a loop, through a
pointer to it, after output on both streams, inside an operand, beside a block
left allocated, and behind a condition not taken) in both modes, the first
seven ending by `aborted` on the call's line with stderr kept and the last by
its return, and gcc's and clang's builds at `-O0` and `-O2`, which die by
SIGABRT with that stderr; an overflow before the call traps first in detection
mode; and it compiles the render of a program that declares `abort` itself.
`runPrograms` runs every DEFINED vector of
every program-level program in both modes and gives its baseline line,
with no trap and no leak in detection mode.  `tests/crun_test.sh` runs
`tests/locations/entry.c` and `tests/locations/main_mode.c` as `main`:
its stdout and stderr the program's bytes alone, its status 257 as exit
code 1, a status of 261 and a trap both exit code 5 and told apart by the
outcome file, an order note and a rejection in the outcome file, and
`--outcome` required, `--steps` and `--report` refused.  pytest:
`tests/test_frontend.py::test_std_headers`, `::test_std_header_rejects`,
`::test_exit_decl`, `::test_abort_decl`, `::test_lib_noproto_decl`, `int getchar();` accepted
and `long getchar();` and `int putchar();` rejected, `::test_headers_name_no_parameters`, no
header naming a parameter and a `status` macro before `stdlib.h`, `::test_split_lines`, the lines gcc splits under
`-isystem` read, around a header's macro in another macro's arguments too,
and a header included twice without a guard rejected, and
`::test_iso646`, a unit on all eleven of `iso646.h`'s macros exported as
the unit on their operators, and digraphs `RejectUnsupported(ParseError)`; `tests/test_oracle.py::test_program_classes`,
`::test_program_run` and `::test_run_native_program`, the classes and
the native runner on a program; `::test_header_macro_args_agree`, the
strings beside `INFINITY`, `NAN`, `INT_MAX`, `EDOM` and `isnan(1.0)` in a
macro's arguments, printed alike by gcc, clang and the semantics;
`::test_std_headers_agree`, which
compiles `tests/oracle/std_headers.c`, each macro's value, size and
signedness and each type's size and signedness in the six headers,
`iso646.h`'s eleven spelled and the values of its eight that are not
assignments, and
`offsetof` a macro and its value for members past padding, in an array,
one past it, in a nested struct and a union, and as an array length, with
gcc and clang against glibc's headers and runs it under the semantics
against the repo's, one stdout and exit code, the outcome an exit; and
`tests/test_corpus.py::test_program_vectors`, each vector `argv` and
`stdin` only and in exactly one baseline line.  Corpus, ten vectors each,
at zero divergence against the five builds: `arg_check`, argument checks
with a usage message on stderr and status 1; `line_filter`, a line filter
over stdin read a fixed-size chunk at a time; `exit_nested`, an
expression parser that exits from its recursion; and `status_wrap`, exit
statuses above 255, by return and by `exit`.  With formatted I/O (§5.21):
`table_fmt`, a column formatter on printf's flags and lengths, and
`num_reader`, a scanf loop over each integer conversion, ten vectors
each, and `line_parse`, a `fgets` and `sscanf` record parser, seven.
With the library (§5.22): `tokenize`, a word splitter on string.h's
search functions, eight; `num_parse`, a number checker on the strto and
ato families, `abs` and `div`, ten; `char_class`, a ctype census over
stdin, eight; and `buf_shift`, a line editor on the copying functions,
six DEFINED and two UB.  With `fread`: `byte_rows`, a dump of stdin in
rows of 8 bytes and, with `-w`, a sum of 4-byte words with a partial last
word, ten.  With `iso646.h`: `iso646_ops`, a permission-mask tool over
`argv` on all eleven of its macros, ten.  With floating input and output
(§5.21, §5.22): `float_table`, a column printer on printf's floating
conversions, `float_stats`, a summary of the numbers scanf reads, and
`float_calc`, a calculator over `strtod` and `strtof`, ten each.  With
`math.h` (§5.23): `float_roots`, a solver of quadratics read from stdin,
`float_round`, the ways to make a number whole and `fmod` side by side,
`float_powers`, a table of `pow`, `float_shade`, a colour converter on the
`float` functions, and `float_blur`, a row smoothed by weights from `expf`,
ten each.  `float_blur` calls `abort` when no weight is above 0, which no
vector reaches, since a vector that dies by a signal is RESOURCE.

**Not yet supported**: environment variables (`getenv` is not declared;
a vector with `env` is reported as not supported); `max_align_t`, which
glibc aligns to 16 by a `long double` member, where the fragment has no
type aligned to more than 8, so `stddef.h` lacks it; `offsetof` in an
enumerator's value, read before any struct, rejected as of an incomplete
type; the rest of the standard library.
A program that defines or declares, with a type of its own, a name the
real headers declare and the repo's do not (`int div(int, int)` beside
`stdlib.h`) is accepted, but its render does not compile against glibc's
headers.

## 5.21 Formatted input and output

ADR `0036-formatted-io.md`.  The printf and scanf families (C11 7.21.6)
are declared by the repo's `stdio.h` with their prototypes, `restrict`
left out, as it does not change a parameter's type for compatibility
(6.7.6.3p15):

```
int fprintf(FILE *, const char *, ...);          /* 7.21.6.1 */
int fscanf(FILE *, const char *, ...);           /* 7.21.6.2 */
int printf(const char *, ...);                   /* 7.21.6.3 */
int scanf(const char *, ...);                    /* 7.21.6.4 */
int snprintf(char *, size_t, const char *, ...); /* 7.21.6.5 */
int sprintf(char *, const char *, ...);          /* 7.21.6.6 */
int sscanf(const char *, const char *, ...);     /* 7.21.6.7 */
```

The front end reads a library prototype's ellipsis as a last `"..."` in
its parameter list (`_LIB_PROTOS`), so these seven may be declared, by the
header or by the program with the same prototype; any other declaration
of one is `RejectUnsupported(<name> not its <clause> prototype)`, a
definition `RejectUnsupported(definition of <name>)`, unless it is the
program's own `static` one (§5.20).  A variadic function
type and a variadic function a program defines stay rejected
(`RejectUnsupported(variadic function type)`, `EllipsisParam`): `va_list`
is not supported.  A call of any of the seven is a step: `printf`,
`fprintf`, `sprintf` and `snprintf` by the output rules below, `scanf`,
`fscanf` and `sscanf` by the input rules after them.

The library models follow glibc 2.43, the oracle's C library
(`glibc_version` in `bench/baseline/oracle-env.json`, Ubuntu 26.04 LTS;
VERSIONS.md): where C leaves a result to the implementation, or "glibc,
probed" is written below, the answer is 2.43's.  `bench/gen_baselines.py`
fails on another upstream glibc version.  glibc 2.39 answers two scanf
cases differently: `%x` of `0xg`, which 2.43 fails after consuming `0x`,
leaving `g` (`runScanf` case 9, `num_reader`'s `08-bad-hex`), and `%Nc`
given fewer than N bytes, where 2.43 stores the bytes read and gives `EOF`
(`%5c` of `ab`, `runScanf` case 13); a run against such a glibc differs
there.

- **Arity.**  A call passes at least the fixed parameters (6.5.2.2p2);
  fewer is `ArityMismatch`, in `validate` and in `typeOf`.  The fixed
  arguments are checked and converted by their parameters, as any
  prototype's (§3); the format is always the last of them.
- **Default argument promotions.**  The elaborator casts each argument
  past the parameters to its own type's promotions (6.5.2.2p7,
  `argPromote`): a `char`, `signed char`, `unsigned char`, `short`,
  `unsigned short` or `_Bool` to `int`, an array or a function to its
  pointer, unqualified; an `int`, a `long` or a pointer is left as it is.
  `checkConversions` checks each such argument of the elaborated program
  against its own type's promotion (site `arg<i>:<callee>`), so an
  elaborated call that skipped one is rejected.
- **The format is a string literal** (`TypeError.BadFormat <callee> "the
  format is not a string literal"` otherwise), adjacent literals included,
  which the front end joins: a `const char *` variable or a `char` array
  object holding a format is rejected.  So every check below is static,
  made by `typeOf` on the source and again on the elaborated call, where
  the literal is under its `const char *` cast; only the arguments'
  values are left to the run.  A non-literal format would need each
  variadic argument's type checked when the call runs, and an outcome
  that is neither a trap nor a rejection.  The format ends at its first
  null byte, as the library reads it.
- **Parsing** (`CSemantics/Format.lean`, no memory and no
  configuration).  `parsePrintf` reads a format into ordinary bytes and
  specifications (`Spec`: the flags `-`, `+`, space, `#` and `0`, a width
  and a precision each none, a number or `*`, a length and the conversion,
  7.21.6.1p4); `parseScanf` into directives (`Dir`: white space, a run of
  the C locale's `isspace` bytes, space, `\t`, `\n`, `\v`, `\f` and `\r`;
  an ordinary byte; `%%`; or a conversion with its width, length and, for
  `[`, its members and whether `^` negates them, 7.21.6.2p3).  In a
  scanset, `]` first, after any `^`, is a member, and a `-` between two
  members, the first not above the second, is the range between them,
  otherwise itself, as glibc reads it.
- **What each conversion takes** (`Spec.wants`, `Dir.wants`).  printf: a
  `*` width, then a `*` precision, each an `int`, then the conversion's
  argument: `d` and `i` an `int` for no length, `hh` and `h` (the
  promoted type), `long` for `l`, `z`, `t` and `j` (`size_t`'s and
  `ptrdiff_t`'s signed types and `intmax_t`, `long` here), `long long` for
  `ll`; `u`, `o`, `x` and `X` the unsigned types of the same widths; `c`
  an `int`, `s` a string, `p` a pointer, `%` none; `f`, `F`, `e`, `E`,
  `g`, `G`, `a` and `A` a `double`, with no length or with `l`, which has
  no effect (7.21.6.1p7).  scanf: `d` and `i` a
  pointer to `signed char`, `short`, `int`, `long` or `long long` by the
  length (`z`, `t` and `j` `long`), `u`, `o`, `x` and `X` to the unsigned
  ones; `f`, `F`, `e`, `E`, `g`, `G`, `a` and `A` a pointer to `float`
  with no length and to `double` with `l` (7.21.6.2p11); `c`, `s` and `[`
  a character array.
- **Argument types.**  Each argument's promoted type must take its
  conversion: for an integer, the type or the one of the same rank with
  the other signedness (7.16.1.1p2), so `%u` of an `int`, `%d` of an
  `unsigned int`, `%hhu` of a `char` and `%zd` of a `long` are accepted;
  for a floating conversion, `double`, a `float` being promoted to it;
  for `s`, a pointer to `char`, `signed char` or `unsigned char`, any
  qualifier; for `p`, a pointer to `void` or to a character type; for
  scanf's integers, a pointer to the type or to the one of the same rank
  with the other signedness, the pointee not `const`, so `%d` into an
  `unsigned int *` is accepted here and traps `scanRange` at its store in
  detection mode (7.16.1.1p2's counterparts are `va_arg`'s values, not a
  pointer's pointee, and 7.21.6.2p12 gives `d` a pointer to a signed
  integer: the store is undefined, J.2 165); for scanf's floating
  conversions, a pointer to the type itself, the pointee not `const`; for
  `c`, `s`
  and `[`, a pointer to a non-`const` character type.  Anything else is
  `BadFormat <callee> "<conversion>: argument <n> does not have the type
  it takes"`, `n` the argument's place in the call from 1: `%f` of an
  `int`, `%d` of a `double`, `%ld` or `%c`
  of an `int` or a `long` the other way, `%s` or `%p` of an `int *`,
  `%zu` of an `unsigned int`, scanf's `%ld` into an `int *`, `%d` into a
  `const int *` or of an `int`, `%hhd` into a `char *` (plain `char` is
  not `signed char`), `%c` into an `int *`, `%f` into a `double *` or a
  `const float *`, `%lf` into a `float *` (J.2: the argument is not of
  the type the conversion takes, 7.21.6.1p9, 7.21.6.2p13).  Fewer
  arguments after the format than it takes is `"too few arguments"`
  (7.21.6.1p2); more are evaluated and ignored, as p2 and 7.21.6.2p2 say.
  An argument after the format of `void` type is `IncompleteType`: its
  value cannot be used (6.3.2.2p1), and an argument has a
  complete object type (6.5.2.2p4); gcc and clang reject it too.
- **Rejected in a printf format**, each `BadFormat <callee>
  "<specification>: <reason>"`: the `L` length (`long double`, as the
  front end rejects the type, §5.23); `n`
  (`the n conversion`); any other conversion byte (`no conversion <c>`);
  a format ending inside a specification (`the format ends inside a
  conversion specification`); `l` with `c` or `s` (`wide characters`);
  another length with `c`, `s`, `p` or `%`, or any but `l` with a
  floating conversion (`a length modifier with <c>`, 7.21.6.1p7); `#`
  with `d i u c s p` (`the # flag with <c>`, p6);
  `0` with `c s p` (`the 0 flag with <c>`, p6); `+` or space with `u o x X
  c s p` (`the + flag with <c>`, `the space flag with <c>`); a precision
  with `c` or `p` (`a precision with <c>`, p4); a flag, width or
  precision between `%` and `%` (`anything between % and %`, p8); a
  width or precision past `INT_MAX` (`a width or precision past
  INT_MAX`).  The flags, lengths and precisions are J.2's: "an invalid
  conversion specification is found in the format" (7.21.6.1p9) and the
  flag or length given with a conversion it is not defined for.  gcc's and
  clang's `-Wformat`, in the oracle builds' `-Wall -Werror`, reject each
  flag, precision and length case, an unknown conversion, a trailing `%`
  and the argument mismatches above, but clang accepts `%l%` and `%5%`,
  and both accept `%n` and `%lc`, rejected here as not supported; the
  cases both reject are `runOracleTest`'s.
- **Rejected in a scanf format**, the same way: `*`, assignment
  suppression (`assignment suppression`: no argument to check its
  conversion's type against is the one case it leaves, and the corpus
  does not use it); the `L` length (`long double`); `n`; any other
  conversion byte, `p` among them; a width of 0 (`a width of 0`,
  7.21.6.2p3); `l` with `c`, `s` or `[` (`wide characters`); another
  length with `c`, `s`, `[` or `%`, or any but `l` with a floating
  conversion; a width or length between `%` and `%`;
  a `[` with no closing `]` (`an unterminated [`).  gcc and clang reject
  a width of 0, an unterminated `[` and the pointer mismatches but `%hhd`
  into a `char *` (clang accepts it), and accept `*`; gcc's
  `-pedantic-errors` rejects `%d` into an `unsigned int *`, which is
  accepted here, as gcc and clang accept it without
  `-Wformat-signedness`, and traps at its store in detection mode.

The output (`ioCall`'s arms, `printfOut` in `CSemantics/Step.lean`,
`Spec.fmt` in `CSemantics/Format.lean`).  Each call's arguments are
evaluated left to right, as every library call's (§5.20); then
`printfOut` reads the format from its literal (`strAt`), parses it
again with `parsePrintf`, and forms the whole output, a pure function of
the arguments and the memory, before anything is written or stored.  No
trap writes output, so a call that traps leaves the output of the calls
before it and none of its own.

- **Arguments.**  Each conversion takes its `*` width, its `*` precision,
  then its value, left to right (7.21.6.1p5); arguments past the last
  conversion are evaluated and ignored.  A negative `*` width is the `-`
  flag and its magnitude, a negative `*` precision none.  An integer is
  read as the type the conversion's `va_arg` reads (`Spec.argType`): `int`
  for `hh`, `h`, `c` and `*`, whose values are promoted, else `d`'s and
  `i`'s signed type and `u`'s, `o`'s, `x`'s and `X`'s unsigned one, by the
  length.  An argument of that type's counterpart (7.16.1.1p2) whose value
  the type cannot represent, `%u` of `-1` or `%d` of `3000000000u`, is
  undefined (7.21.6.1p9): detection mode traps `fmtArg` (J.2 153), and
  defined mode reduces it to the type, which is what glibc prints
  (`4294967295`, `-1294967296`).
- **Integers** (7.21.6.1p6-p8), as glibc writes them: the value is first
  converted to the conversion's type, so `hh` and `h` narrow (`%hhd` of
  300 is `44`); digits are decimal, octal, lowercase hex for `x`,
  uppercase for `X`; the precision is the minimum digit count, 1 by
  default, and precision 0 with value 0 gives no digits; `#` makes `o`'s
  first digit 0 (so `%#.0o` of 0 is `0`) and gives `x` and `X` a nonzero
  value's `0x` or `0X`; `+` and space sign a non-negative `d` or `i`; `0`
  pads with zeros after the sign and prefix to the width and is ignored
  with `-` or a precision; the width pads with spaces on the left, or on
  the right with `-`.
- **Floating conversions** (7.21.6.1p4-p8; `Spec.fltDigits`), as glibc
  writes them.  A finite `double` is exactly `m * 2^e`, with `m` and `e`
  read from its bits; its digits are computed from that value on natural
  numbers, as `n / 10^k` or, for `a`, 13 hexadecimal digits, and rounded
  once to the precision, to nearest, ties to even (`places`; F.5 asks for
  correct rounding).  So `%.0f` of 0.5 and of 2.5 are `0` and `2`, and
  `%.2f` of 9.995, just below the decimal, `9.99`.  No more digits are
  computed than the value has, at most about 1100, and zeros follow them
  to the precision.
  - The sign is `-` when the sign bit is set, -0 and a NaN included, else
    `+` or a space under those flags.
  - `f`: every integer digit and as many after the point as the precision,
    6 by default.
  - `e`: one digit before the point, the precision's after it, 6 by
    default, and an exponent of a sign and at least two digits; a rounding
    that carries to 10 gives 1 and the next exponent.
  - `g`: with P the precision, 6 by default and 1 for 0, and X the
    exponent `e` gives at P - 1 places, after its rounding, `f` at
    P - 1 - X places when P > X and X >= -4, else `e` at P - 1; then
    trailing zeros go, and a point with nothing after it, unless `#` is
    given.  So 999999.5 is `1e+06`.  Under `#` glibc still drops the zeros
    in one case, a value below 10^P that rounds to it and so takes `e`'s
    style: `%#g` of 999999.5 is `1.e+06`, where p6 gives `1.00000e+06`,
    and the semantics prints glibc's (§5's deviation table).
  - `a`: `0x1.` and the fraction's digits with `p` and the exponent for a
    normal value, `0x0.` and `p-1022` for a subnormal, `0x0p+0` for zero.
    With no precision, all 13 digits less trailing zeros; with one,
    rounded on the hexadecimal digits, ties to even, a carry into the
    leading digit left as 2, or 1 for a subnormal, not renormalized:
    `%.0a` of 1.5 is `0x2p+0`.  C leaves the leading digit to the
    implementation (p8).
  - `#` keeps the point with no digit after it; the `0` flag's zeros go
    after the sign and `0x`, whatever the precision, and not with `-`.
  - An infinity is `inf` and a NaN `nan`, with their sign as above; the
    precision and `#` do nothing, and the `0` flag pads with spaces.
  - `F`, `E`, `G` and `A` write every letter in upper case: `INF`,
    `1E+06`, `0X1P+0`.
- **`c`** writes `(unsigned char)` of its `int`; **`%`** writes `%`.
- **`s`** reads its string by `strAt` to its null, each byte a load of an
  `unsigned char`: a null pointer is `nullDeref` in defined mode and
  `nullArg` in detection mode, whatever the precision (gcc may turn
  `printf("%s\n", p)` into `puts(p)`, which faults); a byte past its
  block `oobDeref` in defined mode and `arrayArg` in detection mode; a
  never-written byte `indetUse`.  With a precision p it reads at most p bytes, stopping at a
  null (`strUpTo`), so `%.3s` of an unterminated `char[3]` is defined.
- **`p`** writes `(nil)` for a null pointer, else `0x` and this
  allocator's address in lowercase hex, as glibc's `%#lx`, padded by the
  width.  The addresses are not a native build's, so the corpus does not
  print them.
- **printf** writes to stdout, **fprintf** to its stream, checked first
  (`streamOf`: `badStream` otherwise, before the format is read); each
  returns the bytes written (7.21.6.1p14).  `fprintf` to stdin writes
  nothing, reads no string and returns -1, as glibc's (probed:
  `fprintf(stdin, "")` and `fprintf(stdin, "ab")` both give -1).
- **sprintf** stores the output and a null by `storeChars`, as stores by
  the program, and returns the output's length (7.21.6.6p2-3).
  **snprintf**`(s, n, ...)` stores the first `min(len, n - 1)` bytes and a
  null when n > 0, nothing when n = 0 (`s` may then be null), and returns
  the whole length `len` (7.21.6.5p2-3).  A store past the destination's
  array is `oobDeref`, to a null `s` with n > 0 `nullDeref`, from the
  store, and in detection mode `arrayArg` and `nullArg`; the output before
  the call stays written.  A destination that
  overlaps a `%s` argument (7.21.6.6p2) is not detected: the output was
  formed first, so the call stores it (§5's deviation table).
- **Limits.**  A width, or a precision of `d i u o x X` or of a floating
  conversion, whatever its value, past 16 MiB
  (`maxObj`, the object limit) ends the run with `outOfMemory` (§4) at
  that conversion, before its bytes are formed, so nothing of the call
  is written or stored; a `*` width of 20000000 and a literal precision
  of 20000000 both do, though glibc would write them.  A `%s` precision
  only bounds the bytes read and builds none, so it has no limit.  The
  bound is per call too: the call's bytes are counted as they are
  formed, each literal byte and each conversion's output, and the first
  that takes the count past 16 MiB ends the run with `outOfMemory`
  there, nothing of the call written or stored, so a call never holds
  more than 16 MiB and one conversion's bytes.  Two `%16777216d`
  conversions in one call do, and so does `%.16777216d` of -1, whose
  sign makes 16777217 bytes (`runPrintf`, cases 25 and 26).
- **The result past `INT_MAX`** (`printfRes`).  Each of the four gives
  its length as an `int` (7.21.6.1p14, 7.21.6.3p3, 7.21.6.5p3,
  7.21.6.6p3); a length past `INT_MAX` (2147483647) gives -1, after the
  bytes are written or stored as they are, and stores `EOVERFLOW`, 75 on
  x86-64, in `errno` when the program links it (`frontend/lib/errno.c`,
  the configuration's statics naming `errno`), as glibc 2.43 does.  J.2
  163 makes such output undefined for `printf` and `fprintf`, and C11
  gives `sprintf` and `snprintf` no `int` for it: not trapped in either
  mode (§5's deviation table).  No run builds 2^31 bytes in a test's
  time, so `runPrintf` calls `printfRes` itself.
- **Footprints** (§5.7): `printf` and `fprintf` write their stream,
  `sprintf` and `snprintf` the bytes they store, and all four read each
  `%s` string, with its null or its precision's bytes, and write `errno`
  for a length past `INT_MAX`; so two `printf`
  calls in one expression, an `sprintf` beside a read of its buffer, and a
  `%s` read beside a store to its string are order notes.

The arms change the streams only by `IOState.put`, so `ioCall_extends`
and `out_extends` (`CSemantics/Frame.lean`) cover them, and the four
reach `Step` and `step?` through the I/O constructors with no new case in
`step_iff`.  `ioCall` takes the configuration's statics, for `errno`,
passed alike by each I/O constructor, by `step?` and in `step_iff`, and
its error is an `Outcome`, a trap or the memory limit.

The input (`ioCall`'s arms, `scanIn` and `scanCall` in
`CSemantics/Step.lean`, `scan` in `CSemantics/Format.lean`).  Each call's
arguments are evaluated left to right; then `scanIn` reads the format
from its literal (`strAt`), parses it again with `parseScanf`, and `scan`,
a pure function of the directives and the input bytes, gives the bytes
consumed, each store in order and the result.  `scanCall` then makes the
stores.

- **The input item** (7.21.6.2p9) is the longest sequence of input bytes,
  within the field width, that is, or is a prefix of, a matching
  sequence.  Its bytes are consumed and the byte after it is left, the one
  byte of push-back glibc gives: `%d` of `12x` reads 12 and leaves `x`;
  `%d` of `-x` consumes the `-` and fails, so a `getchar` then gives `x`;
  `%x` of `0xg` consumes `0x` and fails, leaving `g` (glibc, probed).
- **Directives** (p5-p8).  White space skips any number of white-space
  bytes, none included, and never fails.  An ordinary byte must be the
  next byte: another is a matching failure, the end an input failure.
  `%%` skips white space, then matches `%`.  Every conversion but `c` and
  `[` skips white space first; the end there is an input failure.
- **Integers** (p12).  The item is a sign, then `0x` or `0X` for `x` and
  `X`, for `i` its base by its prefix (`0x` 16, `0` 8, else 10), then the
  base's digits, all within the width.  An item that is no matching
  sequence, a lone sign, a `0x` with no hex digit, a width that ends
  inside `0x` (`%2x` of `0x1f`), is a matching failure, its bytes
  consumed.  The value is strtol's for `d` and `i` and strtoul's for `u`,
  `o`, `x` and `X` (a negated magnitude reduced modulo 2^64, so `%u` of
  `-1` is `ULONG_MAX`), over 64 bits, saturated at the 64-bit limits when
  the magnitude passes them.
- **Floating conversions** (p12; `scanFlt`).  All eight letters read the
  same items, those `strtod` reads (§5.22), case ignored: an optional
  sign, then a decimal constant, a hexadecimal one after `0x`, `inf` or
  `infinity`, or `nan` or `nan(chars)`, all within the width.
  - The bytes consumed are the longest prefix of some such item, and they
    match only when they are one whole, that is, when `fltItem` takes all
    of them.  So `1.5.2` gives 1.5 and leaves `.2`, `0b1` 0 and leaves
    `b1`, and `nan(12)` is taken whole, but `1ex`, `1e+x` and `0x1px`
    fail leaving `x`, `100ergs` leaving `rgs`, `0xg` leaving `g`, and a
    lone `0x`, `infi`, `nan(` and `nan(12` fail with nothing left, where
    `strtod` would give the shorter item.  A width cuts an item as the end
    does: `0x1p3` gives 0 under a width of 1, fails under 2 and 4, and
    gives 1 under 3.
  - In an item begun with `n` or `i` glibc also consumes the byte that
    breaks it, if the width has room: `nx5` and `infix5` leave `5`,
    `nan(a-b)5` `b)5`.  After a whole `nan`, `nan(chars)`, `inf` or
    `infinity` the next byte is left, `x` of `infx`.  C leaves that byte
    unread in both (p9; §5's deviation table).
  - The value is `fltItem`'s, rounded once to the object's type: `%f` of
    `1.00000005960464477550` stores `0x3f800001`.  Out of range it is an
    infinity, a subnormal or a zero, which the object holds, so nothing is
    undefined (p10) and nothing traps in either mode; the item sets
    `errno` to `ERANGE` (34), as `strtod` does, and the assignment counts.
- **errno** is what glibc 2.43 leaves, the last of `scan`'s results,
  stored after the objects where the program links `errno` (`setErrno`).
  glibc keeps what `errno` held when the call first read the end of the
  input, and a directive that reads there again sets `errno` back to it.
  It skips a conversion's white space with `errno` 0, so when that skip is
  what reached the end, the value kept is 0.  With `errno` 5 before:
  - `%lf%c` of `1e999` reads the end while `errno` is still 5, sets 34,
    and `%c` sets it back to 5; `%lf%d` and `%lf ` do the same.
  - `%lf%c` of `1e999 ` leaves 34, the space being read, and so do `%lf`
    alone and `%5lf%c` of `1e999`: the width stops the item, so `%c` is
    the first to read the end.
  - `%5lf%d` of `1e999`, `%lf%d` of `1e999 ` and `%d%d` of `7 ` leave 0,
    and so does any conversion but `c` and `[`, which skip no white space,
    of an empty input.  Setting `errno` to 0 is not C's (7.5p3; §5's
    deviation table).
  - An integer item past 64 bits, undefined (p10), sets `errno` to
    `ERANGE` in defined mode, as glibc's `strtol` and `strtoul` do under
    its conversions, and is taken back the same way: `%ld` of
    `99999999999999999999` leaves 34 and stores `LONG_MAX`, `%ld%d` of it
    leaves 5, and of it with a space after it 0.  A value 64 bits hold
    sets nothing, though the object cannot hold it: `%5ld%d` of
    `99999999999999999999`, its `%d` item 15 digits, leaves 5.  Detection
    mode traps
    `scanRange` first (below).
- **Characters** (p12).  `c` reads exactly its width, default 1, white
  space included, and stores no null; the end before the width stores the
  bytes read and is an input failure (`%5c` of `ab` stores `ab` and gives
  -1).  `s` reads up to its width of non-white-space bytes and stores them
  and a null.  `[` reads up to its width of bytes in its set, or out of
  it after `^`, at least one, and stores them and a null; none read is a
  matching failure, or an input failure at the end.
- **The result** (p16) is the number of assignments, or `EOF` when an
  input failure comes before the first conversion completes (glibc,
  probed: `sscanf("", "abc")` and `sscanf("x", "x%d", &n)` give -1,
  `sscanf("1", "%d %d", ...)` 1, `sscanf("ab", "ac")` 0, `sscanf("  ", "
  ")` 0, `sscanf("5", "%d%%", &n)` 1).
- **Stores** (p10), in order, each through its pointer, as a store by the
  program: an integer at the pointee's type by `store`, its effective
  type recorded in detection mode, so a null pointer is `nullDeref`, one
  past the array `oobDeref` (in detection mode `nullArg` and `arrayArg`,
  as every access through a pointer argument; §5.22), and in detection
  mode a type the object's
  effective type refuses `aliasViolation` (`effTypeOk`, as `storeAt`;
  6.5p7, 7.21.6.2p10); a floating value by `storeVal`, under the same
  checks and with the same record; `c`'s, `s`'s and `[`'s bytes by
  `storeChars`, so a string longer than its array is `oobDeref` at the
  first byte past it, `arrayArg` in detection mode.  The stores before a
  trap are made.
- **Out of range** (p10).  An integer outside 64 bits, the conversion's
  type, or the object's type (`%u` into an `int *` of `3000000000`) is
  undefined: detection mode traps `scanRange` (J.2 165) on the call, and
  defined mode stores glibc's value, the saturated one reduced modulo 2^N
  to the object's width (glibc, probed: `%d` of 99999999999 stores
  1215752191, `%d` of 2147483648 -2147483648, `%hu` of 70000 4464, `%u`
  of -1 4294967295, `%ld` of 99999999999999999999 `LONG_MAX`, `%ld` of
  -9223372036854775809 `LONG_MIN`).
- **The other signedness** (p12).  An object of the conversion's rank
  and the other signedness (`%d` into an `unsigned int *`, `%u` into an
  `int *`, `%hhd` into an `unsigned char *`) does not have the type the
  conversion takes, whatever the value: detection mode traps `scanRange`
  (J.2 165) on the call, and defined mode stores as glibc does, the value
  reduced modulo 2^N to the object's width, as for a value out of range.
- **scanf** and **fscanf** read stdin from its one position, shared with
  `getchar`, `getc`, `fgetc` and `fgets`, and move it past the bytes
  consumed, so those read on from there.  `fscanf`'s stream is checked
  first (`streamOf`): stdout or stderr give -1 with nothing read or stored
  (glibc, probed: `fscanf(stdout, "%d", &x)` and `fscanf(stderr, " ")`
  give -1).  **sscanf** reads its string by `strAt` to its null before the
  scan, so a missing null is `oobDeref` and a null pointer `nullDeref`,
  in detection mode `arrayArg` and `nullArg`; its scan ends at the null.  A string that overlaps a `%s`, `%[` or `%c`
  destination (7.21.6.7p2) is not detected: the stores are of the string
  as it was read, where glibc reads bytes already stored (§5's deviation
  table).
- **Footprints** (§5.7): `scanf` and `fscanf` write stdin's position and
  each object they store, `sscanf` reads its string with its null and
  writes each object it stores, and all three write `errno` when they set
  it, to 34 or to 0, and not when it ends as it was; so two `scanf` calls
  in one expression, two `sscanf` calls that store one object, and an
  `sscanf`'s store beside a read of its object are order notes.

The input arms change only stdin's position, so `ioCall_extends` covers
them unchanged; no `Step` constructor and no `step_iff` case is new.

Tests: `runPrintf` runs each defined case of `tests/locations/printf.c`
in both modes, every flag on `d i u o x X` with widths and precisions,
`*` widths and precisions negative ones included, each length on 0, -1
and its type's limits, `INT_MIN`, `#` with 0, precision 0 with value 0,
`%hhd` of 300, `%c`, `%s` with and without a precision, `%.3s` of an
unterminated `char[3]`, `%%`, a null `%p`, `fprintf` to stderr and to
stdin, `sprintf`'s and `snprintf`'s results and buffers (`n` = 1, and 0
with a null pointer), the counterparts and an extra argument that writes
to stderr, and compares each with gcc and clang at `-O0` and `-O2`; the
two counterparts not representable in both give glibc's output in
defined mode and `fmtArg` on their lines in detection mode.  The five
undefined cases trap on their lines in both modes with their output so
far: a null `%s` (`nullDeref`, `nullArg` in detection mode), an
unterminated one (`oobDeref`, `arrayArg` in detection mode), `sprintf`
and `snprintf` past a `char[4]` (the same), and a stream that is not one
(`badStream`).  In Lean only: a non-null `%p` is `0x` and its
pointer's address as `%#lx` prints it; the `0` flag with `-` or a
precision, which `-Wformat` rejects, matches glibc's probed bytes; a `*`
width of 20000000 to `printf` and a precision of 20000000 on `%d` to
`fprintf` on stderr end with `outOfMemory` on their lines, nothing
written, in both modes; `printfRes`, on the memory of a program that
names `errno`, gives 2147483647 with `errno` unchanged and, at
2147483648, -1 with `errno`'s bytes 75; and the order notes above.

`runFltPrintf` (over `tests/locations/fltprintf.c`) prints doubles set
from their bits, so that no compiler folds a call, in both modes, and
compares every byte of output and each result with gcc and clang at `-O0`
and `-O2`: each of the eight conversions under each of the 32 sets of
flags, at widths 0, 1 and 20 and at no precision and 0, 1, 3, 13, 17 and
40, on both zeros, the least and greatest subnormals, the least normal,
the greatest finite, both infinities, NaNs of both signs, 0.5, 1.5, 2.5,
0.1, 9.995, 999999.5, 999.5, 9.9999996, 0.000099999996, 1e100,
`0x1.fffffffffffffp+0`, `0x1.08p+0` and
`0x1.18p+0`; and, under the `0` flag and under `+#` at width 20, on 300
bit patterns from a fixed seed, a third any bits, a third with an
exponent near 0 and a third with few fraction bits, for ties.  Its single
cases are `%.1100f`, `%.1100e` and `%.1100a` of the least subnormal,
`%.2000g` and `%#.2000g` of 0.1, `%f` and `%.400f` of the greatest finite,
negative `*` widths and precisions, a `float` argument, literal widths and
precisions, infinities and NaNs under `0`, `%f` beside other conversions,
`sprintf`, `snprintf` cut short, and `fprintf` to stderr.  In Lean only: a
precision of 16777217 of `f`, `g` and, for an infinity, `a`, a `*`
precision of 20000000 of `E`, and a `*` width of 16777217 end with
`outOfMemory` on their lines, nothing written, in both modes; and an
array's `double` never written traps `indetUse`.

`runScanf` runs each defined case of `tests/locations/scanf.c` in both
modes, fed its stdin: `d i u o x X` with and without widths, `c`, `s`,
`[` and `%` with widths, each length `hh h l ll z t j` into an object of
its type, `i`'s three bases, white space and ordinary bytes, the
push-back of `-x`, `12x` and `0xg`, `scanf` then `fgets` on the rest of
the line, `EOF` at the start, the counts at matching failures, `%5c` of a
short input, the scansets `^`, `]` first, a range and `d-a`, a local
string, `fscanf` of stdout, stderr and stdin, `%1x` of `0x5`, which a
width of 1 leaves no room for the prefix in, so it reads `0` and leaves
`x` for a `%c`, and `%%%d` of `  %7`, `%%` skipping the white space;
a later `getchar` shows each case's stdin position.  It compares each
result and output with gcc and clang at `-O0` and `-O2`, the four out of
range (`%d` of 99999999999, `%u` of -1, `%hhd` of 300, `%ld` of
99999999999999999999) and the three into the other signedness (`%u` into
an `int *`, `%d` into an `unsigned int *`, `%hhd` into an `unsigned char
*`, each of a value both types hold) included, which store glibc's
values in defined mode and trap `scanRange` on their lines in detection
mode, and `%d`
into a `long` through an `int *`, which stores gcc's bytes in defined
mode and traps `aliasViolation` on its line in detection mode.  The six
undefined cases trap on their lines in both modes: `%s`, `%3c` and
`%[a-z]` past their arrays and an unterminated `sscanf` string
(`oobDeref`, `arrayArg` in detection mode), a null pointer (`nullDeref`,
`nullArg` in detection mode), and a stream that is not one
(`badStream`).  gcc's build under the oracle's gcc+ubsan+asan flags
reports a `SUMMARY` on stderr for each store past an array, from ASan's
scanf interceptor, and none for any in-range defined case; it does not
report the unterminated `sscanf` string, which glibc reads with its own
`strlen`, out of ASan's reach.  `g`'s fifteen cases, `errno` 5 before
each, compare the stored values, the result and `errno` with gcc and clang
at `-O0` and `-O2` in defined mode: `%ld`, `%lu`, `%lx` and `%li` past 64
bits of both signs, one past `LONG_MAX`, `%ld%d` with 7, nothing and a
space after the item, `%ld%c`, `%5ld%d`, and three in range; the first
twelve trap `scanRange` on their lines in detection mode, and the last
three give the same output there.  In Lean only: the order notes above.

`runFltScanf` (over `tests/locations/fltscanf.c`) makes one conversion of
an input in both modes and compares the result, the bits of a `float` and
a `double`, `errno` and the bytes left on stdin with gcc and clang at
`-O0` and `-O2`, 5752 rows: each of the eight letters, with and without
`l`, through `scanf`, `fscanf` and `sscanf`, on eight inputs; `%f` and
`%lf` with no width and under each width from 1 to 8 on 122 named inputs,
empty and white-space ones, each item above, values at `float`'s and
`double`'s limits, halfway between two neighbours and out of range; from a
fixed seed, 500 joined from pieces of constants; and, with `errno` 5
before, sixteen formats that go on after an item, `%lf%c`, `%lf `,
`%5lf%d` and `%d%d` among them, through `sscanf` and `scanf` on 21 inputs,
the twelve with no `%d` on the 500 too.  Its single cases,
compared too: a loop that reads numbers to the end of stdin, a failure
after one assignment, floating conversions beside others, stores into
members, elements and allocated storage, `errno` kept by an exact
subnormal and set by an overflow, and stores into an object of another
type, `%lf` into a `long`, `%f` into an `int` and into a `double`, which
trap `aliasViolation` on their lines in detection mode, as does reading as
a `long` the allocated storage a `%lf` stored.  A null destination and one
past its array trap `nullArg` and `arrayArg` in detection mode,
`nullDeref` and `oobDeref` in defined mode.  In Lean only: those traps,
the order notes, in a `switch` case too, and an overflow in a program that
does not link `errno`.

`runFormats` accepts a function using each printf conversion with
each flag C gives it a meaning for, widths, precisions, `*` for both and
each length, each scanf conversion with widths and lengths, white space,
ordinary bytes, `%%`, `%[^\n]`, `%[]a-]` and `%3[a-z]`, adjacent literals
and the counterparts, and compiles its render with gcc under
`translation_validate.sh`'s flags; accepts extra arguments, `%p` of a
`char *` and `%s` of a `const unsigned char *`; finds the elaborated call's
`char`, `short`, `unsigned char` and `_Bool` arguments cast to `int`, an
array and a `long` as they are, and the format under its `const char *`
cast; and rejects sixty-one calls each with its `BadFormat` callee and
message, `printf()` and `snprintf(b, 4)` with `ArityMismatch`,
`fprintf("x", "y")` with a type error, and a `void` call's value after
the format with `IncompleteType`; and runs a static initialized to
`sizeof(printf("%d\n", 1))`, folded to 4 as `sizeof` of any call is.  `runOracleTest`'s cases: one
accepted function with `%hhd` of an `int`, `%u` of an `int`, `%d` of an
`unsigned int`, `%s` of an `unsigned char *`, `%hd` of a `char`, `%zd`,
`%jd` and `%td` of a `long`, `%x` of an `int`, `%c` of an `unsigned int`,
and scanf's `%c` into an `unsigned char *`, `%s` into a `signed char *` and
`%3[a-z]`, one with `%f` of a `double` and of a `float`, `%+.3e`, `%#g`,
`%-12a` and `%0*.*lf`, one with scanf's `%f`, `%le` and `%5lg`, and
twenty-three rejected ones, `%f` of an `int`, `%d`, `%hf` and `%Lf` of a
`double`, and scanf's `%f` into a `double *` and `%lf` into a `float *`
among them, gcc and clang agreeing.
pytest:
`tests/test_frontend.py::test_format_decls`.

Corpus, program-level programs (§5.20) at zero divergence against the
five builds and in both modes.  `table_fmt`, a column formatter,
`driver [-w WIDTH] [-x] NUM...`, reads its numbers with a digit reader
of its own into an array it allocates and prints them as a table: `%*d`
and `%-*s` at the run's width, `%+d`, `% d`, `%05d`, `%.3d`, `%4.0d` of 0,
a cut `%-4.4s` and, with `-x`, `%#o`, `%#x` and `%#X`, 0 among them; each
length on a value of its type, `%hhd` of a `signed char`, `%hd` of a
`short`, `%zu` of a `size_t` count, `%ld`, `%lld`, `%td` of a pointer
difference and `%jd` of an `intmax_t`; a totals line whose cells come
from `snprintf`, its size the run's width, cut with its full length
shown, and `sprintf`; and a bad argument, a usage line by `fprintf` on
stderr with status 1.  `num_reader` reads numbers from stdin with
`scanf` in a loop, each column's conversion picked by a mode flag, `%d
%i %u %o %x %hhd %hd %ld %lld %zu %td %jd`, and checks every return:
`EOF` ends the loop, and a 0 is reported by `fprintf` on stderr and its
bad byte skipped with `getchar`, the push-back of `-y` and `0xg` among
them; it prints the count, sum, minimum and maximum, and gives status 1
for bad input, 2 for a bad flag.  `line_parse` reads stdin with `fgets`
and parses each line with `sscanf(line, "%15[a-z_]:%c %d %39[^\n]",
...)` into a struct, a key by a scanset, a kind by `%c`, a number and the
rest; a line giving fewer than three fields (0, 1 and 2 among the
vectors, a key past its width among them) or a kind not a lowercase
letter is reported with its number on stderr, a rest past 39 bytes is
cut, and it exits with the number of bad lines.  Each printf flag and
each length of both families is in a DEFINED vector.  No vector gives a
value outside its type or a counterpart not representable in both, since
a DEFINED vector runs without a trap in detection mode; those stay
`runPrintf`'s and `runScanf`'s.

Two more are on the floating conversions.  `float_table`, `driver STYLE
WIDTH PRECISION`, prints a built-in table of doubles by `%f`, `%e`, `%g`
or `%a`, its width and precision taken by `*`, plain and under each of
`-`, `+`, space, `0` and `#`: both zeros, ties, 1/3, 999999.5, whose `%#g`
is glibc's `1.e+06`, the least subnormal and an infinity among the values,
and no precision (-1), 0, 1, 2, 4 and 17 among the vectors; a table of
floats, passed promoted, by `%.9g` and `%a`; and on each row a cell
`snprintf` cuts to 11 characters, its full length beside it.  `float_stats`
reads stdin with `%lf`, or `%f` with `-f`, to `EOF`, and prints the count,
sum, mean, least and greatest by `%.*g`: hexadecimal items, `inf` and
`INFINITY`, `nan(12)`, items out of range, whose `ERANGE` it reads and
whose infinity, subnormal or zero it counts, and empty input are in its
vectors, and so are `1e+x`, `3e`, `0xg` and a `6e-` that ends the input,
each a bad item reported on stderr with the byte after it, or the end,
and status 1.
Neither prints a NaN, whose sign the compilers may choose differently:
`float_stats` counts one read apart, and says so when infinities of both
signs leave no sum.

**Not supported**: `long double` and its `L` length, `%n`, scanf's `*`, wide
characters, a format that is not a string literal, a program's own
variadic functions, and the positional `%n$` forms, which C does not
define.

## 5.22 The C library: strings, conversions and characters

ADR `0037-libc-strings.md`.  The rest of the library a command-line
program uses: 7.24's string functions, 7.22.1's conversions, 7.22.6's
integer arithmetic, 7.4's character handling, `setlocale` for `"C"` and
7.5's `errno`.  Part of it is written in C and run through the semantics,
linked into the program by name; the rest is modeled in Lean as steps, as
§5.20's and §5.21's functions are.

- **C or Lean.**  A function is written in C where C code gives it the
  traps the standard gives it: the read-only string functions, the strto
  and ato families, `abs` and `div`, and ctype.h's functions; and so is
  `math.h`'s `pow` and `expf`, whose values are an algorithm's (§5.23).  The copying
  functions (`memcpy`, `memmove`, `memset`, `strcpy`, `strncpy`, `strcat`,
  `strncat`) are Lean models, since they must detect overlap without
  comparing pointers into different objects, which C code cannot do
  (`crossObjectPtrOp`), and carry effective types.  So are `strtod`,
  `strtof` and `atof` (ADR `0042-float-io.md`) and `math.h`'s `fabs`,
  `sqrt`, `ceil`, `floor`, `round`, `trunc`, `fmod` and `fma` (ADR
  `0043-float-math.md`, §5.23) with their `float` forms (ADR
  `0050-lib-coverage.md`), since rounding once needs
  integers of any size.  Built: `abs`,
  `labs`, `llabs`, `div`, `ldiv`, `lldiv`, the seven strto and ato
  functions, `errno`, string.h's ten search and compare functions,
  ctype.h's fourteen functions, `setlocale`, `pow` and `expf`, all in C, and the seven
  copying functions, `strtod`, `strtof`, `atof` and `math.h`'s eight exact
  functions, each in `double` and in `float`, in Lean.
- **The library's units.**  `frontend/lib` holds the library's C source,
  written for this repo (MIT) but for `math.c` and `mathf.c`, which are
  adapted under their own MIT license (`THIRD_PARTY_NOTICES`):
  `stdlib.c` defines the six functions, the seven conversions and their
  scan, `__lib_strto`, `string.c` the ten string
  functions, `ctype.c` ctype.h's fourteen, `locale.c` `setlocale`,
  `math.c` `pow`, `mathf.c` `expf` (§5.23) and `errno.c` `int errno;`; `lib.h` declares the library's own checks,
  `__lib_nonnull`, `__lib_ctype` and `__lib_int`.  The
  front end's `_LIB_C` maps each name a unit defines to its file.  After
  parsing the program's units, `export` appends each library unit that a
  unit linked so far names by an identifier, and repeats until none is
  new, each parsed once, in the order first named, by the same
  preprocessor as the program's, so a unit includes the repo's headers.
  The linked units then go through linkage's renames, tags and statics as
  any other unit (§5.19).  Every identifier a unit declares other than the
  standard names it defines begins with `__lib_`, a reserved name
  (7.1.3p1), so linking renames no name of the program: its objects,
  locals and parameters export alike with a call of `abs` and without.  A
  program that includes the headers and names nothing links nothing.
- **Rules.**  In a library unit, and only there, a library function may be
  defined, its type checked against its prototype as a declaration's is,
  and `errno` may be defined.  A program's own `static` function of such a
  name (§5.20) is not the library's, and its uses link no unit.  In a
  program, a file-scope definition of
  `errno` is `RejectUnsupported(definition of errno)` (7.5p2), and a call
  or a designator of a function in C with no declaration visible
  `RejectUnsupported(<name> undeclared)`; a Lean-modeled function called
  before its declaration is still left out of `libs` for `validate` to
  reject (§5.20).
- **The lib marker.**  Each function and each object of a library unit
  carries `"lib": true` (`CFunc.lib`, `CStatic.lib`), and `libs` never
  names a function in C.  Otherwise a library function is a function of
  the program: `validate`, the elaborator and the type checker treat it as
  the program's own, and a call pushes a frame (§3).  The render (§8)
  leaves out the library's functions and objects and includes the real
  header of each library name the program uses, each once, `stdio.h`, then
  `stdlib.h`, then `string.h`, then `errno.h`, then `ctype.h`, then
  `locale.h` (`libHeader`, `CSemantics/Render.lean`), so
  the rendered program runs against the C library the native builds
  link.  The tags `__div`, `__ldiv` and `__lldiv` render as `div_t`,
  `ldiv_t` and `lldiv_t`, their definitions left to the real header, as
  `__file` renders as `FILE`.
- **Locations.**  A trap inside a library function reports the program's
  call: while the innermost frames of `Config.calls` are calls of library
  functions, `trapLoc` (`CSemantics/Run.lean`) gives the `callerLoc` of
  the outermost of them, the location of the call in the program.
  There an `oobDeref`, a read past the array an argument points into, is
  the argument's (`libTrap`, by `argTrap`): `arrayArg` in detection mode,
  `oobDeref` in defined mode; every other trap is the access's own.
  Elsewhere it keeps its two rules (§8).  The step and memory limits
  there (`outOfFuel`, `outOfMemory`) report the same call (`libLoc`,
  `outLoc`), so no outcome names a library file (`runLibLink`: strlen's
  loop out of fuel at each of its steps, and a function marked the
  library's whose block is over 16 MiB).
- **A unit's own functions.**  A unit may define a function of its own
  under a reserved name, as `stdlib.c`'s `__lib_strto`; it is linked with
  its unit and marked `lib` as the standard ones are.  `stdlib.c` calls
  `isspace`, so a program naming any of its functions links `ctype.c`
  and `errno.c` too, and `memcpy`, so its render includes `string.h`.
  `math.c` and `mathf.c` set `errno`, so a program naming `pow` or `expf`
  links `errno.c` too, but neither links the other, so a program with
  `expf` alone does not set up `pow`'s tables.  Their types, like their
  functions, have names that begin with
  `__lib_`; the render leaves out a structure or union so named
  (`renderStructDefs`).
- **errno** is an `int` object the library defines, declared by `errno.h`
  as `extern int errno;`, with `EDOM` 33, `ERANGE` 34 and `EILSEQ` 84,
  glibc's values.  It has static storage, so it is 0 at the start
  (7.5p3), and no library function but scanf's family sets it to 0 (§5.21);
  the strto family sets
  it to `ERANGE` or to 22, glibc's `EINVAL`, and `strtod`, `strtof` and
  `atof` to `ERANGE`.  glibc's `errno.h` makes
  it a macro, `(*__errno_location ())`; the render includes that header
  and names `errno`, which the macro takes over.  `errno` has thread
  storage duration (7.5p2), so `&errno` is no address constant (6.6p9):
  a static whose initializer takes it is `NotConstantInit`, as gcc and
  clang reject it, the library's objects being left out of the names a
  constant address may take.
- **abs and div** (7.22.6).  `abs`, `labs` and `llabs` are `n < 0 ? -n :
  n`: of the type's minimum (7.22.6.1p2) the negation overflows,
  `signedOverflow` (J.2 36) in detection mode, and wraps to the minimum in
  defined mode, as glibc gives.  `div`, `ldiv` and `lldiv` compute `quot`
  by `/` and then `rem` by `%`, the quotient truncated toward zero
  (6.5.5p6, 7.22.6.2p2): the minimum by -1 is `divOverflow` and a zero
  divisor `divByZero`, in both modes.  Each traps at the program's call,
  and J.2's own entry for 7.22.6 is not the one reported (§5's deviation
  table).  The results are structs: `div_t` is `struct __div { int quot;
  int rem; }`, `ldiv_t` the same of two `long`s and `lldiv_t` of two `long
  long`s, as glibc lays them out.
- **The strto and ato families** (7.22.1.2, 7.22.1.4).  `strtol`,
  `strtoll`, `strtoul`, `strtoull`, `atoi`, `atol` and `atoll` are C in
  `stdlib.c`, declared by `stdlib.h` with their 7.22.1 prototypes,
  `restrict` left out, over one scan, `__lib_strto`, as glibc:
  - `__lib_nonnull` on the string; `endptr` may be null.
  - A base other than 0 or 2 to 36 gives 0 with `errno` 22, glibc's
    `EINVAL`, and stores no end (§5's deviation table).
  - Leading bytes `isspace` (ctype.c's) gives true are skipped, then one
    `+` or `-`.
  - Base 0 reads `0x` or `0X` as base 16, a leading `0` as base 8, and
    otherwise base 10; base 16 takes an optional `0x` or `0X`.  A `0x`
    with no hex digit after it is the number 0, its end at the `x`.
  - The digits, `0`-`9`, then `a`-`z` and `A`-`Z` as 10 to 35, below the
    base, accumulate in `unsigned long long`, past its maximum only
    marked, so the library itself traps no `signedOverflow`; the end is
    the first byte not read, stored when `endptr` is not null.  Nothing
    converted gives 0 with the end at the start and `errno` unchanged.
  - The end is stored by `memcpy`, as bytes, not through a `char **`
    lvalue: 7.22.1.4p5 gives the store to the library and no lvalue
    type, so `strtol(s, (char **)&e, 10)` with `const char *e` keeps
    `e`'s declared type and traps nothing in detection mode, as the
    sanitizers are silent; in allocated storage the end's bytes take
    `char *`'s record (`copyTys`), as a store would.
  - On overflow, `strtol` and `strtoll` give `LONG_MAX` or `LONG_MIN` and
    `strtoul` and `strtoull` `ULONG_MAX`, with `errno` `ERANGE` (34).  A
    negative number is negated in the unsigned type (7.22.1.4p5), so
    `strtoul("-1")` is `ULONG_MAX` with no error; one past `ULONG_MAX` is
    `ULONG_MAX` and `ERANGE`.
  - `strtoll` and `strtoull` give `strtol`'s and `strtoul`'s values,
    `long long` being as wide as `long`.  `atoi` is
    `__lib_int(strtol(s, 0, 10))`; `atol` and `atoll` give `strtol`'s
    value, as glibc.
  - No function sets `errno` to 0 (7.5p3), so a call that converts in
    range leaves it as it found it.
  Their traps are their reads' at the program's call: a null string is
  `nullArg` in detection mode and `nullDeref` in defined mode, and a read
  past an unterminated array `arrayArg` in detection mode and `oobDeref`
  in defined mode (`libTrap`).
- **strtod, strtof and atof** (7.22.1.3, 7.22.1.1).  Steps of `ioCall`,
  as §5.20's functions are, declared by `stdlib.h` with their 7.22.1
  prototypes, `restrict` left out (`strtodCall`):
  - The string is read to its null through `argTrap`, each byte a load of
    an `unsigned char`, as §5.20's strings are (`strAt`), since 7.1.4p1
    makes the argument a string, as `strtol`'s string and `strcspn`'s set
    are read (below).  So
    every unterminated array is detected the same way, whatever byte
    follows the item: `{'1', ' '}` as `{'1', 'x', 'y', 'z'}`, each
    `arrayArg` in detection mode and `oobDeref` in defined mode, and a null
    string is `nullArg` and `nullDeref`.  A loop over a long string of
    numbers reads the rest of the string at each call.
  - The item (p3, p4) is the longest prefix after the white space that is
    an optional sign, then, case ignored: decimal digits with an optional
    point and an optional `e` exponent; `0x`, hexadecimal digits with an
    optional point and an optional `p` exponent; `inf` or `infinity`; or
    `nan` or `nan(chars)`, chars letters, digits and `_`, perhaps none
    (`fltItem`).  An exponent without digits is not part of it, `1e+x`
    ending after the `1`; `0x` with no hexadecimal digit after it is the
    `0` alone; `nan(` without its `)`, or with another character before
    it, ends after `nan`.  There is no binary prefix and no suffix:
    `0b1` ends after the `0`, `1.0L` before the `L`.
  - The value is the item's, read exactly and rounded once, to nearest,
    ties to even, to `double`, or for `strtof` straight to `float`
    (`fltRound`, over the item's digits and exponent as a ratio of two
    integers; `fltScale` decides an exponent far out of range alone).  A
    value past the greatest finite one, rounded, is an infinity of its
    sign, `HUGE_VAL` or `HUGE_VALF` (p10).  A minus sets the sign bit of
    every result, of a zero, an infinity and a NaN too.
  - A NaN is quiet.  Its payload is chars read as `strtoull` with base 0
    reads them, when it reads all of them, saturated at 2^64 - 1, and
    otherwise 0, cut to its low 51 bits for `double` and 22 for `float`,
    as glibc's: `nan(0x123)` is `0x7ff8000000000123`, `nan(12x)` and
    `nan` `0x7ff8000000000000`.
  - `errno` is `ERANGE` (34) on overflow, and on underflow as glibc sets
    it on x86-64: when the result is inexact and the value, rounded to 53
    or 24 bits with no least exponent, is below the least normal.  So
    `0x1p-1074`, an exact subnormal, leaves `errno` as it was, as
    does `0x1.fffffffffffff8p-1023`, which rounds to the least normal,
    and `0x1.fffffffffffff7p-1023`, which gives the same bits, sets it,
    as does any nonzero value that rounds to 0.  Nothing else sets it,
    and as any library function's it is stored where the program links
    `errno` (`setErrno`).
  - The end (p5) is the string's pointer past the item, with its
    provenance; with nothing converted the value is 0, the end the
    string's start (p7), and `errno` unchanged.  It is stored at a
    non-null `endptr` as `strtol`'s is, as 8 bytes and not through a
    `char **` lvalue, so a `const char *e` given as `(char **)&e` traps
    nothing; in detection mode allocated storage takes `char *` as its
    type.
  - `atof(s)` is `strtod(s, 0)`.  Out of `double`'s range its behavior
    is undefined (7.22.1p1); it gives `strtod`'s value and `ERANGE` in
    both modes, and no `convRange` (§5's deviation table).
- **convRange** (7.22.1p1).  An `atoi` value `int` cannot represent is
  undefined.  `__lib_int` is a `HeapFn` arm (`libInt`, `int (long)`),
  reached through the heap call's `Step` constructors as `__lib_ctype`
  is, declared by `lib.h` and only a library unit may declare it
  (`RejectUnsupported(__lib_int is the library's own)`).  In detection
  mode it traps `convRange` (J.2 119) at the program's call; otherwise it
  gives the value reduced to `int` by `mkVal`, glibc's `(int)strtol` (§5's
  deviation table).  The render includes no header for it.  `atol` and
  `atoll` are not checked: a value `long` cannot represent, as undefined
  (7.22.1p1), gives `strtol`'s limit and `ERANGE` in both modes, a gap in
  detection mode (§5's deviation table).
- **String search** (7.24.4, 7.24.5, 7.24.6.3).  `memchr`, `memcmp`,
  `strchr`, `strcmp`, `strcspn`, `strlen`, `strncmp`, `strrchr`, `strspn`
  and `strstr` are C in `string.c`, declared by `string.h` with their 7.24
  prototypes, `restrict` left out.  Each reads every byte as an `unsigned
  char` (7.24.1p3) through a pointer it walks along the array, and a
  comparison gives the difference of the first differing pair as
  `unsigned char`s (7.24.4p1), so only its sign is glibc's; a search
  returns its pointer with the `const` cast away, as 7.24.5 types it, and
  `strchr` and `strrchr` convert `c` and match the null too.  Their traps
  are their reads', at the program's call: a read past the array is
  `arrayArg` in detection mode and `oobDeref` in defined mode (`libTrap`),
  and a never-written byte that decides a comparison
  `indetUse`.  `strcspn`, `strspn` and `strstr` first read the set or
  needle to its null, as the address sanitizer's checks of them do, since
  7.1.4p1 makes it a string: an unterminated one is a read past the array
  even when
  the answer comes before its end.  `memcmp` reads all `n` bytes of both, as the sanitizers'
  `memcmp` checks do, so a size past either array is a read past it and a
  never-written byte among them `indetUse` even after the first
  difference (7.24.4.1p2, 7.24.1p1).  `strncmp`, `memcmp` and `memchr` read
  nothing for a size of 0, as glibc.
- **nullArg** (7.1.4p1).  glibc declares every pointer parameter of the
  ten nonnull, so each function first calls `__lib_nonnull` on each of
  them.  The check is a Lean model, since C code cannot raise the trap: a
  `HeapFn` arm (`libNonnull`, `void (const void *)`), reached through the
  heap call's `Step` constructors as `free` is, with no constructor or
  `step_iff` case of its own.  A null pointer is `nullArg` (J.2 108) in
  detection mode, whatever the size, as the undefined behavior
  sanitizer's nonnull check reports; in defined mode the check does
  nothing, so with a size of 0 the call reads nothing and gives 0 or a
  null pointer, as glibc does, and otherwise the first read is
  `nullDeref` (§5's deviation table).  Only a library unit may declare
  `__lib_nonnull`: a program's declaration is
  `RejectUnsupported(__lib_nonnull is the library's own)`, and `libs`
  names it, so the importer reads it as the program's other library
  functions; the render includes no header for it.  The functions in C
  report their reads' traps at the program's call: a null one there is
  the read's `nullDeref`, so in detection mode only the check gives
  `nullArg`, and a read past the array is `arrayArg` in detection mode
  and `oobDeref` in defined mode (below).
- **arrayArg** (7.1.4p1).  The functions modeled in Lean, the copying
  functions here and 7.21's (§5.20, §5.21), make their accesses through
  their pointer arguments as the library, not as the program: each read
  or store through one goes through `argTrap` (`Step.lean`), so in
  detection mode a null pointer is `nullArg` (J.2 108) and an access past
  the array the argument points into `arrayArg` (J.2 109, the bullet
  after 108: a pointer passed to a library function array parameter
  whose address computations and object accesses are not all valid).  In
  defined mode each stays the access's own, `nullDeref` or `oobDeref`;
  `deadDeref`, `indetUse`, `constWrite` and `literalWrite` are the
  access's in both modes.  Per function: `memcpy` and `memmove` read past
  the source or store past the destination, `memset`, `strcpy`,
  `strncpy`, `strcat` and `strncat` store past the destination, and
  `strcpy`, `strncpy`, `strcat` and `strncat` read a string past its
  array, each `arrayArg`; a null one of each is `nullArg` before any
  access (the check below); `puts`, `fputs`, `sscanf`, `strtod`,
  `strtof` and `atof`'s string, each read to its null, and
  `fgets`' destination, `printf`'s `%s`, `sprintf`'s and `snprintf`'s
  destination and the `scanf` family's stores are `nullArg` when null and
  `arrayArg` past the array.  The functions written in C, `strlen`,
  `strcmp`, `strncmp`, `strchr`, `strrchr`, `strstr`, `strspn`,
  `strcspn`, `memcmp`, `memchr` and the others in `frontend/lib`, read
  through their arguments by the program's own steps, so the runner
  relabels a trap raised inside a library frame (`libTrap`,
  `CSemantics/Run.lean`): an `oobDeref` there is `arrayArg` in detection
  mode, as `strcpy` past its array is, and `oobDeref` in defined mode.
  A `nullDeref` there is left as it is, so a null argument is `nullArg`
  only by `__lib_nonnull`, and removing one of those checks fails
  `runStrSearch`.  `runStrSearch` runs an unterminated argument of
  `strlen`, `memcmp`, `strspn`, `strcspn` and `strstr` to `arrayArg` in
  detection mode and `oobDeref` in defined mode.
- **Copies** (7.24.2, 7.24.3, 7.24.6.1).  `memcpy`, `memmove`, `memset`,
  `strcpy`, `strncpy`, `strcat` and `strncat` are declared by `string.h`
  with their 7.24 prototypes, `restrict` left out, are in `libs`, and are
  `HeapFn` arms (`heapCall`, `CSemantics/Step.lean`) reached through the
  heap call's `Step` constructors as `free` is, with no constructor or
  `step_iff` case of their own; the render includes `string.h` for them.
  Each call evaluates its arguments, then, in this order: in detection
  mode a null pointer argument traps `nullArg` (7.1.4p1), whatever the
  size; the bytes it reads; the overlap check; the stores; and it returns
  its destination.  An overlap is two byte ranges of one block that
  intersect, an empty range overlapping nothing, and traps `overlap`
  (J.2 100) in both modes, before any byte is stored.
  - `memcpy(d, s, n)` and `memmove(d, s, n)`: `n = 0` does nothing
    (7.24.1p2); `memcpy`'s `[d, d+n)` against `[s, s+n)` (7.24.2.1p2);
    the `n` bytes at `s` read by `loadBytes` and stored at `d` by
    `storeBytes`, so the cells go as they are: a pointer fragment keeps
    its provenance and a never-written byte stays indeterminate, and the
    accesses' traps are `memTrap`'s (`nullDeref`, `deadDeref`,
    `oobDeref`, `constWrite`, `literalWrite`), through `argTrap`.  `memmove` reads every byte
    before it stores one (7.24.2.2p2), so an overlap is copied as if
    through a temporary.
  - The effective types (6.5p6, third sentence) go with the bytes in
    detection mode (`copyTys`): the records lying wholly inside the bytes
    read, each byte's (`Mem.heapTys`) for allocated storage and each
    scalar's of the declared type (`leavesAt` over `Mem.effTys`) for a
    declared object, shifted to `d` and written as `recordEffTy` writes
    them, the bytes copied losing their own first, when `d`'s block is
    allocated.  A declared destination keeps its declared type.  So an
    `int` copied into allocated storage reads back as `int` and traps
    `aliasViolation` read as `short`.
  - `memset(s, c, n)`: `n = 0` does nothing; otherwise `n` bytes of
    `(unsigned char)c` (7.24.6.1p2) stored by `storeChars`, so in
    allocated storage they are untyped, as a character store leaves them.
    At most one byte past `s`'s block is formed, the first store that
    fails, so a size such as `(size_t)-1` traps as that store does.
  - `strcpy(d, s)`: the string at `s` by `strAt`, then `[d, d+len+1)`
    against `[s, s+len+1)` (7.24.2.3p2), then the string and its null
    stored by `storeChars`.
  - `strncpy(d, s, n)`: `n = 0` reads and stores nothing; otherwise at
    most `n` bytes of `s` by `strUpTo`, then `[d, d+n)` against the bytes
    read, the null included when it came before `n` (7.24.2.4p2), then
    those bytes and nulls up to `n` (p3), so a source of `n` bytes or more
    leaves `d` unterminated.  The nulls stop one byte past `d`'s block,
    as `memset`'s bytes do.
  - `strcat(d, s)`: `d`'s string and `s`'s by `strAt`, then
    `[d, d+|d|+|s|+1)` against `[s, s+|s|+1)` (7.24.3.1p2), then `s` and
    its null stored at `d+|d|`.
  - `strncat(d, s, n)`: `d`'s string by `strAt`, at most `n` bytes of `s`
    by `strUpTo` (none for `n = 0`), then `[d, d+|d|+k+1)`, `k` the bytes
    taken, against the bytes of `s` read (7.24.3.2p2), then those bytes
    and a null stored at `d+|d|`.
  The str copies store characters, so the bytes they write into allocated
  storage are untyped, the character-array row of §5's deviation table.
  The unsequenced check's footprint of a call (`ioFoot`,
  `CSemantics/Run.lean`) has the bytes each reads and stores, computed by
  the same `strAt` and `strUpTo`.  A copy through a pointer has the same:
  its first step resolves the callee (`fnOf`) and leaves the call by name,
  whose step `ioFoot` sees, the note naming the pointer
  (`tests/locations/call_order.c` `cp`, each copy and `memset` through a
  pointer).
- **ctype** (7.4).  `isalnum`, `isalpha`, `isblank`, `iscntrl`,
  `isdigit`, `isgraph`, `islower`, `isprint`, `ispunct`, `isspace`,
  `isupper`, `isxdigit`, `tolower` and `toupper` are C in `ctype.c`,
  declared by `ctype.h` with their 7.4 prototypes, in the `"C"` locale,
  the one every program starts in (7.11.1.1p4).  Each first calls
  `__lib_ctype` on its argument, then classifies it by comparisons on the
  `int`, with no table and no static object: upper `A`-`Z`, lower
  `a`-`z`, alpha the two, digit `0`-`9`, xdigit the digits, `A`-`F` and
  `a`-`f`, space ` ` and `\t` to `\r`, print 32 to 126, graph 33 to 126,
  blank ` ` and `\t`, cntrl 0 to 31 and 127, punct graph and not alnum,
  alnum alpha and digit (7.4.1); 128 to 255 and `EOF` are in no class.
  An `is` function returns the bit glibc's macro gives, upper 256, lower
  512, alpha 1024, digit 2048, xdigit 4096, space 8192, print 16384,
  graph 32768, blank 1, cntrl 2, punct 4, alnum 8, and otherwise 0.
  `tolower` and `toupper` map `A`-`Z` and `a`-`z` and give any other
  value as it is, except -128 to -2, which give `c + 256`, glibc's table.
- **ctypeArg** (7.4p1).  An argument neither `EOF` (-1) nor 0 to 255 is
  undefined.  `__lib_ctype` is a `HeapFn` arm (`libCtype`, `void (int)`),
  reached through the heap call's `Step` constructors as `__lib_nonnull`
  is, declared by `lib.h` and only a library unit may declare it
  (`RejectUnsupported(__lib_ctype is the library's own)`).  In detection
  mode it traps `ctypeArg` (J.2 113) at the program's call; otherwise it
  does nothing, so -128 to -2 give glibc's table result and a value
  outside -128 to 255 the comparisons', 0 and `c` itself, where glibc
  reads past its table (§5's deviation table).  The render includes no
  header for it.
- **setlocale** (7.11.1.1).  `locale.h` gives `NULL`, the `LC_` macros
  with glibc's values and `setlocale`, C in `locale.c`.  The locale stays
  `"C"`: a category outside 0 to 6 gives a null pointer; a null locale,
  a query, gives the string literal `"C"`; `"C"`, `"POSIX"` and `""`,
  compared by `strcmp`, give that same literal, `""` being `"C"` because
  the runs set no locale variables; any other name gives a null pointer
  and changes nothing (7.11.1.1p8).  The literal is read-only, so a store
  through the result traps `literalWrite`.  `errno` is not set.

Tests: `runLibLink` (`tests/GoldenTests.lean`, over
`tests/locations/absdiv.c`): each defined case, `abs`, `labs` and `llabs`
of 0, 1, -1, the maximum and the minimum plus 1, `div`, `ldiv` and
`lldiv` of each sign pair and of the limits, a `div_t` held, passed and
returned, and `errno` at the start, after a store and its three macros,
gives gcc's and clang's result at `-O0` and `-O2` in both modes;
`static int *ep = &errno;` is `NotConstantInit`; each
undefined case traps on the line of its call, its location naming no
library file, the minimum's `abs` the minimum in defined mode; the render
includes `stdlib.h`, `string.h` and `errno.h`, holds none of the library,
compiles, and gives the defined cases' results.  `runStrSearch` (over
`tests/locations/strsearch.c`): each function on empty and one-byte
strings and with a match at the start, the middle, the end and none,
`strchr` and `strrchr` of the null, `strstr` with an empty needle,
`strspn` and `strcspn` with an empty set, `strncmp` and `memcmp` with `n`
shorter and longer than the strings and bytes above 127, gives gcc's and
clang's result at `-O0` and `-O2` in both modes; `strlen` of an
unterminated array, `memcmp` past one and `memcmp` past two arrays that
differ in their first byte, and `strspn`, `strcspn` and `strstr` with an
unterminated set or needle whose answer comes before its end, trap
`arrayArg` in detection mode and `oobDeref` in defined mode, and `memchr`
over a never-written byte `indetUse` on the line of the call in both
modes; `strlen`, `strcmp` and `strstr` of a null pointer trap `nullArg`
in detection mode and `nullDeref` in defined mode, and `memcmp`, `memchr`
and `strncmp` of one with a size of 0 trap `nullArg` in detection mode
and give 0 or a null pointer in defined mode; a null known only at run
time for each pointer parameter those leave, `strchr`'s, `strrchr`'s,
both of `strspn`'s and `strcspn`'s, and the second of `strcmp`'s,
`strncmp`'s and `memcmp`'s and the first of `strstr`'s, traps `nullArg`
in detection mode, and in defined mode `nullDeref`, or gives 0 for
`strncmp` and `memcmp` with a size of 0; the render starts with
`string.h`'s include, holds no `__lib_`, and compiles.  `runStrCopy`
(over `tests/locations/strcopy.c`): each copying function with `n` of 0,
1 and the whole array, `strncpy`'s null padding and its unterminated copy,
`strncat` with `n` shorter and longer than `s`, `memmove` over overlapping
ranges both ways, `memset` of 0, 255 and 300, a struct holding a pointer
copied by `memcpy` and the copied pointer dereferenced, and an `int`
copied by `memcpy` and `memmove` into allocated storage and read as
`int`, gives gcc's and clang's result, a hash of the destination's bytes,
at `-O0` and `-O2` in both modes.  In Lean only: that copy read as
`short` traps `aliasViolation` in detection mode and gives the bytes in
defined mode; an uninitialized `int` copied by `memcpy` and used traps
`indetUse`; a character loop's copy and `memset` into allocated storage,
then read as `short`, do not trap.  Each overlap traps `overlap` in both
modes on its line; `memcpy`, `memset` and `strncpy` of a null pointer
with a size of 0 trap `nullArg` in detection mode and return it in
defined mode; `memcpy(NULL, s, 4)` and `strcpy(NULL, s)` trap `nullArg`
in detection mode and `nullDeref` in defined mode, as do `memmove`,
`strcat` and `strncat` to a null pointer and `strcpy` and `strncpy` from
one, each null known only at run time, while `memmove` from one with a
size of 0 returns its destination in defined mode; a store past the array,
`memset` and `strncpy` with a size of `(size_t)-1` included, and a read
past the source trap `arrayArg` in detection mode and `oobDeref` in
defined mode, and `strcpy` into a string
literal `literalWrite`.  gcc's build under the oracle's gcc+ubsan+asan
flags reports `memcpy-param-overlap`, `strcpy-param-overlap`,
`strncpy-param-overlap`, `strcat-param-overlap` and
`strncat-param-overlap` for the five overlaps and nothing for a defined
case.  `runCtype` (over `tests/locations/chars.c`): each of the fourteen
functions on `EOF`, 0, `'\t'`, `' '`, `'0'`, `'9'`, `'A'`, `'Z'`, `'a'`,
`'z'`, `'_'`, 127 and 200, `setlocale` of `"C"`, `"POSIX"`, `""`, a
query, `"fr_FR"`, category 99, and a query after a failed request, gives
gcc's and clang's result at `-O0` and `-O2` in both modes, the native
runs with every locale variable glibc reads removed; `isalpha(-2)`,
`toupper(-50)` and `isdigit(-128)` give glibc's table result in defined
mode, natively too, and trap `ctypeArg` on their lines in detection mode;
`isalpha(256)` and `tolower(1000)` trap `ctypeArg` in detection mode and
give the comparisons' result in defined mode, in Lean only, and so do
the other ten classes of 256; a store through `setlocale`'s result traps
`literalWrite` in both modes.
`runStrto` (over `tests/locations/strto.c`): `strtol` in bases 0, 2, 8,
10, 16 and 36, the prefixes `0x`, `0X` and `0` and a lone `0x`, each
leading whitespace byte, `+` and `-`, an empty string and one with no
digits, `LONG_MAX`, `LONG_MIN` and one past each, `strtoul` of -1 and of
a negative number past `ULONG_MAX`, `strtoll`, `strtoull`, bases 1 and
37, a null `endptr`, `errno` left as a call found it, and `atoi`, `atol`
and `atoll` in range, each a mix of the value, the end's offset and
`errno`, gives gcc's and clang's result at `-O0` and `-O2` in both modes;
`atoi("99999999999")` and `atoi("-2147483649")` give glibc's value in
defined mode, natively too, and trap `convRange` on their lines in
detection mode; `atoi(0)` and `strtol(0, 0, 10)` trap `nullArg` in
detection mode and `nullDeref` in defined mode, and `strtol` of an
unterminated `char[2]` `arrayArg` in detection mode and `oobDeref` in
defined mode; `strtol` and `strtoul` storing into a
`const char *` end through a `(char **)` cast give gcc's and clang's end
offsets in both modes, with no trap.
`runStrtod` (over `tests/locations/strtod.c`): `strtod` and `strtof` on
each string and `atof` on the named ones, 1573 rows, give the result's
bits, the end's offset and `errno` as gcc's and clang's builds give them
at `-O0` and `-O2`, in both modes.  The 151 named strings are overflow and
the greatest finite values, subnormals and values that round to 0, both
sides of the least normal, exponents of twenty digits, values double
rounding would change, every place an item ends, white space of each
kind, infinities and NaN payloads; 560 strings from a fixed seed are
decimal and hexadecimal digits with a point and an exponent, and points
halfway between two neighbouring values, a third at the least exponent,
written in hexadecimal and in all their decimal digits, with the
decimals just below and above each.  In both modes too: `errno` kept by an
exact subnormal and by an empty string, the three called through function
pointers, a `const char *` end, an end in allocated storage, a write
through the end and a parsing loop.  A null string and an unterminated
`char[2]` trap on their lines, and so do arrays with no null whatever
follows the item, `{'1', ' '}`, `{'1', 'x', 'y', 'z'}` and `{' ', '1',
','}`, as do a byte never written (`indetUse`)
and in detection mode the read as a
`long` of an end stored in allocated storage (`aliasViolation`).  Two calls
that both set `errno`, or store one end, are an order note (§5.7), as is
one beside a store to its string, and two that do neither none, in a
`switch` case too; the elaborated program's render compiles with gcc.
pytest:
`tests/test_frontend.py::test_lib_units`,
`tests/test_frontend.py::test_float_lib_decls`,
`tests/test_frontend.py::test_string_decls`,
`tests/test_oracle.py::test_std_headers_agree` with `EDOM`, `ERANGE`,
`EILSEQ`, the `LC_` macros and the three structs' sizes, and
`tests/test_oracle.py::test_ctype_agrees`, which runs
`tests/oracle/ctype_all.c`, the fourteen functions on -1 to 255, under
gcc and clang against glibc and under the semantics, one stdout and exit
code.

Corpus, program-level programs (§5.20) at zero divergence against the
five builds and in both modes on every DEFINED vector.  `tokenize` reads
stdin with `fgets`, cuts the newline `memchr` finds and splits each line
into words by `strspn` and `strcspn` over blanks and commas; it matches a
keyword by `strcmp` and a `no` prefix by `strncmp`, splits `key=value` at
`strchr`'s `=`, names a file's suffix by `strrchr`, gives where `strstr`
finds a needle, orders two fields by `memcmp` and pads by the widest
`strlen`; an unknown keyword or a missing operand is a line on stderr and
status 1.  `num_parse`, `driver [-b BASE] [-g GROUP] [-u] [-l] NUM...`,
takes the base from `atoi` and the group from `atol` and `atoll`, and
converts each number by `strtol`, `strtoll`, `strtoul` or `strtoull` by
flag, `errno` set to 0 before each call, checking `endptr` for no digits
and trailing bytes and `errno` for `ERANGE` on each, both limits and
`strtoul` of a negative number among them; it prints each signed number's
magnitude and its quotient and remainder by `abs` and `div`, `labs` and
`ldiv` past `int`, or `llabs` and `lldiv`; a bad flag, base or group
gives status 2.  `char_class` calls `setlocale(LC_ALL, "C")` and checks
its name, reads stdin with `getchar`, counts each byte as an `unsigned
char` in the twelve classes, `EOF` in none, control bytes, `DEL` and
bytes above 127 among them, and prints the input folded by `toupper` and
`tolower`, cut at 47 bytes.  `buf_shift` edits one line in a block it
allocates by commands in its arguments: `strcpy`, `strncpy` padded and
cut, `strcat`, `strncat` shorter and longer than its source, an insert
and a delete by `memmove` over the overlapping tail, a yank into a block
of its own and a doubling through a fresh one by `memcpy`, a paste, and a
clear by `memset`; a command that does not fit is a line on stderr and
status 1.  Its two UB vectors are a `memcpy` within the line between
overlapping ranges, `memcpy-param-overlap` under the address sanitizer,
and a paste before any yank, `memcpy` of a null pointer with a size of
0, `invalid-null-argument` under the undefined behavior sanitizer's
nonnull check; `runDetectOracle` runs each vector a program's
`bench/baseline/<name>.ub.txt` lists as `main` in detection mode and
requires a trap the label allows, `overlap` for the five
`*-param-overlap` labels and `nullArg` for `invalid-null-argument`.
Every function of this section is called by a DEFINED vector.  No
DEFINED vector gives `atoi` a value out of `int`, a ctype function a value
out of range or `abs` a minimum, since a DEFINED vector runs without a
trap in detection mode; those stay `runStrto`'s and `runCtype`'s.
`float_calc`, `driver [-f] [-s SCALE] EXPR...`, evaluates `+ - * /` and
parentheses over the numbers `strtod` reads, or `strtof` with `-f`, by
recursive descent: `endptr` moves it past each number, and gives no number
in `1+` and the bytes left in `1e` and `0x`; `errno`, 0 before each call,
gives `ERANGE` for `1e309`, `1e-400` and `4.9e-324` and not for the exact
`0x1p-1074`; the scale is `atof`'s, `abc`'s 0 rejected with status 2.  It
prints each result by `%.17g` and `%a`, and an error or a result that is
not a number is a line on stderr and status 1.

## 5.23 Floating point

ADR `0041-floats.md`, and `0043-float-math.md` and
`0050-lib-coverage.md` for `math.h`.  `float` and
`double` are the real floating types
(C11 6.2.5p10), binary32 and binary64 (Annex F, F.2).

- **Types.**  The front end gives `float` and `double` as `"float"` and
  `"double"`, a const one as `{"const": true, "type": "float"}`, through a
  typedef as any type; they are `CType.float false` and `CType.float
  true`.  `long double` is rejected as `RejectLongDouble`, there being no
  80-bit floating type to translate it to, and any `_Complex` type as
  `RejectComplex`; a typedef of either, or of a struct with such a member,
  carries that reason after its name.
- **Constants.**  A floating constant (6.4.4.2), decimal or hexadecimal,
  is read exactly from its text and rounded once, to nearest, ties to
  even (F.5), to its own type: `double` with no suffix, `float` with `f`
  or `F`, straight from the text, never through `double`, so
  `1.00000005960464477550f` is `0x3f800001`, where rounding through
  `double` gives `0x3f800000`.  A subnormal result is kept.  The front
  end emits `{"kind": "fltlit", "type": "double", "bits": N}`, N the bit
  pattern, so no floating value passes through JSON text; it is
  `CExpr.fltlit dbl bits`, of type `CType.float dbl false`, and
  evaluates to `Value.flt dbl bits`.  A constant that rounds to an
  infinity, or a nonzero one that rounds to 0, is `RejectFloatRange` at
  the constant, as gcc's `-Woverflow` under `-Werror` rejects it; one
  with `l` or `L` is `RejectLongDouble`.  A constant is never negative:
  `-1.5` is unary `-` on `1.5`.
- **Values.**  A floating value is its bit pattern (`Value.flt`), below
  2^32 or 2^64, so copying, passing and returning one keeps every bit, a
  signaling NaN's payload included, as gcc and clang do at `-O0`.  It is
  zero when its bits but the sign bit are 0, either zero (6.3.1.2).
- **Sizes and bytes.**  `float` has size 4 and alignment 4, `double` size 8
  and alignment 8 (ABI 3.1.2), so `struct { char c; double d; float f; }`
  has size 24, alignment 8, and its members at 0, 8 and 16.  A floating
  object is stored as the unsigned integer of its size holding its bits,
  little-endian, so a character type, a union member and `memcpy` see
  the bytes gcc and clang give (6.2.6.1p4, 6.5.2.3p3).  A floating object
  never written reads as an indeterminate value (§5.2), and a floating read
  of a stored pointer's bytes exposes its object as an integer read does
  (§5.12).
- **Effective types.**  `float`, `double` and every integer type are
  distinct for 6.5p7 (§5.14): in detection mode a `float` object read
  through an `unsigned int` or a `double` lvalue traps `aliasViolation`; a
  character type reads any of its bytes.
- **Expressions.**  A floating object is declared, initialized and
  assigned from an arithmetic value, passed to a parameter and returned
  from a function of its type, converted as below, and its address taken,
  its members and elements reached as any object's; a `double` constant
  is a value of `double`, a `float` one of `float`.  A static's
  initializer is an arithmetic constant expression, as below.  A
  floating bit-field is rejected (6.7.2.1p5).
- **Operators.**  The usual arithmetic conversions (6.3.1.8) with a
  floating operand convert the other to `double` when either is
  `double`, else to `float` (`usualFltType`, which `typeOf`'s
  `arithType` and `conv` share as they share `usualArithType`), an
  integer rounded once as below; `FLT_EVAL_METHOD` is 0, so a `float`
  operation is computed in `float`.  `+ - * /` compute a `float` through
  Lean's `Float32` and a `double` through `Float`, each rounded to
  nearest even (F.3), and then x86-64 SSE's NaN rules are applied on the
  bits (`applyFlt`), since Lean canonicalizes NaNs: a NaN operand
  propagates, quieted, and of two NaNs the left operand's; an invalid
  operation with no NaN operand (`inf - inf`, `0 * inf`, `0 / 0`, `inf /
  inf`) gives the default NaN, negative and quiet, `0xffc00000` or
  `0xfff8000000000000`, but in a static's initializer (`Env.fold`, set
  by `initStatics`), where it is the positive one, `0x7fc00000` or
  `0x7ff8000000000000`, as gcc and clang fold it at translation time.
  Division by zero gives an infinity, or the
  default NaN for `0 / 0`, never `divByZero`, in either mode; overflow
  gives an infinity; no floating operation traps (F.9).  Unary `-` flips
  the sign bit only, so a NaN keeps its payload, quiet or signaling;
  unary `+` is its promoted operand (6.5.3.3p2), on an integer operand
  too.  `< <= > >= == !=` compare values: -0 equals +0, and with a NaN
  operand each is false but `!=`, which is true (6.5.8p6, 6.5.9p3,
  F.9.3).  `!`, `&&`, `||`, `?:`'s condition and every statement's
  condition compare with 0 (`isZero`), so either zero is false and a NaN
  or a subnormal true.  `?:` with arithmetic arms has their common type
  (6.5.15p5).  `++`, `--` and `x op= y` (6.5.16.2p3) keep their lowering:
  `x + 1` with the `int` 1 converted by the usual conversions, `x op y`
  likewise, and the result converted back to `x`'s type, so `int i = 3;
  i += 0.5` leaves 3, `float f; f *= 3` multiplies in `float`, and a
  result out of `x`'s integer type's range traps `floatRange` in
  detection mode as any conversion does.  An indeterminate operand gives
  an indeterminate result, a floating divisor too, no value of which is
  undefined.  Of two NaNs under `+` or `*`, gcc's `-O0` keeps the one
  its operand order puts first, which depends on the operands' form (a
  variable, a call, a conversion) and not on their order: `a + b` of two
  variables keeps `a`'s, `f() * g()` of two calls `g()`'s; clang keeps
  the left operand's of a binary operator, as the semantics does (§5
  deviation table), but where the right operand of `+` or `-` is a
  product.  In `x += y` and `x *= y` clang keeps `y`'s when `x` already
  has the operation's type, and the semantics does too: the elaborator
  lowers them to `y + x` and `y * x` (`compBin`).  There gcc keeps `y`'s
  when `y` is a call or a conversion, `x`'s when it is a variable, and
  when it is an array element `y`'s if `x` is one too and `x`'s if `x`
  is a static.  When `x` is converted, `float x; x += d`, and under `-=`
  and `/=`, the semantics and clang keep `x`'s.  One form measured
  agrees with neither compiler: in `a + b * b` of variables both keep
  the product's NaN and the semantics `a`'s; in `a - b * b` and
  `a -= b * b` clang keeps the product's and gcc, as the semantics,
  `a`'s.  On operands read from volatile objects (`runFltMatrix`), both
  compilers keep the left NaN of two of one type under each of `+ - *
  /`, and of a `float` plus a `double`; of a `double` plus a `float`,
  gcc keeps the `float`'s, widened, and clang the left.
- **Rejections.**  `%`, `&`, `|`, `^`, `<<`, `>>` and `~` with a floating
  operand, and their compound assignments, a `switch` whose controlling
  expression is floating (6.8.4.2p1), and pointer arithmetic, `+=`, `-=`
  or a subscript whose integer side is floating (6.5.6p2, 6.5.2.1p1) are
  `BadOperands op l r` with the operand types (`l` = `r` for `~` and
  `switch`, `op` `[]` for a subscript).
- **Conversions.**  Every integer type converts to both floating types,
  both to every integer type, and each to the other, implicitly at an
  assignment, an initialization, a prototyped argument and a return
  (6.5.16.1p1: any arithmetic source into any arithmetic destination),
  and by a cast (6.5.4); the elaborator makes each implicit one a cast
  wherever the two types differ.  A cast between a pointer and a floating
  type is `BadCast` (6.5.4p4), and a pointer is not assignable to a
  floating object nor a floating value to a pointer (`NotAssignable`).
  An indeterminate value converted stays one.
  - An integer to a floating type is rounded once, to nearest even,
    straight to that type (6.3.1.4p2, F.4), never a `float` through
    `double`: `(float)16777217` is `0x4b800000`, and `(float)` of the
    `unsigned long long` `0x8000008000000001` is `0x5f000001`, where
    rounding through `double` gives `0x5f000000`.  `intToFlt` converts
    through Lean's `Int64` or `UInt64` conversion to `Float32` or
    `Float`, each one correctly rounded conversion.
  - `float` to `double` is exact; `double` to `float` rounds to nearest
    even, a value past `float`'s greatest an infinity (6.3.1.5, F.6),
    never a trap.  A NaN is converted on its bits, since Lean's floating
    operations canonicalize NaNs, as SSE's `cvtss2sd` and `cvtsd2ss`
    give it: quieted, its sign kept, its payload shifted left 29 bits to
    `double`, or its top 22 payload bits kept to `float` (`fltToFlt`).
  - To `_Bool` (6.3.1.2) a floating value gives 0 when it compares equal
    to 0, either zero, and 1 otherwise, a NaN and an infinity included;
    never a trap.
  - A floating value to another integer type gives its integer part,
    toward zero, computed exactly from the bits (`fltTrunc`), when the
    type can represent it (6.3.1.4p1).  When it cannot, or the value is
    an infinity or a NaN, the behavior is undefined (J.2 17): detection
    mode traps `floatRange` at the conversion, as clang's
    `-fsanitize=float-cast-overflow` reports it, and defined mode gives
    plain gcc's `-O0` value (`fltToInt`), measured natively: gcc's
    `cvttss2si` or `cvttsd2si` gives the least value of its width out of
    range, at 32 bits for `int` and the narrower types, then reduced
    modulo the type's width, and at 64 bits for `unsigned int`, `long`
    and `long long`, then reduced; an `unsigned long` or `unsigned long
    long` from 2^63 up, +inf included, converts the value less 2^63 and
    adds 2^63 back.  So `(int)` of a NaN is -2147483648, `(short)1e10`
    0, `(unsigned)-1.0` 4294967295, `(unsigned long)` of 2^64 0.
    Plain clang's `-O0` gives 2^63 for `unsigned long` and `unsigned long
    long` from 2^64 up and of +inf, and gcc's value everywhere else; the
    test lists those rows.
- **Calls.**  A floating parameter takes its argument converted to its
  type, an integer one included, and a floating result is returned
  converted to the function's type (6.5.2.2p7, 6.8.6.4p3).  The default
  argument promotions (6.5.2.2p6) make a `float` a `double`
  (`argPromote`): an argument past a prototype's parameters, as in
  `printf`'s `...`, is cast to `double` (`castArgsAt`), so `printf("%d",
  f)` with a `float` `f` is `BadFormat` as for a `double`, and `%f`
  prints either (§5.21).  A pointer is not promoted, so scanf's `%f` takes
  a `float *` and its `%lf` a `double *`, neither the other's (§5.21).  A
  call
  through a declaration without a prototype passes each argument
  promoted: it is a call through the definition's prototype when every
  promoted argument's type is its parameter's (`matchNp`), so a `float`
  to a `double` parameter is defined, and otherwise traps `argType` on
  its line, as a `float` to an `int` parameter or an `int` to a `double`
  one does (§5.19).  A definition with a `float` parameter and a
  declaration of it without a prototype are `ConflictingTypes`
  (6.7.6.3p15), the promotions changing that parameter.
- **`float.h`.**  The repo's own header (`frontend/include/float.h`)
  gives gcc's x86-64 values (5.2.4.2.2): `FLT_RADIX` 2, `FLT_ROUNDS` 1,
  `FLT_EVAL_METHOD` 0, `DECIMAL_DIG` 21, and for `FLT_` and `DBL_` each
  of `MANT_DIG`, `DIG`, `DECIMAL_DIG`, `MIN_EXP`, `MIN_10_EXP`,
  `MAX_EXP`, `MAX_10_EXP`, `HAS_SUBNORM` as integer constants and `MAX`,
  `EPSILON`, `MIN`, `TRUE_MIN` as hexadecimal floating constants of
  their own type, `FLT_MAX` `0x1.fffffep+127F`.  No `LDBL_` macro, as
  `long double` is rejected.
- **`math.h`.**  The repo's own header (`frontend/include/math.h`) defines
  7.12p3 to p5's constants and four of 7.12.3's macros, each as the
  builtin gcc and clang have for it, and declares the eight exact
  functions, each in `double` and in `float`, `pow` and `expf`, below.
  - `HUGE_VAL` is `__builtin_huge_val()`, the `double` infinity
    `0x7ff0000000000000`, `INFINITY` `__builtin_inff()`, the `float`
    infinity `0x7f800000`, and `NAN` `__builtin_nanf("")`, the positive
    quiet `float` NaN `0x7fc00000`.  Each is a `fltlit` node with those
    bits, so it may stand in a static's initializer.
  - `isnan(x)`, `isinf(x)`, `isfinite(x)` and `signbit(x)` are
    `__builtin_isnan(x)`, `__builtin_isinf_sign(x)`,
    `__builtin_isfinite(x)` and `__builtin_signbit(x)`, each a unary
    operator, `{"kind": "unop", "op": "__builtin_isnan", "e": E}`
    (`fltClass`).  The operand is a `float` or a `double`, not promoted,
    and is evaluated once; any other is `BadOperands` with the builtin's
    name.  The result is an `int`, computed from the bits (`evalClass`):
    `isnan` and `isfinite` 0 or 1, `isinf` 1 for +inf, -1 for -inf and 0
    otherwise, `signbit` 0 or 1, 1 for -0 and a NaN whose sign bit is set
    too.  C says only nonzero for a true one; gcc's `signbit` of a
    negative `float` is -2147483648 (§5 deviation table).  None traps, a
    signaling NaN's included; an indeterminate operand gives an
    indeterminate result.
  - The front end reads the seven builtins with or without the header, as
    the compilers do, unless an object of the program has the name, and
    any other argument list is `RejectUnsupported(arguments of
    <builtin>)`.
  - Eighteen functions are modeled, as below: eight in two types, `pow`
    and `expf`.  A call or a designator of any
    other of 7.12, in its `double`, `float` or `long double` form (`sin`,
    `sinf`, `sinl`; `powf`, `exp` and `sqrtl` too), or of `fpclassify`,
    `isnormal`, `isgreater`, `isgreaterequal`, `isless`, `islessequal`,
    `islessgreater` or `isunordered`, that the program does not define is
    `RejectUnsupported(math.h's <name>)`, with or without the header or a
    declaration.
  - A function or an object a program defines at file scope under a name of
    7.12, one of the eighteen or any other, is its own when it is `static` and
    the unit does not include `math.h`.  7.1.3p1 reserves the name
    otherwise, with external linkage always and at file scope once the
    header is included, and defining it is undefined (7.1.3p2): gcc and
    clang may still call the library's, 5 for a call `fmax(2, 5)` of a
    program's `fmax` that multiplies.  So it is
    `RejectUnsupported(definition of <name>)`, the eight macros' names
    included though C reserves those only with the header, and an external
    object with one of the eighteen's names, or any after the header, is
    `RejectUnsupported(<name> declared as an object)`.  `tests/test_frontend.py::test_math_header` has the rejected
    forms of the other names, `::test_own_lib_names`,
    `::test_float_math_decls` and `::test_expf_unit` the eighteen's, and
    `tests/test_oracle.py::test_own_lib_names_agree` runs a program's own
    `round` and `pow` against gcc and clang, in both modes.
  - With the header included, a parameter or a block-scope object named as
    one of the eighteen, `round` or `floorf`, is `RejectUnsupported(round hides
    the library function)`, as with any library function a header declares,
    though C allows it (6.2.1p4) and gcc and clang run it.  One named as
    another of 7.12, `log` or `exp`, is an ordinary object.
- **`math.h`'s exact functions.**  `fabs`, `sqrt`, `ceil`, `floor`,
  `round`, `trunc`, `fmod` and `fma` (7.12.7.2, 7.12.7.5, 7.12.9.1,
  7.12.9.2, 7.12.9.6, 7.12.9.8, 7.12.10.1, 7.12.13.1) are steps of
  `ioCall`, as `strtod` is (§5.22), on `double` operands converted by the
  prototype, so each may be called through a pointer; and so are their
  `float` forms in the same clauses, `fabsf` to `fmaf`, on `float` operands
  with a `float` result.  Each result is
  computed from the operands' bits on integers alone (`mathVal`), exact or
  rounded once, to nearest even, by the function the string conversions
  use (`fltRound`), never through the runtime's own operations.  None
  traps in either mode.
  - One definition gives both types (`mathAbs`, `mathInt`, `mathSqrt`,
    `mathMod` and `mathFma`, `CSemantics/Runtime.lean`), told which by a
    flag, so each rule below is the `float` form's too, with its own type's
    bits.  No `float` result goes through `double`: `fabsf` leaves a
    signaling NaN signaling, which the conversion would quiet, and `fmaf`
    rounds its exact sum to `float` at once.  `fmaf(0x1.001p0f,
    0x1.001p0f, 0x1p-80f)` is `0x1.002002p0f`, since `z` puts the sum above
    the midpoint of two floats; rounded to `double` first it would be the
    midpoint, and then `0x1.002p0f`.
  - `fabs` clears the sign bit and changes nothing else, a NaN's
    included, a signaling one's too (F.10.4.2).
  - `floor`, `ceil`, `trunc` and `round`, whose halves go away from zero,
    give the integer exactly, with the operand's sign on a zero, so
    `ceil(-0.5)` is -0 and `round(0.49999999999999994)` 0; an integer, a
    zero or an infinity is itself (F.10.6).
  - `sqrt` takes the integer root of the significand scaled to 110 bits
    or more, so of 55 or more bits, appends a bit that is 1 when the root
    is inexact, and rounds that once; a zero of either sign and +inf are
    themselves (F.10.4.5).
  - `fmod(x, y)` is the remainder of the two significands at their lesser
    exponent, exact, with `x`'s sign, on a zero too, so `fmod(-6.0, 3.0)`
    is -0; a finite `x` with an infinite `y` is `x` (F.10.7.1).
  - `fma(x, y, z)` forms `x * y + z` as one integer times a power of two
    and rounds it once, so `fma(0x1.0000000000001p0,
    0x1.0000000000001p0, -0x1.0000000000002p0)` is `0x1p-104`, where the
    product rounded first gives 0.  An exact zero sum is -0 only when the
    product and `z` are both negative; an infinite product or `z` gives
    its infinity (F.10.10.1).
  - An invalid operation with no NaN operand gives the default NaN,
    `0xfff8000000000000`, or `0xffc00000` in `float`: `sqrt` of a value below zero, -inf included,
    `fmod` of an infinite `x` or a zero `y`, `fma` of an infinity times
    zero or of infinities that cancel.  `sqrt` and `fmod` then set `errno`
    to `EDOM` (33) where the program links it, as glibc does (7.12.1p2).
    Nothing else sets it: not `fma`, invalid or overflowing, and no
    function given a NaN.
  - A NaN operand comes back quieted, its sign and payload kept, but from
    `fabs`.  Of two, `fmod` gives `x`'s; of several, `fma` gives `y`'s
    first, then `x`'s, then `z`'s, and `z`'s for an infinity times zero
    plus a NaN.  These are the values of gcc's `-O0` and clang's `-O0` and
    `-O2` builds on run-time operands; of three constants, clang's `-O0`
    too computes `fma` at translation time, and gives another NaN in some
    cases (§5 deviation table).  gcc's `-O2`, which expands some calls in line, gives
    another NaN in three cases: `floor`, `ceil` and `trunc` give a
    signaling NaN back as it is; `fmod` of two NaNs keeps, once they are
    quieted, the one of greater significand, and of equal ones the
    positive; and `fma` with both `x` and `y` a NaN keeps `x`'s.  C
    specifies none of these choices (6.2.6.1, F.2.1).
- **`pow`** (7.12.7.4) is a C unit of the library, `frontend/lib/math.c`
  (§5.22), linked when a program names it, so it may be called through a
  pointer, and a call runs some 190 steps.  C does not fix its last
  bit; the unit computes the algorithm the native library has, `exp(y *
  log(x))` with the logarithm in two parts, from two tables of 128
  entries, off by at most some 0.54 units in the last place and so not
  always the correctly rounded value.
  - The native library runs a build for processors with a fused
    multiply-add, on which the bits depend.  The unit follows it: each
    `fma` of the source, and each product that is only a term of a sum, is
    a call of `fma`, the exact step above.
  - Special cases (F.10.4.4): `pow(x, 0)` and `pow(1, y)` are 1 for any
    `x` and `y`, a quiet NaN included; `pow(-1, y)` is 1 for an infinite
    `y`; a zero or an infinite `x` gives a zero or an infinity, negative
    when `x` is and `y` is an odd integer; a negative `x` to an integer
    `y` is negative for an odd one.
  - Any other NaN operand comes back quieted, `x`'s of two, its payload
    kept and its sign too, but that a negative NaN `x` to an odd integer
    `y` comes back positive, as `pow(-NAN, 1.0)` does; and a
    signaling one does in `pow(x, 0)` and `pow(1, y)` too, where a quiet
    one gives 1.
  - A negative finite `x` to a finite `y` that is no integer gives the
    default NaN and sets `errno` to `EDOM`.
  - `errno` is `ERANGE` for a finite `x` and `y` whose result overflows or
    rounds to 0, and for a zero `x` to a finite negative `y`, whose result
    is an infinity.  It is left as it was otherwise: by a nonzero
    subnormal result, by a NaN operand and by an infinite one.
  - A call with constant operands gives the same, as clang's `-O0` does.
    gcc computes some at translation time, at `-O0` too, with other last
    bits, no `ERANGE` and another sign of a negative NaN (§5 deviation
    table), so the differentials below
    take their operands at run time.
  - None of it traps in either mode.  Two calls that both set `errno` in
    one expression are an order note (§5.7).
- **`expf`** (7.12.6.1) is a C unit of the library too, in a file of its
  own, `frontend/lib/mathf.c`, and a call runs some 50 steps.  C does not
  fix its last bit; the unit computes the algorithm the native library
  has, off by at most some 0.502 units in the last place.  In `double`,
  `x` times 32/ln2 is an integer `k` and a rest `r` of at most a half; the
  result is 2^(k/32), from a table of 32 entries, times a polynomial of
  degree three for 2^(r/32), rounded once to `float`.
  - `r` is `fma(32/ln2, x, -k)`, as the native library's build for
    processors with a fused multiply-add has it: with the product rounded
    first two of all inputs give another last bit, `0x4202422f` and
    `0xc27c65d9`.  Each other product that is only a term of a sum is a
    call of `fma` as well, as in `pow`; fused or not, the results are the
    same.
  - Special cases (F.10.3.1): 1 for a zero of either sign, +inf for +inf
    and 0 for -inf, `errno` left as it was by each.  A NaN comes back
    quieted, its sign and payload kept.
  - `errno` is `ERANGE` for a finite `x` in three cases: above
    `0x1.62e42ep6`, some 88.72, where the result is an infinity; below
    `-0x1.9fe368p6`, some -103.97, where it is 0; and between that and
    `-0x1.9d1d9ep6`, some -103.28, where e^x is less than the least
    subnormal and the result is that subnormal.  Any other subnormal
    result leaves it.
  - A call with a constant operand gives the same, as clang's `-O0` does;
    gcc computes one with a normal result at translation time, correctly
    rounded (§5 deviation table).
  - None of it traps in either mode, and two calls that both set `errno`
    in one expression are an order note, as for `pow`.
- **Constant expressions.**  A static of arithmetic type takes an
  integer constant expression, folded to its value as before, or an
  arithmetic constant expression (6.6p8, `arithConst`): integer constant
  expressions and floating constants under the operators a floating
  operand takes, `?:` and `math.h`'s classifications among them, and casts
  between arithmetic types, so `static double d = 1.0 / 3;`, `static float
  f = 2;`, `static int i = 2.5 * 2;`, `static double t = 1 ? 0.5 : 2.0;`
  and `static int n = isnan(NAN);`.  The
  elaborator keeps it as its elaborated expression, cast to the static's
  type, and `initStatics` evaluates it with `evalExpr` before the run,
  so its value is the run's by construction, but for an invalid
  operation's NaN below (F.8.5's translation-time evaluation gives the
  same in round to nearest).  One whose evaluation
  traps, whose integer arithmetic overflows (6.6p4), or whose value is
  outside the integer type it converts to (`fltFits`), as `static int i
  = 1e10;`, is `NotConstantInit`.  A `?:` there, each operand an
  arithmetic constant expression (6.6p3, p8), is replaced by its chosen
  arm cast to the arms' common type (6.5.15p5, `foldICE`), the arm not
  chosen not evaluated, as the run chooses it.  In an integer constant
  expression (6.6p6), an array length, a `case` label, an enumerator, a
  bit-field width or a `_Static_assert`, a floating constant may only be
  a cast's immediate operand (`iceType`): `int a[(int)2.5]` has length
  2, and `case (int)3.9:` is 3; a value outside the cast's integer type
  (`(int)1e10`) is not constant, nor is `(int)(2.5 * 2)` or `(int)-2.5`,
  each rejected as any non-constant there is (`NotConstant`, or the
  front end's reason for a length, an enumerator or a width), as is a
  classification, `case isnan(1.0):`, which gcc and clang fold; an array
  length with one, `int a[isfinite(1.0)]`, is `RejectVLA`, its length
  being no integer constant expression (6.7.6.2p4).  An
  invalid operation in a static's initializer, `0.0 / 0.0`, gives the
  positive default NaN `0x7ff8000000000000` (`Env.fold`), as gcc and
  clang fold it at translation time; a static's initializer has one other
  source of NaNs, `NAN`, positive too, so `-(0.0 / 0.0)`, `0.0 / 0.0 +
  1`, `(float)(0.0 / 0.0)`, `INFINITY - INFINITY` and `1 - NAN` come out
  as both fold them too.
- **Output.**  A run's floating result prints as `FLOAT 0x` and its bits
  in 8 or 16 lowercase hexadecimal digits, alone or as a member of a
  struct or union result.
- **Rendered C.**  `float` and `double` render as themselves.  A floating
  constant renders as a hexadecimal one of the same bits, `0x1.8p+0`,
  with `f` for a `float`; a subnormal as `0x0.` and its digits at
  `p-1022` or `p-126`, zero as `0x0p-1022` or `0x0p-126f`; `math.h`'s
  three constants render as their builtins, and a classification as its
  builtin applied to the operand, `__builtin_isnan(x)`, so a render
  includes `math.h` only for its functions (`libHeader`); so the render's
  re-parse gives the same bits.

Tests: `tests/locations/floats.c` (`runFloats`): float and double objects
copied, passed and returned with their bits, a signaling NaN's payload
included, an array of `double`, the struct's layout, each byte through
`unsigned char *`, a union of `float` and `unsigned int` and one of
`double` and `unsigned long long`, every case checked against gcc and
clang at `-O0` through a driver; in detection mode, the `unsigned int` and
`double` reads of a `float` trapping on their lines and the `unsigned
char` read not; a floating result printed alone and as a member; the
rejections.  `tests/locations/fltconsts.c` (`runFltConsts`): 20 `double`
and 12 `float` constants, decimal and hexadecimal, subnormal, greatest
finite, ties and the `float` constant double rounding would change, each
one's bits as gcc and clang give them at `-O0`; the elaborated render
compiling with gcc, and its re-parse giving the same bits.
`tests/locations/fltconv.c` (`runFltConv`): each of the 12 integer
types' least and greatest values, 0, 1 and -1 to `float` as an argument
and to `double` by a cast; the rounding cases above and ties; `float` to
`double` and back with subnormals, infinities, -0 and NaN payloads built
by `memcpy`; `double` to `float` with `DBL_MAX`, subnormals, ties and NaN
payloads; ±0, a NaN, a subnormal and an infinity to `_Bool`; 22 `double`
and 14 `float` values, in range, at the edges and out of range, an
infinity and a NaN, to each of the 11 other integer types by return,
initialization, assignment, argument and cast.  Every case's defined-mode
result is gcc's and clang's at `-O0` through a driver, clang's ten
differing rows listed by name in `clangVals`; in detection mode each
out-of-range case traps `floatRange` on its conversion's line and every
other gives its defined-mode result.
`tests/locations/fltops.c` (`runFltOps`): `+ - * /` and the six
comparisons on every pair of 14 `float` and 14 `double` values (each
zero, 1, -1.5, 2^24 or 2^53, 3, 0.1, each infinity, quiet and signaling
NaNs of either sign with payloads, the least subnormal and the greatest
finite), so two NaNs in both orders under each operator; each value as
the condition of `if`, `!`, `&&`, `||`, `?:`, `while`, `for` and `do`;
and operands of different types, `16777216.0f + 1`, `0.0 * -1`, `inf -
inf`, `0 / 0`, `1 / 0`, unary `-` and `+` of NaNs, `?:` with `int` and
`double` arms, `++` and `--` on `float` and `double`, `int i; i += 0.5`,
`float f; f *= 3` and mixed comparisons; and compound assignment on two
NaNs (`comp`, 36 rows): `+=` and `*=` to a local, a member, through a
pointer, to an array element and to a static, from a call, a variable,
an element, a conversion and a product, the value used, `x` converted,
`-=` and `/=`.  Every result is returned as its bits or as an integer
and is clang's at `-O0` through a driver, and gcc's but for the rows
`gccVals` lists, two NaNs under `+` or `*` in a form gcc orders the
other way; the named rows are checked against their bits too, and
detection mode gives the same results.  The rejections above, each for
its reason.
`tests/locations/fltcalls.c` (`runFltCalls`): `float` and `double`
parameters and results, an `int` argument to either, a `float` through a
declaration without a prototype to a `double` parameter; 17 statics with
arithmetic constant initializers (`1.0 / 3`, `2` to `float`, `2.5 * 2`
to `int`, `0.1` to `float`, an overflow to an infinity, a tie to -0,
comparisons and `!`, an array and a struct) and eight with `?:` (a
floating condition, arms of two types, an arm out of `int`'s range not
chosen, at block scope), two of them checked elaborated to their chosen
arm; `(int)2.5` as an array
length, `case (int)3.9:`, `(unsigned char)1.5` and `(_Bool)0.5` in labels,
enumerators, a bit-field width and a `_Static_assert`; each `float.h`
macro, the floating ones' bits.  Every result is gcc's and clang's at
`-O0` through a driver, each compiler with its own `float.h`, but the row
`foldVals` lists, `0.0 / 0.0` in a static's initializer; detection mode
gives the same results.  A `float` to an `int` parameter and an `int` to
a `double` one without a prototype trap `argType` on their lines; a
`float` past `printf`'s format is cast to `double`; the rejections above,
each for its reason.  `runFltMatrix`, the operator and conversion
matrix: 23 values of each floating type (each zero and infinity, quiet
NaNs of either sign with payloads 1 and the greatest, the least and
greatest subnormal and normal, 1 and its neighbours, ±2^31, ±2^63, 2^53 ±
1 and 2^24 ± 1 as the type rounds them); every ordered pair of one type
under `+ - * / < <= > >= == !=`, each value under unary `-`, `+` and `!`,
to each of the 12 integer types and to the other floating type, a `float`
with a `double` under `+` and `<` in either order, and each integer
type's boundary values to `float` and to `double`: 13546 cases, each
evaluated by `evalExpr` in defined mode and printed by one C driver that
reads each operand from a volatile object set from its bits by `memcpy`,
so no compiler folds it, and prints a floating result's bits (`%08x`,
`%016llx`) or an integer one (`%lld`, `%llu`).  gcc and clang at `-O0`
give every result but the rows of two named tables: `clangVals`, the
eight conversions to `unsigned long` and `unsigned long long` of +inf and
of the greatest finite value, 2^63 on clang, where the semantics follows
gcc; and `gccVals`, the 16 rows of a `double` NaN plus a `float` NaN,
where gcc keeps the `float`'s and the semantics, as clang, the left.
Detection mode gives the same results but on the 266 conversions out of
an integer type's range, an infinity or a NaN included, which trap
`floatRange`; a third build, clang with `-fsanitize=float-cast-overflow`
recovering, reports exactly those rows, each by its own source line, and
no conversion to `_Bool` or between `float` and `double`.  For each
ordered pair of `float`, `double` and the 12 integer types with a
floating one, under `+ - * / < ==` and `?:` (364 cases), `typeOf` gives
the type `_Generic` gives on both compilers.  `tests/oracle/std_headers.c`
(`test_std_headers_agree`) prints each `float.h` macro, the floating
ones' bits by `memcpy`, and `math.h`'s three constants' bits, compared
with gcc's and clang's builds.
`tests/locations/fltclass.c` (`runFltClass`): `isnan`, `isinf`,
`isfinite` and `signbit` on 16 values of each type set from their bits by
`memcpy`, each zero, 1 and -1, the least and greatest subnormal and
normal, the least subnormal and greatest normal negated, each infinity,
and quiet and signaling NaNs of either sign; the bits of `HUGE_VAL`,
`INFINITY`, `NAN`, `-INFINITY`, `(double)NAN` and `-NAN` at run time and
in statics, and of `INFINITY - INFINITY` and `1 - NAN` in statics; each
macro in a static `int`'s initializer; and operands with side effects,
`isnan(x++)`, `isnan(g())` and `signbit(*p++)`, run once.  The 164
results are gcc's and clang's at `-O0` and `-O2`, each with the native
`math.h`, `isnan`, `isfinite` and `signbit` of the 32 values compared as
truth values and the rest, `isinf`'s sign included, as they are;
detection mode gives the same; the elaborated render compiles with gcc
and its re-parse gives the same results; `isnan(g())` elaborates to the
call in a temporary and the operator over it, in core form; an
indeterminate operand gives an indeterminate result; and an integer, a
character and a pointer operand, and a `case` label, an array length and
a `_Static_assert` with a classification, are each rejected for its
reason.
`tests/locations/fltmath.c` (`runFltMath`): `math.h`'s eight functions,
22056 rows, each the result's bits and `errno` in both modes, through one
driver linked with `-lm` whose operands are read from a volatile table, so
no call is folded at translation time.  The one-operand functions run on
46 values, each zero, the least and greatest subnormal and normal, 0.5,
2^51, 2^52 and 2^53 with their neighbours, 1.5, 2.5, each infinity and
quiet and signaling NaNs with payloads, of both signs, and on 2000 bit
patterns from a fixed seed; `fmod` on every ordered pair of 32 such values
and 2000 generated pairs, half of them some 2000 binades apart; `fma` on
every triple of 14 values and 4000 generated triples: random bits, sums
that cancel, products halfway between two doubles that a far smaller `z`
decides, and subnormal and overflowing results.  gcc and clang at `-O0`
and `-O2` give every row, but for the 48 that `gccVals` lists for gcc's
`-O2` alone, the three cases above, each with its NaN's bits and each
checked to be a NaN the semantics gives other bits for.  Twelve results
are checked by hand; `float` and `int` arguments, calls through pointers
and `errno` left as found; order notes for two calls that both set `errno`
and none for two that do not; and the elaborated render includes `math.h`
and compiles.
`tests/locations/fltmathf.c` (`runFltMathf`): the eight `float` forms by
the same checks, on 22066 rows of their own: the same values of `float`,
with 2^22, 2^23 and 2^24 for `double`'s; `fmodf`'s far pairs some 250
binades apart; and for `fmaf`, products of an odd 12-bit and an odd 13-bit
factor, most halfway between two floats and exact in `double`, beside a
`z` too small for a `double` sum to keep.  On 247 rows rounding to `double`
first would give another float.  gcc and clang at `-O0` and `-O2` give
every row, but for the 70 listed for gcc's `-O2` alone, the same three
cases.  Twenty-two results are checked by hand; `double` and `int`
arguments, 2^24 + 1 among them, which no `float` holds.
`tests/locations/pow.c` (`runPow`): `pow` on 2009 rows, each the result's
bits and `errno` in both modes, no row trapping, and gcc's and clang's at
`-O0` and `-O2`, linked with `-lm`, their operands from a volatile table:
every ordered pair of 40 values, each zero, the least and greatest
subnormal and normal, 0.5, 1 and its neighbours, 2, 3, 10, 2.5, 2^53 - 1,
2^53, 2^53 + 2, infinity, two quiet NaNs and a signaling one, and their
negatives; bases of both signs within four last places of the root of
2^1024, of the least normal, of one and a half times the least subnormal
and of half of it, and exponents as near for bases 2 and 10, each bound
with results on both sides of it; whole powers of 2 and -2 about them;
and powers of a subnormal.  Thirteen
results are checked by hand, the calls of Battery 01 among them; `int`
and `float` arguments, calls through pointers, `errno` as found and then
set, and a call as another's operand; order notes for two calls that both
set `errno` and none for two that do not; and the elaborated render
includes `math.h`, has nothing of the unit and compiles.
`tests/oracle/pow_diff.c` (`tests/test_oracle.py::test_pow_agrees`): `pow`
on 101,024 distinct inputs, each run by the semantics and by gcc's and
clang's builds against glibc, the result's bits and `errno` compared: from
fixed seeds, 40,000 pairs of random bit patterns, 40,000 of a positive `x`
and a `y` whose result is finite, 10,000 within some last places of the
overflow and underflow bounds and 10,000 of an `x` beside 1 or a negative
`x` with an integer `y`, and every pair of 32 special values.  No input
differs; one that did would be named in the test's list `_POW_DIFFS` and
have its paragraph here.  The inputs run in 40 shards, since a run's time
grows with the square of the memory objects it has created.
`tests/locations/expf.c` (`runExpf`): `expf` on 515 rows by `runPow`'s
checks, in both modes and against gcc and clang at `-O0` and `-O2`: 21
values and their negatives, each zero, the least and greatest subnormal
and normal, 2^-29, infinity and quiet and signaling NaNs among them; every
input within eight last places of the overflow, of the first `ERANGE`
below zero, of the first 0 and of the least normal result, each with
results on both sides of it, of 88 and -88, and of the two inputs that
need `r` fused; and five about each of 64 odd multiples of ln2/64, where
the table index changes.  Seventeen results are checked by hand; `int` and
`double` arguments, calls through pointers, `errno` as found and then set,
order notes beside `sqrtf`'s, a program with `pow` and `expf`, and the
render.
`tests/oracle/expf_all.c` (`tests/test_oracle.py::test_expf_every_input`):
the unit itself built by gcc, its products fused only where it calls
`fma`, against glibc's `expf` on all 2^32 bit patterns, the result's bits
and `errno`: none differs.  That run is native; `tests/oracle/expf_diff.c`
(`::test_expf_agrees`) is the semantics', on 101,998 distinct inputs in 40
shards, against gcc's and clang's builds: random bit patterns, values with
finite results, and values some last places from each of those bounds and
from the multiples of ln2/64.  No input differs; one that did would be
named in `_EXPF_DIFFS`, as `pow`'s in `_POW_DIFFS`.
`tests/test_oracle.py::test_pow_constant_operands`: 19 calls of `pow` with
a constant operand, each beside the same call on run-time operands, the
result's bits and `errno`: the semantics, in both modes, and clang at `-O0`
give the two alike, and gcc at `-O0` gives the sixteen it computes at
translation time the value the deviation table says, and the other three,
`pow(0.0, -2.0)`, `pow(-8.0, 0.5)` and a subnormal's square, the library's.
`::test_expf_constant_operands` does so for 15 calls of `expf`, of which
gcc gives `expf(6.2f)` and `expf(70.3f)` another last bit.
`::test_fma_constant_operands` does so for six calls of `fma`, where gcc and
the semantics give the two alike and clang four of the constant ones the NaN
the deviation table says; `::test_fmaf_constant_operands` for seven of
`fmaf`, with the same four.
`tests/test_corpus.py::test_lib_notices` pins the bits of `math.c`'s 657
constants and `mathf.c`'s 37, computed from the upstream files, and the
units' notices.
`tests/test_frontend.py`: `test_float_types`, `test_float_type_rejects`,
`test_float_constants`, `test_float_constant_rejects`, `test_unary_plus`,
`test_math_header`, the seven names' nodes with and without the
header, the names of 7.12 and their definitions rejected, and the forms
that are a program's own, and
`test_math_lib_decls`, the eight functions' calls in both types, their names and
prototypes, and the declarations rejected, `test_float_math_decls`,
those of each `float` form, and `test_expf_unit`, `expf`'s, and what a use
of it links.

The corpus has eleven floating programs, each run by `scripts/lean_diff.sh`
against the five builds.  Three read or print floating values,
`float_table` and `float_stats` (§5.21) and `float_calc` (§5.22), whose
operators give infinities by overflow and by division by zero and, with
`-f`, results narrowed to `float` after each operation.

Five are on `math.h`, program-level with ten vectors each, every result
printed by `%a` and by `%.17g`, or `%.9g` for a `float`.  `float_roots`
solves the quadratic whose coefficients each line of stdin gives.  It forms the discriminant with
each product's rounding error added back by `fma`: 7.5625 and 2^-102
where plain products give 0, and so two roots and not one.  `sqrt`'s
`EDOM` tells that there is no real root, `signbit` which sum does not
cancel, `isfinite` a discriminant or a root that overflows, and `fabs`
the size of a Newton step from each root, by `%a` alone; a zero leading
coefficient, a malformed line and a coefficient that is not finite are in
its vectors.
`float_round`, `driver [-m MODULUS] NUMBER...`, names each number's class
by `isnan`, `isinf` and `signbit` and prints its `floor`, `ceil`, `trunc`
and `round`, the fraction left when `isfinite` allows one, and its `fmod`
by the modulus: halves of both signs, 0.49999999999999994 and its
negative, which `round` takes to zeros, zeros of both signs, values
above 2^52 and the last half below it, infinities, an infinite modulus,
and a zero one and an infinite operand, whose `EDOM` it reports.
`float_powers`, `driver BASE FROM TO [STEP]`, prints `pow` of the base to
each exponent of a range: whole and fractional ones, a negative base,
`EDOM` for its fractions, zeros of both signs to negative powers and
overflows of both signs, each `ERANGE` with `HUGE_VAL` or `-HUGE_VAL`,
powers that round to 0, `ERANGE` too, subnormal results, which leave
`errno` at 0, and a base one last place above 1 to exponents up to 1e16.
`float_shade`, `driver [-s STEPS] H,S,L...`, turns a colour's hue,
saturation and lightness into red, green and blue by `fabsf`, `fmodf` and
`floorf`, puts each part on a scale by `truncf`, `roundf` and `ceilf`,
takes its `sqrtf`, and makes the three a vector of length 1 by `fmaf` and
`sqrtf`, beside the square root's error by `fmaf`: halves of both signs,
scaled parts and hues past 2^23, a hue of -1e-30, which rounds up to 360,
zeros of both signs, a subnormal part, a grey, which has no hue and so
takes an infinite one, scaled parts that overflow to either infinity, and
the `EDOM` of `fmodf` for an infinite hue and of `sqrtf` for a part below
0.
`float_blur`, `driver SIZE RADIUS`, smooths the numbers on stdin with
weights that `expf` gives, each printed with its bits, which an untagged
union in a block reads: `expf` of zeros of both signs, a subnormal result,
which leaves `errno` at 0, results that underflow to 0 and overflow, each
`ERANGE`, an infinite radius, distances of halves, a row past 2^23, and a
radius of -0 and a number out of `float`'s range, both refused.
None prints a NaN an operation gave, whose sign the compilers may choose
differently, nor a classification's value, which C leaves open when true.

The other three are function-level.  `float_sums` sums `1/k` for `k` up
to `|x| % 200 + 1` in `float` and in `double`, forward and backward, by `+=` with
`1.0f / (float)k` and `1.0 / k`, so each order's rounding is the
operators' above, and hashes the four sums' bits read by `memcpy` into
`unsigned` and `unsigned long long` objects.  `float_convert` carries `x`
through `double`, `float` and `unsigned long long` and back, the `float`
rounding past 2^24, compares the results and converts `x % 4` scaled by
`1e9` back to `int`: when `x % 4` is 3 or -3 that value is outside `int`'s
range, and those inputs, `bench/baseline/float_convert.ub.txt`, are
`float-cast-overflow` under clang's sanitizer build; `runDetectOracle`
requires each to trap `floatRange`, the trap that label allows.
`float_bytes` builds a `double` and a `float` from `x`'s bytes through a
union's `unsigned char` array, widens the `float` to `double`, and takes
the three apart through `unsigned char *`: exponent fields, `d != d` and
the sign bit; `x` = -1 gives a NaN of each type, 2147483647 a `float`
NaN and -2147483648 a `float` -0.

---

## 6. Running the differential gate

The differential gate compares the Lean runner's output against `gcc`
baselines compiled and run on the host.  It covers every program in
`bench/corpus`.

**One-shot run:**

```
bash scripts/lean_diff.sh
```

This prints `PASS: <name>` / `FAIL: <name>` for each program and exits
non-zero on any failure.

**As part of `lake test`:**

```
lake test
```

`lake test` compiles and runs `tests/GoldenTests.lean`, which calls
`scripts/lean_diff.sh` as the final step.  A non-zero exit from the script
propagates as a test failure.

**The floating matrix:**

`lake test` also runs `runFltMatrix` (§5.23) on every run, not behind
`LEAN_FULL_MATRIX`: every floating operator and conversion on the special
values of `float` and `double`, 13546 cases evaluated by `evalExpr`,
against plain gcc and clang at `-O0` and against clang's
`-fsanitize=float-cast-overflow` reports, at zero divergence, with the
rows where gcc and clang differ from each other in two named tables.  It
collects every divergence before it fails, and takes about 25 seconds.

**In CI** (`lean-differential` job in `.github/workflows/ci.yml`):

The CI job runs `bash scripts/lean_diff.sh` directly.  The `lean-build`
job runs `leanprover/lean-action@v1` which checks that the project compiles
without errors.

**Adding a program to the gate:**

`scripts/lean_diff.sh`, `scripts/translation_validate.sh`, and the test
suites all read `bench/corpus` directly, so a new program just needs its
directory, a `bench/spec.py` entry, its generated golden and baseline, and
a regenerated `bench/perf-baseline.txt` (see `bench/README.md`). Run
`lake test` to confirm it passes.

**Program-level programs:**

A directory holding `main.c` is a program-level program (§5.20): it has
no `bench/spec.py` entry, and its inputs are its `vectors/*.json`.
`scripts/lean_diff.sh` runs `lean_diff` on it with the entry `main`, which
runs each vector's `argv` and `stdin` and prints
`rc=<status & 255>;out=<stdout>;err=<stderr>`, compared byte for byte
with its baseline's lines, as a function-level program's values are; the
gate passes only when every vector's exit code, stdout and stderr agree
with the five builds.  `runPrograms` in `lake test` checks the same lines
in both modes, and `scripts/translation_validate.sh` runs each vector on
the program's identity and elaborated renders with gcc.

### Outcome classes

The oracle classifies every input as DEFINED, UB, RESOURCE, or DISAGREE (see
`bench/README.md`). UB inputs are never compared as values: in C they have no
correct expected output, which is also why test-based evaluation of
translations cannot score them. Here the classification is automatic.
Sanitizers do not detect every kind of undefined behavior, so DEFINED means no
sanitizer reported any, not that none exists; the planned detection mode
narrows that gap. On DEFINED inputs this semantics must match both gcc and
clang.

### Battery 01's executable vectors

**What runs.** `scripts/fetch_battery.sh` fetches Battery 01 of the public
test corpus at its pinned commit, fetching that commit itself rather than
a tag, a sparse checkout of
`Public-Tests/B01_synthetic`, `Public-Tests/B01_organic` and
`tools/cando2`, the tool the library test cases' runners are written on,
in the user's cache, and nothing of it enters
the repo; a cached checkout with an edited, added or ignored file is
refused, not used, and a clean one from before the last two were fetched
is widened in place.  `bench/battery.py` runs its 43 executable test cases, the ones
with `test_case/src/*.c` and `test_vectors/` and no `runner/src/main.rs`;
the 80 library test cases, whose vectors drive a harness in another language,
run through a C driver each, as the next subsection says.
A test case's `.c` files are its translation units, given to
`crun` as a directory with `-I` that directory, as a native build of the
test case is given it (§5.19), and each vector, `test_vectors/*.json`, runs as
`main` with `argv[0]` `./driver`, then its `argv`, and its `stdin`
(§5.20).  A vector not marked `has_ub` runs in defined mode
(`crun --outcome`); one marked `has_ub`, with any value, runs in
detection mode (`crun --outcome --detect`) and is left out of the pass count, its trap, J.2 entry and
location listed beside its `has_ub` text and note in the results' UB
report, the `has_ub` text being the value when it is a string, as the
corpus uses it to describe the undefined behavior.  A vector not marked
`has_ub` that exits or aborts also runs in detection mode, and when that run traps,
its trap, J.2 entry and location go in the UB report with `(not marked)`
as its `has_ub` text, its outcome still the defined-mode run's; at the
pinned commit that is `009_stack_buffer_overflow`'s
`test08_overflow_int1.json`, a pass whose `atoi` of 9000000000 is outside
`int`'s range (7.22.1p1), `convRange`, J.2 119.  The exit code
compared is `status & 255` against the vector's `rc`, 0 when absent,
`rc` itself unmasked, so a vector expecting 256 or -1 never passes;
stdout and stderr are compared as bytes when the pattern is exact, the
default when `is_regex` is absent, and with Python's `re.search` when it
is a regex.  The vectors' regexes are written for a regex engine whose
syntax is not Python's, so each is translated and any construct beyond the
corpus's few stops the run rather than being read as Python would read
it: `$` is the end of the text only (`\Z`), an escape of an ASCII
character that is neither a letter nor a digit is that character, `\d`,
`\D`, `\n`, `\t` and `\r` are kept, and alternation, groups, repetition
other than `*`, `\b`, `\<`, nested or set-operation classes, and `\s`,
`\S`, `\w` and `\W`, whose sets in that engine are not Python's, are
refused; no pattern at the pinned commit uses one of the four.  A vector
with `env` is reported as unsupported.

**Outcomes.** Each vector is one of: pass; fail, its exit code, stdout or
stderr not the vector's, or its run ended by `abort`, the detail then `abort at`
the call's location, since no vector expects a signal; rejected, by the front end or `validate`, with the
reason, which starts `Reject`, `TypeError` or `ValidationError`, the
runner stopping, naming the vector and `not a rejection`, on any other,
a front-end crash or one of `crun`'s own errors; unsupported (env);
trapped, on a vector not marked `has_ub`, which a call of `abort`, being defined
(§5.20), never is; out of
fuel, with the fuel used; resource (memory); has_ub, for every vector
marked so; and a test case with no vector is listed as no vectors.  The
results give two pass fractions, over every vector not marked `has_ub`,
and the passes among the vectors not marked `has_ub` of the test cases
neither rejected nor unsupported over those vectors, then the test cases
neither rejected nor unsupported whose every vector not marked `has_ub`
passes, over those with such a vector.  At the pinned commit 190
vectors pass, 18 are rejected (none of them marked `has_ub`), 13 are
marked `has_ub`, and none fails, traps or runs out of fuel: 190/208
(91.3%) of the vectors not marked `has_ub` pass, 190/190 (100.0%) of
those of accepted test cases, and 38/38 (100.0%) accepted test cases
pass every such vector, one passing vector being the undefined `atoi`
above.  `008_long_run`'s only vector is `76.json.bak`, set aside in the
corpus, so it has no vectors.

**Rejection reasons.**  Floating types, constants and conversions are
read (§5.21, §5.23), so none of them is a reason.  A program naming `long
double` is rejected as `RejectLongDouble` and one naming a `_Complex` type
as `RejectComplex`; no test case at the pinned commit names either.

- `TypeError.BadFormat`, `%llx: argument 2 does not have the type it
  takes`: `042_float_union` prints a `uint64_t`, `unsigned long` on
  x86-64, with `%llx`, which takes an `unsigned long long`
  (7.21.6.1p9, §5.21); gcc's and clang's `-Wformat` report it too.
- `RejectVLA`: `031_disjoint_arrays`'s `int out[len]`, whose length `len`
  is a parameter, is a variable length array (6.7.6.2p4), and the
  semantics has none.
- `RejectUnsupported(include <alloca.h>)`: `alloca` is not a standard
  function, and the repo's standard headers do not include its header.
- `RejectUnsupported(ParseError)`: `043_iso646_and_digraphs` writes
  digraphs (6.4.6p3), `<%` and `%>`, which gcc -E keeps and the parser
  does not read; its `%:include <iso646.h>` finds the repo's header.

**Explanations.** Every vector not marked `has_ub` that fails, traps or
runs out of fuel also runs under plain gcc and clang builds of its test
case: the `.c` files in name order, the oracle's flags without `-Werror`
and with `-I` the source directory, linked with `-lm`, each built as
`driver` in its own directory and run from it.  `-Werror` is the repo's own rule, and a
warning changes no generated code.  `bench/battery01/causes.json` maps
`<test case>/<vector file>` to its `kind` and `cause`.  The kind
`compilers` holds when the semantics exited and both builds give its exit
code, stdout and stderr byte for byte, so that the vector's expectation
is what differs, for example glibc against the reference's C library;
otherwise the vector is a `divergence`, with an `id`, `D1`, `D2` and so
on, whose paragraph here, starting with the id in bold and a period
(`**D1.**`), gives its cause in the semantics, the C clause and what a
fix would take.  A vector is unexplained when it has no entry, its
entry's kind is not the computed one, a build fails or a run times out,
or no paragraph of this subsection starts with its divergence's id; an
entry for a vector that passes, is rejected or does not exist is
unexplained too.
At the pinned commit no vector needs an explanation, so `causes.json` is
empty and no divergence is recorded.

**Running it.** `python3 bench/battery.py` fetches the corpus, runs every
vector and writes `bench/battery01/results.md`, exiting 1 when a vector
is unexplained; `--root DIR` runs a checkout already on disk.
`python3 bench/battery.py --check` regenerates the results in memory and
exits 1, printing a unified diff, when they differ from the committed
file, or when a vector is unexplained.  The `battery` job of
`scripts/ci_local.sh` and `.github/workflows/ci.yml` runs
`bash scripts/fetch_battery.sh && python3 bench/battery.py --check`, so a
change to the semantics or the front end that moves any vector's outcome,
detail, steps or UB report line, or leaves a vector unexplained, fails CI
until the results are regenerated and committed.  The corpus is fetched
once and then read from the fetch script's cache, keyed by the pinned
commit; the workflow keeps that directory with `actions/cache` under a key
of the same commit, `battery01-lib-<commit>`, so that a cache from before
the library test cases were fetched is not reused.

### Battery 01's library vectors

**What runs.** The 80 library test cases of the same checkout, 42 under
`Public-Tests/B01_synthetic` and 38 under `Public-Tests/B01_organic`, hold
1,003 vectors, 46 of them marked `has_ub`.  A vector is the state a function
reads and the state it leaves, with the stdout, stderr and exit code
expected.  `bench/battery_lib.py` gives each test case a C driver, `main.c`
in one flat directory with the test case's own files, which reads the
state's text on stdin, calls the function as the test case's runner does,
and prints the line `== state` and the state's text after what the function
printed (ADR `0044-library-vectors.md`).  The text is a line a field, an
integer in decimal and a floating value as its bits in hexadecimal.  gcc
and the semantics are given that same directory and text: `crun` runs it as
a program (§5.20), with no `argv` but `argv[0]`, a vector not marked
`has_ub` in defined mode, and again in detection mode when it exits, one
marked in detection mode, as the executable vectors.

**Native check.** The gcc build of each driver runs every vector not marked
`has_ub` first: the exit code is the vector's, stdout and stderr match its
patterns, and the state it leaves is the vector's, a field that is itself
floating within the corpus's tolerance, an absolute 1e-6 or a relative
machine epsilon of the type.  All 957 match, every one with the vector's
exact bits, so the tolerance decides none.

**Outcomes.** As the executable vectors', without unsupported (env), a
library vector having no `env`.  A pass asks for more: the run matches the
vector as the native check has it, and its exit code, stdout, the state's
text in it, and stderr are the gcc build's byte for byte.  A last bit that
the tolerance would hide is a fail whose detail gives both values' bits,
`returns: 3fc00000 not gcc's 3fc00001`.  A rejection of a test case's first
vector is the rest's too, the C being the same.  At the pinned commit 934
vectors pass, none fails or traps, one runs out of fuel, 23 are rejected
(1 of them marked `has_ub`), 45 are marked `has_ub` and run, and one test
case, `008_long_run_lib`, has no vectors: 934/957 (97.6%) of the vectors
not marked `has_ub` pass, 934/935 (99.9%) of those of the test cases not
rejected, and 72/73 (98.6%) such test cases pass every one.

**Rejection reasons.** Each is in a test case's own C; none is a driver's,
and one located in `main.c` is unexplained, below.  A `ParseError` has no
location, so which file it is in is not checked.

- `RejectUnsupported(ParseError)`, 8 vectors, `RejectUnsupported(include
  <alloca.h>)`, 1, and `TypeError.BadFormat` on `%llx`, 5:
  `043_iso646_and_digraphs_lib`, `018_stack_buffer_overflow_loop1_lib` and
  `042_float_union_lib`, for the reasons their executable twins are, above.
- `RejectVLA`, 9: `031_disjoint_arrays_lib` and
  `030_mutable_buffer_overlap_extrahard_lib`, whose `int out[len]` has a
  parameter for its length (6.7.6.2p4).

**UB labels.** Each of the 45 vectors marked `has_ub` that run traps, with
its J.2 entry and its location in the test case's C, not in the driver:
`indexOOB` (49) 24 times, `shiftOverflow` (51) 8, `ptrArithOOB` (46),
`uninitRead` (11), `floatRange` (17), `fmtArg` (153) and `oobDeref` (47)
twice each, and `deadPtrUse` (10), `divByZero` (45) and `nullArg` (108)
once.  The other one, `test04.json` of
`030_mutable_buffer_overlap_extrahard_lib`, is rejected for its variable
length array and has no label
(`tests/test_oracle.py::test_lib_ub_labels_but_vla`).  An `oobDeref` is
`3.json` of `gaussian_kernel_lib`: its loop stores `2 * (size / 2) + 1`
elements, one more than an even `size`.  The two `fmtArg` are
`010_integer_overflow_lib` and `019_integer_overflow_char_max_multiply_lib`,
described in the corpus as an integer overflow: the `char` result out of
range is implementation-defined (6.3.1.3p3), and what is undefined is
printing the negative `char` with `%02x` (7.21.6.1p9).
Every one of `next_double_lib`'s 75 vectors, none marked, passes in defined
mode and traps in detection mode, `aliasViolation`, J.2 37: the function
reads a `uint64_t` object through a `double *` (6.5p7).  So do the 5 of
`ima_parse_lib`, at `lib.c:87:5`: the function reads the bytes it is given
through pointers to the file format's structs.  They are in the results' UB
report as `(not marked)`.

**Explanations.** A vector not marked `has_ub` that fails, traps or runs
out of fuel or memory, and one marked that runs and does not trap, needs an
entry in `bench/battery01/lib-causes.json`, of the shape of `causes.json`'s,
always a `divergence`, since a pass is already defined by the gcc build.  A
vector with no entry, an entry for a vector that needs none, and an id that
leads no paragraph of this subsection are unexplained, each listed.  So is
any vector, marked or not, whose trap in either mode, or whose rejection,
is in the driver, `main.c`: that is a defect of the driver, not a label or
C the semantics does not cover, and no entry excuses it.  A test case with
a `main.c` of its own stops the runner.

**D1.** `ldexp_q2_lib`'s `53.json` runs out of fuel.  Its loop takes at
most 120 from `exp_q2` a pass, and `exp_q2` is `INT_MAX`, so it ends after
17,895,698 passes, each 18 steps: 322,122,685 steps, by the count of its
other vectors, against a fuel of 1,000,000.  The C is defined, a loop may
run any finite number of passes (6.8.5p4), and gcc's build ends with the
vector's state.  More fuel alone does not settle it: `crun`'s observed run,
`runObs`, returns through a native stack frame a step, and `crun` aborts
with a stack overflow between 14 and 20 million steps.  A fix would carry
the step count in an argument, so that the run is a loop, and prove
`runObs_run` again; the run would then take about eight minutes a mode.
The same loop passes on the vectors with fewer passes, 834 in `55.json`.

**Running it.** `python3 bench/battery.py` runs both parts and writes
`bench/battery01/lib-results.md` after `results.md`; with `--check` it
writes neither, and it exits 1 when either part has an unexplained vector
or differs from its file, or when a vector fails natively.
`python3 bench/battery_lib.py` runs this part alone.  `--root DIR`, in
either, does not run the library vectors under the semantics.

### Translations of Battery 01's library programs

**What is fetched.** A public repository holds a translation of each of the
80 library test cases by each of 17 translators, 1,360 crates, with the
result its authors published for each.  `scripts/fetch_translations.sh`
fetches them at a pinned commit into the cache, and none is copied here (ADR
`0045-translations.md`).  A translation whose copy of the C differs from the
battery's in more than comments and white space is excluded; at the pinned
commit none does.

**How they run.** Natively; the semantics runs none of it.  The corpus's own
runner of a test case loads a shared library, calls the function on a
vector's state and compares the state, output and exit code it leaves.  It
first runs the C, built by the oracle's gcc, on every vector not marked
`has_ub`: all 957 pass, and were one to fail no translation would be built.
Each translation is then built by `cargo build --release`, none naming a
toolchain, under Rust 1.94.1, or under `nightly-2026-01-18` where every
feature gate of the crate's root is one of syntax 1.94.1 has (below), with
the dependency versions of its committed lock file, and its library runs
under the same runner, one process a vector, 10 seconds each, every vector
twice.

**What a pass is.** A translation passes when it builds and every vector
passes in both runs, as the runner compares: a floating field within the
corpus's tolerance, as for the library vectors above.  It varies when a
vector passes in one run alone, and fails otherwise, a library without the
function failing every vector.  A test case with no vector to run,
`008_long_run_lib` and `update_md5_lib`, whose one is marked `has_ub`, is
passed by building.  A failing vector here is the runner's verdict on a public
vector and nothing more: telling a translation's bug from undefined behavior
of the C, on other inputs, is done in the next subsection, Battery 01's library
programs beyond the vectors.

**Results.** `bench/battery01/translations.md`, at the pinned commits: of the
1,360, 1,133 pass, 47 fail, 180 do not build and none varies.  The published
result is a pass or a fail, and for 51 of the fails the failing vectors by
name, which are then compared too, a translation that does not build failing
them all.  1,352 results are the published ones and 8 differ: 3 published
passes fail or do not build, and 5 published fails pass.

**Explanations.** A result that differs needs a cause in
`bench/battery01/translation-causes.json`, whose id leads a paragraph here.  A
difference in no entry, an entry's translation that does not differ or does
not exist, an id with no paragraph and a paragraph with no entry are
unexplained, each listed.

**The feature gate.** 60 crates, 20 each of `c2rust`, `c2saferrust` and
`laertes`, have `#![feature(raw_ref_op)]` at their root and no file naming a
toolchain.  Every stable compiler refuses the attribute (E0554), though the
syntax it names, `&raw const` and `&raw mut`, is stable since Rust 1.82.
They are built under `nightly-2026-01-18`, the last nightly before 1.94
branched to beta, whose `rustc` is `1.94.0-nightly` from an ancestor of
1.94.1's commit, so the compiler is the one the stable 1.94.1 came from; a
crate with any other gate stays on 1.94.1.  The crates are not edited and
no stable compiler is told to accept the attribute.  Built so, all 60 give
the published result: 54 published passes pass, the 3 published fails of
`c2saferrust` fail exactly the vectors named, and the 3 published build
failures of `laertes` fail to build (E0308).  Under 1.94.1 the 57 that are
not published build failures were differences, which this explained until
2026-12-24 as T1 (ADR `0046-translations-review.md`).

**T2.** `claude-cross-prompt`'s crates are programs or an `rlib` and give no
library to load.  Its `008_long_run_lib` and `update_md5_lib`, the two test
cases with no vector to run, are published passes, as nothing was loaded;
here a crate that gives no library is a build failure.

**T3.** 5 published fails pass here: `contrast_ratio_lib` of `c2saferrust`,
`gemini-3.1-pro-preview`, `gpt-5.4` and `kimi`, and `gpt-5.4`'s `pow43_lib`.
The published logs fail 6 vectors of the first, the same in all four, and 10
of the second.  Those are exactly the vectors on which the translation's
`float` is not the vector's bit for bit, off by 1 to 4 in the last place; it
is the vector's on every other.  The published comparison was exact, and the
runner at the battery's pinned commit accepts them within its tolerance: with
that runner's comparison made exact, outside the repository, these 5 fail the
published vectors, and all 327 translations that build of the 23 test cases
with a fraction in a vector give their published result, 308 of them passes.

**T4.** `c2saferrust`'s `hex2bin_lib`, a published pass, crashes here on all 5
vectors.  Its exported function is a Rust function over slices, with no
`extern "C"`, so it takes seven machine words where the C call passes six, and
reads the last, a pointer it writes through, from a place on the stack that
the caller never set.  Called with a null or a valid pointer there it passes
all 5, and with another value it crashes on all 5: the result is the
caller's leftover, and the published runner's, whose build is not known, was
a harmless one.  A nightly for the crate, the runner or both changes nothing.

**Running it.** `python3 bench/translations.py` fetches both checkouts, runs
all of it and writes the results; with `--check` it writes nothing and exits 1,
printing a unified diff, when they differ from the file.  It also exits 1 when
a difference is unexplained or the C build fails a vector.  With names it
prints a line each and writes nothing: a test case's is its C build's, and
`<translator>/<test case>` a translation's.  `--lock` writes the lock files
that are missing and runs nothing: the runners are built as the corpus's
own workspace, with its one lock file, `bench/battery01/locks/runner.lock`,
and a translation with the file `bench/battery01/locks/translations.json`
names, each text kept once, under the first 16 digits of its sha256.  It
needs `rustup`, which installs the toolchains, and the network for the
packages cargo has not cached.

**In CI.** The full run is local, with its results committed.  The
`translations` job of `.github/workflows/ci.yml` runs
`python3 bench/translations.py --subset --check`: five test cases by three
translators, a rule-based tool and two language models, each the C build,
then the build and the two runs as above.  It exits 1, printing a unified
diff, when a row of one of the fifteen in the results file, its outcome,
vectors, comparison, cause or message, is not what it gets or is missing, when
one is unexplained, or when the C build fails a vector; the other 1,345 and
their causes it does not judge.  Without `--check` it prints the fifteen's
rows, and either way writes nothing.  The fifteen hold passes, one of them
built by the nightly, reproduced fails, a build failure and two explained
differences (ADRs `0045-translations.md` and `0046-translations-review.md`).

### Battery 01's library programs beyond the vectors

**What runs.** `python3 bench/migration.py` gives each of the 80 library test
cases about 1,000 seeded inputs, and runs the C and every translation that
builds on each, natively, by one driver (ADR `0047-migration-oracle.md`).  The
semantics runs only where that leaves a question: an input on which a
translation is not the C's bit for bit, or on which the C crashes, exits, does
not finish, passes the output limit or varies between its two runs.  It runs the
same driver on the same text, in detection mode, once for an input and all its
translations.

**The inputs.** Each test case's inputs are first the input state of each of
its public vectors, named `vec_` and the vector's file name, then the runner's
zero state and four patterns, then byte files from a seeded generator, `_VERSION`
1 and `_SEED` 20261220, until it has 1,000 distinct inputs (`_COUNT`).  The
corpus's runner turns a file into a state as its `--fuzzed` does; of each
thousand files a tenth are random bytes, the rest states drawn by their types,
integers near the ends of their types, small, zero or the length of an array of
the state, floats special or plain, or a public vector's state with a field or
two drawn again.  Where a test case has no more than 1,000 states, the files are
every state in turn instead: `013_poor_quality_addition_lib` and
`014_dead_code_lib` have one.  A generator that gives fewer in 50,000 files stops
the command.  Files that give one state are one input, named after the first.
The 80 test cases have 1,000 distinct inputs each but for those two, 78,002,
from 133,412 files.  Each
runs natively twice on each side, in two environments, under fixed limits and a
fixed address layout, so that two runs give one result.

**Classes.** Each comparison on such an input is the first of these that holds:

- undefined: the semantics traps.  C allows any result, so whatever the
  translation does is allowed.
- semantics defect: the semantics gives a defined result and the compiled C
  another, or the compiled C crashes, varies or does not finish; or the trap is
  one known to be wrong.  It is never counted against a translation.  A compiled
  C that dies by SIGABRT where the semantics ends by `abort` (§5.20) is no
  defect: that is the C's defined result, which a translation must give too, so
  one that aborts agrees, and one that panics or returns is a divergence.
- agrees: every bit is the C's, as on the inputs the semantics does not run,
  whatever the semantics says of the input but a trap or a defect.
- unjudged: the translation is not the C's bit for bit, and the semantics
  rejects the program or stops at a limit, its fuel, its memory or the native
  runs' megabyte of output.  It is not counted as a divergence, for want of a
  verdict, and nothing excuses it: the report lists each such translation, and
  each input with what the compiled C did and the sanitizer's check.
- accepted: an entry of the policy file names the difference, and its condition
  is seen.
- divergence: all else, a defect of the translation.

**Unspecified values.** Where C allows several results, a translation that gives
another of them may be right, but no policy entry names such a difference, so it
is a divergence.  The script still marks it: `027_ctype_ascii_lib` prints what
`isalnum` and the other class functions return, of which C says only that it is
nonzero when true (7.4.1p1), and glibc gives 8 where a translation gives 1.  A
difference in such a number alone is grouped apart, and its group's note says
that it differs only in a value 7.4.1p1 leaves open; one that differs in a zero,
or in the characters `tolower` and `toupper` give, is in the stream's own group.
What the implementation defines, the width of `int` or whether `pow` sets `errno`
when a result rounds to zero (7.12.1p6), is a divergence too: the oracle is the C
on this platform.

**The policy.** `bench/battery01/policy.json` is a list of entries, each with an
`id`, a `kind`, a sentence, `why`, and for a tolerance its `value`.  An entry
applies only where its condition is observed.  Two kinds are:

- `float-tolerance`: every difference of the state is in a field whose own type
  is a float, and |a - b|, rounded to the type, is at most `value`, or at most
  the type's machine epsilon (f32's for a `float`, f64's for a `double`) times
  the larger magnitude.  That is the benchmark runner's
  `approx::Relative::default().epsilon(1e-6)` with `value` 1e-6, and not a ratio
  of 1e-6 to the result.  A NaN where the C has a NaN
  of other bits is not: the runner's rule takes no NaN as equal (though it writes
  every NaN of a state it does not compare as `null`), and C leaves a NaN's
  sign and payload unspecified (Annex F), so such an input is a divergence,
  grouped apart with a note, as an unspecified value is.
- `bytes-text`: each stream of the translation is the C's bytes read as UTF-8,
  each invalid sequence replaced by one U+FFFD as Rust's
  `String::from_utf8_lossy` has it (a sequence cut short is one, any other byte
  that starts none is one), and the outcome and the state are the C's.  Where
  the C prints only UTF-8, that is the C's own output.

A file that names any other kind is refused, a sentinel value that becomes an
`Err` or a null pointer from an allocation that becomes a panic among them: a
kind is implemented when a project first needs one, with a condition tied to
where the difference is (ADR 0048).  So is an unknown key, a repeated id or kind,
and a value that is not a positive number.  The committed file has two entries,
P1, the benchmark's tolerance, 1e-6, and P2, bytes as text.  The
exact results are reported beside an accepted one: the report's file of the test
case has each accepted input with its entry and each value that differs, its path
and both sides' bits, and `migration.md` a row a translation and entry, with the
first such input's bits and the largest absolute difference.

**What the compiled C did.** For an input on which the semantics gives no result,
the report says how the compiled C ended, what it printed and each field of the
state it changed, cut at 80 characters with the full length given, and then the
check that the oracle's gcc sanitizer build names, or that it reports none.
Addresses, paths and process numbers are taken out, and an input on which the C
varies has no values, so that two runs give the same text.

**Reproducers.** A translation's diverging inputs are grouped by what differs
first, the outcome, a stream or a field, and the smallest input of each group is
reduced by delta debugging over the state's fields, each step kept only where it
still diverges in the same way by the native runs and the semantics.  The result
is a vector of the corpus's, or where none can hold it, a NaN, a zero byte in a
string or output that is not UTF-8, the runner's bytes with a JSON of the bits.
The corpus's own runner then runs it, and must pass the C on it.

**The report.** `bench/battery01/migration.md` has the counts by translator and
by test case, each class beside the exact count, every group with its
reproducer, the published passes that have a divergence and whether each differs
only in values C leaves unspecified, the accepted differences with their exact
values, the undefined inputs by trap and place with what the compiled C did, the
translations with unjudged differences, the unjudged test cases, the defects and
the translations not run.  `bench/battery01/migration/<test case>.json` has the
test case's state space and every input of every translation in its class but
exact, which is the rest of the inputs given, names as ranges of files in a row:
the classes most of its translations have once, and a translation's own only
where they differ.  Each accepted input is a line with its entry and both
sides' values, each undefined input a line with its trap, J.2 entry, place, what
the compiled C did and the sanitizer's check, and each unjudged input a line
with its verdict, what the compiled C did and the check.  The reproducers are in
`bench/battery01/reproducers/<translator>/`, each array on one line.  A count is
of inputs, an input
once for each translation run on it, of distinct inputs, of groups or of
translations, and says which.  A translation with no divergence has none on
these inputs, which does not show it correct.

**Results.** All 80 library programs: 78,002 distinct inputs, 75,866 of them
given to the translations, the C not finishing 1,001 and the driver refusing
1,135.  Of the 1,360 translations 1,167 translations run, 180 do not build and
13 lack the function, 1,109,168 inputs in all.  The semantics runs on 22,780
distinct inputs: it gives a result on 10,399, 84 of them not the compiled C's,
finds 8,713 undefined, rejects 2,457 and stops at a limit on 1,211.  The inputs
by class:

| class | inputs |
|---|---|
| exact | 957,956 |
| accepted by P1, the tolerance | 1,694 |
| accepted by P2, bytes as text | 90 |
| undefined | 126,269 |
| unjudged | 4,989 |
| semantics defect | 1,248 |
| divergence | 16,922 |

16,922 diverge, in 131 groups: 98 translations have a divergence, of 35 programs
and 15 of the 17 translators, and 62 published passes are among them.  P1's rule
decides 4 groups: `contrast_ratio_lib`'s 72 inputs in each of `c2saferrust`,
`gemini-3.1-pro-preview`, `gpt-5.4` and `kimi`, a `float` 2 ulps from the C's,
12.112619 for 12.112621 in the reproducer, a relative 1.6e-7, which is more than
an absolute 1e-6 and more than f32's machine epsilon times the larger.  It
accepts a zero of the other sign, all that differs on its 25 inputs of
`hsl_to_rgb_lib` and `normalize_lib`.  P2 accepts 45 inputs in each of
`claude-minimal` and `gpt-5.4` of `003_string_slicing_lib`, which print U+FFFD
for each byte of the C's that is not UTF-8.  4,619 of the diverging inputs, in 8 groups of
`027_ctype_ascii_lib`, differ only in a value 7.4.1p1 leaves open, and 209, in 30
groups of `hsl_to_rgb_lib`, `tfm_lib` and `to_barycentric_lib`, in a NaN's bits:
27 translations differ only in a value C leaves unspecified, 27 published passes
among those, and are not shown to have a translation bug.  The runner passes the C of 129 reproducers and fails
the translation on 95, passes it on 34: 4 whose function no longer has the C's
signature, and the 30 of a NaN's bits, since it writes a NaN as `null`.  It has
no result for the C of 2, both of `027_ctype_ascii_lib`, whose C prints
`tolower`'s byte 0xff, which is not UTF-8; `claude-minimal` prints it as U+00FF,
not U+FFFD, so P2 does not accept it.  4,989 inputs differ where the semantics
has no verdict, the program rejected or a run past a limit, in 23 translations, 19 of them published passes; the report lists each, and each input
with what the compiled C did.  An exact translation agrees on such an input.  57
test cases have every translation that builds run and judged on every input.
Translations that fail public vectors and have no divergence here lack the
function, or are of a program the semantics rejects, but for two: `gpt-5.4`'s
`pow43_lib`, whose differences P1 accepts (T3), and `c2saferrust`'s
`gaussian_kernel_lib`, which takes a slice, so that it reads the size from a
register the C's caller never set, and here differs only where the C is
undefined or the semantics gives no result of the call.  `kimi`'s
`017_signed_length_confusion_lib`, which fails `data` = 99, diverges on that
vector's input, `vec_test05`.
The rejected inputs are those of five programs, each for one construct: a
variable-length array in `030_mutable_buffer_overlap_extrahard_lib` and
`031_disjoint_arrays_lib`, `srand` in `008_long_run_lib`, `alloca.h` in
`018_stack_buffer_overflow_loop1_lib`, and in `042_float_union_lib` an argument
of another type than `%llx` takes.  But for `008_long_run_lib`, which has none,
their public vectors are rejected for the same reasons.  Of the 1,211 past a limit 1,171
are of four programs that print in a loop as often as the input says, and 18 of
`gaussian_kernel_lib`, whose loops are as long as the size it is given.

**The programs judged since.** With `math.h`'s `float`
functions, structures defined in a block and `abort` (ADR `0050-lib-coverage.md`)
nine programs once rejected are judged.  Every translation of `half2float_lib`
and `ima_parse_lib` is exact, and those of `hsv_to_rgb_lib` differ only where the
C is undefined.  The other six have 32 groups:

- `hsl_to_rgb_lib`, a NaN's bits, 14 groups of 11 inputs.  In
  `l - 0.5f * c` both operands are NaNs, `0xffc00123` and `0x7fc00123` in the
  reproducer; the C gives the left one and these translations the product's.
- `hsl_to_rgb_lib`, values, 3 groups.  The C's third range is written
  `h < 120.0f && h < 180.0f`, so it holds for every negative hue and for none
  from 120 to 180.  `c2saferrust` and `kimi` write `h >= 120.0`, and differ on
  both, 194 inputs each.  `gpt-5.4` keeps the test and takes `rem_euclid`, never
  negative, for `fmodf`, which keeps the hue's sign, and differs on 102 negative
  hues.
- `tfm_lib`, `gpt-5.4` and `kimi`, 36 inputs each.  The C's
  `0 > sqd ? 0 : sqd` keeps a NaN, and `sqd.max(0.0)` gives zero for it, so a
  number is returned for a NaN on 35.  On the other the zero leads to an infinity
  less itself, so the result is a NaN there too, of other bits, a group of its
  own.
- `gaussian_kernel_lib`, `claude-minimal`, 22 inputs, the converse.  The C's
  `v > 0 ? v : 0` gives zero for a NaN, and `if v <= 0.0 { v = 0.0; }` keeps it.
  Each has a radius of zero, the least subnormal or a NaN, which makes an
  exponent a NaN.
- `float2half_lib`, `claude-minimal`, 208 inputs.  Its two tables of 512 numbers
  are not the C's in 78 and 60 places.
- `normalize_lib`, `tfm_lib` and `bin2hex_lib` of `c2saferrust`, 324, 356 and 345
  inputs in 9 groups.  Each takes slices where the C takes pointers, and
  `bin2hex_lib` returns a `String`, so it reads registers the C's caller never
  set: it writes nothing, panics, or crashes.  `bin2hex_lib` has no check of the
  lengths either, on which the C calls `abort`: on 78 inputs where the C aborts it
  returns or dies by SIGSEGV.

No group of these is a last bit alone, and none panics where the C aborts.

**Traps in the driver.** On 414 inputs of `hex2bin_lib` the trap is `misaligned`
(J.2 25) in `main.c`.  The test case's runner passes an integer of the state as a
pointer, and the driver does as it does, so an input where that integer is
neither zero nor aligned gives the function a pointer to nothing.  The function
writes through it, so the call is undefined whichever side of it traps.

**Defects.** `bench/battery01/migration-causes.json` has an entry for each cause,
with an `id`, the `cause` and its `defects`, each a test case and what differs,
or a trap and its place.  What differs is the outcomes, a stream, the first
field that differs, or every field whose NaN's bits alone differ followed by
`nan bits`, each as a path without an element's index; so an entry for a NaN's
bits in a field explains no other difference there.  The id leads a paragraph
here.  A defect in no entry, an
entry's defect that is not found, an id with no paragraph and a paragraph with no
entry are unexplained: each is printed, and the command exits 1.

**S1.** An allocation over 16 MiB gives a null pointer, a deviation in the
table of §5.  The drivers of `gaussian_kernel_lib`, `hex2bin_lib`,
`merge_sort_lib`, `normalize_lib`, `synth_pair_lib` and `tfm_lib` allocate
buffers whose length is a field of the state, so on 79 inputs the semantics' run
ends in the driver, with exit status 2, before the call, where the compiled C
goes on.  Nothing is known of the C there.

**S2.** Which NaN an operation on two gives is a deviation too, in the
same table.  `to_barycentric_lib` computes a dot product, as here:

```c
struct v { float x, y; };
float dot(struct v a, struct v b) { return a.x * b.x + a.y * b.y; }
```

With `a.x` the NaN `0x7fc00000`, `a.y` the NaN `0xffc00123` and `b` two ones, gcc
gives `0xffc00123`, and clang and the semantics `0x7fc00000`.  On 5 inputs both
products are NaNs and the result's bits are not gcc's, in `returns.x` on 3 and
`returns.y` on 2, the entry's two defects.  Every other field is.

**Running it.** `python3 bench/migration.py` fetches both checkouts, runs every
input, reduces every divergence and writes the report, removing a reproducer no
longer made; about 30 minutes on 24 processors.  With `--check` it writes
nothing and exits 1, printing a unified diff, when a file is not what the run
gives, is missing or is one too many; with test cases named, for their files
alone.  It also exits 1 when a defect of the semantics is unexplained or the
runner does not pass a reproducer's C; a divergence changes no exit status.
With names and no `--check` it prints its lines and writes nothing, and so it
does with `--battery` or `--root`.  It needs what the translations need, and
`setarch` and `prlimit` (`VERSIONS.md`).

---

## 7. Theorem inventory

All core theorems are axiom-guarded with `#guard_msgs in #print axioms`.
No `sorryAx` appears anywhere in the build.

| Theorem | File | Axioms |
|---|---|---|
| `step?_sound` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step?_complete` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_iff` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_det` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `halt_no_step` | `Step.lean` | `[propext, Classical.choice, Quot.sound]` |
| `unwindToLoop_spec` | `Step.lean` | `[propext]` |
| `funcs_unchanged` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `statics_unchanged` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `fns_unchanged` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `files_unchanged` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `out_extends` | `Frame.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_zero` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_mono_of_cont` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_halt_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_stuck_stable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `runObs_run` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_progress` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `step_runnable` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `run_not_stuck` | `Run.lean` | `[propext, Classical.choice, Quot.sound]` |
| `contOK_kontAt` | `Run.lean` | `[propext, Quot.sound]` |
| `validate_prog` | `Validate.lean` | `[propext, Classical.choice, Quot.sound]` |
| `validate_calls` | `Validate.lean` | `[propext, Classical.choice, Quot.sound]` |
| `validate_vars` | `Validate.lean` | `[propext, Classical.choice, Quot.sound]` |
| `initConfig_funcs` | `Validate.lean` | `[propext, Classical.choice, Quot.sound]` |
| `mkVal_inRange` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `mkVal_idem` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `mkVal_unsigned_mod` | `Runtime.lean` | `[propext]` |
| `convert_x86_inRange` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `mkVal_id_of_inRange` | `Runtime.lean` | `[propext, Quot.sound]` |
| `convert_idem` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `convert_id_of_inRange` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `convert_bool` | `Runtime.lean` | `[propext, Classical.choice, Quot.sound]` |
| `decode_encode` | `Memory.lean` | `[propext, Quot.sound]` |
| `wf_empty` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `alloc_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `free_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `setReadOnly_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `setWritable_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `setLiteral_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `setEffTy_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `store_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `storeBytes_wf` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_store_same` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_store_other` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `loadBytes_storeBytes_same` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `loadBytes_storeBytes_other` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_alloc_unchanged` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_alloc_same` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_free` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |
| `load_free_other` | `Memory.lean` | `[propext, Classical.choice, Quot.sound]` |

The four in `Validate.lean` are the function-table and global-table
invariants (ADR 0034): in a validated program, `validate_calls` says each
direct call names a function the table holds, or a library function the
program declared; `validate_vars` says each name an expression reads is a
parameter, a local, a static, a function or a function's object, a
library function the program declared and that has a type (`libFnType?`)
or its object;
`validate_prog` says the validated program is the program given; and
`initConfig_funcs` says a run starts with the validated table, which
`funcs_unchanged` keeps.

`files_unchanged` says no step changes `Config.files`, the standard
streams' blocks, and `out_extends` that each step's stdout and stderr
extend the ones before it, so no step removes output and the trace a run
stops with is its whole trace (§5.20).

`Classical.choice` appears in soundness, completeness, and stability proofs
because `cases` on inductive types under dependent pattern matching uses it
internally.  Every memory theorem carries it too, since `Mem` has
`Std.HashMap` fields (`layouts`, `effTys`, §5.14) and `Std.HashMap`'s own
operations depend on it: `#print axioms Std.HashMap.getD` and
`Std.HashMap.insert` each report `[propext, Classical.choice, Quot.sound]`,
so `Mem.wf` and `Mem.mk.injEq` do, and no constructive form is available
short of giving up the hash map.  `Quot.sound` is required by `BEq`
instances derived from `DecidableEq` on `HashMap`-backed types.  `propext`
is required by `simp` lemmas that rewrite propositions.  None of these is a
proof-irrelevance or excluded-middle assumption about the semantics itself.

`#print axioms literalType` and `#print axioms evalExpr` (both plain
`def`s, not theorems) report the same three axioms, confirmed directly:

```
'literalType' depends on axioms: [propext, Classical.choice, Quot.sound]
'evalExpr' depends on axioms: [propext, Classical.choice, Quot.sound]
```

checked alongside every arithmetic primitive they call —
`IntType.minVal`/`maxVal`/`width`/`modulus`, `rankWidth`, and `mkVal`/
`mkValFor` all report "does not depend on any axioms".  `evalExpr` is
defined with `termination_by e => sizeOf e`: Lean 4 compiles
non-structural (well-founded) recursion through `WellFounded.fix`, and the
equation lemmas proving that the compiled function unfolds as written are
themselves proved using `Classical.choice`/`propext`/`Quot.sound` — a proof
obligation about the *definition*, not a computational step the running
program performs.  `literalType` is not recursive, but exhibits the same
axiom set for the same underlying reason: `convType` (`CSemantics/Types.lean`)
and `promoteType` (`CSemantics/Runtime.lean`), also non-recursive and checked
the same way, already carry a `[propext]` dependency from their own nested
pattern matches, which is the same elaborator-generated-equation-lemma
mechanism at smaller scale.
None of these axioms appear in the compiled, kernel-reducible code that
actually executes; they are artifacts of *proving things about* the
definitions, erased at runtime, and are not a soundness or computability
assumption about the semantics.

---

## 8. Source locations

The front end (`frontend/c_to_json.py`) emits a `"loc"` field on every
statement node and every function definition it serializes to JSON, since
schema version 2.  It reads each unit as `gcc -E` gives it (§5.19), with
`-isystem frontend/include`, the repo's standard headers (§5.20): the
line markers gcc keeps give each location its file and line, and columns
are those of the preprocessed text, which differ from the source's where
gcc changed the line (a comment, a macro, a spliced line).  A failure of
the preprocessor is a rejection, `RejectUnsupported(include <name>)` for
a standard header the repo has none of and `RejectUnsupported(preprocessor:
<gcc's message>)` otherwise, at gcc's location.  The current schema version
is **30** (field `schema_version: 30` in the top-level object); the Lean
importer accepts only 30 and rejects anything else with an error naming the found and expected
versions.  Schema v30 lets `libs` name the `float` forms of `math.h`'s
eight exact functions (§5.23).  Schema v29 lets a `unop`'s `op` be one of `math.h`'s four
classification builtins, and `libs` name its eight exact functions (§5.23).  Schema v28 lets `libs` name `strtod`, `strtof` and `atof`
(§5.22).  Schema v27 adds the type names `float` and `double` and the
floating constant `fltlit` with its bits (§5.23).  Schema v26 gives a `sizeof e` in an integer constant expression
`vars`, the types of the objects and functions it depends on, each once,
by which the importer folds it (§5).  Schema v25 adds the optional top-level `names` object, each
name the front end emitted in place of a source name mapped to that
source name, which messages print (§5.19).  Schema v6 gives an array type its length, `{"array": T, "len":
E}` (§3).  Schema v5 carries case labels, enumerator values and
`_Static_assert` conditions as expressions, each an integer constant
expression (§5).  Schema v4 added the pointer type and expression shapes described
in §5.2: `{"ptr": T, "const"?: true}`, `{"kind": "addrof", "e": E}`, and
`{"kind": "deref", "e": E}`.  A pointer type can carry a `"typedef"` field
at its use site like any other typedef'd type (§5).  Schema v3 is the one
carrying the full integer type set described in §5: the twelve canonical
type strings, `const`/array-element type shapes, integer-literal
`radix`/`suffix` metadata, `cast` expression nodes, and typedef-reference
annotations — see `VERSIONS.md` for every version's changelog, v1→v2
through v12→v13.

### Loc structure

```
{ file : Option String, line : Nat, col : Option Nat }
```

`file` is `none` when the location is in the program's own file, its
first unit — the common case — and otherwise the basename of the file a
line marker names, another unit or a `#include`d header; the front end
never emits a full or repository-relative path.  `col` uses 1-based column
numbers matching pycparser's `Coord.column` attribute, in the preprocessed
text.  Both fields are
optional so that hand-constructed programs (unit tests, bench programs) can
omit them without issue.

### How locations propagate at runtime

`CStmt.codeLoc l s` is a pure annotation wrapper: its step fires once,
sets `c.curLoc := some l`, and replaces itself with the inner statement `s`.
Subsequent steps inherit that `curLoc` until another `codeLoc` fires.

A loop's test runs before or after each pass of its body. When the
elaborator lowers it to statements (a `do` loop's always; a `while` or
`for` loop's when its condition has a call, a store or a check),
each of them is a `codeLoc` at the loop's location, so on every pass a
trap or an order-dependent note (§5.7) there has the loop's line: a `do`
loop's is the line of its `do` (`runLoopTest`,
`tests/locations/loop_test.c`).

When the runner raises a trap, `trapLoc c t` selects the reported location:

| Case | Location used |
|---|---|
| `noReturnValue f` | `c.calls.head?.bind (·.callerLoc)` — the call site |
| Any trap at loop retest (`c.cont = .seq [] (.loop _ _ _ loc)`) | `loc` — the loop-entry location stored when the loop first entered its body |
| All other traps | `c.curLoc` — the most recent `codeLoc` annotation |

Inside a library function every one of these is replaced by the
program's call of the outermost library frame (`libLoc`, §5.22), and an
`oobDeref` there is `arrayArg` in detection mode (`libTrap`, §5.22).
`outOfFuel` and `outOfMemory` use that call there too, and `c.curLoc`
elsewhere (`outLoc`).

### Rendered output format

When `loc = some l`, results are prefixed in GNU format:

```
file:line:col: TRAP ...
file:line: TRAP ...          (when col is absent)
file:line:col: OUTOFFUEL
```

`file` here is `l.file`, or (the common case) the program's own file name
(`CProgram.file`) when `l.file` is `none` — `renderResult`/`locToString`
(`CSemantics/Run.lean`) take that name as a parameter, so a trap or
`outOfFuel` in the program's own file is never rendered with a placeholder.

When `loc = none` (hand-constructed programs that omit the optional `loc`
field), the prefix is omitted and output is identical to the pre-location
format.

### Front-end rejection format

Rejections from the front end also use GNU format:

```
file:line:col: RejectName
```

The rejection name is unchanged; only a location prefix is prepended when
coordinate information is available from pycparser, or from gcc for a
preprocessor's rejection.  `file` is the path the front end was given, or
a header's path as gcc names it.

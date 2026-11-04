# 0020 Elaborator: stored values, void operands, objects in branches

Status: accepted, 2026-11-03

## Context

Three elaborated programs differed from C, and no corpus program covered
them:

- `(x = 3) + f(&x)`, with `f` storing 7 in `x`, gave 15; C allows only 11
  or 7, and gcc and clang give 11. The assignment's value was a read of
  `x` placed after the call. `(a[a[0]] = 5) + 0` with `a[0]` zero read
  `a[5]`: the read came after the store had changed its own index.
- `(z / k, 5)` with `k` zero gave 5. The comma dropped a left operand
  without a call, so the division by zero never ran.
- `k ? mk(k).v : 0`, with `mk` returning a struct, stopped with
  `unboundVar`. The member of the call's result is read from a memory
  object, which was declared inside the arm but allocated only by a
  block, and the arm was not one. The right operand of `&&` and `||` and
  a `for` step had the same gap.

## Decision

- An assignment's, compound assignment's or `++E`'s value is the value it
  stored, in a temporary. For a variable the temporary reads it right
  after the store; for any other lvalue the temporary holds the right
  operand converted to the left operand's type, and the store takes it,
  since the lvalue's address may depend on the object just stored.
- A comma's left operand is evaluated as an expression statement is: its
  value is read, and checked against the side effects inside it, as
  `elabExpr` does for a statement (`(a[a[0]++], 7)` traps `unsequenced`,
  as `a[a[0]++];` does); its residual becomes an expression statement,
  unless it is a temporary or a constant, which can neither trap nor
  change anything.
- The statements of a `?:` arm, of `&&`'s or `||`'s right operand and of
  a `for` step become a block when they declare a memory object, as an
  `if` statement's branches already do.

## Grounds

C11 6.5.16p3: an assignment has the value of its left operand after the
assignment, and is not an lvalue; a call in the same expression is
indeterminately sequenced with it (6.5.2.2p10), so it may run between the
store and the use, but cannot change the value; the left operand's own
value computation, its address included, precedes the store. 6.5.17p2:
the left operand of a comma is evaluated as a void expression, so its
undefined behavior is the program's. 6.2.4p6: an object exists from
entry to its block.

## Consequences

`stored_values` covers the defined cases in the differential gate; it
trapped or gave other values before. `tests/locations/comma_void.c`
covers the comma: its left operands trap on their lines. The comma cannot
be in the corpus, whose builds reject an unused left operand
(`-Wunused-value`). `min3`'s `(t = c, ...)` gains a temporary, 19 steps
to 21; no other corpus program's elaboration changes.

## Alternatives considered

Reading every lvalue back after the store: wrong when the store changes
the lvalue's own address (`a[a[0]] = 5`). The converted right operand for
a variable too: the same value, but the variable is then never read, so
the rendered program of `(c = a + 300) + 0` fails translation
validation's `-Wunused-but-set-variable`. A flag telling each operand
whether its value is used, so a discarded assignment needs no temporary:
a parameter on every recursive call to save one statement where a comma
discards an assignment.

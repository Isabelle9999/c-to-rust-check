# 0011 Arrays as memory objects

Status: accepted, 2026-10-15

## Context

Arrays were values held by name in `Env.arrays`, and existed only as
parameters. A call copied each array argument in and back out on return,
which cannot express aliasing: `validate` rejected one array passed to two
array parameters (`DuplicateArrayArg`), and a local array, a
multidimensional one, `&a[i]`, a subscript through a pointer and pointer
arithmetic were all rejected. ADR 0002 decided that arrays are memory
objects (D3), with their length in their type (D6) and a subscript checked
against that length (D8).

## Decision

**Types.** `CType.array (elem : CType) (len : Nat)`: the element is any
type, an array included, and the length is an integer constant expression
above 0 (C11 6.7.6.2p1), evaluated when the document is read, with the
program's enumerators (schema 6). A parameter declared as an array is
read as a pointer to its element (6.7.6.3p7), after its length, when
given, passes the same check, and a `const` in its brackets is the
pointer's own: `int a[]` is `int *`, `int a[][5]` a pointer to `int[5]`,
`int *a[]` `int **`.

**Objects.** Every array is a memory object (D3), allocated when its block
is entered, its size its length times its element's (`typeSize`), with its
element's alignment (`typeAlign`, ABI 3.1.2). An array used as a value is
its first element's address (6.3.2.1p3, `decay`), so a call passes that
address and the callee's writes land in the caller's array. Copy-in and
copy-out, `Env.arrays`, the frames' alias lists, `badArrayArg` and
`DuplicateArrayArg` go.

**Subscripts.** `a[i]` whose base has array type stays `.index` in the
core. `evalArr` finds the array (a variable, an element of an enclosing
array, or `*p` for a pointer to an array), and `elemPtr` checks `i` against
that array type's own length, below it for an access and up to it for
`&a[i]` (6.5.3.2p3), trapping `indexOOB` otherwise; so `a[1][7]` in
`int a[4][5]` traps although it stays inside the block (Annex J.2). An
element that is itself an array is its first element's address, and `*p`
for a pointer to an array requires the whole array inside `p`'s live
block. A store `a[i] = e` is the new `assignIndex` rule. `p[i]` with a
pointer base is `*(p + i)` (6.5.2.1p2). A `const` array is read-only once
declared (6.7.3p9).

**Arithmetic.** `p + n`, `n + p` and `p - n` move by `n` elements
(6.5.6p8). The result must lie in `p`'s block, from its start to one past
its end, or the step traps `ptrArithOOB`; a null `p` traps `ptrArithOOB`,
and a `p` into a freed block `deadPtrUse` (D8). `++`, `--`, `+=` and `-=`
move a pointer by the same rule. The check is against the block, not a
row: `int *p = a[1]; p[7]` in `int a[4][5]` stays inside the block and
does not trap, as D8 defers, and the deviation table records it.

**Entry arrays.** A pointer-to-integer parameter of the entry function
takes an array input, placed in a block of its own (`initConfig`); crun
and the differential harness keep their `<len> <elems>` convention.

## Grounds

C11 6.2.4p2 (a pointer to an object past its lifetime is indeterminate),
6.3.2.1p3, 6.5.2.1p2, 6.5.3.2p3, 6.5.6p8, 6.7.6.2p1, 6.7.6.3p7, and Annex
J.2's out-of-range subscript entry, naming `a[1][7]` for `int a[4][5]`;
the x86-64 System V ABI 3.1.2 (an array has its element's alignment).
`tests/oracle/arrays.c`: the undefined-behavior and address sanitizer
builds of gcc and clang report each of its eleven undefined cases
(clang's memory sanitizer the indeterminate element) and none of its nine
defined ones, and `tests/locations/arrays.c` runs the same function
through the semantics, each trap at its line.

## Consequences

The new rules `assignIndex` and `assignIndexTrap` replace the five
`assignArr` rules, each with its `step?` and `step_iff` cases; the call and
return rules lose their alias bookkeeping, and `run_not_stuck` keeps its
proof. Frame.lean's name-indexed array lemmas retire: the block lemmas of
Memory.lean cover arrays. Pointer arithmetic that leaves its array traps at
the arithmetic, dereferenced or not, where the sanitizer builds report only
a dereference. An object over 16 MiB ends the run with `outOfMemory`, a
resource limit like fuel: no native stack holds one, and the runner keeps
every byte.

## Alternatives considered

Keeping copy-in and copy-out beside arrays in memory: two representations
of one object, with aliasing still wrong. Lowering every subscript to
`*(a + i)`: that checks only the block, so `a[1][7]` in `int a[4][5]` would
read `a[2][2]` without a trap. Adjusting array parameters in the front end:
their length check needs the constant evaluation the importer does.

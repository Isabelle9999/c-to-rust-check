# 0028 Pointers and integers

Status: accepted, 2026-11-09; amends 0002 D9 and 0027

## Context

0027 gave the memory an exposed set and a synthesis rule, so a pointer
copied byte by byte works once its object is exposed. But the only
operation that exposed anything was an integer-typed read of a stored
pointer's bytes: 0002 D9 deferred every cast between a pointer and an
integer, and the type checker rejected them. So the idioms that keep an
address in an integer did not run — a tag bit in the low bits a pointer's
alignment leaves free, an xor-linked list's one link word, a check that an
address is aligned — and `size_t`, `ptrdiff_t`, `intptr_t` and
`uintptr_t` were types the semantics wrote by hand at the two sites that
need them (`sizeof`'s result, a pointer difference). No program could
observe an address at all, so the ABI's placement rule for array
variables, which gcc and clang follow and the semantics did not, was
unreachable by any test.

0027 also left a deviation of its own: exposure took effect when a
statement ended, so one statement that both exposes an object and rebuilds
a pointer into it — `*(int *)(uintptr_t)&x`, or a byte copy written as one
expression — would get a pointer with no provenance and trap, on a program
C and TS 6010 define.

## Decision

- Exposure and synthesis at the casts, on 0027's `Mem.exposed` and
  `synth`. A pointer cast to an integer type exposes its block (`exposes`,
  `CSemantics/Eval.lean`), and an integer cast to a pointer type takes the
  address the value reduces to as a `uintptr_t` together with the
  provenance `synth` gives it: the live exposed block whose range or one
  past its end holds the address, or none. A cast to `_Bool` compares with
  null and exposes nothing (6.3.1.2).
- A statement is evaluated on the memory its own expressions expose:
  `seen mem env es` exposes `exposedBy mem env es` and repeats on the
  result until a pass exposes nothing new (`CSemantics/Step.lean`), which
  is the memory every rule already computed for its result, now the memory
  its expressions are evaluated in, in `step?` and in `Step` alike, so no
  transition family and no `step_iff` case is new. The repetition is what
  makes a nested round trip work — a statement that rebuilds `p` from
  `p`'s own address and reads its bytes,
  `((unsigned char *)(uintptr_t)&p)[i]` for each `i`, then dereferences
  the pointer those bytes give: the character read that exposes the object
  `p` points to is itself through a pointer the same statement
  synthesizes, so one pass
  finds only the first exposure. A pass that grows the exposed set takes a
  block, so the number of blocks bounds the passes, and a statement that
  exposes nothing new costs the one pass it cost before. This amends 0027,
  drops its end-of-statement deviation row, and completes the closure of
  0002 D1's byte-copy deviation: a round trip through an integer and a
  byte-by-byte copy keep their object in the statement that exposes it, as
  gcc and clang give them. The cost: a synthesis sequenced before the
  exposing cast inside one statement also succeeds, where TS 6010 gives no
  provenance. That is a report this semantics misses, never a trap on a
  program C defines and never a wrong value, since the address is the same
  either way; telling
  the two apart would need exposure inside `evalExpr`, which 0027 rejected
  for a reason that still holds.
- An unsequenced check is a statement of its own, so `exposes` takes each
  guard and, where the guard is nonzero, the expressions an access's
  address is computed from (`accLoc`'s own, never the access's load). An
  lvalue reached through an integer therefore finds its object and the
  check reports the clash — `x++ + *(int *)(uintptr_t)&x` traps
  `unsequenced` as `x++ + *(int *)&x` does — where the address alone would
  leave the check with no object and nothing to compare.
- An integer of value 0 cast to a pointer type is the null pointer,
  whether or not it is a constant expression (6.3.2.3p3 fixes the
  constant; gcc and clang give the same for a variable).
- An address no live exposed block holds gives a pointer with no
  provenance, as 0027's byte loads already give one: it may be copied and
  compared, an access through it traps `oobDeref` and arithmetic on it
  `ptrArithOOB`.
- A pointer cast to an integer type that cannot hold its address
  (6.3.2.3p6) truncates in defined mode, as gcc and clang do, and traps
  `addrTruncated` in detection mode — J.2 entry 24, counted as 0018 says.
  `_Bool` is not narrow in this sense: it is compared with null. The
  allocator starts above 2³² (`Mem.empty`, at 2³² + 4096), as an x86-64
  address is, so no type narrower than 64 bits holds an object's address.
- An integer cast to a pointer type its address is not aligned for traps
  `misaligned` in detection mode, by the same rule 0027 gave a
  pointer-to-pointer cast. C makes only the access undefined for an
  integer source, so this is the stricter direction and a deviation row;
  defined mode keeps the address.
- `Target` names the address types (`CSemantics/Runtime.lean`): `size`,
  `uintptr`, `ptrdiff` and `intptr`, on x86-64 `unsigned long`, `unsigned
  long`, `long` and `long`. `sizeof`'s result is `size` and `p - q`'s is
  `ptrdiff`, the two places that wrote the type by hand. There are no
  built-in typedef names: a program declares `size_t` and the rest itself,
  which C11 6.7p3 allows beside a header's identical definition, so the
  corpus programs and the oracle harness need no change.
- An array variable of 16 bytes or more is placed at 16-byte alignment
  (`objAlign`, `CSemantics/Eval.lean`), as the ABI requires and gcc and
  clang place one; a smaller array and every other object keep
  `typeAlign`. `_Alignof` and a member's offset inside a struct keep
  `typeAlign` too, since the rule is about where a variable goes, not
  about the type: gcc gives `_Alignof(int[8])` as 4.

## Grounds

C11 6.3.2.3p3 (a null pointer constant), p5 (an integer to a pointer,
implementation-defined, the result possibly unaligned), p6 (a pointer to
an integer; undefined when the type cannot hold the address), 6.3.1.2
(a scalar to `_Bool`), 6.7p3 (a typedef may be repeated identically),
6.5.3.4p2 and 6.5.6p9 (the types `sizeof` and `p - q` give); Annex J.2
entries 24 and 25. TS 6010 §4.2.5 (exposure and synthesis), §4.3.1 and
§4.3.2 (a cast of a pointer to an integer exposes; a cast of an integer to
a pointer synthesizes), §4.2.6 (ambiguous provenance, which 0002 D2's gap
between blocks rules out, so no disambiguation rule is needed). x86-64
System V ABI 3.1.2 (an array of 16 bytes or more has 16-byte alignment).

gcc and clang on x86-64, at `-O0` and `-O2`, agree on every value the
fixtures pin: a round trip through `uintptr_t`, `intptr_t` or `size_t`
gives a usable pointer; a non-constant 0 cast to a pointer is null; a
narrowing cast truncates; `(uintptr_t)&a[0] % 16` is 0 for an array
variable of 16 bytes or more, and the builds disagree among themselves
below that size, which is why only the ABI's own threshold is pinned.

## Consequences

Semantics version 12. The JSON AST schema stays 13: nothing in the front
end changes, since a program declares the address types itself. The
deviation table gains two rows (a truncated address, an integer cast to a
pointer type its address is not aligned for) and loses one (exposure at
the end of a statement); the undefined-behavior table gains
`addrTruncated`. Every corpus program runs in the same steps, and the
corpus gains `tag_ptrs`, the tagged-pointer idiom.

An address value is this allocator's, not a native run's, so no corpus
program or oracle case prints, returns or branches on one; what the gate
compares is address-independent — a round trip, a difference of two
element addresses, an array variable's alignment residue, tag bits set and
cleared. A string literal's array is a static, so `objAlign` places a
literal of 16 bytes or more 16-aligned, where gcc and clang emit one into
a read-only section with no alignment beyond a byte:
`(uintptr_t)"0123456789abcdef" % 16` is 0 here and has no one value
there (it differs between gcc and clang, and with the other literals in the
file), so a literal's residue is not among them. A narrowing cast and
a cast of a narrow integer to a pointer cannot be oracle cases at all:
`-Wpointer-to-int-cast` and `-Wint-to-pointer-cast` are on by default and
the oracle builds use `-Werror`, so Lean fixtures carry them. A program can now name any address, so detection mode's
`misaligned` depends on this allocator's layout, as 0027 already recorded
for pointer casts. Its stricter direction for an integer source is a
report on a program the oracle defines: no sanitizer build flags a cast on
its own, so a tagged pointer whose tag is cleared on the pointer side
(`(int *)(u | 1)`, then `(uintptr_t)p & ~(uintptr_t)1`, nothing accessed
while the tag is set) runs under gcc, clang and both sanitizer builds and
detection mode reports it. The modes therefore agree on every defined
input of this corpus, which clears a tag on the integer side before every
cast, and not of every program C defines; the fixture pins the
pointer-side program in both modes so the cost is visible rather than
latent in the corpus's choice of idiom. `addrTruncated` is decided by
the address, not the destination's width, for a destination narrower
than 64 bits (a 64-bit one, `intptr_t` too, holds every address and never
traps), and the allocator starts above
2³², so `(int)p` and `(unsigned)p` of an object's address trap in
detection mode and truncate in defined mode, where a round trip back
through a pointer finds no object and traps `oobDeref`, as the same
program compiled for x86-64 crashes. An earlier version started at 4096,
where every 32-bit destination held an ordinary program's addresses and
the round trip ran to a value under both modes while gcc with its
sanitizers reported the crash. Trapping every destination narrower than
a pointer, whatever the address, would read 6.3.2.3p6 as a property of
the target rather than of the value; a pointer with no object at a small
address still fits, and the `(unsigned)`-hash program the last
alternative below keeps working still runs in defined mode. `objAlign` is a `simp` definition because
the concrete-run proofs reach it through `allocObjs`.

## Alternatives considered

Keeping exposure at the end of a statement and documenting
`(T *)(uintptr_t)p` as a deviation: a one-statement round trip is a common
idiom, and it would trap in defined mode, whose results are compared with
gcc's and clang's. Provenance carried in the integer, so that an address
remembers its object through any arithmetic: TS 6010 chose the model
without it, and 0027's exposed set already builds on that choice, which
also keeps an integer a plain integer in every proof. Trapping every
narrowing pointer-to-integer cast in defined mode: gcc and clang define
the result as truncation, so a program that hashes an address through an
`unsigned` would stop in the mode meant to reproduce them.

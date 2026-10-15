# 0010 Integer constant expressions

Status: accepted, 2026-10-14

## Context

C11 asks for an integer constant expression (6.6p6) as a case label
(6.8.4.2p3), an enumerator's value (6.7.2.2p2) and a `_Static_assert`'s
condition (6.7.10p3), and a null pointer constant is one whose value is 0
(6.3.2.3p3). The front end evaluated case labels and enumerator values
itself, for a few forms only (a literal, a negated literal, an enumeration
constant, and for an enumerator `+`, `-` and `*`), in unbounded integers,
and rejected the rest; a null pointer constant had to be a literal `0`;
`_Static_assert` was rejected. So `case 'a' + 1:`, `enum { A = 1 << 2 }`
and `p == (1 - 1)` were rejected, and `enum { A = 0u - 1 }` was accepted
with the value -1, where C gives 4294967295, outside `int`.

## Decision

**Representation.** The front end emits case labels, enumerator values and
`_Static_assert` conditions as expressions (schema 5) and evaluates
nothing. `CaseLabel.explicit` holds expressions; `CProgram.asserts` holds
each assertion's condition and location, from file scope or a block.

**Evaluation.** `constValue` (`CSemantics/Types.lean`) gives an integer
constant expression's value, or none if the expression is not one:

- Form (6.6p6): integer and character constants, enumeration constants
  and casts to integer types, combined by unary, binary and `?:`
  operators. `iceType` gives the expression's type by `typeOf`'s rules
  without evaluating it, or none for any other form.
- Value (6.6p11): each enumeration constant is replaced by its value and
  each `?:` by its chosen arm cast to the `?:`'s type, then `evalExpr`
  evaluates the result with the conversions, wrapping and traps it uses at
  run time. An operand that is not evaluated does not count: the arm of
  `?:` not chosen, and the right operand of `&&` or `||` when the left
  decides (6.5.13p4, 6.5.14p4, 6.5.15p4).
- Range (6.6p4): a trap, or a signed `+`, `-`, `*`, `<<` or unary `-`
  whose exact result is outside its type, gives none.

**Uses.** A case label that is not a constant is `TypeError.NotConstant`,
and labels are compared for duplicates by value. An enumerator value that
is not one is rejected when the document is read, since enum types are
computed from the values. Each `_Static_assert` is checked before the
functions: `StaticAssert` when its value is 0, `NotConstant` when it has
none. A null pointer constant is an integer constant expression whose
value is 0, wherever the type checker and the elaborator ask for one.

## Grounds

C11 6.3.2.3p3, 6.5.13p4, 6.5.14p4, 6.5.15p4 and p5, 6.6p4, p6 and p11,
6.7.2.2p2 and p3, 6.7.10p2 and p3, and 6.8.4.2p3. Compiler evidence: the
accept/reject oracle cases added with this change, each matching gcc and
clang under `-std=c11 -pedantic-errors -Wall -Wextra -Werror`, among them
a trapping or overflowing operand that is not evaluated (accepted) and
one that is (rejected); and `bench/corpus/const_exprs`, whose labels,
enumerators and assertions use shifts, `?:`, character arithmetic, a
narrowing cast and unsigned wraparound, and which matches every oracle
build on every input.

## Consequences

The schema goes to 5 (`VERSIONS.md`). `Types.lean` imports `Eval.lean`,
and enumerator values are computed in the importer. No transition is added
or removed and no proof changes: `?:` and enumeration constants are gone
before the core, and an assertion is only checked, never run.

## Alternatives considered

Keeping the evaluation in the front end: a second evaluator, in Python,
with its own conversion and overflow rules, which had already drifted
from C. A separate constant evaluator in Lean: a second copy of the
arithmetic `evalExpr` already has, when 6.6p11 says the rules are the same
as for any expression. Evaluating `?:` in `evalExpr`: the core has no
`?:` (the elaborator lowers it to statements), and every proof over
`evalExpr` would gain a case.

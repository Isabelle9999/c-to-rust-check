# 0007 Block scopes

Status: accepted, 2026-10-13

## Context

The frontend rejected a compound statement used as a statement
(`RejectUnsupported(Compound)`) and every declaration in a `for` init
(`RejectUnsupported(DeclList)`), and `validate` rejected any name declared
twice in a function (`Redeclaration`), even in two different blocks, which
C allows. A local or parameter named like an enumeration constant was read
as the constant: with `enum E { A };`, `int A = 5; return A;` gave 0, where
gcc and clang give 5. Validation, the type checker and the elaborator all
keep one flat table of names per function.

## Decision

The frontend resolves names by block. It keeps a stack of scopes: one for
the parameters and the function body's own block, and one more for each
compound statement, each `if`, loop and `for` substatement, each `for`
statement and each `switch` body. A declaration is bound in the innermost
scope from its declarator on, its own initializer included. Its name is the
source name if no other declaration in the function has that name yet,
else the first `name_k` (k = 1, 2, ...) that the function does not already
mention. An identifier resolves to the innermost binding, and to an
enumeration constant only when no binding is in scope. Two declarations of
one name in the same scope keep the same name, so `validate` still rejects
them. A compound statement is emitted as `{"kind": "block", "body": [...]}`
(`CStmt.block`), and a `for` whose init declares variables as a block
holding those declarations and then the loop. The elaborator splices a
block's statements into the enclosing list, dropping the block's own
location, since each statement inside has its own.

## Grounds

C11 6.2.1p4 (a block's identifiers have scope to the end of the block and
hide an outer declaration of the same name), p7 (scope begins just after
the declarator); 6.7p3 (no two declarations of an identifier with no
linkage in the same scope); 6.8.2 (a compound statement is a block);
6.8.4p3 and 6.8.5p5 (selection and iteration statements and their
substatements are blocks; a `for` init declaration's scope is the loop).
Compiler evidence: the seven accept/reject oracle cases added with this
change, and `bench/corpus/block_scopes`, where gcc and clang read each
use through the declaration in scope.

## Consequences

No `Step`, `step?` or `step_iff` change: blocks are spliced before core
form, and a function's names stay unique, so every flow-insensitive walk
over a function's declarations stays correct. A program with no name
declared twice gives the same JSON as before. A renamed variable appears
under its numbered name in messages (`uninitRead "x_1"`). Once memory
objects have lifetimes, a block that declares one stays a block instead of
being spliced.

## Alternative considered

Scope-aware passes in Lean: validation, the type checker, the elaborator's
type context and its temporary naming would each need the blocks in
scope at every use. Rejected: renaming once in the frontend, which already
resolves identifiers to enumeration constants, keeps every Lean pass as it
is.

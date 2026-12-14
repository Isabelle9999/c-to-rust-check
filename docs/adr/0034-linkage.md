# 0034 Linkage

Status: accepted, 2026-11-23; extends 0022's naming of statics to several
translation units, 0030's declarations of the allocation functions to every
function, and 0018's counting of traps to two traps of one clause

## Context

A program was one file with no preprocessor. The front end rejected every
function declaration but 7.22.3's four, so a call had to come after its
callee's definition, two functions could not call each other, and a
`static` helper read as any other function; it rejected every directive but
`#pragma pack` (`RejectPreprocessor`), so a program could not include its
own header. Real C keeps its declarations in headers, its helpers `static`,
and its modules in units of their own, and a migration test suite holds a
case of two units whose header declares a function without a prototype
(`int f();`). A Rust translation turns those units into modules and their
internal names into private items, and the C side has to run the original
as gcc links it.

A call through a declaration without a prototype is the one place where a
call's arguments are not converted to the callee's parameters: they are
promoted (C11 6.5.2.2p6), and a call whose promoted arguments do not match
the definition is undefined when it runs. gcc does not warn of the
mismatch across units, and none of the oracle's five builds checks it.

## Decision

- **Function declarations** (6.7.6.3, 6.9.1). A prototype at file or block
  scope declares a function, and a call may come before the definition.
  Each definition carries the types of its other declarations, every unit's,
  in source order (`CFunc.redecls`, the document's `redecls`), each
  parameter unqualified and an array parameter adjusted (6.7.6.3p7, p15);
  `validate` rejects one not compatible with the definition's type
  (`ConflictingTypes`, 6.7p4, 6.2.7p2). A declaration of a function no unit
  defines is accepted; a use of it is rejected as any undeclared name is
  (`UnknownFunction` for a call, `UnboundVar` for a designator), which
  matches 6.9p5. The allocation functions keep 0030's rule.
- **Storage classes and linkage** (6.2.2). `static` gives a function
  internal linkage, no storage class or `extern` external linkage, and a
  later declaration with an earlier one visible keeps its linkage (p4). A
  block-scope function declaration takes `extern` or nothing (6.7.1p7). One
  name with both linkages in a unit is rejected (`linkage of g changes`,
  p7), and so is one name for a function and an object (`g declared as an
  object`, 6.7p3), in either order. `inline` is accepted on a function of
  internal linkage, `static inline` among them; on one of external linkage,
  plain `inline` and `extern inline`, it is rejected (`inline function`),
  since 6.7.4p7's inline definitions are not modelled. An identifier list,
  in a definition or a declaration (6.9.1p13, 6.11.7), is rejected
  (`identifier list`).
- **Declarations without a prototype** (6.7.6.3p14). One is accepted, and
  its result type goes to the definition (`CFunc.npRets`, `np_rets`);
  `validate` rejects a definition whose result is not compatible with it,
  or whose parameters the default argument promotions change
  (`ConflictingTypes`, 6.7.6.3p15). The front end marks a direct call
  `noproto` when the visible declaration of the callee has no prototype:
  the composite type has one once any visible declaration has (6.2.7p3),
  a block's declaration composed with the prior declaration visible where
  it is made, none past an object hiding it (6.2.7p4), and a definition `T f() {...}` is a declaration without one (6.9.1p7). A
  direct call with no declaration of the callee visible, the definition
  later in the unit or in another unit only, or a block's declaration out
  of scope, is rejected (`g undeclared`, 6.5.1p2), as gcc rejects it at
  `-std=c11`, and so is a designator used as a value (`int (*p)(int) = g;`,
  `(*g)(k)`) with none visible; a call to one of the allocation functions
  keeps 0030's rule.
  The importer makes a marked call the surface expression `CExpr.callNp`.
- **The matching call and `badCall`.** The elaborator's first pass
  (`matchNp`) compares a `callNp`'s arguments, their static types promoted
  (`argPromote`), with the definition's parameters: one that matches in
  number and in every type is an ordinary `.call`, converted as a call
  through the prototype is, which gives the same values. Any other is
  lowered to the core statement `CStmt.badCall f byCount args`, then a
  temporary of the result's type that nothing reads. Its step evaluates
  the arguments left to right by `evalDet`, as a call's are, and halts
  with an argument's own trap, or else with `argCount f` (J.2 entry 38)
  when the number differs and `argType f` (entry 39) when it does not:
  `Step` gains `badCallArgTrap` and `badCallMismatch`, `step?` the matching
  branch, and `step_iff` both. The trap is at the call's place in
  evaluation order, and one Step family serves the three statement
  positions a call takes.
- **Against the definition's type.** Calls are checked and converted
  against the definition's type; no composite type is built. Every
  declaration is checked compatible with the definition, so a conversion
  to the definition's parameter type gives the value a conversion to the
  composite's would.
- **Several units.** The front end takes the program's files in order and
  preprocesses and parses each on its own; for a corpus program the order
  is `prog.c`, then its other `.c` files by name. It links them by name and
  emits one program, so Lean receives one `CProgram`, `file` naming the
  first unit and every location elsewhere naming its file. Naming follows
  0022: the first unit keeps its names; a later unit's internal name is
  renamed `name_k` when it collides with an earlier unit's, and an
  internal name of any unit when another unit gives it external linkage;
  an external object named like a declaration inside any unit's function
  gets one program-wide fresh name. A one-file program therefore exports
  as before. An external name is one function or object: one with a
  function in one unit and an object in another is rejected (`g declared
  as an object`, 6.2.2p2), two external definitions are rejected (`g defined
  twice`, 6.9p5), a tentative definition in each of two units counting as
  two (6.9.2p2), and an external object evaluated and defined in no unit
  is rejected (`extern g not defined here`); so is each use of a function
  of internal linkage its unit does not define, by its source name, not
  the name it is renamed to (`h not defined here`, 6.9p3); a use in
  `sizeof`'s operand, which 6.9p3 allows, is rejected too (not
  supported). Two definitions of one
  function in one unit stay `validate`'s `DuplicateFunction`.
- **Tags and enumerations.** Tags, typedefs and enumeration constants are
  per unit, kept apart by renaming. A tag a later unit defines as an
  earlier one did (the same members, names, order and types after the
  renames so far, 6.2.7p1) is the same tag, an anonymous one matched by its
  definition; any other is renamed `tag_k`, and an enumeration's tag and
  constants follow the same rule. The definitions are compared with
  typedef names read as the types they name, a length, width or value that
  is an integer literal by its value, and an enumeration by its constants'
  names and values, an implicit value the previous plus one (6.7.2.2p3),
  when each given value is an integer literal. The renaming repeats until
  nothing changes, and an anonymous tag that stops matching becomes a type of its
  own, so it ends. `compatible` compares tags by name, so a shared header's
  types are compatible across units and different ones are not, which is
  how an external declaration whose type crosses units through a tag is
  checked.
- **The preprocessor.** Each unit is read as the oracle's pinned gcc
  preprocesses it: `gcc -E -std=c11 -nostdinc <the unit>`, run with
  `LC_ALL=C` so its messages can be matched; the command is in
  `VERSIONS.md`. A quote include is searched for in the including file's
  own directory, as the native builds search, then in the `-I`
  directories and `frontend/include` (`-isystem`), as an angle include
  is; the
  `-iquote <the unit's directory>` this change first passed also found a
  nested header's `"t.h"` in the unit's directory, which gcc and clang
  do not, and ADR 0039 dropped it and added `-I <dir>`.
  `#include "x.h"`, `#define`, conditionals
  and include guards work, a trigraph is what gcc makes of it (5.2.1.1),
  and `#pragma pack` survives as a pragma line. `RejectPreprocessor` is
  gone. `#include <name>` is rejected (`include <name>`) at gcc's location
  until the repo's own standard headers exist; any other failure of gcc is
  `preprocessor: <gcc's message>`, at its location or at the unit's path
  when it gives none.
- **Locations.** Line markers give every location's file and line, so a
  trap in a header names the header. Columns are the source's: gcc turns
  a comment and each run of white space into one space and expands
  macros, but keeps each line's tokens on their own line padded to the
  first one's column, so the front end matches a changed line's tokens in
  order against the source line, a macro's expansion at the macro's name,
  and on a line it cannot match gives the first token's column. The
  front end reads the preprocessed text wherever
  it reads source by a coordinate (a string literal's pieces, a
  designator), and rejects such a read on a line gcc's output holds twice,
  a header included twice without a guard (`source line read twice`).
- **The render.** The elaborated render stays one file, since internal
  names are already unique. It prints a prototype for every function
  after the statics' `extern` declarations, so a forward call and a call
  between units compile, and `(void)` for an empty parameter list, in
  definitions too, since clang with `-Werror` rejects a `()` definition
  after a `(void)` prototype (`-Wstrict-prototypes`). A `badCall` renders
  as the call through
  a pointer to the function's type without a prototype, so gcc compiles
  the call the source made.
- **The table theorems** (`CSemantics/Validate.lean`, next to the checks
  they are about). `validate_calls`: each direct call in a validated
  program names a function its table holds, or a library function it
  declared. `validate_vars`: each name an expression reads is a
  parameter, a local, a static, a function or a function's object.
  `validate_prog` and `initConfig_funcs` tie them to the run, whose table
  `funcs_unchanged` keeps.

## Grounds

C11 5.1.1.1 (translation units), 6.2.2 (linkage), 6.2.7p1-p3 (compatible
and composite types), 6.5.2.2p6 (a call through a declaration without a
prototype), 6.7p3-p4, 6.7.1p7, 6.7.4, 6.7.6.3p14-p15, 6.9p5, 6.9.1p7,
6.9.2p2, 6.10.2 (source file inclusion), and J.2's entries 38 and 39.

The fixture `tests/locations/noproto.c` (`runNoProto`): f(0) to f(5), the
calls C defines (an `int`, a `char` promoted, none to a `()` definition, a
prototype declared after the first declaration, a block-scope declaration,
a mismatch on a path not taken), give the values gcc and clang give at
`-O0` and `-O2`, in both modes; f(6) to f(9), too many arguments, too few,
a `long` and a pointer for an `int` parameter, trap `argCount` or `argType`
on their lines, and f(10) an argument's `divByZero` first. clang with
`-Werror` rejects passing arguments through a declaration without a
prototype (`-Wdeprecated-non-prototype`), so the fixture's native builds
turn that warning off and the corpus's one such call passes none.
`runFnDecls` runs forward calls, mutual recursion, a block-scope prototype
hiding a local, static and static inline functions and parameters named
apart, rejects incompatible declarations and the use of one never defined,
and compiles both renders; `runLink` runs a program over two units and a
header, each unit's static helper and enumeration its own, a trap in the
header's function located there, a tag spelled two compatible ways in two
units as one type, and rejects declarations incompatible across units, by
a function's type and by a struct tag's, two definitions, and a call only
another unit declares. The corpus adds `fwd_decls`, `link_module` and `link_state`,
the last two over two units and a header each, at zero divergence against
the five builds.

## Consequences

Semantics version 18. The JSON AST schema is 21: `redecls`, `np_rets` and a
call's `noproto`. `CExpr` gains the surface `callNp`, `CStmt` the core
`badCall`, `CFunc` `redecls` and `npRets`, and `Trap` `argCount` and
`argType`. A program of one file with no declaration exports as before,
but for the schema version, and runs in the same steps. The deviation
table gains a row for the mismatched call: it is undefined (6.5.2.2p6),
traps `argCount` or `argType` in both modes, and no native build reports
it. The front end reads `T (*)()` as a pointer to a function with no
parameters, since the schema's function type always carries its
parameters, so a render with a `badCall` compiles with gcc but cannot be
read back, and translation validation does not cover a program with a
mismatched call.

Not supported: plain and `extern` inline functions of external linkage,
and identifier lists. A use of a function of internal linkage its unit
does not define in `sizeof`'s operand, which 6.9p3 allows, is rejected
(`h not defined here`). A length, width or enumeration value that is a
constant expression other than an integer literal is compared across
units as spelled, so `int b[1 + 2]` in one unit and `int b[3]` in another
make two tags, and an external declaration through them is rejected
(`ConflictingTypes`). A pointer parameter's array length is judged by the
definition's: a later declaration may complete a length the definition
leaves open, and the composite type would take it. `#include <...>` waits
for the repo's own standard headers. Two units with one file name in
different directories read their locations as one file.

## Alternatives considered

Preprocessing with clang -E: gcc is the oracle's first compiler and already
pinned; a front door for real-world code may revisit the choice with
normalization. Rejecting declarations without a prototype: a migration
suite's case uses one in a header. Rejecting a mismatched call through one
before the run: it is undefined only when the call runs, so the program can
be defined on inputs that never reach it. Linking in Lean with tags keyed
by their unit: `validate`'s tables, `compatible` and the theorems would all
need a notion of a unit, where the front end already owns the naming of
statics and keeps tags per unit. A run-time check in `evalCallArgs`: every
call would carry the declaration it went through, and the three call
positions of `step?`, `Step` and `step_iff` would each gain a mismatch
branch, where the mismatch is known before the run and one statement
carries it. `-I` the program's directory always: `#include <x.h>` would
find the program's own `x.h` though no native build was given that
directory; it is passed only when asked for, as `-I <dir>` (ADR 0039).
`-iquote` the unit's directory: it searches more than the native builds
do, finding a nested header's `"t.h"` in the unit's directory where gcc
and clang find none, so ADR 0039 dropped it.

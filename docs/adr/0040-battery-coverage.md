# 0040 Battery coverage

Status: accepted, 2026-12-08; makes `sizeof e` an integer constant
expression (changes 0013's "Not yet"), adds a `sizeof`'s `vars` (schema
26), adds `fread` and `iso646.h`, and reruns Battery 01

## Context

Battery 01 of the public test corpus rejects 14 of its vectors for three
small gaps: `iso646.h` (8), `sizeof e` in an array length (4) and `fread`
(2). The decision record of this milestone settles each, and this ADR
gains a section for each as it lands.

The second gap is ADR 0013's "Not yet". C makes `sizeof e` an integer
constant expression when `e`'s type is complete and not a variable
length array type (6.6p6, 6.5.3.4p2), but the importer evaluates array
lengths, enumerator values and bit-field widths while reading the
document, before any object's type is known, and checks assertions
outside their blocks. So `char raw[sizeof(x)]`, in
`037_cast_to_char_ptr_int_no_strict_aliasing`, was
`RejectUnsupported(sizeof e in an array length)` from the front end, and
`case sizeof x:` and an assertion on `sizeof x` were `NotConstant`.

## Decision

- **`sizeof e` in an integer constant expression.** The record's item 2,
  as written: when `e`'s type is complete and not a variable length array
  type, `sizeof e` is an integer constant, accepted in array lengths,
  case labels, enum values, bit-field widths and `_Static_assert`, folded
  as static initializers already fold it; a VLA type keeps its VLA
  rejection; `037_cast_to_char_ptr_int_no_strict_aliasing` must run.
  - The front end records each object's emitted name with its type's
    JSON, as declared, and an open array's initializer: a local, a
    parameter, a file-scope or block static, and a block-scope extern's
    binding. A parameter declared as an array is recorded at the pointer
    it is adjusted to (6.7.6.3p7).
  - While it exports an integer constant expression, an array
    declarator's length, an enumerator's value, a bit-field's width, a
    case label, a `_Static_assert`'s condition, a designator's index or
    an `offsetof` index, each `sizeof e` gets `vars`: one flat map of
    every recorded object or function it depends on, each once, mapped
    to `{"type": T}` or, open, `{"type": T, "init": E}`: those its
    exported operand names by a `var` node, and those their types and
    lists name, transitively. A `sizeof` inside the operand or inside a
    recorded type or list has no `vars`, so the document grows with the
    objects a `sizeof` depends on, not with its nesting: a chain of 24
    arrays each sized by the two before it gave 729 MB of JSON when each
    nested `sizeof` carried its own map, and gives 336 KB. A function is
    recorded at its type, a definition's or a declaration's, one without
    a prototype as a definition with `()` is, and a declared library
    function at its prototype, so `sizeof &main` is constant; functions
    are kept apart from the objects, so a parameter of a function's name
    hides it only in its own function. A call in
    the operand there is `RejectUnsupported(sizeof of a call in a constant
    expression)`. `_check_dim` keeps only its `RejectVLA` test.
  - The importer reads such a `sizeof` in `fromJsonCExpr?`, the one
    reader of all seven positions: `vars`' entries, each read as a
    declared object's, among the entries read before it, a round per
    level of nesting, a `sizeof` without `vars` in them folded among
    those; then `foldAmong` gives a `TyCtx` of their names at their
    types, an open one completed by `openLen` on its list, an open
    compound literal in the operand by its list, and the operand's
    string literals under their marks at `char[n + 1]` with their
    bytes, and `foldSizeof` gives the value once `typeOf` accepts the
    `sizeof`, so an incomplete operand, a bit-field or a flexible array
    member keeps `.sizeofExpr e` and its position fails as any other
    expression that is not constant.
- **`fread` on the standard streams.** The record's item 3: `fread`
  (7.21.8.1) reads stdin only, as `fgets` does, and is an `IoFn` whose
  call is `ioCall`'s, so `Step`, `step?` and `step_iff` take it as they
  take `fgets`, with no case of their own.
  - The stream by `streamOf` first, as the other stream functions, a bad
    one undefined (7.1.4p1); glibc 2.43's `_IO_fread` returns 0 for a
    request of 0 before it touches the stream, so this order is the
    repo's, not glibc's. Then the request, the product `size * nmemb`, 0
    only when a factor is 0, and a product past the array, one of 2^64
    or more included, traps: no array holds the request (7.1.4p1,
    7.21.8.1p2). gcc's `-O2` `__fread_chk` aborts on it only because
    Ubuntu's gcc defines `_FORTIFY_SOURCE=3` there by default; plain
    gcc, clang and gcc with ASan wrap instead. A request of 0 gives 0 and
    touches nothing, but a null `ptr` is `nullArg` in detection mode
    (7.1.4p1), as `memcmp`'s of size 0 is.
  - Otherwise `ptr` is checked as `fgets`'s `s`, a live, modifiable
    array, and as `memset`'s destination, the whole request at most one
    past its block, before anything is read, so a request past the array
    traps however few bytes stdin has; stdout or stderr gives 0.
  - On stdin the request's first bytes, or all stdin has, are stored at
    `ptr` by `storeChars` through `argTrap` and dropped from stdin. The
    result, an `unsigned long`, is `nmemb` when all were read and the
    bytes read divided by `size` otherwise, so a partial element at the
    end is stored and not counted.
  - `ioFoot` gives the bytes stored, the lesser of the request and
    stdin's length, so a read of the destination beside the call is an
    order note, as for `fgets`.
- **`iso646.h`.** The record's item 1: `frontend/include/iso646.h`, in
  `stdbool.h`'s shape, defines 7.9p2's eleven macros, and the front
  end reads what they expand to. `and_eq`, `or_eq` and `xor_eq` expand to `&=`, `|=` and `^=`, so
  compound assignment takes all ten of 6.5.16.2's operators: the front
  end accepts `&=`, `|=`, `^=`, `<<=` and `>>=` beside the other five,
  and the elaborator's `compoundToBinop` lowers each, as those, to
  `x = x op e` with `x` evaluated once, the binary operator's typing,
  conversions and traps applying (integer operands only, 6.5.16.2p2).

## Grounds

C11 6.2.1p7, 6.5.3.4p1, p2, 6.6p6, 6.7.6.2p4, 6.7.6.3p7.

`runSizeofConsts` (`tests/GoldenTests.lean`) runs one source whose
`f(k)` takes `sizeof e` of a local, a parameter, a member, a string
literal and an open static array (`sizeof t / sizeof t[0]`) in each of
the seven positions, `offsetof` through `stddef.h`, with no `sizeof` of
a type: each of six inputs gives in both modes the value gcc and clang
give at `-O0` and `-O2`. A block assertion on `sizeof` of a local that is
false is `StaticAssert`, `case sizeof x:` beside `case 4:` is
`DuplicateCase 4`, and `struct T *p; char b[sizeof *p];` is rejected
when read. `tests/test_frontend.py::test_sizeof_constant_exprs` checks
each position's `vars`, by emitted names, a renamed local's included,
none on a `sizeof` elsewhere, and the call rejection;
`test_sizeof_vla_lengths` keeps `RejectVLA` for a pointer to a variable
length array and exports the two constant cases. With `_check_dim`'s
second test restored the front-end test fails; with `vars` ignored by
the importer the corpus program and the test's source are rejected when
read. `bench/corpus/sizeof_consts` covers the positions but `offsetof`
end to end against the five builds. `runSizeofChain` exports a chain of
24 arrays each sized by the two before it, `char p[sizeof &f + sizeof
&g]` with `f` defined and `g` declared after a function `h` with a
parameter `g`, and `char q[sizeof (int[]){1, 2,
3}]`, under a megabyte of JSON, with the values gcc and clang give at
`-O0` and `-O2`; with each nested `sizeof` carrying its own `vars` the
JSON is 84 MB at 20 arrays, without the functions recorded their `vars`
is empty, and without `openCompound` in `foldAmong` the source is
rejected when read.

C11 7.1.4p1, 7.21.8.1p2, p3. `runIo` runs `tests/locations/stdio.c`'s
f(23) to f(27) against gcc and clang at `-O0` and `-O2`, glibc's end of
file in the middle of an element included; f(28), a request past the
array that stdin cannot fill, which no array holds (gcc's `-O2`
`__fread_chk` aborts it only under the fortify default, `VERSIONS.md`),
f(29) to f(32), f(34), a request of `(size_t)-1`, f(35), one past 2^64
that wraps to 2, and f(36), one of 2^64 that wraps to 0, trap on their
lines, and f(33), a null `ptr` with a request of 0, is `nullArg` in
detection mode and 0 in defined mode. With only whole elements stored
`runIo` fails, with `ptr` checked at one byte f(28) and f(34) are
defined and it fails, and with the request modulo 2^64 f(35) returns 2
and f(36) 0 and it fails; without `ioFoot`'s
`fread` case `runEntry`'s order note is missing. `bench/corpus/byte_rows`
reads stdin in rows of 8 bytes and in 4-byte words with `fread`, ten
vectors at zero divergence against the five builds.

C11 6.4.6p3, 7.9p1, p2. `tests/oracle/std_headers.c` includes
`iso646.h`, errors unless each of the eleven is a macro, prints each's
expansion by `#` and the value of an expression on each of the other
eight, and `test_std_headers_agree` gives one stdout and exit code from
gcc and clang on their own `iso646.h` and from the semantics on the
repo's. `tests/test_frontend.py::test_iso646` exports a unit on the
eleven as the unit on their operators, and gives
`RejectUnsupported(ParseError)` for `%:include <iso646.h>` with a
`<% %>` body. Both fail with the header removed.
`bench/corpus/iso646_ops`, a permission-mask tool over `argv` on the
eleven, runs ten vectors at zero divergence against the five builds.
`runCompoundBits` (`tests/GoldenTests.lean`) runs `&=`, `|=`, `^=`, `<<=`
and `>>=` on an `unsigned char`, a `long`, an element, two bit-fields and
inside an expression, four inputs giving in both modes the values gcc
and clang give at `-O0` and `-O2`; `<<=` past `int` traps
`badLeftShift` in detection mode, `>>= 40` `shiftOverflow`, and a
pointer target is `NotScalar`, a `const` one `AssignToConst`.

## Consequences

The JSON AST schema is 26: a `sizeof` in an integer constant expression
may carry `vars`, and the importer rejects 25. A program with a
`sizeof e` of a complete, non-VLA operand in one of the seven positions,
rejected before, runs; every golden document changes only in its
schema version. In `bench/battery01/results.md`,
`037_cast_to_char_ptr_int_no_strict_aliasing`'s four vectors pass,
where they were rejected, the only rows that change: 143/208 (68.8%) of
the vectors not marked `has_ub` pass, 143/143 (100.0%) of those of
accepted test cases, and 28/28 accepted test cases pass every such
vector. A `sizeof` of a struct or union object in an enumerator's value
stays rejected when read, the importer reading enumerations before
structs; a call in the operand is rejected by the front end.

A program may call `fread` on the standard streams; semantics version
23. In `bench/battery01/results.md`, `028_strchr`'s two vectors pass,
where they were `RejectUnsupported(fread undeclared)`, the only rows that
change: 145/208 (69.7%) of the vectors not marked `has_ub` pass, 145/145
(100.0%) of those of accepted test cases, and 29/29 accepted test cases
pass every such vector. A partial element at the end of stdin is stored
and not counted, as 7.21.8.1p3 and glibc give it, so it is no deviation
and the deviation table gains no row. A read from stdout or stderr gives
0 and leaves `errno` unset, where glibc sets `EBADF`, as `fgets`' and
`getc`'s here.

A program may include `iso646.h`. In `bench/battery01/results.md`,
`043_iso646_and_digraphs`'s eight vectors stay rejected, now
`RejectUnsupported(ParseError)` where they were
`RejectUnsupported(preprocessor: iso646.h: No such file or directory)`:
its `<%` and `%>` are digraphs (6.4.6p3), which gcc -E keeps and the
parser does not read. Its `%:include` is a directive gcc reads, which is
why the reason was the preprocessor's and not `include <iso646.h>`. No
other row changes and the fractions stay 145/208 (69.7%), 145/145
(100.0%) and 29/29.

The 14 vectors of the Context, after this milestone:

- `037_cast_to_char_ptr_int_no_strict_aliasing`, its four vectors: pass.
- `028_strchr`, its two vectors: pass.
- `043_iso646_and_digraphs`, `test01.json` to `test08.json`: rejected,
  `RejectUnsupported(ParseError)`, for its digraphs.

## Alternatives considered

Threading a scope through the importer's readers: each reader of a
statement, a type and a declaration would carry the objects declared so
far, which the front end already tracks for renaming, and the readers
of the seven positions are one, `fromJsonCExpr?`. A type checker in the
front end: a second typing of C beside the Lean one, which would have
to agree with it on every type; `vars` gives the Lean side the declared
types and keeps the typing there.

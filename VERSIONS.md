# VERSIONS
JSON AST schema: 30
Semantics version: 27

The Lean importer accepts only schema_version 30.  Documents with a missing or
different schema_version are rejected before any other field is read, with an error
naming the found and expected versions.

Schema v29 → v30: `libs` may name `fabsf`, `sqrtf`, `ceilf`, `floorf`,
`roundf`, `truncf`, `fmodf` and `fmaf` (7.12.7 to 7.12.13), which `math.h`
declares, and `abort` (7.22.4.1), which `stdlib.h` declares.  `math.h`'s
`expf` (7.12.6.1) is a C unit of `frontend/lib`, as `pow` is, so never in
`libs`.  No field or kind changes.

Schema v28 → v29: a `unop`'s `op` may be `__builtin_isnan`,
`__builtin_isinf_sign`, `__builtin_isfinite` or `__builtin_signbit`,
`math.h`'s classification macros (C11 7.12.3); and a `fltlit`'s bits may
be an infinity's or a NaN's, `HUGE_VAL`, `INFINITY` and `NAN` (7.12p3 to
p5).  `libs` may name `fabs`, `sqrt`, `ceil`, `floor`, `round`, `trunc`,
`fmod` and `fma` (7.12.7 to 7.12.13), which `math.h` declares; `pow`
(7.12.7.4), which it declares too, is a C unit of `frontend/lib`, so a
function marked `lib` and never in `libs`.  No field or kind changes.

Schema v27 → v28: `libs` may name `strtod`, `strtof` (7.22.1.3) and
`atof` (7.22.1.1), which `stdlib.h` declares.  No field or kind changes.

Schema v26 → v27: the type names `float` and `double` (C11 6.2.5p10),
as a string or as `{"type": "float", "const": true}`, wherever a type
goes; and the expression kind `fltlit`, a floating constant (6.4.4.2),
`{"kind": "fltlit", "type": "float" or "double", "bits": N}`, N its bit
pattern as an integer, below 2^32 or 2^64.  No other field or kind
changes.

Schema v25 → v26: a `sizeof` of an expression in an integer constant
expression (an array length, an enumerator's value, a bit-field's width,
a case label, a `_Static_assert`'s condition, a designator's index or an
`offsetof` index) carries `vars`, one flat object mapping each object or
function it depends on, each once, to `{"type": T}`, or `{"type": T,
"init": E}` for an array of unknown size its initializer completes, as
declared at that point: those its operand names and those their types
and lists name; a parameter's array type is the pointer it is adjusted
to, a function's type `{"fn": R, "params": [...]}`.  A `sizeof` inside
the operand or a mapped type or list carries no `vars` and is read among
the same map.  The importer folds such a `sizeof` to its value; one
without `vars` outside such a map reads as before (ADR 0040).  `libs` may name `fread` (7.21.8.1), which `stdio.h`
declares.  No other field or kind changes.

Schema v24 → v25: an optional top-level `names` object maps each name the
front end emitted in place of a source name (a renamed internal function
or object, a hoisted block static, a renamed tag or enumeration constant,
a renamed local) to that source name; absent when nothing is renamed.
`CProgram.names` holds it, and `crun` prints a trap's and a message's
names by it (ADR 0039).  No other field or kind changes.

Schema v23 → v24: a function and a static may carry `lib: true`, the
library's own, from a unit in `frontend/lib` the front end linked; absent
is false.  `libs` never names a function the library defines in C.
`libs` may name `__lib_nonnull`, the library's check of a pointer
argument (7.1.4p1), `__lib_ctype`, its check of a character
argument (7.4p1), and `__lib_int`, its check of a conversion's `int`
result (7.22.1p1), which only a library unit declares, and 7.24's
copying functions, `memcpy`, `memmove`, `memset`, `strcat`, `strcpy`,
`strncat` and `strncpy`, which the semantics models.

Schema v22 → v23: `libs` may name 7.21.6's seven functions (`printf`,
`fprintf`, `sprintf`, `snprintf`, `scanf`, `fscanf`, `sscanf`), whose
prototypes end in `...`, the front end reading a library prototype's
ellipsis; no field or kind changes.

Semantics version 26 → 27: `math.h`'s exact functions in `float` and
`expf` (C11 7.12.6.1, 7.12.7 to 7.12.13, ADR 0050).  `fabsf`, `sqrtf`, `ceilf`, `floorf`,
`roundf`, `truncf`, `fmodf` and `fmaf` are steps of `ioCall`, computed on
integers from the `float` operands' bits by the definitions `double`'s have,
exact or rounded once to nearest even, never through `double`; an invalid
`sqrtf` or `fmodf` sets `errno` to `EDOM`.  Each was
`RejectUnsupported(math.h's <name>)`.  156 more of Battery 01's library
vectors pass, those of `hsl_to_rgb_lib`, `hsv_to_rgb_lib`, `normalize_lib`
and `tfm_lib`.  `expf` is a C unit of the library, `frontend/lib/mathf.c`,
with the native library's bits and `errno` on every input
(`test_expf_every_input`); `gaussian_kernel_lib`'s five vectors run, four
passing and the one marked `has_ub` trapping `oobDeref`.  A struct or
union may be defined in a block, its tag scoped to the block (6.2.1p4), the
front end alone changed: it emits such a tag under a fresh name, which
`names` maps to the source's, so the schema stays 30.  It was
`RejectUnsupported(struct or union defined in a block)`.  A declaration
defining a struct or union may have several declarators, and a tag used as a
struct and as a union in one scope, accepted at file scope before, is
rejected.  34 more library vectors pass, those of `float2half_lib`,
`half2float_lib` and `ima_parse_lib`.  `abort` (7.22.4.1) is a step of `ioCall`
that ends the run, from any call depth and in both modes, by a trap of its own,
`Trap.aborted`: defined behavior, with no J.2 entry, which `crun`'s reports give
as the outcome `abort`, never `undefined`.  A call of it was
`RejectUnsupported(abort undeclared)`.  `bin2hex_lib`'s five vectors pass.  No baseline changes.

Semantics version 25 → 26: `math.h`'s constants, classification macros
and exact functions (C11 7.12p3 to p5, 7.12.3, 7.12.7 to 7.12.13, ADR
0043).  `HUGE_VAL`, `INFINITY` and
`NAN` are constants of their bits; `isnan`, `isinf`, `isfinite` and
`signbit` are unary operators on a `float` or a `double`, not promoted,
computed on the bits: 0 or 1, and `isinf` -1 for a negative infinity.  A
static's initializer may use one, an integer constant expression may not.
`fabs`, `sqrt`, `ceil`, `floor`, `round`, `trunc`, `fmod` and `fma` are
steps of `ioCall`, computed on integers from the operands' bits, exact or
rounded once to nearest even; an invalid `sqrt` or `fmod` sets `errno` to
`EDOM`.  `pow` is a C unit of the library, `frontend/lib/math.c`, with the
native library's bits and `errno` on each of 101,024 inputs.  Any other
function of 7.12 the program does not define is
`RejectUnsupported(math.h's <name>)`, declared or not.  Battery 01's 16
vectors rejected for including `math.h` run,
`016_divide_by_zero_float`'s four and `007_errno_pow`'s 12, which pass.
The oracle's builds link with `-lm`.  No baseline changes.

Semantics version 24 → 25: `strtod`, `strtof` and `atof` (C11 7.22.1.3,
7.22.1.1, ADR 0042), steps of `ioCall`.  The longest decimal or
hexadecimal constant, infinity or NaN after white space is read exactly
and rounded once, to nearest even, to `double`, or for `strtof` to
`float`, by one function from a ratio of integers to a floating type's
bits (`fltRound`); an infinity on overflow; `errno` `ERANGE` on overflow,
and when an inexact result is tiny after rounding, as glibc 2.43 on
x86-64; a NaN's payload as glibc reads it; the end stored as bytes.  A
null string is `nullArg` in detection mode, `nullDeref` in defined mode.
And printf's floating conversions (7.21.6.1p8): `%f %F %e %E %g %G %a %A`,
alone or with `l`, take a `double` and print its exact value rounded once
to the precision, ties to even, as glibc 2.43 does, where each was
`BadFormat`; the `L` length is rejected as `long double`.  Battery 01's
results change: 14 more vectors pass, and 5 are rejected for `%llx` of a
`uint64_t`, not for `%a`.  And scanf's (7.21.6.2p12): the same letters
read a `float`, or with `l` a `double`, by `strtod`'s conversion, where
each was `BadFormat`; an item that is only a prefix of a constant, an
infinity or a NaN is a matching failure, its bytes consumed, and the byte
that breaks one begun with `n` or `i` too, as glibc 2.43; a value out of
range is stored with `errno` `ERANGE` and no trap.  12 more battery
vectors pass.  No baseline changes.

Semantics version 23 → 24: floating types (ADR 0041).  `float` and
`double` objects, binary32 and binary64, size and alignment 4 and 8,
stored as the unsigned integer of their size holding their bits; a
floating value is its bit pattern, kept whole by a copy, a call and a
return; `float`, `double` and each integer type are distinct effective
types (6.5p7).  `long double` is `RejectLongDouble` and `_Complex`
`RejectComplex`.  A floating constant is its text's value rounded once,
to nearest even, to its own type; one that rounds to an infinity, or a
nonzero one that rounds to 0, is `RejectFloatRange`, and one with `l` or
`L` `RejectLongDouble`.  Conversions between every integer type and both
floating types, between `float` and `double`, and to `_Bool`, implicit
and by cast (6.3.1.2, 6.3.1.4, 6.3.1.5): an integer rounded once to
nearest even, a `double` out of `float`'s range an infinity, a NaN
converted on its bits; a floating value out of an integer type's range,
an infinity or a NaN, is the new trap `floatRange` (J.2 17) in detection
mode and plain gcc's `-O0` value in defined mode.  Floating operators
(6.3.1.8, 6.5.3.3, 6.5.5 to 6.5.16): `+ - * /` through `Float32` and
`Float` with SSE's NaN rules on the bits, unary `+` and `-`, the
comparisons, `! && ||`, `?:`, conditions, `++ --` and compound
assignment; `%`, the bitwise operators, shifts and `~` on a floating
operand, a floating `switch` and a floating side of pointer arithmetic
are `BadOperands`.  The front end emits unary `+`, which it rejected.  A
`float` argument's default promotion is `double` (6.5.2.2p6), past a
prototype's parameters and through a declaration without a prototype;
`float.h` with gcc's x86-64 values; a static's arithmetic constant
expression initializer (6.6p8) evaluated by `evalExpr`, one that traps
or converts out of range `NotConstantInit`; in an integer constant
expression a floating constant as a cast's immediate operand (6.6p6).

Semantics version 22 → 23: `fread` (C11 7.21.8.1, ADR 0040) on the
standard streams, a step of `ioCall` as `fgets` is: the stream, then the
request, the product `size * nmemb`, not reduced modulo 2^64, so 0 only
when a factor is 0 and a product of 2^64 or more past the destination;
a request of 0 gives 0, a null
pointer then `nullArg` in detection mode; otherwise the destination
checked as `fgets`'s and for the whole request, as `memset`'s, so a
request past it traps, 0 from stdout or stderr, and from stdin the
request's bytes, or all it has, stored and read, the result `nmemb` or
the bytes read divided by `size`, a partial element at the end stored
and not counted, as glibc 2.43.  Battery 01's two `028_strchr` vectors,
rejected as `fread` undeclared, run.  No other baseline or result
changes.

Semantics version 21 → 22: the library's argument traps (C11 7.1.4p1,
ADR 0039).  The functions modeled in Lean, the copying functions and
7.21's, make each access through a pointer argument as the library: in
detection mode a null pointer is `nullArg` (J.2 108), now for `puts`,
`fputs`, `fgets`, `printf`'s `%s`, `sprintf`, `snprintf`, the `scanf`
family's stores and `sscanf`'s string too, and an access past the array
the argument points into is the new trap `arrayArg` (J.2 109), where
both were `nullDeref` and `oobDeref`.  The functions written in C read
through their arguments as the library too: in detection mode a read
past the array there is `arrayArg`, where it was `oobDeref`, and a null
argument stays their `__lib_nonnull` check's `nullArg`.  Defined mode is
unchanged.  `&errno` in a static's initializer is
`NotConstantInit` (7.5p2, 6.6p9).  printf's family: a width, or an
integer conversion's precision, past 16 MiB, or a call's output past
16 MiB, ends the run with `outOfMemory` before the bytes past it are
formed, nothing of the call written, where the bytes were built; a length past `INT_MAX` gives -1 and stores
`EOVERFLOW` (75) in `errno` when the program links it, as glibc 2.43,
where it was clamped to `INT_MAX` (J.2 163, not trapped, in the
deviation table).  A `void` argument after a format is `IncompleteType`,
and `sizeof` of a printf call in a static's initializer is folded, where
it was a `ConversionMismatch`.  No baseline or defined result
changes; Battery 01's two undefined `017_signed_length_confusion`
vectors, an `fgets` past its array, report `arrayArg` (J.2 109) where
they reported `oobDeref` (47).

Semantics version 20 → 21: the library's C units (ADR 0037).  `abs`,
`labs`, `llabs`, `div`, `ldiv` and `lldiv` (C11 7.22.6) and `errno`
(7.5) are C in `frontend/lib`, linked into a program that names them and
run as its own functions, a frame pushed: the minimum's `abs` wraps in
defined mode and is `signedOverflow` in detection mode, `div` of the
minimum by -1 is `divOverflow` and by 0 `divByZero` in both modes.  A
trap, an out of fuel or an out of memory inside a library function
reports the program's call (`trapLoc`, `outLoc`); the library functions
run as steps, 7.21.6's apart, may be called through pointers.
`errno` is 0 at the start.  String search: `memchr`, `memcmp`, `strchr`,
`strcmp`, `strcspn`, `strlen`, `strncmp`, `strrchr`, `strspn` and
`strstr` (7.24) are C in `frontend/lib/string.c`, their traps their
reads'; a null pointer argument is the new trap `nullArg` (J.2 108) in
detection mode, through `__lib_nonnull`, a `HeapFn` arm, and in defined
mode does nothing for a size of 0 and is the read's `nullDeref`
otherwise.  String copies: `memcpy`, `memmove`, `memset`, `strcpy`,
`strncpy`, `strcat` and `strncat` (7.24.2, 7.24.3, 7.24.6.1) are steps,
`HeapFn` arms of `heapCall`: `memcpy` and `memmove` copy the bytes as
they are, provenance and indeterminate bytes with them, and in detection
mode their effective types into allocated storage; `memset` and the str
copies store characters.  A copy between overlapping objects other than
`memmove`'s is the new trap `overlap` (J.2 100) in both modes, and a null
argument `nullArg` in detection mode.  ctype: the twelve classification
functions, `tolower` and `toupper` (7.4) are C in `frontend/lib/ctype.c`,
in the "C" locale, each `is` function returning glibc's bit; an argument
neither `EOF` nor an `unsigned char` value is the new trap `ctypeArg`
(J.2 113) in detection mode, through `__lib_ctype`, a `HeapFn` arm, and
glibc's table result in defined mode.  setlocale (7.11.1.1) is C in
`frontend/lib/locale.c`: the locale stays "C", a query, "C", "POSIX" and
"" giving the read-only "C" and any other name a null pointer.
Conversions: `strtol`, `strtoll`, `strtoul`, `strtoull`, `atoi`, `atol`
and `atoll` (7.22.1.2, 7.22.1.4) are C in `frontend/lib/stdlib.c`, as
glibc: the limit and `ERANGE` on overflow, `strtoul` of a negative number
negated in the unsigned type, a base other than 0 or 2 to 36 0 and errno
22; an `atoi` value `int` cannot represent is the new trap `convRange`
(J.2 119) in detection mode, through `__lib_int`, a `HeapFn` arm, and
glibc's `(int)strtol` in defined mode.

Semantics version 19 → 20: printf's family as steps (C11 7.21.6.1,
7.21.6.3, 7.21.6.5, 7.21.6.6; ADR 0036).  A call of `printf`, `fprintf`,
`sprintf` or `snprintf` is a step of `ioCall`: its output, each
conversion's bytes as glibc writes them, is formed before anything is
written or stored; `printf` and `fprintf` return the bytes written,
`fprintf` to stdin -1; `sprintf` stores the output and a null,
`snprintf` at most n - 1 bytes and a null, nothing for n = 0, returning
the whole length.  `%s` reads to its null, or its precision's bytes; a
null `%s` traps `nullDeref`, a store past the destination `oobDeref`.
An argument for a conversion's counterpart not representable in both
traps the new `fmtArg` (J.2 153) in detection mode and prints glibc's
output in defined mode.  scanf's family as steps (7.21.6.2, 7.21.6.4,
7.21.6.7): `scanf` and `fscanf` scan stdin from its one position and
move it past the bytes consumed, `fscanf` of stdout or stderr giving -1;
`sscanf` scans its string to the null.  The input item is the longest
prefix of a matching sequence, one byte pushed back; each conversion's
stores are made in order, `c`, `s` and `[` past the array `oobDeref`; the
result is the number of assignments, or -1 on an input failure before the
first.  A value the object cannot represent, or an object of the
conversion's other signedness, traps the new `scanRange`
(J.2 165) in detection mode and stores glibc's value in defined mode.  No
existing baseline or result changes; table_fmt, num_reader and
line_parse, added with this version, call them.

Schema v21 → v22: a static's optional `stream`, 0, 1 or 2, marks one of
the three standard streams (C11 7.21.1p3), `stdin`, `stdout` or `stderr`,
an `extern FILE *` the repo's `stdio.h` declares; the importer rejects one
whose number is not its name's, whose type is not a pointer to struct
`__file`, or that has an initializer.  `libs` may name 7.21.7's functions
(`fgetc`, `fgets`, `fputc`, `fputs`, `getc`, `getchar`, `putc`, `putchar`,
`puts`) and 7.22.4.4's `exit` beside 7.22.3's four, each checked and
converted by its prototype.  `offsetof(T, d)` (7.19p3), the repo's
`stddef.h`'s macro, is `{"kind": "offsetof", "type": T, "path":
[{"field": f} | {"index": E}]}`, d's steps as an initializer's
designators; the importer folds it to the offset from the layout, an
`unsigned long` literal, and rejects a type not defined, a bit-field, a
member the type lacks and an index past the array.
A struct or union tag the program never defines is an incomplete type
(6.2.5p22, 6.7.2.3p8), read with size 0: a pointer to it is allowed, and an
object, array element, member or parameter of it, a dereference, pointer
arithmetic, an index and `sizeof` through a pointer to it are rejected.

Semantics version 18 → 19: program entry and observable behavior (C11
5.1.2.2, 5.1.2.3p6; ADR 0035).  `main` is `int main(void)`, `int main()`
or `int main(int argc, char *argv[])` and its equivalents, any other
`BadMain`; `argv[0]` is `./driver`, each string a modifiable `char` array
and `argv[argc]` a null pointer.  `Config.io` holds stdin, read at one
position, and the bytes written to stdout and stderr, which with the exit
status are the run's observable behavior; buffering is not modeled.  A
call of 7.21.7's `putchar`, `puts`, `fputs`, `fputc`, `putc`, `getchar`,
`getc`, `fgetc` or `fgets` is a step on the three standard streams, and a
stream argument not one of them traps `badStream` (J.2 108); `fgets`'s
`s` not at a byte of a live, modifiable array traps its store's trap
before anything returns, stored to or not (7.1.4p1).  `exit` ends
the run from any call depth as the outcome `exit`, the runner's
`.exited`, with its status as given; a return from `main` gives its
value and its closing `}` 0, compared as `status & 255`.  `out_extends`:
no step removes output.  The repo's standard headers are read with
`-isystem frontend/include`.  A program that includes no header and names
no stream runs in the same steps as before.

Schema v20 → v21: a function's optional `redecls`, the types of its other
declarations (prototypes at file and block scope, C11 6.7.6.3), each a
function type `{"fn": R, "params": [...]}` with every parameter unqualified
(6.7.6.3p15), in source order; absent when empty.  The validator rejects one
not compatible with the definition's type (6.7p4, 6.2.7p2).  A function's
optional `np_rets`, the result types of its declarations without a
prototype (6.7.6.3p14), in source order, absent when empty; the validator
rejects a definition whose result is not compatible with one, or whose
parameter types the default argument promotions change (6.7.6.3p15).  A
call's optional `noproto: true`, a direct call while no visible declaration
of the callee has a prototype (6.5.2.2p6, 6.2.7p3), a `()` definition's
included (6.9.1p7); absent otherwise.  A program may come from several
translation units, given to the front end in order and linked by name
(6.2.2): `file` names the first unit, and every location in another unit or
in a header carries its `file`.

Semantics version 17 → 18: function declarations and linkage (C11
6.7.6.3, 6.2.2; ADR 0034).  A function may be declared before its
definition, at file or block scope, and be `static`; a program may be
several translation units and include its own headers, each unit read as
the front end preprocessor below gives it, and the units are linked by
name in the front end, so Lean still receives one program.  Calls through
a declaration without a prototype (6.5.2.2p6): one whose promoted
arguments match the definition's parameters is a call through its
prototype; any other is the core statement `badCall`, which evaluates its
arguments left to right and halts with `argCount` (J.2 38) or `argType`
(J.2 39), or with an argument's own trap first.  A program of one file
with no function declaration runs in the same steps as before.

Schema v19 → v20: statement kinds `label` (field `name`, C11 6.8.1), `goto`
(field `label`, and an optional `id`, the goto's number in its function,
0 when absent; 6.8.6.1) and `continue` (6.8.6.2).  A labeled statement is its
`label` marker followed by its statement in the same list, and a null
statement (6.8.3) emits nothing.

Semantics version 16 → 17: `goto` and labels within a function (C11
6.8.1, 6.8.6.1) as core statements.  A goto's step finds its label by a
search of the running function's body, `Config.entry` naming the run's
first function, and the goto's own position by the number the elaborator
gives each goto; the blocks it leaves end, the ones enclosing both ends
keep their objects, the ones it enters start with indeterminate objects
and no initializer it passes runs, and each scalar declaration it passes
in a block it enters is bound with no value, a read of it trapping
`uninitRead` (6.2.4p6, 6.8p3); one it passes in a list both ends share
keeps its binding, and is bound with no value only if not bound yet.  A memory object reached again without an initializer is
indeterminate again.  `continue` is lowered to the goto 6.8.6.2p2
defines, so one in a switch reaches its loop; a label a goto names in a
switch case sets the switch's selector, a block or switch holding one
stays a block, and an unused label is dropped.
A goto whose label is not found traps `unknownLabel`, which no validated
program reaches.

Schema v18 → v19: the last member of a struct may carry `"flex": true`, a
flexible array member (C11 6.7.2.1p18), its `"type"` the element's; the
importer gives the member the type `.array T 0`.

Schema v17 → v18: a struct or union definition may carry `"pack": N`, N one
of 1, 2, 4, 8 and 16: the value of a `#pragma pack` in effect where it is
defined, so no member is aligned past N.

Schema v16 → v17: a struct or union member may carry `"bits": <expr>`, its
width as a bit-field (C11 6.7.2.1p9), an integer constant expression; an
unnamed bit-field is the member named `""` (p12).

Semantics version 15 → 16: struct layout (C11 6.7.2.1).  Bit-fields are
placed in bits as the x86-64 System V ABI places them, from the least
significant bit and never straddling a unit of their type; a bit-field is
the core lvalue `bitfield`, read from its bits and promoted as clang
promotes it (a field wider than `int` at its declared type), and stored by
a step of its own, `assignBits`, converted to its declared type and
wrapped to its width, the other bits of a never-written byte and an
indeterminate value taken as 0 bits.  A definition under `#pragma pack`
aligns no member past the pack value, a packed member is read and written
as its bytes, and in detection mode the address of a member not aligned
for its type traps `misaligned` at the `&`.  A flexible array member is
left out of `sizeof` and reached as its first element's address, bounded
by its block.

Schema v15 → v16: a call through a pointer to a function is
`{"kind": "callptr", "fn": <expr>, "args": [<expr>, ...]}` (C11 6.5.2.2p1),
its callee an expression of pointer to function type; a call whose callee
is a name no object in scope has stays `{"kind": "call", "name": ...}`.

Schema v14 → v15: a type may be a function type, `{"fn": <result>,
"params": [<type>, ...]}`, which names a function's result and its
parameters' types (C11 6.2.5p20), each parameter at the unqualified
version of its type (6.7.6.3p15) and an array parameter as the pointer it
is adjusted to (6.7.6.3p7); it takes no `"const"` of its own (6.7.3p9),
and only a pointer's pointee may be one, since no object has a function
type and C allows no array of functions, no member of function type and no
cast to one (6.7.6.2p1, 6.7.2.1p3, 6.5.4p2).

Semantics version 14 → 15: function pointers (C11 6.3.2.1p4, 6.5.2.2p1).
A function designator, `&f`, `*f` and `**f` are one pointer value, over a
one-byte block per function the program names, allocated after the
statics' blocks; it is stored, copied byte by byte and compared like any
pointer, and is an address constant.  Conversions between function
pointer types are allowed (6.3.2.3p8), to `_Bool` compares with null
(6.3.1.2), and to or from an object pointer or another integer rejected.  A call through a pointer is one step that
evaluates the callee and continues as a call by the function's name; a
callee whose type is not compatible with the function's, or that is no
function's address, traps `badFnCall` (J.2 26), and a null one
`nullDeref`, in both modes.

Schema v13 → v14: a top-level `"libs"` array holds the library functions
the program declared at file scope, in declaration order, each one of C11
7.22.3's four (`malloc`, `calloc`, `realloc`, `free`) declared with its own
prototype; a program may not define one (7.1.3).

Semantics version 13 → 14: allocated storage (C11 7.22.3).  A call to one
of the four declared allocation functions is a step: a block of the
requested size aligned to 16, with indeterminate bytes from `malloc` and
zero bytes from `calloc`; a size of zero a unique non-null block of no
bytes, out of bounds to dereference and fine to free; a request over the
16 MiB object limit, or one that takes the live heap over it, the null
pointer C lets any allocation give; `realloc` a new block keeping the first
min(old, n) bytes with their provenance and effective types and freeing the
old one, whose bytes leave the live heap before the new block is counted,
`realloc(p, 0)` freeing and giving null.  `free` of a null pointer
does nothing, of anything that is not the base of a live allocated block
traps `invalidFree`, and of a freed block `doubleFree`, through an address
rebuilt from an integer too.  A value of never-written bytes used traps
`mallocIndet` for bytes `malloc` gave and `reallocIndet` for bytes
`realloc` added (J.2's entries for 7.22.3.4 and 7.22.3.5), not
`indetUse`.  Allocated storage
has its own effective-type model (6.5p6-7): each byte is untyped or a byte
of the scalar stored over it; a store is never refused and records each
scalar of its type over its own bytes, a character, a union and padding
leaving theirs untyped; a read is allowed when each scalar it covers is a
character type or its bytes are untyped or one stored scalar of its start,
size and an allowed type; a read through a union member, and the struct an
access goes through, are not checked there.  Detection mode reports the
blocks a run leaves allocated, as a note and not a trap.

Semantics version 12 → 13: every declared object has an effective type
(C11 6.5p6), its declared type, recorded at offset 0 of its block, and an
access through an lvalue type 6.5p7 does not allow for it traps
`aliasViolation` in detection mode, unless the object's lifetime has ended
or the pointer is outside its block, which keep their own trap; defined
mode reads or writes the bytes, as gcc and clang do at `-O0`.  Allowed are
a compatible type, qualified or not, its signed or unsigned counterpart, an
aggregate or union with such a member, and any character type; a union's
members are each an effective type at their offset, so reading one after
another was written never traps.  Only an effective type whose extent
covers the whole access counts, so a struct read or written through another
tag of the same members traps, and a member access through a pointer is
checked at the pointer's own type as well as the member's (6.5.2.3p3, p4).
The records are per byte range: a record gives its type to the bytes it
covers, and bytes no record covers allow any lvalue type.  Only allocation
records one today, a declared object's type over its whole block; a store
is to record one for storage with no declared type (the heap milestone).

Semantics version 11 → 12: casts between pointers and integers, a pointer
cast to an integer type exposing its object and an integer cast to a
pointer type taking the live exposed object at its address (TS 6010), 0
giving the null pointer; a statement is evaluated on the memory its own
expressions expose, taken to a fixed point; an address an integer type
cannot hold is truncated, trapping `addrTruncated` in detection mode,
with the allocator starting above 2³² as an x86-64 address does,
where an integer cast to a pointer type its address is not aligned for
traps `misaligned` too; the
address types (`size_t`, `ptrdiff_t`, `intptr_t`, `uintptr_t`) named in
Target, with no built-in typedef names; an array variable of 16 bytes or
more aligned to 16, as the x86-64 System V ABI places one.

Schema v12 → v13: `void` is a type, `"void"` or `{"const": true, "type":
"void"}`: a function's result, a pointer's pointee and a cast's type.

Semantics version 10 → 11: void functions and void expressions; `void *`;
casts between object pointers, a misaligned one trapping `misaligned` in
detection mode; a pointer read at an integer type exposes its object, and
a pointer loaded from bytes not stored as one takes the exposed object at
its address (TS 6010).

Semantics version 9 → 10: an initializer list's items run as gcc and
clang run them: one that a later item sets again, or sets a subobject
around, is not evaluated, and the rest run in the order of their
subobjects, each one's side effects and value before the next.

Schema v11 → v12: a compound literal is `{"kind": "compound", "type": T,
"items": [...]}`, its type as a declared object's and its items as an
initializer list's.

Semantics version 8 → 9: compound literals; a block allocates the objects
declared in an `if`'s arms and a loop's own list; a switch case's objects
are no longer hoisted, so they keep `const`.

Schema v10 → v11: a string literal is `{"kind": "strlit", "bytes": [b]}`,
its bytes without the null; a static's `"literal": [b]` marks a string
literal's object.

Semantics version 7 → 8: string literals, read-only, and the trap
`literalWrite`.

Schema v9 → v10: an initializer list is `{"kind": "initlist", "items":
[{"desig"?: [{"field": f} | {"index": E}], "init": E}]}`, an item's own
list nesting as `initlist`; a declared object's array of unknown size is
`{"array": T, "open": true}`, its length its list's.

Semantics version 6 → 7: initializer lists, the core expression `agg`.

Schema v8 → v9: a top-level `"statics"` array holds each object with static
storage, as `{"name": n, "type": T, "init"?: E, "loc"?: L, "func"?: f,
"redecls"?: [T]}`: the file-scope objects and the block-scope statics, one
name each in every function; `func` names a block-scope static's function,
whose objects a `sizeof` in its initializer may name; `redecls` holds the
types of an object's other declarations.

Semantics version 5 → 6: objects with static storage; a block-scope
`static` was read as an ordinary local before.

Schema v7 → v8: a struct or union type is `{"struct": tag, "const"?: true}`;
a top-level `"structs"` array holds each definition, in order, as
`{"name": tag, "union"?: true, "fields": [{"name": n, "type": T}]}`;
`e.f` and `e->f` are `{"kind": "member", "e": E, "field": f, "arrow"?:
true}`.

Semantics version 4 → 5: struct and union values; the conversions at
assignment, initialization, argument and return (made explicit in the
memory-model work); conditions must be scalars.

Schema v6 → v7: `sizeof e` is `{"kind": "sizeof", "e": E}`, `sizeof(T)` is
`{"kind": "sizeof", "type": T}` and `_Alignof(T)` is `{"kind": "alignof",
"type": T}`; the importer reads each of the last two as its value, an
unsigned long literal.

Schema v5 → v6: an array type is `{"array": T, "len": E}`, where `T` is any type,
an array included, and `E` the length, an integer constant expression; a
parameter declared as an array may omit `"len"` and carry `"const": true` for
a const in its brackets, and is read as the pointer it is adjusted to (C11
6.7.6.3p7).

Schema v4 → v5: a case label's `"vals"` holds expressions instead of integers;
an enumerator's `"value"` is an expression, absent when the source gives none;
a top-level `"asserts"` array holds each `_Static_assert` as `{"cond": E,
"loc"?: L}`.  Each is an integer constant expression (docs/semantics.md §5),
evaluated when the document is read for an enumerator and by the type checker
otherwise.

Schema v3 → v4: pointer types and pointer expressions are now accepted.  A
pointer type is `{"ptr": T, "const"?: true}`, where `T` is the pointee type and the
pointer's own constness is recorded in `"const"` (the pointee's own constness, if
any, is recorded on `T` itself, the same as elsewhere).  A pointer type can
carry a `"typedef"` field at its use site, the same as any other typedef'd
type.  `&e` is emitted as `{"kind": "addrof", "e": E}` and `*e` as
`{"kind": "deref", "e": E}`, both mirroring unop's existing `"e"` field.
Schema 4 also has `{"kind": "block", "body": [S, ...]}`, a compound statement;
a `for` whose init declares variables is emitted as a block holding those
declarations and then the loop.

Schema v2 → v3: integer types are now represented by one of 12 canonical strings
(bool, char, schar, uchar, short, ushort, int, uint, long, ulong, llong, ullong)
instead of the single string "int".  Const scalars use `{"const": true, "type":
"..."}`.  Array elements use `{"array": "..."}`.  Integer literal nodes
(`"kind": "intlit"`) now carry `"radix"` (10, 8, 16, or "char") and `"suffix"` ("",
"u", "l", "ul", "ll", or "ull").  Cast expressions are now emitted as `{"kind":
"cast", "type": T, "e": E}` instead of being rejected.  Typedef references carry a
`"typedef": name` annotation at use sites.

Schema v1 → v2: statements and function definitions now carry an optional `"loc":
{"line": N, "file": "...", "col": N}` field.  Earlier versions are rejected by the
current importer.

lean-toolchain: leanprover/lean4:v4.35.0
gcc: gcc (Ubuntu 15.2.0-16ubuntu1) 15.2.0
clang: Ubuntu clang version 21.1.8 (6ubuntu1)
glibc: ldd (Ubuntu GLIBC 2.43-2ubuntu2.7) 2.43
os: Ubuntu 26.04 LTS
python: Python 3.13.13
rust: 1.100.1, installed by rustup in the proofs job (RUST_VERSION in the ci workflow); 1.94.1, Battery 01's own, installed by rustup for its runners and the translations (_RUST in bench/translations.py); nightly-2026-01-18, `rustc 1.94.0-nightly (fe98ddcfc 2026-01-17)`, the last nightly before 1.94 branched to beta, its commit an ancestor of 1.94.1's (e408947bf), installed by rustup for the translations whose feature gates are all of syntax 1.94.1 has (_NIGHTLY and _STABLE in bench/translations.py)
pycparser: 3.00
pytest: 8.3.5
pyright: 1.1.391
ruff: 0.8.6
act: 0.2.99, which scripts/ci_local.sh runs every job of the ci workflow with, in docker; a job without a container runs in catthehacker/ubuntu:act-latest
oracle gcc invocation: gcc -std=c11 -Wall -Wextra -Werror -O0 <sources> -lm
oracle clang invocation: clang -std=c11 -Wall -Wextra -Werror -O0 <sources> -lm
oracle gcc+ubsan+asan: gcc -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=undefined,address,pointer-compare,pointer-subtract -fno-sanitize-recover=all -g <sources> -lm
oracle clang+ubsan+asan: clang -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=undefined,address,pointer-compare,pointer-subtract -fno-sanitize-recover=all -g <sources> -lm
oracle clang+msan: clang -std=c11 -Wall -Wextra -Werror -O0 -fsanitize=memory -fno-sanitize-recover=all -g <sources> -lm
oracle sanitizer runs: UBSAN_OPTIONS=report_error_type=1:print_summary=1 ASAN_OPTIONS=detect_invalid_pointer_pairs=2
Battery 01 of the public test corpus: commit 37960ee08a7c644ee66e29855eca33903f702e67 (tag v2 when pinned), the commit itself fetched by scripts/fetch_battery.sh, a sparse checkout of Public-Tests/B01_synthetic, Public-Tests/B01_organic and tools/cando2
public translations of Battery 01: commit 38352c21068c8ebcf58457ee246cd97feefeea86 (2026-08-05), the commit itself fetched by scripts/fetch_translations.sh, a sparse checkout of Test-Corpus/*/B01_synthetic/*_lib and Test-Corpus/*/B01_organic/*_lib without logs; toolchains in use: nightly-2026-01-18 for the 60 with `#![feature(raw_ref_op)]` and 1.94.1 for the rest, as none has a toolchain file (_RUST, _NIGHTLY and _MOVING in bench/translations.py)
migration harness (bench/migration.py): setarch and prlimit from util-linux 2.41.3 for the runner's fixed address layout and limits, and a kernel and container that allow personality(ADDR_NO_RANDOMIZE) for the driver's; input generator version 1, seed 20261220 (_VERSION and _SEED)
front end preprocessor: gcc -E -std=c11 -nostdinc [-I <dir>]... -isystem frontend/include <the unit>
gcc's fortify default: Ubuntu's gcc defines _FORTIFY_SOURCE=3 at -O1 and above (`gcc -O2 -dM -E`), none at the oracle's -O0; clang defines none

exact apt package versions on the machine the above was recorded on (for the
Dockerfile and the CI jobs): gcc-15=15.2.0-16ubuntu1,
clang-21=1:21.1.8-6ubuntu1, libclang-rt-21-dev=1:21.1.8-6ubuntu1, all from
Ubuntu 26.04's own archive.  The Dockerfile and every CI job that compiles
or runs C use `ubuntu:26.04` and install these exact versions.  26.04's
archive has no Python 3.13, so 3.13.13 is installed by uv 0.13.7
(`uv venv --seed --python 3.13.13`) — see the Dockerfile's header comment
and `docs/cli.md`/`bench/README.md` for related notes found while expanding
the corpus.

The C library is glibc 2.43, recorded as `glibc_version` (the first line
of `ldd --version`) in `bench/baseline/oracle-env.json`.  The baselines
were made with it, and the library models (printf's and scanf's families,
`docs/semantics.md` §5.21) follow it.  `python3 bench/gen_baselines.py`
and its `--check` mode, run by the `pinned-toolchain-gates` job, fail when
the running glibc's upstream version differs from the recorded one; the
distribution's revision (`2ubuntu2.7`) is not compared.  glibc 2.39
(`ubuntu:24.04`) answers two scanf cases differently from 2.43: `%x` of
`0xg` (2.43 consumes `0x`, fails, and leaves `g`; `runScanf` case 9 and
`num_reader`'s vector `08-bad-hex`), and `%Nc` given fewer than N bytes
(2.43 stores the bytes read and gives `EOF`, `%5c` of `ab`; `runScanf`
case 13).  A run on another glibc that differs there is that difference,
not a divergence of the semantics.

The processor has fused multiply-add, the `fma` flag in `/proc/cpuinfo`
on every processor listed.  glibc 2.43 selects its `pow`, `expf` and `fma`
builds by it, `fmaf`'s too, and `frontend/lib/math.c`'s `pow`,
`frontend/lib/mathf.c`'s `expf` and the NaNs of `fma` and `fmaf` are those
of the builds for such a processor (ADR 0043, ADR 0050); on one without,
glibc's `pow` and `expf` may give other last bits and its `fma` and `fmaf`
other NaNs.
clang computes either of three constants at translation time, with another
NaN in the same cases (`docs/semantics.md`'s deviation table).
`test_pow_agrees`, `test_pow_constant_operands`, `test_expf_agrees`,
`test_expf_every_input`, `test_expf_constant_operands`,
`test_fma_constant_operands` and `test_fmaf_constant_operands` read the
flag first and fail naming this requirement on a host without it.

# lean-c-semantics

An executable, proved-sound semantics of C in Lean 4, built as a trusted
reference for C to Rust migration.

Moving C code to Rust is now funded and backed by government policy, and
automatic translators exist, but a translation is still judged by its tests.
Test-based evidence is bounded by test coverage, and tests cannot score inputs
whose behavior is undefined in C, because such inputs have no correct expected
output. This project supplies the missing reference.

- **Run.** Executes C and matches gcc and clang on every defined input in its
  test corpus, checked on every change.
- **Trap.** Stops on division by zero, invalid shifts, out-of-bounds array
  access, pointer arithmetic that leaves its object, pointers compared or
  subtracted across objects, reads of uninitialized variables, uses of
  uninitialized memory, dereferences of null pointers, uses of dangling
  pointers, stores to const objects, a second free of an allocated block,
  a free of something no allocation returned, a call through a pointer
  that is not a function of that type, a stream argument that is not one
  of the three standard streams, and an object written and
  accessed in one expression with no order between the two (`i = i++`),
  with a source location. The detection mode below also reports, as a note
  and not a trap, each block a run leaves allocated, with the call that
  made it. Signed
  overflow wraps, a misaligned pointer reads its bytes, an address cast
  to an integer type that cannot hold it is truncated, and an access
  through a type C's effective-type rule does not allow reads or writes
  the bytes, each listed as a
  deviation in `docs/semantics.md`; a detection mode traps on them instead,
  on the addresses this allocator gives, which are not a native run's, so
  whether a cast is misaligned or loses an address is its layout's
  (`docs/semantics.md` §5.12, §5.13, §5.14).
- **Prove.** The executable step function is proved equivalent to a
  relational small-step semantics, and deterministic, so the code that runs in
  tests is the object the theorems are about. The surface-to-core elaborator
  is validated by differential testing, not proved.

Where it is going: checking Rust translations against the C original beyond
their tests, labeling undefined behavior in migration test suites
automatically, and proving that safe Rust translations, once modeled in Lean,
refine the original C. See `docs/adr/0001-direction.md`.

Current coverage: all 12 integer types (x86-64 LP64), C11 promotions and
conversions, control flow (`goto` and labels within a function,
`continue`, the null statement), function calls and recursion, function
declarations (prototypes, forward and block-scope declarations, and
declarations without a prototype, a call through one that does not match
the definition its own trap), static functions, programs of several
translation units linked by name, the program's own headers read through
gcc's preprocessor, whole programs that start at `main` with `argc` and
`argv` and end by a return or `exit` with an exit status, the standard
streams and character I/O (`putchar`, `puts`, `fputs`, `fputc`, `putc`,
`getchar`, `getc`, `fgetc`, `fgets`) and `fread`, the printf and scanf families
(`printf`, `fprintf`, `sprintf`, `snprintf`, `scanf`, `fscanf`,
`sscanf`) with literal formats and integer and string conversions,
string.h's search, compare and copying functions (`strlen`, `strcmp`,
`strncmp`, `strchr`, `strrchr`, `strstr`, `strspn`, `strcspn`, `memchr`,
`memcmp`, `memcpy`, `memmove`, `memset`, `strcpy`, `strncpy`, `strcat`,
`strncat`), stdlib.h's conversions and integer arithmetic (`atoi`,
`atol`, `atoll`, `strtol`, `strtoll`, `strtoul`, `strtoull`, `abs`,
`labs`, `llabs`, `div`, `ldiv`, `lldiv`), ctype.h's fourteen functions,
locale.h's `setlocale` for the `"C"` locale and `errno`, a run's stdout,
stderr and exit status being what it is compared on, the repo's own
standard headers (`stdio.h`, `stdlib.h`, `stddef.h`, `limits.h`,
`stdbool.h`, `stdint.h`, `string.h`, `ctype.h`, `locale.h`, `errno.h`,
`iso646.h`, agreeing with glibc's on x86-64), enums, casts,
typedefs, integer constant expressions and `_Static_assert`, `sizeof` and
`_Alignof`, a static type checker, the `crun` CLI, and pointers (address-of, dereference, arithmetic,
comparison and subtraction within an array, loads and stores through them,
pointer parameters and returns) over a byte-level memory with block
lifetimes, where arrays, multidimensional ones included, live as objects
and a value read from uninitialized memory is carried until it is used.
Structs and unions: member access, layout by the x86-64 System V ABI,
whole-struct copies, passing and returning by value, and a union's members
sharing bytes; bit-fields, definitions under `#pragma pack` and flexible
array members, laid out as the ABI and gcc and clang lay them, a
bit-field read and stored in its own bits. Objects with static storage: file-scope objects and
block-scope statics, zero or initialized by a constant expression before
the run, alive for all of it. Initializer lists for arrays, structs and
unions, local or static, with designators, braces left out, and arrays
sized by their list, their items run in the order gcc and clang run
them. String literals as read-only arrays, a write to one
its own trap, and character arrays initialized from them. Compound
literals, objects of their block or static outside a function. `void`:
void functions, `(void)e`, `void *` and casts between object pointers,
with an object's bytes read and written through a character pointer and
a pointer copied byte by byte still usable, as C's provenance rules
(ISO/IEC TS 6010) allow. Casts between pointers and integers, through the
address types a program declares itself, with the object an address is
cast back to found by the same provenance rules, and array variables
placed as the x86-64 System V ABI places them. Every declared object has
an effective type, its declared type, and the views of it C allows — its
unsigned counterpart, a union's other members, any character type, a
whole-struct copy — are told from the ones C makes undefined.
A detection mode (`crun --detect`) traps on signed overflow, undefined
left shifts, misaligned pointer casts, truncated addresses, an access
through a type the effective-type rule refuses, a printf argument its
conversion's type cannot represent (`fmtArg`), a scanf value its
object cannot (`scanRange`), a null pointer passed to a library function
(`nullArg`), an access past the array a library function's pointer
argument points into (`arrayArg`), a character function's argument that is neither `EOF` nor
an `unsigned char` (`ctypeArg`) and an `atoi` value out of `int`
(`convRange`) instead of wrapping or going on; on the corpus it traps on every input a sanitizer flags, with the trap the sanitizer's label names, and changes no
other result. A copy between overlapping objects other than `memmove`'s
(`overlap`) traps in both modes. Each trap names its C11 Annex J.2 entries
(`docs/semantics.md` §5.5), and `crun --report` prints a run as one JSON
object: defined with its result, undefined with the entry and location,
or stopped by a resource limit, and `crun <dir> main --outcome <file>`
writes a program's run, its exit status included, to that file, its
stdout and stderr being the program's own. A defined result that the order of a call
and the rest of its expression can change, an order C leaves unspecified
(`f(p) + g(p)` with both writing `*p`), is reported with its location.
Battery 01 of the public test corpus's executable vectors run under the
semantics: 145/208 (69.7%) of the vectors not marked undefined pass, and
145/145 (100.0%) of those of the test cases it accepts, the rest rejected
with a reason and every failing vector explained, of which there are none
(`bench/battery01/results.md`); one passing vector, an `atoi` out of
`int`'s range, is undefined and listed in the UB report.
The first refinement proof exists: for one corpus program, a safe Rust
translation returns the C result on every defined input, and an off-by-one
translation provably does not. See `docs/adr/0016-first-refinement-proof.md`.

## License

MIT; see LICENSE. Code adapted into the benchmark corpus keeps its own
license; see THIRD_PARTY_NOTICES.

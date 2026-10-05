# bench

This corpus is the seed set for differential validation of the C-to-Lean interpreter against native execution. Five build variants compile each program; the oracle compares outputs and classifies each input as DEFINED, UB, RESOURCE, or DISAGREE. The Lean runner executes the elaborated core program and its output is required to match the oracle's output on all DEFINED inputs. Surface-form seeds exercise the surface-to-core elaborator end-to-end, following the differential methodology of Cedar (AWS, FSE 2024) and KCC (Ellison & Roşu, POPL 2012).

## directory convention

`bench/corpus/<name>/prog.c` contains the target function(s) only — no `main`, no `#include`. The first line of every file is a comment header:

```
/* tier | name | signature */
```

where `tier` is `core` or `surface`, `name` is the function name, and `signature` is the full C signature.

## tier rules

**core** — follows Clight discipline (Blazy & Leroy, J. Automated Reasoning 2009): all expressions are pure and terminate; assignments and function calls appear only as statements; no side effects occur inside expressions; only `while` loops are used. The constructs `for`, `do-while`, compound assignment, `++`/`--`, `?:`, comma, and `switch` do not appear.

**surface** — uses one or more constructs from the elaborator target set: `for`/`do-while`, compound assignment, `++`/`--`, `?:`, comma, or `switch`. The harness runs gcc on the original surface program and the Lean runner on the elaborated core output, validating the elaborator end-to-end. The elaboration architecture follows CompCert's SimplExpr pass (Leroy et al.).

No program uses `goto`, `#include`, floating-point types, variable-length arrays, unions, or `main`.

## input classification

Each input is classified by running five build variants (gcc plain, clang plain, gcc+ubsan+asan, clang+ubsan+asan, clang+msan) and applying these rules in order:

| Class | Condition |
|-------|-----------|
| **UB** | any sanitizer build exits nonzero with a `SUMMARY:` line; the check name is recorded |
| **RESOURCE** | any build is killed by a signal without a `SUMMARY:` line, or exceeds the 10 s timeout |
| **DEFINED** | both plain builds exit 0 with identical stdout; all three sanitizer builds exit 0 with that stdout; and a second plain-gcc run produces the same output |
| **DISAGREE** | plain builds differ while all sanitizers are clean; generation fails immediately |

## baseline provenance

`bench/baseline/<name>.txt` holds the committed native-oracle transcript for each corpus program.  Each file begins with a `# seed=SEED count=N` header, followed by one line per DEFINED case in the form `<stdin>\t<output>`.  Cases are boundary first (all combinations of per-parameter boundary values: min, max, 0 and ±1 where in range; arrays: empty and one-element), then `N_RANDOM=100` seeded-random cases.

`bench/baseline/<name>.ub.txt` lists UB inputs as `<stdin>\t<check-name>` (created only when non-empty).

`bench/baseline/<name>.resource.txt` lists RESOURCE inputs as `<stdin>\t<reason>` (created only when non-empty).

`bench/baseline/<name>.sha256` pins the DEFINED transcript with a SHA-256 digest.

`bench/baseline/oracle-env.json` records the gcc and clang versions and exact flags used for each build variant; compiler version information is stored there, not in the transcript files, so the transcripts remain independent of compiler version.

These files are produced by running `python3 bench/gen_baselines.py` from the repository root.  The script compiles a harness for each program via `oracle/gen_harness.py` and runs all five build variants.  The seed (`SEED = 20260101`) is committed; given the same Python version the generator is deterministic and regenerates byte-identical output when all inputs remain DEFINED.

The transcripts are the reference set the Lean runner is differentially tested against: for every DEFINED case the Lean evaluator must produce output that is byte-for-byte identical to the oracle's output.  This follows the committed-corpus differential methodology of Cedar (Amazon Web Services formal-methods team, FSE 2024) and the seeded randomized differential testing approach of Csmith (Yang et al., PLDI 2011).

## real-project provenance

Every corpus program's signature and parameters stay `int` (the harness
generator in `oracle/gen_harness.py` only understands `int` scalars and
`int[]` arrays), so real-world adaptations keep the function's declared
boundary `int` and move the exercised type machinery (unsigned types, casts,
enums, const, mixed-width arithmetic) inside the function body.  Ten of the
programs added past the original eleven are adapted from permissively
licensed real C projects; the rest are hand-written to reach type-machinery
edges the adapted functions don't:

| Program | Source project | File / section | Commit or version | License | Adaptation |
|---|---|---|---|---|---|
| `popcount32` | Bit Twiddling Hacks (Sean Eron Anderson, Stanford) | "Counting bits set, Brian Kernighan's way" | public domain, no version control (static page) | public domain | source `for`-loop rewritten as `while` (no `for` sugar needed); `unsigned int` parameter widened to `int` at the signature boundary |
| `next_pow2_32` | Bit Twiddling Hacks | "Round up to the next highest power of 2" | public domain, no version control | public domain | statements unchanged; domain narrowed to non-negative `x <= 1000000` so the result never crosses the int/unsigned representation boundary |
| `clz32` | Bit Twiddling Hacks | "Find the log base 2 of an integer", binary-search method, inverted | public domain, no version control | public domain | rewritten with `if`-statements in place of the page's branchless array-indexed form (no array literals in this fragment) |
| `ctz32` | Bit Twiddling Hacks | "Count the consecutive zero bits (trailing) on the right", binary-search method | public domain, no version control | public domain | rewritten with `if`-statements in place of the branchless array-indexed form |
| `reverse_bits8` | Bit Twiddling Hacks | "Reverse bits the obvious way" | public domain, no version control | public domain | narrowed from the page's variable-width version to a fixed 8-iteration loop over one byte |
| `is_digit_c` | musl libc (`kraj/musl` GitHub mirror) | `src/ctype/isdigit.c` | `9b2d8a1646391d5217f9a358555aebcaab5b8aaf` | MIT | narrowed to a single byte via `(unsigned char)c` rather than musl's raw `int c` (which must also tolerate `EOF`) |
| `is_alpha_c` | musl libc (`kraj/musl` mirror) | `src/ctype/isalpha.c` | `9b2d8a1646391d5217f9a358555aebcaab5b8aaf` | MIT | same narrowing as `is_digit_c` |
| `fls32` | NetBSD `src` | `sys/sys/bitops.h`, `fls32()` | `37caa6a62450429dc22bdf5fd7bc7c998c6db339` | 2-clause BSD (The NetBSD Foundation) | unchanged except for the `int` signature boundary |
| `ffs32` | NetBSD `src` | `sys/sys/bitops.h`, `ffs32()` | `37caa6a62450429dc22bdf5fd7bc7c998c6db339` | 2-clause BSD (The NetBSD Foundation) | unchanged except for the `int` signature boundary |
| `ffs_linear` | NetBSD `src` | `common/lib/libc/string/ffs.c`, revision 1.1 (2005-12-20), the original linear-scan `ffs()` before the 2011 switch to `ffs32` | `9382df1cc06626da662b871712677558c35959a7` | BSD-3-Clause (The Regents of the University of California) | `mask >>= 1` rewritten as an explicit assignment (this fragment's compound-assignment set is limited to `+=, -=, *=, /=, %=`) |

Hand-written additions, targeting type-machinery edges the adapted functions
above don't reach:

| Program | Edge exercised |
|---|---|
| `u8_wrap_add` | `unsigned char` addition wraparound (255+1 wraps to 0) |
| `u16_mul_wrap` | `unsigned short` multiplication wraparound mod 65536, with the domain bounded so the promoted-`int` intermediate product never overflows |
| `cast_narrow_chain` | a chain of narrowing/widening casts (`int -> short -> unsigned char -> int`) |
| `enum_weekday_next` | the `enum` `CType` end to end: cast to/from an enum type, enum-typed locals, the elaborator's enum pre-pass |
| `sum_widen_long` | widening two `int`s to `long` before summing, then narrowing back |
| `gcd_rec` | recursive-call counterpart to the iterative `gcd` already in the corpus (no existing program exercised recursion) |
| `fact_rec` | recursive-call counterpart to the iterative `fact` |
| `const_scale` | a `const`-qualified local read in arithmetic |
| `mixed_width_promote` | the usual-arithmetic-conversions rule that same-rank mixed signedness converts the signed operand to unsigned (C11 6.3.1.8) |
| `hex_digit_value` | hex-digit-to-value decoding; logically the same table as musl's `src/internal/intscan.c` digit-value table, rewritten as range comparisons since this fragment allows no static array literals (or globals) to hold a lookup table — kept hand-written rather than counted as an adaptation since no source line is reused |

## known frontend issue found while authoring this corpus

`frontend/c_to_json.py`'s integer-literal parser used to strip a trailing
integer-literal suffix with a trailing-strip regex matching characters from
`{u, U, l, L, f, F}` at the end of the literal text.  For a **hex** literal,
this also matched trailing hex digits that happen to be `f`/`F`:
`0x0000FFFF` had its literal text's `"FFFF"` tail consumed as a bogus
"suffix", leaving `"0x0000"` to parse as the value — silently turning
`0x0000FFFF` into `0` with no error.  This was caught by the Lean
differential gate (`scripts/lean_diff.sh`): `ctz32`/`ffs32` disagreed with
the gcc oracle until it was found and fixed.  The parser now determines the
radix from the literal's prefix and walks the digit run valid for that
radix from the front, so trailing hex digits can never be misread as a
suffix; `ctz32` and `ffs32` use their natural hex masks again.

`frontend/c_to_json.py` previously also dropped a bare file-scope enum
definition (`enum E { ... };` with no declarator) silently: its file-scope
loop expected such a `Decl`'s `.type` to be a `TypeDecl` wrapping an `Enum`
node, but pycparser gives a `Decl` whose `.type` is directly the `Enum`
node, so the branch never matched and the declaration fell through to
`RejectUnsupported(Decl)`. This mattered because `CSemantics/Render.lean`
renders a program's `enums` field as exactly that shape (a file-scope `enum
Tag { ... };`), so the render-then-reparse round trip in
`scripts/translation_validate.sh` failed for any enum-typed program. Fixed
by adding the matching branch for the actual pycparser shape (registering
the enum's members, emitting no spurious declaration); `enum_weekday_next`
is in `scripts/translation_validate.sh`'s `PROGRAMS` list and passes both
`identity` and `elab` modes.

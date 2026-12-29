# Oracle: five-build native reference runner

This directory provides a native oracle for differential testing of the Lean C semantics.  Given a corpus program and an input tuple, the oracle compiles the program with five build variants and classifies each input as DEFINED, UB, RESOURCE, or DISAGREE.  The Lean evaluator is correct when its output matches the oracle's output byte-for-byte on every DEFINED input.

This methodology follows established differential-testing practice for C implementations: compile each program under multiple compilers and sanitizer configurations, and treat agreement across all of them as the ground truth.  Runtime sanitizers detect undefined behavior on concrete inputs following standard practice for differential C testing.

---

## Scripts

### `gen_harness.py`

```
python3 oracle/gen_harness.py <prog.c> [<out-dir>]
```

Reads the one-line header comment in `prog.c` to determine the target function name and parameter shapes, cross-checks against `frontend/c_to_json.py` output on the program's units (`prog.c`, then the other `.c` files beside it in name order), then writes a compilable C harness to stdout. The function returns `int`, printed in decimal, or a struct, printed as `crun` prints one: `{x = 1, a = {2, 3}}`, members in order, a union as its first member (`docs/semantics.md` §5.3).

The harness `#include`s `prog.c` by a path relative to `<out-dir>` (defaults to the current directory), and only `prog.c`: the program's other units are compiled with the harness, so each keeps its own internal names.  The harness reads input from stdin, calls the target function, and prints `%d\n` to stdout.

Exits nonzero and prints a diagnostic to stderr if the header is malformed, the frontend rejects the file, or the header and frontend disagree on parameter names or shapes.

### `run_native.sh`

```
bash oracle/run_native.sh <compiler> <san-flags> <bench-dir> [<input-file>]
```

Generates the harness for `<bench-dir>/prog.c`, compiles it and the directory's other `.c` files with the pinned base flags plus any sanitizer flags, linked with `-lm`, and runs it.  Both `<compiler>` and `<san-flags>` are required; there is no default that silently picks `gcc`.  Pass `""` as `<san-flags>` for a plain (non-sanitized) build.

Input is read from stdin by default.  Pass a file path as an optional fourth argument to read from that file instead; pass `"-"` to force stdin explicitly.

`UBSAN_OPTIONS=report_error_type=1:print_summary=1` is exported before running the binary so each sanitizer report ends with a `SUMMARY:` line, and `ASAN_OPTIONS=detect_invalid_pointer_pairs=2` so a build with `pointer-compare,pointer-subtract` checks that `<`, `<=`, `>`, `>=` and `-` take two pointers into one object, null ones included.

A `<bench-dir>` holding `main.c` and no `prog.c` is a program-level program, and its fourth argument is a vector file, `{"argv": [...], "stdin": "..."}`.  Every `.c` file in the directory, `main.c` first and the rest in name order, is compiled with the same flags to `driver`, which is run as `./driver` from its own directory, so `argv[0]` is `./driver`, with the vector's `argv` after it and its `stdin` as UTF-8 bytes.  The script prints one line, the result as the program's baseline gives it (see below), and exits 0 whenever the program ran, whatever its exit code:

```
$ bash oracle/run_native.sh gcc "" <dir> v.json     # v.json: {"argv": ["a b", "c"], "stdin": "x;y"}
rc=3;out=./driver\x0aa b\x0ac\x0ax\x3by;err=
```

Named error messages on stderr:

| Condition | Message |
|-----------|---------|
| compilation fails | `CompileError: failed to compile harness for <path>`, or for a program `CompileError: failed to compile <dir>` |
| binary exits nonzero | `RuntimeError: binary exited with code N` (function-level only) |
| a program times out or is killed by a signal | `RuntimeError: driver timed out`, `RuntimeError: driver killed by signal N` |
| a program without a vector file, or a vector with `env` | `RunNativeError: ...` |

---

## Five build variants

| Name | Compiler | Extra flags |
|------|----------|-------------|
| gcc | gcc | (none) |
| clang | clang | (none) |
| gcc_san | gcc | `-fsanitize=undefined,address,pointer-compare,pointer-subtract -fno-sanitize-recover=all -g` |
| clang_san | clang | `-fsanitize=undefined,address,pointer-compare,pointer-subtract -fno-sanitize-recover=all -g` |
| clang_msan | clang | `-fsanitize=memory -fno-sanitize-recover=all -g` |

All builds use the pinned base flags: `-std=c11 -Wall -Wextra -Werror -O0`, and link with `-lm` after the sources, since the native library keeps `math.h`'s functions apart.

The five builds and their flags are fixed.  Changing any build requires regenerating every baseline (`bench/baseline/`) and updating `VERSIONS.md`.

---

## Input classification

Each input is classified in this order:

| Class | Condition |
|-------|-----------|
| **UB** | any sanitizer build exits nonzero with a `SUMMARY:` line; the check name is extracted from that line |
| **RESOURCE** | any build is killed by a signal without a `SUMMARY:` line, or exceeds the per-input timeout (10 s) |
| **DEFINED** | both plain builds exit 0 with identical stdout; all three sanitizer builds exit 0 with that same stdout; and a second run of the plain-gcc binary produces the same output (non-determinism check) |
| **DISAGREE** | plain gcc and plain clang produce different stdout while every sanitizer build is clean; generation fails and reports the program, input, and both outputs |

A program-level program's vector is classified in the same order over its stdout, stderr and exit code, a nonzero exit code a result and not a failure: UB on a sanitizer build's `SUMMARY:` line (a leak is LEAK, a stack overflow RESOURCE); RESOURCE on a timeout or a signal; DEFINED when all five builds agree on all three and a second plain-gcc run gives the same (NONDETERMINISTIC when it does not); DISAGREE when plain gcc and plain clang differ while no sanitizer build has a `SUMMARY:` line.

A program whose output differs between two runs of the plain-gcc binary (e.g., prints a pointer address) would otherwise be classified DEFINED but is instead reported as non-deterministic, causing generation to fail.  The detection approach is two separate runs; the second run's output is compared to the first.

---

## Baseline output files

| File | Contents |
|------|----------|
| `bench/baseline/<name>.txt` | DEFINED cases only, tab-separated `input<TAB>output` (same format as before) |
| `bench/baseline/<name>.sha256` | SHA-256 digest of the `.txt` file |
| `bench/baseline/<name>.ub.txt` | UB cases: `input<TAB>check-name` (created only when non-empty) |
| `bench/baseline/<name>.resource.txt` | RESOURCE cases: `input<TAB>reason` (created only when non-empty) |
| `bench/baseline/oracle-env.json` | compiler versions and exact flags per build |

For a program-level program each line's input is the vector's path from the repo root, `bench/corpus/<name>/vectors/<v>.json`, and a DEFINED line's output is `rc=<status & 255>;out=<stdout>;err=<stderr>`.  In stdout and stderr a backslash is written as two backslashes, and `;` and every byte outside 0x20-0x7e as a backslash, `x` and two lowercase hex digits, so the line holds no tab or newline of its own.

---

## Pinned base invocation

```
gcc  -std=c11 -Wall -Wextra -Werror -O0 <sources> -lm
clang -std=c11 -Wall -Wextra -Werror -O0 <sources> -lm
```

`-O0` disables all optimisation.  `-lm` is a library, not one of the base flags `oracle-env.json` records.  `-Werror` turns every warning into an error.  If clang rejects a corpus program through `-Werror`, generation stops and reports the warning.

---

## Input format

Input is whitespace-separated decimal integers on stdin.  There are two parameter shapes.

**Scalar parameters** — one token per parameter, in declaration order:

```
<p1> <p2> ...
```

**Array + length parameter pair** — the array immediately followed by its length in the C signature is represented as the length first, then that many element tokens:

```
<len> <a[0]> <a[1]> ... <a[len-1]>
```

Remaining scalar parameters follow after the array block.

---

## Worked examples

### max2 — two scalar parameters (plain gcc)

```
$ printf '3 5\n' | bash oracle/run_native.sh gcc "" bench/corpus/max2
5
```

`max2(3, 5)` returns 5.

### sum_array — array + length (plain gcc)

```
$ printf '5  2 4 6 8 10\n' | bash oracle/run_native.sh gcc "" bench/corpus/sum_array
30
```

Length is 5; elements are 2 4 6 8 10.  `sum_array([2,4,6,8,10], 5)` returns 30.

### pow2sum — one scalar parameter (plain gcc)

```
$ printf '3\n' | bash oracle/run_native.sh gcc "" bench/corpus/pow2sum
7
```

`pow2sum(3)` accumulates powers of 2: 1 + 2 + 4 = 7.

### max2 with sanitizers (clang + ubsan/asan)

```
$ printf '3 5\n' | bash oracle/run_native.sh clang \
    "-fsanitize=undefined,address -fno-sanitize-recover=all -g" bench/corpus/max2
5
```

---

## Output format and byte-for-byte match requirement

The oracle prints exactly one line: the decimal representation of the return value followed by a newline (`\n`).  No leading zeros, no extra whitespace, no trailing characters.

The Lean evaluator must produce output that is **byte-for-byte identical** to the oracle's output on every DEFINED input.  Any difference in whitespace, sign representation, or newline convention is a failure.

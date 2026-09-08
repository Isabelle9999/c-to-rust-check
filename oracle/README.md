# Oracle: native gcc reference runner

This directory provides a native gcc oracle for differential testing of the Lean C semantics.  Given a corpus program and an input tuple, the oracle compiles and runs the program with the pinned gcc invocation and prints the canonical integer result.  The Lean evaluator is correct when its output matches the oracle's output byte-for-byte on every input.

This methodology follows differential-testing practice established by Cedar (Amazon Web Services formal-methods team), KCC (Ellison & Roşu 2012, "An Executable Formal Semantics of C with Applications"), and Csmith (Yang et al. 2011, "Finding and Understanding Bugs in C Compilers").

---

## Scripts

### `gen_harness.py`

```
python3 oracle/gen_harness.py <prog.c> [<out-dir>]
```

Reads the one-line header comment in `prog.c` to determine the target function name and parameter shapes, cross-checks against `frontend/c_to_json.py` output, then writes a compilable C harness to stdout.

The harness `#include`s `prog.c` by a path relative to `<out-dir>` (defaults to the current directory).  The harness reads input from stdin, calls the target function, and prints `%d\n` to stdout.

Exits nonzero and prints a diagnostic to stderr if the header is malformed, the frontend rejects the file, or the header and frontend disagree on parameter names or shapes.

### `run_native.sh`

```
bash oracle/run_native.sh <bench-dir> [<input-file>]
```

Generates the harness for `<bench-dir>/prog.c`, compiles it with the pinned invocation, and runs it.  Input is read from stdin by default.  Pass a file path as an optional second argument to read from that file instead; pass `"-"` to force stdin explicitly.  Only a real path argument (not absent, not `"-"`) is checked for existence.

Named error messages on stderr:

| Condition | Message |
|-----------|---------|
| compilation fails | `CompileError: failed to compile harness for <path>` |
| binary exits nonzero | `RuntimeError: binary exited with code N` |

---

## Pinned gcc invocation

```
gcc -std=c11 -Wall -Wextra -Werror -O0
```

Flags are fixed.  `-O0` disables all optimisation so the compiled output is maximally predictable and reproducible.  `-Werror` turns every warning into an error, rejecting harnesses that compile with undefined-behaviour-adjacent constructs.  Do not add sanitizers, additional flags, or optimisation levels.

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

### max2 — two scalar parameters

```
$ printf '3 5\n' | bash oracle/run_native.sh bench/corpus/max2
5
```

`max2(3, 5)` returns 5.

### sum_array — array + length

```
$ printf '5  2 4 6 8 10\n' | bash oracle/run_native.sh bench/corpus/sum_array
30
```

Length is 5; elements are 2 4 6 8 10.  `sum_array([2,4,6,8,10], 5)` returns 30.

### pow2sum — one scalar parameter, helper function included

```
$ printf '3\n' | bash oracle/run_native.sh bench/corpus/pow2sum
7
```

`pow2sum(3)` accumulates powers of 2: 1 + 2 + 4 = 7.  `prog.c` defines a helper `twice` that is included automatically via `#include`.

### File-based invocation

A file path may be passed as a second argument when the input is on disk:

```
$ bash oracle/run_native.sh bench/corpus/max2 inputs/max2_case1.txt
5
```

---

## Output format and byte-for-byte match requirement

The oracle prints exactly one line: the decimal representation of the return value followed by a newline (`\n`).  No leading zeros, no extra whitespace, no trailing characters.

The Lean evaluator must produce output that is **byte-for-byte identical** to the oracle's output.  Any difference in whitespace, sign representation, or newline convention is a failure.

---

## References

- Ellison, C. and Roşu, G. (2012). "An Executable Formal Semantics of C with Applications." *POPL 2012*.
- Yang, X., Chen, Y., Eide, E., and Regehr, J. (2011). "Finding and Understanding Bugs in C Compilers." *PLDI 2011*.
- Amazon Web Services. Cedar formal verification: differential testing of the Cedar policy evaluator against its Lean specification.

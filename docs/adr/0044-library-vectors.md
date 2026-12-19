# 0044 Battery 01's library vectors

Status: accepted, 2026-12-19

## Context

Battery 01 of the public test corpus holds 80 library test cases beside
the executable ones of ADR 0038, 42 under `Public-Tests/B01_synthetic` and
38 under `Public-Tests/B01_organic`. A library vector has no command line:
its `lib_state_in` and `lib_state_out` are the values a function reads and
leaves, and a runner in another language, `runner/src/main.rs`, declares
that state, loads the function and calls it, on the corpus's tool
`tools/cando2`. A C program that does what a runner does needs the state
in a form C reads with `scanf`, and its output compared with the vector's
as cando2 compares it. Only `B01_synthetic` was fetched, and nothing read
a state.

## Decision

- **Fetch.** `scripts/fetch_battery.sh` checks out three directories at
  the commit ADR 0038 pins: `Public-Tests/B01_synthetic`,
  `Public-Tests/B01_organic` and `tools/cando2`. A clean cached checkout at
  that commit lacking one is widened in place by one `git sparse-checkout
  set` of the three; the script exits 1, naming the directory, when that
  fails or one is still missing. A fresh fetch is the same six git calls.
- **Runners, read by fixed forms.** `bench/battery_lib.py`'s `read_runner`
  gives a runner's state fields in order with their types, the symbol, the
  signature's parameter and return types, and the structs and enumerations
  the file declares. It knows the items the 80 runners have: `use`, a
  `type` alias, a `state_member!` struct or enumeration, a `repr(C)`
  struct, which alone may hold pointers, and one `harness!`; and only the
  types they use. Anything else stops it, naming the test case. The symbol
  of a harness that names none is the test case's name without `_lib`, as
  cando2 has it. ADR 0038 refused to interpret the runners because their
  `run` bodies are arbitrary code; that stands. What is read is a
  declaration in one macro's syntax, so it needs no front end for that
  language, and a form never seen is an error and not a guess.
- **Direct calls.** A `run` body is read only when the whole of it is one
  call of the symbol, its result assigned to `self.returns` or dropped, each
  argument one of four forms over one field `f`: `self.f`, a scalar;
  `self.f.as_ptr()`, a `CString`, with or without a cast to `*mut c_char`;
  `self.f.as_bytes()[0] as c_char`, a `CString`'s first byte; and
  `util::vec_as_ptr(&self.f)` or `util::vec_as_mut_ptr(&mut self.f)`, a
  `Vec`. Any other body is no error: it gives no call, and the program then
  needs a hand-written driver.
- **State text.** One line a field, in the harness's order, tokens
  separated by single spaces: an integer in decimal, a `c_char` as its
  number, a bool 0 or 1, an enumeration its variant's number from 0, a
  float its bits in 8 or 16 hexadecimal digits, a `CString` its byte count
  then each byte as two hexadecimal digits, a `Vec` its count then its
  elements, an `Option` 0, or 1 then its value, an array's elements and a
  struct's fields in order. `read_json`, `write_json`, `read_text` and
  `write_text` go between it and the JSON. In between, a float is the
  integer of its bits, so no conversion changes a NaN's payload.
- **Strict.** An integer outside its type, a value of another type, a
  missing or unknown field at any depth, a missing or extra token or line,
  an integer not in its shortest form and a missing final newline stop the
  runner, naming the test case, the vector and the field by its path,
  `points[2].x`.
- **Numbers.** A float field takes an integer too. The vector's decimal is
  rounded once to the field's own type, so an `f32` is not rounded to
  `double` first, and `-0`, which four vectors write, keeps its sign. A
  number that rounds to an infinity is refused, as are `NaN` and
  `Infinity`, which JSON does not have. cando2 writes a NaN or an infinity
  as `null`; `write_json` stops instead, since a `null` is not read back as
  either.
- **Strings.** A `CString` is read from a JSON string, as its UTF-8, or
  from an array of byte values, and written as the array, which is how
  cando2 writes it and is the only form for bytes that are not UTF-8. A
  zero byte is refused.
- **Comparison.** `compare` gives `exact`, every bit equal; `tolerance`,
  only floating values differ and cando2 takes each as equal, with each
  one's path and both values' bits; or `differs`, with the first other
  difference's path and values. cando2's rule, in
  `tools/cando2/src/approx_eq.rs` and the generated `eq` of
  `tools/cando2/src/lib.rs`, is narrower than a relative 1e-6: 1e-6 is the
  absolute difference allowed, beside a relative one of the type's machine
  epsilon, and it applies only to a field that is itself a float. A float
  in a `Vec`, an `Option`, an array or a struct is compared by `==`, so
  there only a zero's sign may differ. A NaN equals nothing; the same NaN
  on both sides is still `exact`, the bits being equal.
- **Vectors.** `load_vector` takes the allowed keys as `keys`, the eight of
  ADR 0038 by default. `load_lib_vector` allows `lib_state_in` and
  `lib_state_out` too and returns their JSON. `lib_state_in` is required,
  and `lib_state_out` unless the vector is marked `has_ub`, which cando2
  does not run. A non-empty `stdin` or `argv` stops it, a driver's stdin
  being the state, and so does an `env`, which no driver is given. An absent
  stdout or stderr pattern is the empty output, as cando2 compares it. Only
  a file ending in `.json` is a vector.
- **Stricter than cando2.** It takes a field that is absent or `null` in
  `lib_state_out` as not compared, an absent `Option` in `lib_state_in` as
  none, and an unknown field inside a struct as nothing. Here the first
  two stop, a `null` is an absent `Option` and is compared, and an unknown
  field stops. No vector at the pinned commit omits a field.
- **Drivers.** Each program is run by a C program that reads the input
  state's text on stdin, calls the function as the runner's `run` does, and
  prints the state it left. `gen_driver` writes it when `run` is a direct
  call and every field is a scalar, a `CString` or a `Vec` of scalars. It
  opens by naming the runner it mirrors, includes the standard headers and
  the test case's own, and holds only the helpers it uses. They read a
  `long long`, an `unsigned long long` or hexadecimal digits and convert,
  since `scanf`'s `%hhd` takes no `char *`; input they cannot read exits 2.
  A floating value is set from its bits, and printed as them, by `memcpy`.
  A `CString` is a `malloc` of its byte count plus one and a `Vec` one of
  exactly its size, so an access past the end is past the object; an empty
  `Vec` is a null pointer, as cando2 gives it. A `CString` is printed with
  the byte count it was read with, zero bytes the function wrote included;
  `read_text` refuses those, so such a vector fails. The runner panics on
  the first byte of an empty string; the driver exits 2.
- **The `== state` line.** The driver prints the line `== state` between the
  function's output and the state. Stdout is split at the last one: the
  state's text cannot hold it, so a function may print it itself, and text
  with no final newline before it stays as it was.
- **Hand-written drivers**, `bench/battery01/drivers/<test case>.c`, in the
  same layout and text, for the programs whose `run` does more than call:
  `003_string_slicing_lib` passes a null pointer for an absent `Option` and
  a pointer to the value otherwise, and `020_stack_linked_list_lib` builds
  a linked list in one array. Each was written for this repository. One for
  no library test case, or for a program the generator covers, stops the
  runner, so no program has two drivers.
- **Build.** The files of `test_case/src` and `test_case/include` and the
  driver, as `main.c`, are put in one flat directory, which is what the
  semantics is given; two files of one name, or a directory among them,
  stop the runner. gcc builds its `.c` files with the oracle's flags, less
  `-Werror`, and `-I` that directory.
- **Native check.** `python3 bench/battery_lib.py <test case>...` runs each
  vector not marked `has_ub`. The exit code is the vector's `rc`, 0 when
  absent; the function's stdout and stderr match the vector's patterns; the
  state compares `exact` or `tolerance`. Anything else fails, named with the
  test case, the vector and what differs, and the command exits 1; nothing
  excuses it. A value within the tolerance is reported with both values'
  bits.

## Grounds

`tests/test_oracle.py`, offline: `test_fetch_battery_widens` runs the
script through a git that logs its arguments, on a checkout lacking two
directories, one holding all three, a `set` that fails and one that leaves
a directory missing; `test_lib_runner_read` reads a runner with each form
and refuses fourteen changes to it, a file with no harness, one with two
and one with no symbol; `test_lib_state_text` takes each type from a
vector's JSON to text and back, with the integer types' limits, a negative
zero, the least subnormal, the largest `f32` and a decimal that two
roundings would get wrong, and checks every refusal's path;
`test_lib_state_compare` has values just inside and just outside the
tolerance for both types, at 1 and where a relative 1e-6 would differ,
zeros, infinities and NaNs, and a difference inside a `Vec` of structs;
`test_lib_driver` builds a driver for each argument form, and the two
hand-written ones, with gcc, clang and gcc's sanitizers under the oracle's
flags, on functions written for the test, and has nineteen bodies and three
field types with no generated driver; `test_lib_native` runs the command
over a fake corpus with a vector wrong in each of its state, stdout, stderr
and exit code, one within the tolerance, one marked `has_ub` and each stop;
`test_lib_drivers_named` reads the first line of each committed driver.

At the pinned commit the 80 runners are read, and the 1,003 vectors, 46 of
them marked `has_ub`, 7 of those with no `lib_state_out`, load; each state
is the same after going to text and back, and to JSON and back.

The 42 synthetic programs, 40 with a generated driver, hold 195 vectors, 10
of them marked `has_ub`; `008_long_run_lib` has none. All 42 build, and the
other 185 vectors match natively, 185 exact and none only within the
tolerance. The 42 drivers compile with gcc and clang under the oracle's
flags, `-Werror` included.

The macro, the vector format and the comparison's call were read in the
checkout. The two libraries they call, for JSON and for the relative
comparison, are not in it: that the first rounds a decimal once to an
`f32`, with the `float_roundtrip` feature `tools/cando2/Cargo.toml` turns
on, and that the second keeps the machine epsilon as its relative bound
when only `epsilon` is set, is what those libraries are known to do, not
checked here against their source or by a run of cando2.

## Consequences

The semantics does not run a library vector yet, and the organic programs
are not checked natively yet. `bench/battery01/results.md` does not change.
No step changes and the semantics version stays 26.

## Alternatives considered

Committing each vector's text, 1,003 files that could drift from the
vectors. Reading the state as JSON in C, which needs a JSON parser in
each driver and has no form for a NaN. Committing the generated drivers, 40
files that could drift from the generator. Printing floating values in
decimal, where 9 or 17 digits keep a value but not a NaN's payload and put
the text's rounding between the two results compared.

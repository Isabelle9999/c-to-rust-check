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
  `run` bodies are arbitrary code; that stands. The body is skipped here,
  not read, and what is read is a declaration in one macro's syntax, so it
  needs no front end for that language, and a form never seen is an error
  and not a guess.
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
  being the state. An absent stdout or stderr pattern is the empty output,
  as cando2 compares it. Only a file ending in `.json` is a vector.
- **Stricter than cando2.** It takes a field that is absent or `null` in
  `lib_state_out` as not compared, an absent `Option` in `lib_state_in` as
  none, and an unknown field inside a struct as nothing. Here the first
  two stop, a `null` is an absent `Option` and is compared, and an unknown
  field stops. No vector at the pinned commit omits a field.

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
zeros, infinities and NaNs, and a difference inside a `Vec` of structs.

At the pinned commit the 80 runners are read, and the 1,003 vectors, 46 of
them marked `has_ub`, 7 of those with no `lib_state_out`, load; each state
is the same after going to text and back, and to JSON and back.

The macro, the vector format and the comparison's call were read in the
checkout. The two libraries they call, for JSON and for the relative
comparison, are not in it: that the first rounds a decimal once to an
`f32`, with the `float_roundtrip` feature `tools/cando2/Cargo.toml` turns
on, and that the second keeps the machine epsilon as its relative bound
when only `epsilon` is set, is what those libraries are known to do, not
checked here against their source or by a run of cando2.

## Consequences

Nothing runs a library vector yet; the C drivers that read this text come
next. `bench/battery01/results.md` does not change. No step changes and
the semantics version stays 26.

## Alternatives considered

Committing each vector's text, 1,003 files that could drift from the
vectors. Reading the state as JSON in C, which needs a JSON parser in
each driver and has no form for a NaN. Printing floating values in
decimal, where 9 or 17 digits keep a value but not a NaN's payload and put
the text's rounding between the two results compared.

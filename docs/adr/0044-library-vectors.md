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
- **Shared shapes.** The organic runners use more, and a form is read when
  two or more of them share it, each a fixed pattern matched whole:
  `self.f.as_ptr()` and `self.f.as_mut_ptr()`, an array, cast to a pointer
  to its innermost type when it has more than one dimension;
  `&raw mut self.f as *mut T`, the same with `&mut`, and
  `&raw const self.f as *const T`, the address of a struct or an array, `T`
  being the struct, the array's innermost type or `c_void`; and `self.f`, a
  struct by value, which `returns` may be too. A cast to any other type is
  refused. Before the call there may be one of two statements.
  `self.v = vec![0; self.n as usize]`, `0.0` for a floating `Vec`, drops
  what the `Vec` held for zeros, the length a field's value, times a
  constant, plus a constant. `let mut s = T { .. }` builds a `repr(C)`
  struct, each member in order one of the forms, to be passed as
  `&raw mut s as *mut T` or with `&mut`, and after the call statements
  `self.f = s.m` may copy its scalar members back.
- **Structs are the header's.** A driver declares a struct by the C type of
  the test case's header and names its members as the header does, `R` where
  the runner has `r`. The header is read by `frontend/c_to_json.py`, which
  resolves its typedefs, and not by a second reader of C. A runner's struct
  is the header's whose tag, or whose typedef name when it has no tag, is
  the same but for case and underscores, `ImaInfo` and `ima_info`. Its
  members must have the same names, by the same rule, in the same order,
  each of the same type; a pointer's `const` is not compared, and an array's
  dimensions are taken together, since `[[u8; 24]; 3]` and
  `unsigned char[64 + 8]` are the same bytes. A runner with a struct that
  differs, or that the header lacks, has no generated driver, and the
  command stops, naming the test case and the struct.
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
  call and every field is a scalar, a `CString`, a `Vec` of scalars, or a
  struct or an array of scalars or structs that the call uses. It
  opens by naming the runner it mirrors, includes the standard headers and
  the test case's own, and holds only the helpers it uses. They read a
  `long long`, an `unsigned long long` or hexadecimal digits and convert,
  since `scanf`'s `%hhd` takes no `char *`; input they cannot read exits 2.
  A floating value is set from its bits, and printed as them, by `memcpy`
  into a declared object. A read one is then stored at its own type: a
  `memcpy` of the integer into a `Vec`'s `malloc`ed elements would make
  their effective type the integer's (6.5p6), and the function's own read
  of them undefined (6.5p7).
  A `CString` is a `malloc` of its byte count plus one and a `Vec` one of
  exactly its size, so an access past the end is past the object; an empty
  `Vec` is a null pointer, as cando2 gives it. A `CString` is printed with
  the byte count it was read with, zero bytes the function wrote included;
  `read_text` refuses those, so such a vector fails. The runner panics on
  the first byte of an empty string; the driver exits 2, as it does for a
  zeroed `Vec` whose length cannot be allocated, a negative one among them.
  An array of several dimensions is declared with one, its elements in the
  same order, so that a function may walk it through the pointer to its first
  element that it is given.
- **The `== state` line.** The driver prints the line `== state` between the
  function's output and the state. Stdout is split at the last one: the
  state's text cannot hold it, so a function may print it itself, and text
  with no final newline before it stays as it was.
- **Hand-written drivers**, `bench/battery01/drivers/<test case>.c`, in the
  same layout and text, for the programs whose `run` does more than call:
  `003_string_slicing_lib` passes a null pointer for an absent `Option` and
  a pointer to the value otherwise; `020_stack_linked_list_lib` builds
  a linked list in one array; `bitwriter_add_lib` points a struct's buffer
  at a local `int` and sets two members to 0; `collided_lib` passes each
  shape, four floats, by address, the header having no type for it, and the
  function reads it as a circle or a box; `colourblind_lib` passes the
  addresses of three scalars; `hex2bin_lib` converts the integer
  `hex_end_p` itself to the pointer argument, null for the 0 every vector
  has; `merge_sort_lib` gives its second `Vec` of structs `size` zeroed
  ones; `read_side_info_lib` builds four granules, each with a pointer to
  its own table of 23 bytes, and prints the 23 bytes each points to
  afterwards. Each was written for this repository. One for
  no library test case, or for a program the generator covers, stops the
  runner, so no program has two drivers.
- **Build.** The files of `test_case/src` and `test_case/include` and the
  driver, as `main.c`, are put in one flat directory, which is what the
  semantics is given; two files of one name, or a directory among them,
  stop the runner. gcc builds its `.c` files with the oracle's flags, less
  `-Werror`, and `-I` that directory.
- **Native check.** `python3 bench/battery_lib.py` runs each vector not
  marked `has_ub`, of every test case or of those named. The exit code is
  the vector's `rc`, 0 when absent; the function's stdout and stderr match
  the vector's patterns; the state compares `exact` or `tolerance`. Anything
  else fails, named with the test case, the vector and what differs, and the
  command exits 1; nothing excuses it. A value within the tolerance is
  reported with both values' bits.
- **Results.** With no test case named, the command writes
  `bench/battery01/lib-results.md`: the commit; the numbers of test cases,
  vectors, `has_ub` vectors, and vectors exact, within the tolerance and
  failing; a row a test case, with its set and whether its driver is
  generated or hand-written; and a row for each floating field within the
  tolerance but not exact, with both values' bits. A failing vector is still
  written, with what differs, and the command exits 1. A test case with no
  driver stops it, as does a corpus without 42 synthetic and 38 organic test
  cases and 46 `has_ub` vectors, and then nothing is written. `--check`
  regenerates the text in memory and exits 1 with a unified diff when the
  file differs, as `bench/battery.py` does. Test cases run in a pool of
  threads, and rows are in the order of their names.
- **Under the semantics.** Each vector then runs on `crun`, given the same
  flat directory and text as the gcc build, by `bench/battery.py`'s own
  `run_vector`: in defined mode, and again in detection mode when it exits,
  or in detection mode alone when marked `has_ub`. `crun` is built once
  before the threads start, and a rejection of a test case's first vector
  is given to the rest.
- **Byte for byte.** A pass needs the run to match the vector by the native
  check's rules, and its exit code, stdout, the state's text in it, and
  stderr to be the gcc build's. The tolerance is the corpus's allowance for
  a translation; between the semantics and the compiled C it would hide a
  wrong rounding, so a last bit is a fail, with both values' bits.
- **Explained or exit 1.** `bench/battery01/lib-causes.json` has an entry of
  ADR 0038's shape, always a `divergence`, for each vector not marked
  `has_ub` that fails, traps or runs out of fuel or memory, and for each
  marked one that runs without a trap. A missing entry, one nothing needs,
  and an id that leads no paragraph of docs/semantics.md's library
  subsection are unexplained, listed, and make the command exit 1. So is a
  trap located in the driver, `main.c`, in either mode, marked or not and
  whatever its entry: a marked vector is not run natively, so a driver's own
  defect would otherwise pass as its label. So is a rejection located there,
  which would otherwise read as the program using C not covered. A
  `ParseError` has no location and is not caught.
- **Fuel.** 1,000,000, six times the longest run that finishes, 167,194
  steps. It is the library vectors' own, since `crun` aborts with a stack
  overflow between 14 and 20 million steps, not far past the executable
  vectors' 10,000,000.
- **One command, one file.** `bench/battery.py` without `--root` runs the
  executable vectors, then these, and exits 1 if either part does, so the
  `battery` job runs both with the command it had. `lib-results.md` gains,
  after the native tables, the fuel, the outcomes' counts, the fractions,
  the rejection reasons, a row a vector and the UB report, as `results.md`
  has them, by the same function. With `--root` or a test case named,
  `bench/battery_lib.py` still runs natively only.
- **Cache key.** The workflow's is `battery01-lib-<commit>`, since a cache
  saved under the old one has only `Public-Tests/B01_synthetic`.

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
`test_lib_drivers_named` reads the first line of each committed driver;
`test_lib_driver_shapes` builds a driver for each shared shape with the same
three builds, on functions that write through every pointer they may, with an
empty `Vec` and a length of zero and of minus one; `test_lib_driver_refused`
has a driver for none of the bodies a token or so away from each, nor for an
`Option`, an enumeration, a `Vec` of structs or a struct the call does not
take, and refuses fifteen changes to a header's structs by the test case's
name; `test_lib_run_all` runs every test case of a fake corpus with both sets,
and has the file's whole text, the same from a second run, `--check` on it
unchanged, with one byte changed and absent, four wrong expected counts, a
test case with no driver and a vector that fails; `test_lib_results` has the
committed file's counts equal to its rows' sums, its commit the fetch
script's, no failing vector, and its hand-written rows the committed drivers;
`test_lib_outcomes` has every outcome on functions written for the test, a
test case rejected after one run of `crun`, traps marked and not marked with
their locations, and outputs altered in the state's last bit, stdout, stderr
and exit code each failing; `test_lib_explain` has `bench/battery.py` run both
parts over a fake checkout, with an entry needed, missing, of the other kind,
for nothing and with no paragraph, and `--check` on the file and on one byte
changed; `test_lib_driver_trap` has a trap in the driver unexplained, marked
and not, with an entry and without, and from a driver with a null
dereference run under the semantics; `test_lib_labels` has the committed
file's outcomes, counts, labels and explanations agree with each other,
`lib-causes.json`, the docs and README.md, and no label in a driver.

At the pinned commit the 80 runners are read, and the 1,003 vectors, 46 of
them marked `has_ub`, 7 of those with no `lib_state_out`, load; each state
is the same after going to text and back, and to JSON and back.

The 42 synthetic programs, 40 with a generated driver, hold 195 vectors, 10
of them marked `has_ub`; `008_long_run_lib` has none. All 42 build, and the
other 185 vectors match natively, 185 exact and none only within the
tolerance. The 42 drivers compile with gcc and clang under the oracle's
flags, `-Werror` included.

The 38 organic programs are in three groups. The direct calls cover 11:
`bin2hex`, `crc16`, `div_euclid`, `encode_quant`, `float2half`, `half2float`,
`ldexp_q2`, `max_size_frame`, `pow43`, `rev16` and `wcscat`. The shared
shapes cover 21 more: `contrast_ratio`, `dequantize_granule`,
`flac_validate`, `flip_horizontal`, `gaussian_kernel`, `hdr_bitrate`,
`hdr_compare`, `hsl_to_rgb`, `hsv_to_rgb`, `ima_parse`, `md5_digest`,
`next_double`, `normalize`, `premultiply`, `rgb_to_hsv`, `synth_pair`, `tfm`,
`to_barycentric`, `tritanopia`, `update_frame_header` and `update_md5`. The
other 6 each do something of their own: `bitwriter_add` builds a struct with
constants and the address of a local, `collided` has a struct its header
lacks, `colourblind` passes an enumeration and pointers to scalars,
`hex2bin` turns an integer into a pointer, `merge_sort` fills a `Vec` of
structs, and `read_side_info` builds an array of structs in a loop.

The 32 organic programs with a generated driver hold 775 vectors, 32 of them
marked `has_ub`, the one vector of `update_md5_lib` among those. All 32
build, and the other 743 vectors match natively, every one exact: 310 in the
first group and 433 in the second. The 32 drivers compile with gcc and clang
under the oracle's flags, `-Werror` included.

The 6 of the third group, with hand-written drivers, hold 33 vectors, 4 of
them marked `has_ub`, and the other 29 match natively, every one exact, under
each of the oracle's five builds. The drivers compile under each with
`-Werror`.

Together, in `bench/battery01/lib-results.md`: 80 programs, 72 with a
generated driver and 8 with a hand-written one, and 1,003 vectors, 46 marked
`has_ub`. The other 957 are all exact: none is only within the tolerance and
none fails, so no result relies on cando2's tolerance.

Under the semantics, in the same file: of the 957 vectors not marked
`has_ub`, 735 pass, 221 are rejected and one, `ldexp_q2_lib`'s `53.json`,
runs out of fuel, recorded as D1; none fails or traps. Of the 80 programs
65 are accepted, 14 are rejected, and `008_long_run_lib` has no vector to
run. Of the 46 marked `has_ub`, 44 trap, each with its J.2 entry, at a
location in the program and not in the driver, and 2 are rejected. No
rejection comes from a driver: the 10 reasons were each found in the test
cases' own C. The 75 vectors of `next_double_lib`, not marked, trap in
detection mode, the function reading a `uint64_t` through a `double *`
(6.5p7, J.2 37). `bench/battery01/results.md` is unchanged.

The macro, the vector format and the comparison's call were read in the
checkout. The two libraries they call, for JSON and for the relative
comparison, are not in it: that the first rounds a decimal once to an
`f32`, with the `float_roundtrip` feature `tools/cando2/Cargo.toml` turns
on, and that the second keeps the machine epsilon as its relative bound
when only `epsilon` is set, is what those libraries are known to do, not
checked here against their source or by a run of cando2.

## Consequences

A change to the semantics, the front end or a driver that moves any library
vector's outcome, steps or label fails the `battery` job. No organic runner
has an `Option`, so the generator has no form for one.

Running the translations takes from here the checkout, with the runners and
their tool, and the native results: a translation is compared with a C build
that reproduces every public vector to the bit. The harness over inputs
beyond the tests takes the drivers and the state's text, which run any state
of a program on the semantics, the byte comparison with the gcc build, which
tells a defect of the semantics from one of a translation, and the labels.
Two things bound it. For the 14 rejected programs the semantics gives no
verdict until their C is covered. And every public input of `next_double_lib`
is undefined by the standard, though the compiled C agrees with the vectors,
so by the rule that any result is allowed there, no difference on it counts
against a translation; whether that is wanted is for that milestone.
No step changes and the semantics version stays 26.

## Alternatives considered

A form for every runner, where one used once saves no hand-written driver
and is another pattern to check. Committing each vector's text, 1,003 files
that could drift from the vectors. Reading the state as JSON in C, which
needs a JSON parser in each driver and has no form for a NaN. Committing
the generated drivers, 40 files that could drift from the generator.
Printing floating values in decimal, where 9 or 17 digits keep a value but
not a NaN's payload and put the text's rounding between the two results
compared. Fuel for the one long vector: about 16 minutes more a job, and a
change to the runner first.

# 0047 The migration oracle's inputs and native runs

Status: accepted, 2026-12-20

## Context

The public vectors are what the translations of ADR 0045 were made to pass,
so they cannot show what a translation gets wrong elsewhere. The oracle needs
other inputs, and the C's result on each. The corpus's runner takes both
roles: `lib --fuzzed <file>` builds a state from bytes and `--write-json`
writes the run as a vector. But it writes none when the C does not return, and
then nothing says which state the bytes were; and it writes a NaN as `null`,
which it cannot read back.

## Decision

- **The command.** `python3 bench/migration.py [<name>...]` makes the inputs of
  the test cases named, or of all 80, runs the battery's C on each under the
  battery's runner, and prints a line a test case. Then it runs the C and the
  translations through one driver, below. A name is `<test case>`, with all its
  translations, or `<translator>/<test case>`. It takes the builds from
  `bench/translations.py`, and writes nothing, in a checkout or here. With
  `--battery` and no `--root` no translation is read.
- **The inputs.** A test case has 1,000 byte files, `s0001` to `s1000`, for
  `--fuzzed`, then the runner's `--zero`, and its `--pattern` of 16, 64, 256
  and 1,024 bytes. Files that decode to one state are one input: the first
  name stands for them, and both numbers are printed.
- **The seed.** `_SEED` is 20261220 and `_VERSION` is 1. The generator starts
  from the SHA-256 of the version, the seed and the test case's name, so a
  program added changes no other's files. It uses `random.Random`'s
  `getrandbits` alone, the generator's own output, and no method over it, which
  another Python may change. A test holds the digest of one program's files:
  a generator that makes others is a new version.
- **The shares**, constants in the script:
  - 100 files of random bytes, 1 to 4,096 of them.
  - 600 states drawn by their types and then encoded. An integer is zero, or
    near an end of its type or of a narrower one, or small, or of any
    magnitude. A float is a zero, a one, a subnormal, the largest, an infinity,
    a NaN, or an ordinary value, most often. A `Vec` or a string has 0 to 300
    elements, half the time all of one state the same number, and text is most
    often printable. An integer field that is not a `c_char` is three times in
    four the length of one of the state's `Vec`s or strings, or a half or a
    quarter of it, at times one off.
  - 300 states of the public vectors, each with one or two fields drawn again,
    inside a struct or one element of an array too. A test case with no vector
    has 300 more of the second kind.
- **The decoder.** `decode` builds the state the `arbitrary` crate builds from
  the same bytes, at version 1.5.0, which every lock file of a runner has:
  integers little-endian, a `usize` as 64 bits, a float from its bits, a `bool`
  a byte's low bit, an `Option` a `bool` and then its value, a `Vec` an element
  after each `bool` that is true, a `CString` a `Vec` of bytes without its
  zeros, an array's elements and a struct's fields in order, an `enum`'s
  variant a 32-bit integer times their number over 2^32, and zeros for
  whatever is past the end. The state is `bench/battery_lib.py`'s, a float its
  bits. `encode` gives bytes that decode to a state. A type that neither knows
  stops the command, naming the test case.
- **How it is checked.** Wherever the runner writes a vector, its
  `lib_state_in` must be the decoded state, a `null` there standing for a NaN
  or an infinity and for nothing else. A difference stops the command, naming
  the test case and the input: it is a defect here.
- **A run.** A process for each distinct input, in a directory of its own, as
  many at once as the machine has processors.
- **The outcomes.** Returned, with the vector; crash, with the signal;
  timeout; exit, with the status; or no result from the runner, with the
  reason. Any other output stops the command.
- **The verbose report.** With no vector to compare with, the runner takes a
  child that leaves no state for its own failure and ends with exit status 5,
  whatever the child died of. Only `-l verbose` prints the child's wait status,
  so the command asks for that and reads it there.
- **The limits.** The oracle's 10 seconds are the processor's time, set by
  `prlimit`, so that a C function that does not end dies of `SIGXCPU`; 20
  seconds by the clock are the runner's. The address space is 512 MB and a
  file 4 MB: the temporary files may be in memory, and a function that prints
  for 10 seconds on every processor fills it. The address layout is fixed by
  `setarch`, so that two runs of a C that writes out of bounds agree.

The native runs:

- **The driver, and why not the runner.** The runner shows no state when a
  vector passes, so no bits; it writes a NaN as `null` and then compares with
  none; and it takes a library that calls `exit(0)` for a pass. So both sides
  run through the drivers of ADR 0044, which reproduce the runner on every
  public vector: `main.c`, compiled once a test case by the oracle's gcc with
  the flags of the C's build, linked with the shared library by its file name,
  its run path `$ORIGIN` and its symbols bound at the start. The one executable
  is copied beside the C's library and each translation's, and started there as
  `./driver`: the caller is the same on both sides, to the length of its
  arguments. A library without the function fails at the start whatever the
  input, and is one result, no symbol.
- **The outcomes.** Returned, with the function's output and the state after
  it; exit, with the status, the output and no state; panic, an abort with
  Rust's message on stderr, kept without its place and thread; crash, with the
  signal; timeout; output limit, with a digest of what was written; and, of the
  C alone, refused: the driver ends before the call where the runner panics or
  has no memory for the state, on an empty string's first byte or a buffer of a
  negative length. A driver that refuses any other input stops the command.
- **The limits**, set once in each process of a pool, which the drivers inherit:
  512 MB of address space, a file of 1 MB, no core file, an 8 MB stack and a
  fixed address layout. 10 seconds of the processor's time on both sides, 1 for
  the C where it did not finish in the runner's 10, and 20 seconds by the clock.
  An input the C does not finish is not given to the translations.
- **Two environments.** Every input runs twice on both sides: with no variable
  but the one that turns off the heap's cache, and then with 3,000 bytes more,
  which move the stack, and `MALLOC_PERTURB_`, which fills the heap. A result
  that depends on a stack address or on uninitialized heap memory then mostly
  differs between the two, and does so again in the next run.
- **The C against the runner.** Where both return, the states must be the same,
  by the floats' bits, a `null` for a NaN or an infinity; where not, the
  outcomes. A difference is kept as a note when the C failed on either side,
  when its own two runs differ, or when one of the oracle's sanitizer builds
  reports the input; any other stops the command, naming the program and the
  input.
- **The comparison**, of two runs under the same environment: exact, the
  outcome, the output and every bit; nan, where only a NaN's bits are others;
  tolerance, where `compare` of `bench/battery_lib.py` takes the state as the
  runner does, with each value's bits from both sides; or what differs first,
  the outcome, stdout, stderr, or the first field's path and both values. stderr
  counts since the runner compares it with a recorded vector's. What a crash, a
  panic or a timeout left in the output is not compared: the C's is lost in its
  buffer. An input counts as the worse of its two.
- **Varying.** An input on which the C's two runs differ is counted apart, its
  values not printed. One on which the translation alone varies is counted by
  its kind, and marked.

## Grounds

Random bytes alone test little. An integer read from them is nearly always
huge, so a length is not the length of anything, and the function stops at its
first access or goes through memory it does not own; a `Vec` ends at the first
even byte, after one element on the average; a float is rarely near one. Of
`pow43_lib`'s raw files in a sample, 16 of 17 crashed, and all 15 of
`030_mutable_buffer_overlap_extrahard_lib`'s. They stay, at a tenth, since they
reach states nobody thought of.

The shares were set by the spread. At first 83 of 100 shaped states of
`hex2bin_lib` crashed: its runner passes a `c_char` field as a pointer, so only
zero is valid there, and 71 of 100 of `bin2hex_lib`'s stopped at its check that
one buffer is twice the other. Hence zero as a kind of its own, the fractions
of a length, and no length in a `c_char`. They now return on 350 and 337
inputs, over a third, the lowest shares but one.

`008_long_run_lib` returns on no input: it does the same fixed work for any
seed, more than 10 seconds of it, and no choice of inputs changes that. It is
the only program whose inputs nearly all end in one kind of failure.

All 80, 2026-12-20:

| | |
|---|---|
| files | 80,400 |
| distinct inputs | 59,126 |
| the C returns | 54,376 |
| crashes | 2,967 |
| exits | 1 |
| does not finish | 306 |
| no result from the runner | 1,476 |

54 programs return on every input. 305 of the 306 that do not finish are
`008_long_run_lib`'s, and one is a loop that writes over its own counter.

A second run gave the same lines. With a random layout, as at first, it gave
others for `009_stack_buffer_overflow_lib` and `dequantize_granule_lib`, by one
and two returns: both write past a buffer, and where that lands changed from run
to run. A value the C reads out of bounds still changes under the runner, whose
memory is random in other ways: in 5 runs, on 44 of `normalize_lib`'s inputs.

The native runs, all of them, 2026-12-20, the command twice:

| | |
|---|---|
| inputs, by the driver on the C | 59,126 |
| the C returns | 54,140 |
| crashes | 3,322 |
| does not finish | 306 |
| past the output limit | 626 |
| refused, as by the runner | 732 |
| of all these, varying | 73 |
| of all these, not as the runner's, each explained | 1,978 |
| translations that do not build | 237 |
| without the function | 13 |
| run | 1,110 |
| their inputs, compared | 811,070 |
| exact | 765,717 |
| with other NaN bits | 345 |
| within the tolerance | 1,730 |
| different | 42,183 |
| varying in the C | 1,095 |
| of all these, varying in the translation alone | 321 |

275 translations differ on some input, 785 are exact on every input where the C
does not vary, and 14, those of `008_long_run_lib`, have no input.

The two runs, 12 minutes each, gave the same lines but for two causes. `s0500`
of `dequantize_granule_lib` varied in the C in the second only, which moves one
input from different or exact to varying in each of its translations and in the
totals. And `normalize_lib` had 70 and 71 inputs not as the runner's, since the
runner's side changes, as above; its native lines are the same.

Earlier complete runs did not agree in more places:

- the heap's cache writes a key, random in each process, into what is freed,
  and an out-of-bounds read found it: 28 inputs of `merge_sort_lib`. The cache
  is off.
- with 1 second for the C, as first planned, some inputs of
  `flip_horizontal_lib` ended on either side of it. The slowest C that finishes
  takes some 2.5 seconds and the others do not finish in 10, so the limit is now
  the runner's, where nothing is near it.
- 4 inputs, 2 of `flip_horizontal_lib` and 2 of `dequantize_granule_lib`, vary
  with every setting here. 3 of them are the same each time in a build without
  the stack canary, random in each process, where 3 others of the first program
  vary instead: what is read there is most likely random bytes the kernel gives
  each process, which no setting here reaches. Hence no values are printed.
  `s0500` is the one of them that does not vary in every pair of runs.

An input can be undefined and still give the same state twice here and another
under the runner, since what lies past a buffer is the caller's: `s0107` of
`merge_sort_lib` was the first. The two environments do not show it, and the
sanitizer builds do. `update_md5_lib` differs on every input this way: its loop
reads 32 integers a step for 5 steps from an array of 128.

Temporary crates, by the runner and by the driver, gave the same output: a last
line printed through Rust's standard output without a newline is lost under
both, as nothing flushes a library's; `printf`'s is there under both; a mix of
the two has Rust's first under both; and `exit(0)` is an exit with status 0,
its `printf` output kept. The runner, given a vector, calls that last a pass.

`tests/test_oracle.py`, offline: `test_fuzz_decode` has the bytes by hand for
every type, the end of the data, and states encoded and decoded back;
`test_fuzz_inputs` the same files from two calls, others from another seed or
name, the boundaries, the lengths, the distinct inputs and the digest;
`test_fuzz_c_outcomes` each outcome from the texts the real runner prints,
twelve outputs it must not read as one, input states that are not the decoded
one, the options and the limits, and the checkout unchanged. With libraries gcc
builds in place of the translations', `test_native_driver` has one executable
with each library beside it, a missing function, and what a driver sees of its
arguments, environment and limits; `test_native_outcomes` each outcome, what
varies, and what the translations are not given; `test_native_compare` the
comparison, the C against the recorded outcome and the stop, and the lines.

## Consequences

What the runner does not record:

- A NaN's bits, or that a value is a NaN and not an infinity: both are `null`,
  in the state out too. The decoder has them for the state in.
- More than 4 MB of output, the limit here.
- Output that is not UTF-8: it fails before it can say how the child ended.
- A state above some 300 kB: at 500 kB the runner hangs, the limits here or
  not. By the clock alone that would read as a C function that does not end;
  by the processor's time it is told apart. A C function that sleeps would be
  taken for it, and none here does.
- A run in which its own code fails before the call: a buffer of a negative
  length makes it panic, and one past the address space makes it abort.
- Whether it was the C that ended the process: a stack the C overflows is
  reported by Rust's own handler, as `SIGABRT`.
- `has_ub`: it writes `false`, and reads any `has_ub` as a mark to skip the
  vector. A vector it wrote must lose that key before it is given back.

None of these says anything of the C, so each input is kept, with its state,
for the drivers and for the semantics.

An outcome is of one run. On an input where the C is undefined another run may
end otherwise, and the inputs aim at such places. Nothing may be concluded from
a crash or a returned value before the semantics has said whether the C is
defined there.

A difference is not yet a translation's defect, for the same reason, and a
translation that agrees is only known to agree on these inputs. Uninitialized
stack memory is not filled by either environment, so a value read from it may
look stable. The fixed layout needs the `personality` call, which a container's
default profile refuses; the test job runs without that profile.

A type new to the corpus stops the command, and so does another version of the
crate in a lock file, by the test. No step changes and the semantics version
stays 26.

## Alternatives considered

Building the state with the crate itself, in a small Rust program: exact by
construction, but a program a test case, with each one's types again, and no
way back from a state to bytes, which the shaped inputs need. Writing the
shaped states as vectors and not as bytes: the runner reads no NaN and no
infinity from JSON. The runner's own `--random`: its bytes come from the
system and are gone after the run. A coverage-guided fuzzer: it would reach
further, and its inputs depend on the compiler, the machine and the time it is
given, where these are the same on any machine from two numbers.

For the native runs, loading each library with `dlopen` in one process: faster,
but a crash ends them all and one input's statics reach the next. Random
layouts, as the system has: each run would give the undefined inputs another
answer, and the report could not be reproduced. A wall clock for the limit: it
depends on what else the machine does.

# 0047 The migration oracle's inputs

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

- **The command.** `python3 bench/migration.py [<test case>...]` makes the
  inputs of the test cases named, or of all 80, runs the battery's C on each
  under the battery's runner, and prints a line a test case. It takes the
  build of the runners and of the C from `bench/translations.py`, and writes
  nothing, in a checkout or here.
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
  for 10 seconds on every processor fills it.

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
| the C returns | 54,382 |
| crashes | 2,961 |
| exits | 1 |
| does not finish | 306 |
| no result from the runner | 1,476 |

54 programs return on every input. 305 of the 306 that do not finish are
`008_long_run_lib`'s, and one is a loop that writes over its own counter.

A second run gave the same inputs and the same lines but for two programs,
`009_stack_buffer_overflow_lib`, 437 returns for 436, and
`dequantize_granule_lib`, 660 for 658. In five runs more, 34 of the latter's
inputs ended in more than one way, a crash and a return or two signals: both
functions write past a buffer there, and where that lands changes from run to
run.

`tests/test_oracle.py`, offline: `test_fuzz_decode` has the bytes by hand for
every type, the end of the data, and states encoded and decoded back;
`test_fuzz_inputs` the same files from two calls, others from another seed or
name, the boundaries, the lengths, the distinct inputs and the digest;
`test_fuzz_c_outcomes` each outcome from the texts the real runner prints,
twelve outputs it must not read as one, input states that are not the decoded
one, the options and the limits, and the checkout unchanged.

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
for the drivers of ADR 0044 and for the semantics.

An outcome is of one run. On an input where the C is undefined another run may
end otherwise, and the inputs aim at such places. Nothing may be concluded from
a crash or a returned value before the semantics has said whether the C is
defined there.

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

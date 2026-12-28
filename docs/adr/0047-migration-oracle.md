# 0047 The migration oracle's inputs, native runs, classes and reproducers

Status: accepted, 2026-12-20; its inputs, the policy's kinds, the defects'
keys and the files changed by 0048

## Context

The public vectors are what the translations of ADR 0045 were made to pass,
so they cannot show what a translation gets wrong elsewhere. The oracle needs
other inputs, and the C's result on each. The corpus's runner takes both
roles: `lib --fuzzed <file>` builds a state from bytes and `--write-json`
writes the run as a vector. But it writes none when the C does not return, and
then nothing says which state the bytes were; and it writes a NaN as `null`,
which it cannot read back.

A difference between the two sides is not yet a defect of the translation. Where
the C is undefined any result is right, and no native run shows that surely. The
semantics does, so it is asked.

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
  the same bytes, at version 1.5.0, which the runners' lock file has:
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

The classes:

- **The verdict.** The semantics runs the same driver on the same text, in
  detection mode, through the function the battery runs it by. It runs where a
  translation is not exact, and where the C crashes, exits, varies, passes the
  output limit or does not finish; once for an input, for all translations and
  both environments. Its output has the native runs' limit of 1 MB. A rejection
  is the program's, so the first input's stands for the others.
- **The classes**, of each comparison on such an input, the first that holds:
  1. undefined: the semantics traps;
  2. semantics defect: it gives a result and the compiled C another, or the trap
     is listed as wrong;
  3. agrees: exact;
  4. unjudged: it rejects the program or stops at a limit;
  5. accepted: an entry of the policy, named with it;
  6. divergence.
- **Why this order.** Undefined comes first since it makes every later question
  empty: no policy and no equality says anything of a C that has no meaning
  there. A defect of the semantics comes before the translation is looked at, as
  its verdict is then worth nothing. A policy entry is only for what would be a
  divergence, so it hides nothing of the classes before it.
- **Why unjudged is a class of its own.** The semantics said nothing of the C
  there. A divergence would blame the translation for what may be undefined, and
  undefined would excuse it for what may be a defect. It comes after agrees, as
  a translation exact there differs in nothing, whatever the C is. The report
  lists each translation with such a difference, published passes among them,
  and gives each input's reason and what the gcc sanitizer build says, which is
  a hint and no verdict: a build that reports nothing has not shown that the C
  is defined.
- **What C leaves unspecified.** A translation that gives another of the allowed
  results may have no defect, but no kind of the policy names it, and a
  difference no entry names is never accepted. So it is a divergence. The
  diverging programs were read for such values, and `_OPEN` in the script has a
  pattern and a clause for each program that prints one, one now: what a class
  function of `ctype.h` returns when true (7.4.1p1). Two lines that the pattern
  matches may have other nonzero numbers; a difference in such numbers alone is
  grouped apart, and the group carries a note naming the clause. Where more
  differs, the line shown is the first that differs in more than such a value.
  What C leaves to the implementation is a divergence too: the oracle is the C
  as this platform has it.
- **The policy**, `bench/battery01/policy.json`, is the list of differences a
  reader has agreed to, each with an id, a kind and a sentence. An entry is
  applied where its condition is observed, and nowhere else. `float-tolerance`
  needs every difference within its value by the runner's rule: |a - b| at most
  1e-6, or at most the field type's machine epsilon (f32's for a float, f64's
  for a double) times the larger magnitude, the difference rounded to the type,
  which is the runner's `approx::Relative::default().epsilon(1e-6)` and not a
  ratio of 1e-6; `wrap-panic` needs a panic whose whole message is Rust's overflow check of an addition,
  subtraction, multiplication or negation, and a wrap that the semantics notes
  outside the driver. A NaN of
  other bits is not taken with the tolerance: the runner's rule takes no NaN as
  equal, though it writes a NaN as `null`,
  and no kind names it, so it is a divergence, grouped apart with a note that C
  leaves a NaN's bits unspecified (Annex F), as an unspecified value is. With no
  tolerance entry a near value is a divergence too.
- **The kinds refused.** A sentinel for an error, a panic on a null allocation,
  and bytes taken as text are differences a translation may be allowed, but
  nothing here sees whether one happened. An entry that cannot be checked would
  excuse any difference, so the file is refused, with the reason.
- **What the compiled C did** on an input with no result: its outcome, what it
  printed and the fields it changed, cut at 80 characters, and the check the gcc
  sanitizer build names, run once on it. Without addresses, paths and process
  numbers, and with no values where the C varies, two runs give one text.
- **The semantics' defects** are explained as the translations' differences are:
  `bench/battery01/migration-causes.json` has each cause with its programs and
  what differs, `docs/semantics.md` a paragraph for its id, and what is in one
  and not the other is printed and fails the command.

The reproducers, with `--reduce`, which writes nothing either:

- **The groups.** A translation's divergences are grouped by what differs first:
  the kinds of both outcomes, the stream, or the field, an element's index left
  out. A group has one reproducer.
- **Why not one an input.** A single defect diverges on hundreds of inputs, and
  each of them reduces to much the same state. One a translation would be too
  few: a second defect that shows in another field would not be seen. The group
  is what can be observed without knowing the defect, so two defects in one field
  share a reproducer, and one defect that shows in two fields has two.
- **The order of size.** First the number of elements in the state's `Vec`s and
  strings, an `Option`'s value counted as one; then the sum of how far its
  scalars are from zero. An integer's distance is its size, then its sign; a
  float's is least for zero, then one, then goes by its decimal digits, its
  exponent and its sign, with an infinity after every finite value and a NaN
  last. A `bool` is nearest at false and an `enum` at its first variant. The
  order is fixed, and the group's smallest input by it, then by name, is the one
  reduced.
- **The reduction.** Delta debugging over the elements of each `Vec` and string:
  halves, then smaller parts and what is left without each, until no one element
  can go. Then the elements that can be zero are made so, many at once by the
  same method, and each scalar goes toward zero: zero itself, half of the way,
  a quarter, to one less; a float through zero, one, and itself to a few digits.
  An `Option` is tried absent, an array goes element by element and a struct
  field by field; a string's bytes stop at 1, as it cannot hold a zero. The
  passes repeat until one changes nothing.
- **What is kept.** A state that is smaller by the order and is still a
  divergence of the same group, by the same classes and policy as above: so a
  reproducer is never undefined, unjudged or accepted. The native
  sides run first, as they cost little, and the semantics only where they differ
  as the group does. Its verdict is kept by the state's text, for every group of
  every translation of the program, so no state is asked twice.
- **The lengths.** An integer field that holds the number of elements of a `Vec`
  or string is made the new number with it, where the removal alone will not do:
  a C that goes by the length reads out of bounds without that.
- **The bound.** One reduction runs at most 5,000 states, `_TRIES`. What it has
  by then is the result, and the report says that it stopped there.
- **The form.** A vector of the battery's, as its runner reads them: the state
  in, the C's state out, and what it printed. JSON has no NaN and no infinity,
  and a pattern no byte that is not UTF-8. Where the state or the C's result has
  one, or a string with a zero byte, or the C does not return, the reproducer is
  the bytes of `--fuzzed`, with a small JSON of the bits of both states and the
  reason, and the report says so.
- **The confirmation.** The corpus's runner, which is not ours, runs each one,
  the C first. It must pass the C: otherwise the driver and the runner disagree,
  which is a defect here, and the command fails. Then it runs the translation,
  and the report has what it says: that it fails, and how, or that it passes. A
  pass does not drop the reproducer, since the runner looks at less; nor does a
  failure of another kind than the driver's, which is stated.

The report, written when nothing is named and neither checkout is given:

- **The files.** `bench/battery01/migration.md` has the commits, the toolchain,
  the generator's version and seed, a summary, a table by translator and one by
  test case, the divergence groups, the published passes with a divergence, the
  translations with unjudged differences, the undefined inputs by test case,
  trap, J.2 entry and place, the unjudged test cases, the semantics' defects and
  the translations not run, each with its reason. `bench/battery01/migration/<test
  case>.json` has every input of each translation in its class, each group with
  its note, each undefined input with its label and each unjudged one with its
  verdict, what the compiled C did and the sanitizer's check, and the defects by
  their reason. The reproducers are
  `bench/battery01/reproducers/<translator>/<test case>[-<n>]`, a `.json` and,
  in the bytes form, a `.bin`. A file no longer made is removed.
- **The run.** Every divergence is reduced, as `--reduce` does.
- **What a count counts.** Each is labelled inputs, distinct inputs, groups or
  translations. An input is counted once for each translation run on it. The
  accepted inputs have a column of their own by entry, beside the exact ones, so
  a reader who refuses the tolerance counts them as divergences. A translation
  with no divergence is said to have none on these inputs, and no more.
- **Ranges.** An input's name in a JSON file is in a range of files in a row,
  `s0001-s0003`. A file whose state an earlier one has is no input, so a range
  holds only inputs.
- **The same bytes.** Keys and rows come in one order: the translators' and the
  test cases' names, the inputs' and the classes'. No time, path or address is
  written; in a result shown, an address, a path or a process number becomes
  `_`, as in what the compiled C did. A file of 1 MB or more stops the command.
- **`--check`** writes nothing, and exits 1 with a unified diff where a file
  differs, is missing or is one too many, a `.bin` as lines of hexadecimal. With
  test cases named it looks at their files alone; the markdown is of all.
- **The pinned sets alone.** With `--battery` or `--root` nothing is written,
  as `translations.md` is written only of the fetched checkouts.
- **The exit status** is 1 for an unexplained defect of the semantics, a
  reproducer whose C the runner does not pass, and with `--check` a file that
  differs. A divergence is a result, and changes nothing.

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

The classes of the same comparisons, 2026-12-20:

| | |
|---|---|
| inputs the semantics ran | 17,431 |
| defined | 6,731 |
| undefined | 5,561 |
| rejected | 4,627 |
| past a limit | 512 |
| comparisons | 811,070 |
| agrees | 648,255 |
| undefined | 79,889 |
| unjudged | 68,740 |
| semantics defect | 468 |
| unspecified | 3,650 |
| accepted, all by the tolerance | 1,717 |
| divergence | 8,351 |

58 translations of 27 programs have a divergence. Two complete runs, the second
of 20 minutes, gave the same number of each, the first from before the class for
unspecified values, with 12,001 divergences.

The defects are 32 inputs of 4 programs, with two causes, both stated
deviations. On 27 the driver's buffer is over the 16 MiB the semantics
allocates, and it ends before the call; on 5 an addition of two NaNs gives the
other one. No trap was found to be wrong. This was looked for in three ways:

- at least one input of each kind of trap, and of every program whose inputs are
  nearly all undefined, was read against the C's source: 14 kinds, 26 programs;
- the sanitizer builds name a check for the kinds they know. For conversions of a
  float out of range, which gcc's does not check here, a clang build that does
  reports every one of the 692 inputs;
- the notes on the order of calls were printed for some 750 diverging inputs of
  27 programs. There was none, so no divergence there hangs on that order.

23 divergences of 8 translators were read against the C and the translation. All
but those of one program are defects: a pointer's signature become a `&str` or a
slice, a quotient or a constant that is another, a step in half the precision, a
comparison or a tie the other way round, a text that is not UTF-8 refused. The
one was `027_ctype_ascii_lib`, whose 3,685 divergences led to the class for
unspecified values: most are a class function that gives 1.

The reproducers of the same divergences, 2026-12-20:

| | |
|---|---|
| diverging inputs | 8,351 |
| translations | 58 |
| groups, each with a reproducer | 74 |
| the runner passes the C | 68 |
| and fails the translation | 64 |
| of these, ending otherwise than under the driver | 7 |
| and passes the translation | 4 |
| the runner has no result for the C | 6 |

The command, named those 58 translations, was run twice, some 11 minutes each,
and gave the same output to the line. No reduction came near the bound: of 71
whose states were counted, half ran under 20 and the longest 272.

The 4 that pass are translations whose function no longer has the C's signature
or calling convention, so what they read is the caller's: 1 takes a `&str` and an
`Option`, 1 a slice, and 2 are of one function that takes and returns structs by
Rust's convention. The 7 that end otherwise are of the same kind. The 6 without
a result print a byte that is not UTF-8, where the runner stops before it can
say how the child ended; the driver and the semantics have the C's output.

All 74 reduced states were read with the C and the translation. Each is a defect
of the translation, and none led to another class or policy entry. The kinds:

- a pointer and a length become a slice, a `&str` or an `Option`, or a function
  without `extern "C"`: the arguments are read from the wrong registers;
- text taken as UTF-8: a byte over 127 printed as another character, or an input
  with one refused or taken as empty;
- a signed value compared or used as an unsigned one, so that a negative size or
  start panics, crashes or is skipped;
- arithmetic in `float` where the C has `double`, or a quotient rounded another
  way, or a size past the end of `int` not wrapped as the C's conversion does;
- a number with text after it refused, where the C reads the number;
- an error missing, added or printed on the other stream;
- a value outside an `enum` taken as one in it, a sentinel that is also a valid
  value, a tie in a sort put in another order, a NaN's comparison the other way
  round;
- a slip: a shift assigned to a shadowing variable and lost, 88200 for
  the C's 882000, a `goto` not followed.

The report of the whole, 2026-12-20, written once and then checked by a second
run, some 30 minutes each, which gave the same bytes:

| | |
|---|---|
| files written | the markdown, 80 test cases' JSON, 88 reproducer files |
| largest | 160 kB, `dequantize_granule_lib.json` |
| translations run | 1,110 |
| inputs exact | 648,255 |
| accepted by the tolerance | 1,717 |
| divergence | 8,351, 74 groups, 58 translations |
| published passes with a divergence | 33 |
| test cases with every translation that builds run and judged | 50 |

Its numbers are those above, run for run. Every translation that fails a public
vector diverges here, lacks the function, or is of a program the semantics
rejects, but one: `kimi`'s `017_signed_length_confusion_lib` fails the vector
with `data` = 99, and no seeded input has a `data` between 17 and 99 that
reaches the defect, since the generator draws an integer near an end of a type,
small, zero or of any magnitude.

After review, the same day, the classes changed as above: an exact translation
agrees where the semantics has no result, a difference only in a value C leaves
open is a divergence with a note, and `wrap-panic` takes an overflow panic
alone. The report written again:

| | |
|---|---|
| inputs exact | 708,301, of them 60,046 that were unjudged |
| unjudged | 8,694, in 70 translations, 59 of them published passes |
| divergence | 12,001, 82 groups, 61 translations |
| of these, only a value 7.4.1p1 leaves open | 3,650, 8 groups |
| published passes with a divergence | 36 |
| test cases with every translation that builds run and judged | 53 |

The runner passes the C of 76 reproducers, the 8 new ones among them, and fails
each of those 8 translations; it has no result for the C of the same 6. The
committed policy has no `wrap-panic` entry, so that change moves no input.

After a second review, the same day, a NaN of other bits is a divergence with a
note, no longer accepted with the tolerance. 53 inputs of `to_barycentric_lib`
move, 4 of each of 13 translations and 1 of `c2saferrust`'s, all in `returns.y`;
no other test case's file changes. The report written again:

| | |
|---|---|
| accepted by the tolerance | 1,664 |
| divergence | 12,054, 96 groups, 74 translations |
| of these, a NaN's bits | 53, 14 groups |
| published passes with a divergence | 49 |

The runner passes the C of the 14 new reproducers and the translation too, as
it writes a NaN as `null`.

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
`test_policy_file` has the committed file and every refusal;
`test_migration_classes` each class from a C program and a changed one, their
order, and one verdict for two translations; `test_migration_undefined` what is
said of the compiled C, twice; `test_migration_causes` each way the file, the
paragraphs and the defects found can disagree, and that the committed ones do
not. `test_reduce` has each rule of the reduction on states whose smallest form
is known, the linked lengths, the bound, and one verdict a state;
`test_reduce_groups` the groups and the input each starts from;
`test_reproducers` both forms, and every answer of the runner, the C's failure
among them. `test_migration_report` has both forms of the report from a small
set, the ranges, the order, a published pass listed and a published fail not, a
translation not built with its reason, the same bytes from two runs, `--check`
on each way a file differs and with a name, and the exit status;
`test_migration_results` holds the committed files against each other,
`translations.md`, the policy and the reproducers; `test_migration_counts` the
numbers in README.md and `docs/semantics.md` against the report's.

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

A divergence is a translation's defect as far as the semantics and the reading
above go, and a translation that agrees is only known to agree on these inputs.
The semantics is not run where every translation is exact and the C returns the
same twice, so agreement there may be on an undefined input: all 43 of the exact
inputs of `update_md5_lib` that were tried are. The classes that differ do not
depend on it.

A program that the semantics rejects is judged on none of its inputs, whatever
its translations do; each construct it learns moves inputs out of that class.
Where the driver ends early, by the first cause above, the same holds of the
input. A wrap entry accepts an overflow panic of a run in which the function
wrapped somewhere, not only at the place of the panic: the two have no common
name for a place. A program that prints an unspecified value is a divergence,
and one new to the corpus has no note until it is read. Uninitialized
stack memory is not filled by either environment, so a value read from it may
look stable. The fixed layout needs the `personality` call, which a container's
default profile refuses; the test job runs without that profile.

A type new to the corpus stops the command, and so does another version of the
crate in a lock file, by the test. No step changes and the semantics version
stays 26.

A reproducer is the least state the steps above find, not the least there is. It
shows one way its group diverges, and the group's other inputs may have another
defect behind them: the number of inputs is printed, and they stay in the
report. The runner confirms less than the driver finds, for the reasons listed
above: no output that is not UTF-8, and a NaN and an infinity are one to it.

A translation that changed the function's signature or its calling convention
reads registers and stack the C's caller never set. Its result then hangs on the
caller, so it may end one way under the driver and another under the runner. The
divergence is real, as no C program may link with such a library, but the state
says little of why.

The report is of one machine's run: the fixed layout and the limits make it the
same from run to run there, and `--check` runs it all again, some 30 minutes; no
CI job does. A result shown in it has no address, so a hexadecimal number a
program prints with `0x` reads `_` there, and the reproducer has the bytes. A
defect the inputs do not reach is not in it, as `kimi`'s above, and a new
generator is a new version with other inputs.

## Alternatives considered

Building the state with the crate itself, in a small Rust program: exact by
construction, but a program a test case, with each one's types again, and no
way back from a state to bytes, which the shaped inputs need. Writing the
shaped states as vectors and not as bytes: the runner reads no NaN and no
infinity from JSON. The runner's own `--random`: its bytes come from the
system and are gone after the run. A coverage-guided fuzzer: it would reach
further, and its inputs depend on the compiler, the machine and the time it is
given, where these are the same on any machine from two numbers.

For the verdict, the sanitizer builds alone: they have no check for a pointer
moved out of bounds and not used, an argument of the wrong type to `printf`, or
one out of range to a class function. For unspecified values, a second
compiler's C: it uses the same library, so most such values are the same in it,
and one that is would be no proof. Every input through
the semantics, whether the sides differ or not: it says more of the C and
nothing more of a difference, at many times the runs.

For the native runs, loading each library with `dlopen` in one process: faster,
but a crash ends them all and one input's statics reach the next. Random
layouts, as the system has: each run would give the undefined inputs another
answer, and the report could not be reproduced. A wall clock for the limit: it
depends on what else the machine does.

For the reproducers, making the bytes smaller and not the state: a byte removed
moves every later field, so most candidates are another state altogether.
Reducing by the runner's answer: it costs more a run, passes what it cannot see,
and does not know an undefined C, toward which a reduction goes readily. Keeping
any divergence, not the group's: the reduction slides from a rare defect to a
common one, and the rare one is lost.

For the report, one JSON file for all: some 3.6 MB, past the size every file
keeps. Every input by name: a range of files in a row is a tenth of the size and
reads back to the same names. Every input of every translation in the markdown:
some 800,000 rows, which no reader reads; it has the counts and the groups, and
points to the JSON. The report from the printed lines: they give the first of
each kind alone. Written by any run, of a checkout given too: the committed
report would then say nothing of which commits it is of.

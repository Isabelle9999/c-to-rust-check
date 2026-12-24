# 0045 The public translations of Battery 01

Status: accepted, 2026-12-20

## Context

A public repository holds translations of Battery 01's test cases to
another language, made by 17 translators, rule-based tools and language
models, each with the result its authors published. They are what the semantics is to judge translations on. The
repository has no license file, so nothing of it may enter this one, and
its README describes directories (`translated_rust/`) it does not have at
the commit used. Nothing here fetched or read it.

## Decision

- **Fetch, never vendor.** `scripts/fetch_translations.sh` fetches the
  commit `38352c21068c8ebcf58457ee246cd97feefeea86`, 2026-08-05, by itself,
  into `${XDG_CACHE_HOME:-$HOME/.cache}/lean-c-semantics/translations-<commit>`
  with the six git calls of ADR 0038's script. The sparse checkout is three
  patterns, `/Test-Corpus/*/B01_synthetic/*_lib/`,
  `/Test-Corpus/*/B01_organic/*_lib/` and `!logs/`, so it needs
  `--no-cone`. A cached checkout is taken when it is clean, ignored files
  counted, and at the commit; anything else there is refused and left as it
  is, and a failed fetch or another head leaves no directory. There is no
  widening, the patterns having been one set from the start.
- **The crate.** A translation is
  `Test-Corpus/<translator>/<set>/<test case>/`. Its crate is `verified/`
  where that exists and `translated/` otherwise: a translator that checks
  its own work keeps what it began with in `translated/`, and the result
  published for it, the one the set's `summary.json` counts, is of
  `verified/`. One translator has a `result.json` in both, one only in
  `verified/`, and one has `verified/` in the synthetic set alone.
- **What is read of it**, by `bench/translations.py`, all from the crate:
  `passed` of `result.json`, a boolean, the published result; the channel
  of `rust-toolchain.toml`, or none; and whether `Cargo.toml` has a
  dependency of any of the three kinds, at the top or for a target. A
  development dependency counts, since cargo resolves it into the lock file
  of any build. A translation with no `Cargo.toml` is read, with no answer
  for its dependencies; the two such are published failures.
- **Strict.** A missing or unparsable `result.json`, one with no `passed` or
  with another value than a boolean, a `Cargo.toml` or `rust-toolchain.toml`
  that does not parse, a toolchain file that names no channel, and a test
  case the battery's set does not have stop the command, naming
  `<translator>/<test case>`. So do other numbers of translators and
  translations than the pinned commit's. A test case a translator lacks is
  counted.
- **One name.** The checkout's `007_errno-pow_lib` is the battery's
  `007_errno_pow_lib`. The one pair is written down; no rule turns one
  spelling into the other, so another such name stops the command.
- **Copied C.** A crate's `c_src/` is the C it was made from. Its `.c` and
  `.h` files must be those of the battery's `test_case/src` and
  `test_case/include`, by path, with the same text once each comment is a
  space, a run of white space is one space, or one newline where it holds a
  line's end outside a comment, and literals are as they are. That drops
  blank lines and the spaces at a line's start and end, and keeps every
  other line break, which a directive needs. A translation whose copy
  differs, lacks a file or has another is excluded, the reason the first
  such file in name order: it answers to another program, so a difference
  from the battery's C would say nothing of the translator. A crate with no
  `c_src/` is marked and not excluded, there being nothing against it.
- **The command.** `python3 bench/translations.py` fetches both checkouts,
  or takes them from `--root` and `--battery`, and prints a line of counts a
  translator, then a line for each excluded translation. With both fetched it
  goes on to the C build of all 80 test cases and then, if that passes, to
  the build and the run of every translation, below, and writes the results. A
  name given is a test case, whose C build alone is run, or
  `<translator>/<test case>`, which alone is built and run, from a checkout
  given too, a line printed and nothing written; an unknown one stops the
  command.
- **The runners.** A test case is judged by the corpus's own runner, a
  program on the corpus's tool `cando2`, and not by the drivers of ADR 0044,
  so that a translation answers to what its published result answered to. The
  C build under the runners is the control: until it passes every vector, no
  translation's result means anything.
- **The toolchain.** Rust 1.94.1, the channel of the corpus's
  `rust-toolchain.toml`, installed once a run by `rustup toolchain install
  --profile minimal --no-self-update`, which leaves the machine's `rustup` as
  it is. `cargo` is told the channel by `RUSTUP_TOOLCHAIN`, which wins over a
  toolchain file. A missing `rustup`, or one that fails, stops the command.
- **The environment.** `rustup`, `cargo` and a runner see `PATH`, `HOME`,
  `CARGO_HOME`, `RUSTUP_HOME` and `XDG_CACHE_HOME` of the machine's, and
  nothing else: a `RUSTFLAGS` must not change a build. `cargo` also gets its
  target directory, `CC=gcc` and gcc as the linker, the CI container having
  no `cc`. A call has 20 minutes; past a limit the whole process group is
  killed, here and for a runner.
- **The locks.** The corpus has a workspace over the runners and no
  `Cargo.lock`, which it ignores. Each runner has one here,
  `bench/battery01/locks/runner/<test case>.lock`, made 2026-12-20 by
  `python3 bench/translations.py --lock`, that is `cargo generate-lockfile`
  under Rust 1.94.1 with no version that needs a newer one, and built with
  `--locked`. `--lock` writes the missing ones and never one that is there.
  The 80 hold the same 154 packages beside the runner itself. One lock for
  the workspace would be of all 80 members, and the command may build one.
  Amended 2026-12-24 (ADR 0046): the runners are built as that workspace,
  with one lock, `bench/battery01/locks/runner.lock`, of the same versions.
- **The work directory.** A test case's `test_case`, `runner` and
  `test_vectors`, and the corpus's `tools/cando2` and toolchain file, are
  copied to the same paths in a temporary directory, without the workspace's
  `Cargo.toml`, so each runner is a package by itself. Nothing is written in a
  checkout, as a fetch refuses one with a file added. The runners are built
  one after another in one target directory, which compiles what they share
  once, and each binary is moved out under its test case's name. Amended
  2026-12-24 (ADR 0046): the workspace's `Cargo.toml` and all its members
  are copied, and the runners asked for are built by one call of cargo.
- **The C library.** The `.c` files of `test_case/src`, by the oracle's gcc
  and flags without `-Werror`, as ADR 0044's builds, with `-I` of `include`
  and `src` and `-shared -fPIC`, to `build-ninja/lib<library>.so` in the test
  case's directory, the name the runner gives or else the test case's. For a
  translation the runner looks in `translated_rust/target/release`, cargo's
  release profile.
- **A translation's toolchain.** The channel of its own
  `rust-toolchain.toml`, or Rust 1.94.1, installed once a run before any
  build. A channel with a version or a date is used as it is. One that moves,
  `stable`, `beta` or `nightly`, would build something else another day, so a
  table in the script, `_MOVING`, gives the fixed toolchain to use for it, and
  a channel not in the table stops the command, naming the translation. The
  table holds only channels in use, and at the pinned commit no translation
  has a toolchain file, so it is empty and 1.94.1 builds them all. Nothing is
  guessed from the code: the 60 crates with `#![feature(raw_ref_op)]` name no
  toolchain, so they too get 1.94.1, whose compiler refuses them, and that is
  their recorded result. Amended 2026-12-24 (ADR 0046): a crate with no
  toolchain file whose root's feature gates are all of syntax 1.94.1 has,
  `raw_ref_op` alone, is built by `nightly-2026-01-18`, the compiler 1.94.1
  came from.
- **A translation's lock.** The 553 with dependencies each have a lock file,
  `bench/battery01/locks/<translator>/<test case>.lock`, made 2026-12-20 by
  `--lock` as the runners' are, under the translation's own toolchain. One
  excluded gets none. Dependencies that do not resolve leave no lock file:
  `--lock` prints cargo's message and goes on, and a build asks cargo again and
  records the message as the failure. If they do resolve then, the lock file
  is only missing, and the command stops before any build, naming the
  translation and `--lock`. So no list of such failures is kept by hand; here
  every one resolved. With a checkout given and nothing named `--lock` writes
  the runners' locks alone, as the command then only reads translations.
  Amended 2026-12-24 (ADR 0046): `bench/battery01/locks/translations.json`
  names each translation's lock file, and each text is one file, named by
  its sha256: the 553 are 37 files.
- **A translation's build.** The crate is copied into a temporary directory
  of its own and built there by `cargo build --release --jobs 1`, `--locked`
  with its lock file and `--offline` with no dependency, in the environment
  above and with `TMPDIR` the same directory. As many build at once as the
  machine has processors, and the lines come in order of translator and test
  case. Nothing in a crate is edited. `lib<library>.so`, the name the test
  case's runner loads, is moved to
  `<translator>/<test case>/translated_rust/target/release/`, where the runner
  looks for it, and the directory with the crate and cargo's target is removed
  at once: 1,360 of them would fill a disk.
- **A build's outcome.** Built; excluded, with the reason, and then never
  given to cargo; or build failed. The reason of a failure is the first line
  of cargo's output that starts with `error`, or its last line when none does,
  with the paths of the temporary directory made relative, so that two runs
  give the same text; or that it is still running after the 20 minutes; or
  that the crate built and gave no library of that name. A failure is a result
  and not an error of the command: alone it leaves the exit status 0, and with
  nothing named the status is 1 only for a result that differs from the
  published one and is unexplained, or, with `--check`, for a changed file.
- **A vector.** The runner is started for each one, `<runner> -l quiet -t
  <test case> -v <vector> lib`, and itself calls the function in a child
  process, so no crash and no static reaches another vector. It has no time
  limit unless told one; the limit is the oracle's 10 s, from outside. Its
  one line of JSON and exit status are read as pass (0), or with 1 as fail,
  with its message, or crash, with the signal's name. Anything else stops the
  command, naming the vector: 2 for no library, 3 no symbol, 4 its arguments,
  5 its own failure, and an empty report. It skips a vector marked `has_ub`
  and exits 0; none is given to it.
- **No symbol.** A translation's library without the function ends the runner
  with exit status 3 and `Couldn't find symbol/function with given name`. That
  is a fact about the translation, so each vector fails with that message and
  the command goes on; 12 of claude-minimal's are such. For the C build it is a
  defect here and stops the command, as does status 3 without the message for
  either.
- **A translation's run.** The same runner with `--rust`, its own option, so
  before the word `lib`. `-t` is the translation's directory in the build's
  output, where the run puts a link `test_vectors` to the test case's. Every
  vector not marked `has_ub` runs twice, all of them and then all again, as
  the oracle runs gcc twice: a result that depends on the run must not be
  recorded as either. A translation passes when every vector passes in both
  runs. A vector that passes in one alone makes it `varies`, never a pass. One
  that fails in both in two ways, a mismatch and then a crash, fails. A test
  case with no vector to run is passed by building, as the published results
  have it, and gets no runner.
- **The messages.** The file must be the same from two runs of the command, so
  it names the failing vectors and not how each failed. For the first failing or
  varying one, in the battery's order, it gives the runner's message or the
  signal's name: the vector runs ten more times, for that alone and never for
  the outcome, and what the failing runs all say is written, the temporary
  directories made relative. If they differ only in digits, an address or a
  size, each run of digits is N. Otherwise the text says that the message is
  not the same in every run. A timeout in both runs is `timeout`, not repeated.
- **The comparison.** With `passed`, and where `failures` names the failing
  vectors, with that set too: another set is a difference though both fail. A
  translation that did not build fails every vector. One that varies differs
  from either result, and one excluded is not compared. A `failures` that is
  neither the one entry `unknown` nor names, each once, as many as
  `vectors_failed`, stops the command.
- **The causes.** `bench/battery01/translation-causes.json` is a list of
  entries, an id T1, T2 and so on, a cause and the translations it explains,
  each in one entry. An id leads a paragraph in `docs/semantics.md`'s
  subsection on the translations. One cause holds for many translations, so it
  is not `lib-causes.json`'s entry a vector. A difference in no entry, an
  entry's translation that does not differ or exist, an id without a paragraph
  and a paragraph without an entry are unexplained, and a malformed entry
  stops the command before anything runs. Nothing about the build, the limit,
  the vectors or the comparison is changed to make a result match.
- **The results.** `bench/battery01/translations.md`, written with nothing
  named and no checkout given: the commits, the toolchains and the limit, the C
  build's counts, a row a translator and a row a translation, the build
  failures' messages and the failing vectors. `--check` regenerates it without
  writing, and is refused where it would compare nothing: with a name, with
  `--lock` or with a checkout given. When the C build fails a vector nothing
  is written.
- **The subset.** `--subset` builds and runs fifteen translations, five test
  cases by three translators, a constant in the script, `_SUBSET`. It is the
  full run with those names: the same functions fetch, build, run twice,
  compare and explain, and the C build of the five goes first. Its results are
  the rows the full run would write for the fifteen, taken from the same text,
  and `--check` compares them with the same rows of the committed file. It
  exits 1 with a unified diff when one differs or is missing, and exits 1 when
  one of the fifteen is unexplained or the C build fails a vector. Without
  `--check` the rows are printed; nothing is written in either mode, as a file
  of fifteen would replace the one of 1,360. An entry or a paragraph about
  another translation is not judged. Like `--check` it takes no name, no
  `--lock` and no checkout.
- **Its choice**, from the committed results. The translators are c2rust, the
  rule-based one, and gpt-5.4 and kimi, language models by different makers
  whose crates fail some vectors, which a translator that passes everything
  cannot show. The test cases are `003_string_slicing_lib`, which prints, and
  `023_struct_and_errno_lib`, which prints a struct's fields, of the synthetic
  set, and `contrast_ratio_lib` and `hsl_to_rgb_lib`, floating states, the
  second an array, and `merge_sort_lib`, an array of structs, of the organic
  one. The fifteen hold 7 passes, 6 fails and 2 build failures; 12 reproduce
  the published result, 7 of them published fails, and 3 differ, one by T1 and
  two by T3. The five of c2rust have lock files. Amended 2026-12-24 (ADR
  0046): c2rust's `023_struct_and_errno_lib` is built by the nightly and
  passes, so 8 pass, 1 does not build, and 13 reproduce the published result.
- **The job.** `translations` in `.github/workflows/ci.yml` runs both fetch
  scripts and `python3 bench/translations.py --subset --check`, in the battery
  job's image with gcc alone and no Lean. Its own `RUST_VERSION`, 1.94.1,
  stands over the workflow's, which is the proofs job's. Each checkout is
  cached under its pinned commit, the battery's under the key its own job
  uses. The packages are downloaded each time. `scripts/ci_local.sh` has no
  such job: this one is run by the workflow and, on this machine, by its own
  command.

## Grounds

`tests/test_oracle.py`, offline: `test_fetch_translations_by_commit` runs
the script through a git that logs its arguments, with three of its steps
failing in turn, another head, and a second run on the checkout;
`test_fetch_translations_refuses` on a stray directory, an empty repository,
a clean one at another commit, and one with an edited, an added and an
ignored file; `test_translations_read` has every field of a record over a
fake checkout of two translators and both sets, the printed lines, three
wrong counts and each stop by its name; `test_translations_copied_c` has
sixteen changes to a C file that leave it the same and nineteen that do not,
files missing and added, and no `c_src/`. Of the runners, with a `cargo` and
a `rustup` of the test's own: `test_cando_build` has their calls, directories
and environment, two packages of one name, both checkouts unchanged, the
locks made and kept, and each failure by its name; `test_cando_c_library` a
library of two units, loaded; `test_cando_outcomes` the texts the real runner
printed for each outcome, eleven it must not read as one, and a runner killed
with its child; `test_runner_locks` the committed locks. Of the translations'
builds: `test_translation_lock` has the locks made once, under the right
toolchain, none for an excluded translation or one with no dependency, a
missing one, and dependencies that do not resolve;
`test_translation_build` the four kinds of channel, cargo's calls, the library
where the runner looks, each outcome from two temporary directories, one
reached by a symbolic link, and nothing left behind; `test_translation_locks`
the committed locks, as many a translator as the table below has with
dependencies. Of the runs, with libraries that are the test's own text:
`test_translation_run` has a translation that passes, fails, crashes, times
out, varies, fails in two ways, lacks the function, does not build, is
excluded and has no vector, with each one's row, message and number of runs;
`test_translation_explain` the comparison for each shape of published result,
each thing unexplained, `--check`, what is refused, and the malformed entries
and `failures`; `test_translation_results` the committed results against
themselves, the causes, the docs, the two pinned commits and
`lib-results.md`. Of the subset: `test_translation_subset` runs a fake one of
four in a checkout of six, with the crates given to cargo, the toolchains
installed and the rows printed; `--check` on the committed rows, on seven
changes to them, each row missing and no file, on a row gone outside the
subset, on an unexplained difference inside it and one outside, and on a C
build that fails; nothing written; and what is refused;
`test_translation_job` the workflow's job: its place, its Rust the script's,
the workflow's own still the one of `VERSIONS.md`, the install step the proofs
job's, the command, each cache's path the directory its fetch script makes,
and the fifteen's rows with what the choice asks for;
`test_translation_counts` the counts of README.md and `docs/semantics.md`
against the results file's.

The C build passes all 957 vectors not marked `has_ub` under the runners, at
the pinned commit, 2026-12-20; the 46 marked are not run, and
`008_long_run_lib` has none. Test case by test case these are the counts of
`bench/battery01/lib-results.md`, whose drivers compare exactly.

At the pinned commit, 17 translators with all 80 library test cases each,
1,360 translations:

| translator | no copied C | dependencies | no Cargo.toml | published passes |
|---|---|---|---|---|
| c2rust | 0 | 80 | 0 | 80 |
| c2saferrust | 80 | 80 | 0 | 61 |
| claude | 0 | 80 | 0 | 80 |
| claude-combined | 0 | 80 | 0 | 80 |
| claude-cross-prompt | 0 | 2 | 0 | 2 |
| claude-minimal | 0 | 0 | 0 | 67 |
| claude-no-features | 0 | 19 | 0 | 80 |
| claude-no-iter | 0 | 18 | 0 | 80 |
| claude-no-subtask | 0 | 19 | 0 | 80 |
| codex-gpt54 | 0 | 10 | 0 | 80 |
| codex-gpt55 | 0 | 3 | 0 | 80 |
| gemini-3.1-pro-preview | 0 | 2 | 1 | 74 |
| gpt-5.4 | 0 | 1 | 0 | 70 |
| kimi | 0 | 1 | 1 | 60 |
| kiro | 0 | 78 | 0 | 80 |
| laertes | 0 | 80 | 0 | 77 |
| smartc2rust | 80 | 0 | 0 | 0 |
| all | 160 | 553 | 2 | 1,131 |

None is excluded: the 1,200 copies differ from the battery only in comments,
the 42 synthetic ones of each translator by an older license notice. None
has a toolchain file. The published passes agree with each set's
`summary.json`, test case by test case.

The builds, the same lines from two runs of the whole, 2026-12-20:

| translator | built | excluded | build failed |
|---|---|---|---|
| c2rust | 60 | 0 | 20 |
| c2saferrust | 60 | 0 | 20 |
| claude | 80 | 0 | 0 |
| claude-combined | 80 | 0 | 0 |
| claude-cross-prompt | 0 | 0 | 80 |
| claude-minimal | 80 | 0 | 0 |
| claude-no-features | 80 | 0 | 0 |
| claude-no-iter | 80 | 0 | 0 |
| claude-no-subtask | 80 | 0 | 0 |
| codex-gpt54 | 80 | 0 | 0 |
| codex-gpt55 | 80 | 0 | 0 |
| gemini-3.1-pro-preview | 76 | 0 | 4 |
| gpt-5.4 | 77 | 0 | 3 |
| kimi | 70 | 0 | 10 |
| kiro | 80 | 0 | 0 |
| laertes | 60 | 0 | 20 |
| smartc2rust | 0 | 0 | 80 |
| all | 1,123 | 0 | 237 |

The 237 failures by cause:

- 60, the toolchain: `#![feature]` on a stable compiler (E0554), 20 of each of
  c2rust, c2saferrust and laertes. 54 of them are published passes, so a
  plain stable compiler did not build those.
- 80, no library: each crate of claude-cross-prompt builds, as a program or an
  `rlib`. Two are published passes.
- 80, the translator's own statement: smartc2rust's crates hold a
  `compile_error!` that says there is no translation.
- 15, the code: errors of type, borrowing, names and formats, 9 of them
  in kimi's crates, 3 each in gemini-3.1-pro-preview's and gpt-5.4's.
- 2, no `Cargo.toml`.

None is of a dependency, a missing tool or library, the network or a limit.
The 98 builds published as failed all fail here, and the other 139 failures
here are 57 of the toolchain's, the 80 with no library and the two with no
`Cargo.toml`.

How the results were made, from the checkout's `result.json` files and, at
the same commit, the README and each set's `test.log`; the scripts that
built and judged the translations are not in the repository:

- Each crate was built with `cargo build --release`, and each test case's
  runner, on cando2, in release too. A vector ran as `<runner> lib -c
  <vector>.json`, the translation loaded from the crate's
  `target/release/lib<name>.so`.
- `result.json` is of a program. A failed one has `error`, `build failed` or
  `test failed`. Of the 131 whose test failed, 51 list in `failures` each
  failing vector by name with the reason, and 80 have the one entry
  `unknown`, the two with no `Cargo.toml` among them. `vectors_failed` is
  the list's length, and 1 for the 98 failed builds, so it is no count of
  vectors for either. A passing vector is named only in `test.log`.
- `008_long_run_lib`, with no vector, is a published pass wherever it built,
  so its result says nothing of what it computes. Two translators' did not
  build.
- No file records the toolchain or a time limit. One set's log has a path of
  the toolchain 1.94.0; another translator's have a compiler's source path
  with its commit, `18d13b5332916ffca8eadb9106d54b5b434e9978`, and no
  version. 60 crates, 20 of each of c2rust, c2saferrust and laertes, have
  `#![feature(raw_ref_op)]`, which a stable compiler refuses, so they were
  not built with a plain stable one.
- One translator's crates are programs and not libraries, and another's an
  `rlib` with a program. Neither gives a library to load: the first passes
  only the two test cases with no vector that is run, and the second's 80 all
  failed to build.

The runs, 2026-12-20: 1,079 translations pass, 44 fail, none varies and none
is excluded, beside the 237 not built. 1,295 results are the published ones
and 65 differ, by the causes in `docs/semantics.md`: 57 the toolchain (T1), 2
no library (T2), 5 an exact comparison in the published runs (T3) and 1 an
argument read from the stack (T4). How each was established:

- T1: the 60 crates with `#![feature(raw_ref_op)]` built and run once under
  `nightly-2026-08-05` by a script outside the repository. All 60 then give the
  published result, the 54 published passes among them, and the named vectors
  of the 3 fails that name any. Their recorded result stays the failure under
  1.94.1, and `_MOVING` stays empty. Amended 2026-12-24 (ADR 0046): they are
  built by `nightly-2026-01-18` now, the builds and runs of that day are in
  ADR 0046, and T1 explains nothing and is gone.
- T3: each function called on every vector and its `float` compared bit for
  bit; the vectors that differ are the ones each set's `test.log` fails. Then
  the 23 test cases with a fraction in a vector run by a copy of the runner
  that compares exactly: all 327 of their translations that build give the
  published result, the 5 among them.
- T4: the function called with each kind of value in the place it reads its
  seventh argument from, and the runner and the crate built by the nightly.

## Consequences

The runner passes a function that ends the process with exit status 0,
whatever state it leaves: it has no state to compare then, and compares the
output alone (run here, with a wrong state). No C library does so, as the
drivers see each one's state, but a translation could, and a pass of one
would hide it.

The 54 published passes that a stable compiler refuses cannot be reproduced
under the rule above. `--locked` still needs the network for a package cargo
has not cached, and a failed download would be recorded as that build's
failure, with cargo's message: none was, and a later run that differs shows
it. A published result can be compared vector by vector only for the 51 that
name them; for the rest it is a pass or a fail of the program.

The harness that gives the translations other inputs than the public vectors
starts from here. It must not take one run's outcome as the translation's: a
crate that reads memory it should not gives one failure one time and another
the next, and an ABI mismatch such as T4's may pass by chance. It must compare
floating results exactly beside the tolerance, which here hides the last bits
of 5 translations. It has no library for the 237 that do not build, 60 of
which a nightly toolchain would mostly build, a choice it has to make. And a
failing vector is only the runner's verdict: whether the C is defined on that
input is for the semantics to say. No step changes and the semantics version
stays 26.

## Alternatives considered

Reading `translated/` alone, which for one translator has no published
result and for another is not what its published result is of. Comparing the
copied C byte for byte, which would exclude every synthetic translation for
its license notice, or by the front end's JSON, which it does not give
for every program. Comparing tokens, which would also take two lines
joined as the same where a directive ends at its line.

Every translation in CI, which would build 1,360 crates on each push to
repeat what changes only with the script, the locks or the pinned commits;
the full run is made here when one of those does, and its results committed,
as the baselines are. Fixing a translation that does not build, by an edit, a
feature gate removed or a nightly toolchain chosen for it: the result would be
of another program than the published one, and of 237 such choices (amended
2026-12-24, ADR 0046: the one rule there, a nightly for gates of stable
syntax, is no choice a crate). One lock
file for all, as a workspace's: cargo then picks one set of versions for 553
crates that no one built together, each would change with any other, and a
crate whose requirements conflict would keep the rest from resolving.

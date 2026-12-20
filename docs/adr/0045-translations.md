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
  goes on to the C build of all 80 test cases, below; with test cases named
  it runs the C build of those alone.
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
- **The work directory.** A test case's `test_case`, `runner` and
  `test_vectors`, and the corpus's `tools/cando2` and toolchain file, are
  copied to the same paths in a temporary directory, without the workspace's
  `Cargo.toml`, so each runner is a package by itself. Nothing is written in a
  checkout, as a fetch refuses one with a file added. The runners are built
  one after another in one target directory, which compiles what they share
  once, and each binary is moved out under its test case's name.
- **The C library.** The `.c` files of `test_case/src`, by the oracle's gcc
  and flags without `-Werror`, as ADR 0044's builds, with `-I` of `include`
  and `src` and `-shared -fPIC`, to `build-ninja/lib<library>.so` in the test
  case's directory, the name the runner gives or else the test case's. For a
  translation the runner looks in `translated_rust/target/release`, cargo's
  release profile.
- **A vector.** The runner is started for each one, `<runner> -l quiet -t
  <test case> -v <vector> lib`, and itself calls the function in a child
  process, so no crash and no static reaches another vector. It has no time
  limit unless told one; the limit is the oracle's 10 s, from outside. Its
  one line of JSON and exit status are read as pass (0), or with 1 as fail,
  with its message, or crash, with the signal's name. Anything else stops the
  command, naming the vector: 2 for no library, 3 no symbol, 4 its arguments,
  5 its own failure, and an empty report. It skips a vector marked `has_ub`
  and exits 0; none is given to it.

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
with its child; `test_runner_locks` the committed locks.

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

## Consequences

The runner passes a function that ends the process with exit status 0,
whatever state it leaves: it has no state to compare then, and compares the
output alone (run here, with a wrong state). No C library does so, as the
drivers see each one's state, but a translation could, and a pass of one
would hide it.

Building and running the translations takes the records from here. A crate
with `#![feature]` and no toolchain file needs a compiler the battery's own
pin does not give, which that change has to choose and record. 553
translations need pinned dependency versions, the repository ignoring
`Cargo.lock`. A published result can be compared vector by vector only for
the 51 that name them; for the rest it is a pass or a fail of the program. No step changes and the semantics version stays 26.

## Alternatives considered

Reading `translated/` alone, which for one translator has no published
result and for another is not what its published result is of. Comparing the
copied C byte for byte, which would exclude every synthetic translation for
its license notice, or by the front end's JSON, which it does not give
for every program. Comparing tokens, which would also take two lines
joined as the same where a directive ends at its line.

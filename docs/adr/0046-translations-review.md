# 0046 The translations' review: one lock for the runners, a nightly for stable gates

Status: accepted, 2026-12-24; changes 0045's locks, its work directory and
a translation's toolchain, and retires the cause T1

## Context

A review of ADR 0045's work found two things to change. The 80 runner lock
files, 110,320 lines, differed only in the line naming the runner's
package, and the 80 runner manifests only in `name`: the corpus's root
`Cargo.toml` makes them members of one workspace, which has one lock. Of
the 553 translation locks only 37 texts differ; 237 are the one text of
c2rust's, c2saferrust's and laertes' crates. And 57 translations did not
build only for `#![feature(raw_ref_op)]`, an attribute every stable
compiler refuses (E0554), though the syntax it names, `&raw const` and
`&raw mut`, is stable since Rust 1.82. The owner decided both, 2026-12-22.

## Decision

- **The runners' workspace.** `copy_cases` copies the corpus's
  `Cargo.toml` and `rust-toolchain.toml`, and every directory the
  workspace's `members` globs match there, all 80 runners and
  `tools/cando2`, whichever test cases are run; then the test cases' own
  `test_case` and `test_vectors`. So the workspace is the corpus's at
  every run, and its lock fits with `--locked`. The runners asked for are
  built by one `cargo build --release --locked -p <package>...` in the
  workspace, and each binary is moved out under its test case's name.
- **Its lock.** `bench/battery01/locks/runner.lock`, made from the
  committed lock of `001_helloworld_lib` by `cargo update --workspace
  --offline` under 1.94.1, which added the other 79 members and changed no
  version: its 152 registry packages are those of all 80 old files, which
  were the same in each, with their checksums, and its path packages the
  80 runners, `cando2` and `procspawn`. So the versions are still those of
  2026-12-20. `--lock` writes it when it is missing, by `cargo
  generate-lockfile` in the copied workspace, when a test case is named or
  none is.
- **A translation's lock.** `bench/battery01/locks/translations.json` maps
  each `<translator>/<test case>` with dependencies to a file name, and the
  file is `bench/battery01/locks/<name>.lock`, the name the first 16 hex
  digits of the text's sha256. A text is kept once, whichever translations
  have it, and a file there is never written again. The 553 entries name 37
  files, whose texts are the old files' unchanged. A translation the index
  does not name, or whose file is missing, has no lock: `--lock` makes it,
  and a build stops before any is built, as before. `--lock` writes the
  index after all of its resolutions, never from a thread.
- **The nightly.** A translation with no `rust-toolchain.toml` whose
  library root, `Cargo.toml`'s `[lib] path` or else `src/lib.rs`, has
  feature attributes, `#![feature(...)]` at a line's start, naming only
  gates of syntax 1.94.1 has, `_STABLE`, `raw_ref_op` alone, is built by
  `nightly-2026-01-18`, `_NIGHTLY`. A crate with any other gate stays on
  1.94.1, which refuses it, so no unstable feature is ever enabled; a
  toolchain file still wins. No crate is edited, and `RUSTC_BOOTSTRAP` is
  never set: the environment is still the five variables of 0045.
- **Which nightly.** The last nightly whose `rustc` is `1.94.0-nightly`:
  the channel manifests of 2026-01-12 to 2026-01-24 give `1.94.0-nightly`
  through 2026-01-18 (`fe98ddcfc 2026-01-17`) and `1.95.0-nightly` from
  2026-01-19, the day after which the first `1.94.0-beta.1` was published.
  Its commit is an ancestor of 1.94.1's, `e408947bf`, 59 commits before
  it, and both have LLVM 21.1.8. So the compiler is the one 1.94.1 came
  from, not one from the day of the translations' commit as T1's probe
  was. It is in `VERSIONS.md`, and the results' summary and table name the
  toolchain of each translation.
- **T1 retired.** Nothing differs by it any more, and an entry must explain
  a difference, so it is gone from `translation-causes.json`, and its
  paragraph in `docs/semantics.md` no longer leads with an id. T2 to T4
  keep their ids, which ADR 0045 and the results name.

## Grounds

The run, 2026-12-24, twice, the second by `--check` with no difference:
the 60 crates with the attribute, 20 of each of c2rust, c2saferrust and
laertes, are built by the nightly. All 60 give the published result: 54
published passes pass, c2saferrust's 3 published fails fail exactly the
named vectors, and laertes' 3 published build failures fail to build
(E0308). No other translation's row changed. Of the 1,360, 1,180 build,
1,133 pass, 47 fail and 180 do not build; 1,352 give the published result
and 8 differ, T2 2, T3 5 and T4 1. The subset holds 8 passes, 6 fails and
1 build failure; 13 give the published result and 2 differ, by T3.
c2rust's `023_struct_and_errno_lib`, in it, failed to build before the
change (E0554) and passes all 6 vectors after it.

`tests/test_oracle.py`: `test_cando_build` has one call of cargo, in the
copied workspace with its manifest, and the committed lock its input;
`test_runner_locks` the one committed lock, its packages and the old ones'
count; `test_translations_read` the gates read from the root at either
path, none from a comment, another file or a crate with no manifest, and a
malformed `[lib] path`; `test_translation_lock` the index, a text shared by
two translations kept once, a file there left as it is, and an entry or a
file missing; `test_translation_build` the nightly for a gated crate, its
installation, the lock the index names given to cargo, and `_channel` for
each kind of gate set; `test_translation_run` and `test_translation_subset`
the runners' calls; `test_translation_locks` every committed file named,
named by its sha256, of a text no other has, and the index's counts the
table of 0045; `test_translation_results` the 60 rows of the nightly, the
summary and `VERSIONS.md`.

## Consequences

The workflow's `translations` job builds c2rust's `023_struct_and_errno_lib`
by the nightly, which the script installs through `rustup` as it installs
any toolchain. A download is limited by `_INSTALL`, 3,600 s, and a cargo
call by `_LIMIT`, 1,200 s, since a download's time is the network's: the
nightly's took over 1,200 s on a slow link. `bash scripts/ci_local.sh
translations`, 2026-12-24, printed `PASS translations (5919 s)` and `CI
LOCAL PASS`; its subset step took 26 min, the nightly's download in it, and
printed `c2rust: 5 built` and `translations: 0 unexplained`. The harness
that runs the translations on other inputs has 57 more libraries to load. A
crate that names a gate of unstable syntax, or another gate beside
`raw_ref_op`, is still a build failure, recorded with its message.

## Alternatives considered

A list of the 57 by name: it would choose a toolchain by the result it
gives. `RUSTC_BOOTSTRAP=1` on 1.94.1, or the attribute removed: another
compiler mode or another program than the published one. The nightly of
the translations' commit, 2026-08-05: a 1.99 compiler, not 1.94.1's. One
lock a translator with exceptions: claude's 80 crates have 16 texts, so
duplicates would stay. A full sha256 as the name: 16 digits, checked
against the text by the tests, are enough for 37 files.

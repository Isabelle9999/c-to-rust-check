# 0038 Battery 01's executable vectors

Status: accepted, 2026-11-25; adds `crun --defined` and `--` to 0035's
program entry, and a runner, `bench/battery.py`, for Battery 01 of the
public test corpus

## Context

Battery 01 of the public test corpus holds 43 executable test cases, each
a C program built as `driver` with JSON vectors giving its `argv`, `stdin`
and expected exit code, stdout and stderr, 13 of the vectors marked
`has_ub`. Running them under the semantics checks it against programs
written by others for C to Rust migration, and its detection mode labels
the vectors marked undefined. Nothing ran them: `crun --report` always
turned detection mode on, so a vector not marked `has_ub` could not be
run in defined mode with a report, and a vector whose `argv` began with
one of `crun`'s options was read as that option. Nothing fetched the
corpus, read its vectors, compared their patterns or explained a vector
that fails.

## Decision

- **Fetch, never vendor.** `scripts/fetch_battery.sh` fetches the commit
  `37960ee08a7c644ee66e29855eca33903f702e67`, tag `v2` when pinned, by
  itself, not by the tag (ADR 0039), into
  `${XDG_CACHE_HOME:-$HOME/.cache}/lean-c-semantics/battery01-<commit>`:
  `git init`, `remote add origin`, `fetch --depth 1 --filter=blob:none
  origin <commit>`, a sparse checkout of `Public-Tests/B01_synthetic` and
  `checkout FETCH_HEAD`. It fails, removing the directory, unless the
  checkout's head is that commit, never
  overwrites a directory holding anything else, and prints the path. A
  cached checkout is taken only when `git status --porcelain
  --untracked-files=all --ignored` prints nothing, checked before its
  head, so an edited, added or ignored file in it is refused, left as it
  is.
  `VERSIONS.md` records the pin. No file of the corpus enters the repo;
  repo text calls it Battery 01 of the public test corpus, and its owner
  appears only in the fetch script's address and in THIRD_PARTY_NOTICES.
- **Test cases.** An executable test case is a directory under
  `Public-Tests/B01_synthetic` with `test_case/src/*.c`, a
  `test_vectors` directory and no `runner/src/main.rs`. The runner stops
  unless it finds 43 of them and 13 `has_ub` vectors; a test case whose
  only vector file is set aside (`76.json.bak`) gets one `no vectors` row.
- **crun.** `--defined` makes `--report` run in defined mode, a usage
  error with `--detect`, and `--` ends the options, so no vector's `argv`
  is read as one. A vector runs in 0035's program mode, `--outcome`, its
  exit code, stdout and stderr crun's own, its outcome, steps and trap
  read from the outcome file, `--detect` for detection mode. A directory holding neither `main.c` nor `prog.c` is its
  `.c` files in name order. The runner builds crun once by `lake build
  crun` and runs it from the repo root, its src directory as the program.
  The front end gets `-I <src>` (`crun -I`, ADR 0039), as the record
  builds a test case with `-I` its source directory, so a quote or
  `<name>` include of a header there is found as the native builds find
  it.
- **Vectors.** Any key outside `argv`, `stdin`, `env`, `rc`, `stdout`,
  `stderr`, `has_ub` and `note` stops the runner. `argv` defaults to `[]`,
  `stdin` to `""`, `rc` to 0; an absent stdout or stderr is not compared.
  A pattern is `{pattern}` or `{pattern, is_regex}`, `is_regex` false when
  absent; anything else stops the runner. A non-empty `env` makes the
  vector `unsupported (env)`. A `has_ub` key, `false` too, marks the
  vector, which runs in detection mode with the trap, J.2 entry and
  location in the UB report, beside the `has_ub` value when it is a
  string, the corpus's description of the undefined behavior, and the
  `note`; every other vector runs in defined mode, and when it exits, in
  detection mode too, a trap there going in the UB report with
  `(not marked)` as its `has_ub` text and a count, `unmarked UB`, in the
  summary, its outcome still the defined-mode run's.
- **Patterns.** An exact pattern is compared as bytes with its UTF-8; a
  regex is translated for `re.search` over the output decoded as UTF-8
  with replacement: `$` outside a class becomes `\Z`, since the corpus's
  regex engine reads `$` as the end of the text only; literal characters,
  `^`, `.`, `*`, classes with ranges, negation and escapes, `\n`, `\t`,
  `\r`, `\d`, `\D` and the escape of any other ASCII character neither
  letter nor digit, which is that character, are allowed. `\<` and `\>`,
  word boundaries there, `\s`, `\S`, `\w` and `\W`, whose sets there are
  not Python's (ADR 0039), a `[` inside a class, `&&`, `--` or `~~` in
  one, and anything else stop the runner, naming the vector and the
  pattern, when the vectors load.
- **Outcomes.** pass, fail, rejected, unsupported (env), trapped, out of
  fuel, resource (memory) and has_ub, a `has_ub` vector of a rejected or
  unsupported test case keeping that outcome; a stuck run stops the
  runner. A rejection's reason is the last line of the outcome file's `message`,
  the diagnostic crun prints on stderr for a function run, its location
  stripped, found on the first vector that runs and given to the rest;
  one not starting `Reject`, `TypeError` or `ValidationError`, a
  front-end crash or crun's own error, stops the runner naming the
  vector and `not a rejection` (ADR 0039).
  Locations are relative to the src directory, rows sorted by test case
  and vector file. The fuel is 10,000,000 steps a vector, each vector's
  steps in the results. Two pass fractions: passing vectors not marked
  `has_ub` over all of those, and those of the test cases neither
  rejected nor unsupported over all of theirs; then, added by ADR 0039,
  the test cases neither rejected nor unsupported whose every vector not
  marked `has_ub` passes, over those with such a vector. The exit code compared is `status & 255`
  against the vector's `rc`, `rc` itself unmasked, so a vector expecting
  256 or -1 fails on any exit.
- **Rejection reasons.** A typedef whose type the front end rejects keeps
  that cause after its name, `RejectUnsupported(typedef to non-scalar:
  house_t: RejectFloat)`, and an array length whose names other than
  enumeration constants are all under a `sizeof e` is
  `RejectUnsupported(sizeof e in an array length)`, not `RejectVLA`: it
  is constant (6.6p6), unless its operand has a variable length array
  type (6.5.3.4p2), and only `sizeof e`'s value is not yet read there. An
  operand whose own type is an array whose length, or an element
  array's, names anything but an enumeration constant has such a type,
  and its length is `RejectVLA` (ADR 0039).
- **Explanations.** Every vector not marked `has_ub` that fails, traps or
  runs out of fuel also runs under plain gcc and clang builds: the test
  case's `.c` files in name order, built once a test case by
  `_compile_one` with `_BASE_FLAGS` without `-Werror` and with
  `-I <src>`, each as `driver` in its own directory, run by
  `_run_program` with the vector's `argv` and `stdin`. `-Werror` is the
  repo's rule for the programs it writes or adapts; the corpus's programs
  cannot be edited, and a warning changes no generated code. Its kind is
  `compilers` when the semantics exited and both builds give its exit
  code, stdout and stderr byte for byte, otherwise `divergence`. A build
  that fails or a run that times out gives no kind, so nothing explains
  that vector. `bench/battery01/causes.json` maps
  `<test case>/<vector file>` to `{kind, cause}`, a divergence also an
  `id`, `D1`, `D2` and so on, named in the docs/semantics.md subsection
  with its cause, its C clause and what a fix would take. A vector with no
  entry, an entry of another kind or an id the subsection does not name is
  unexplained, and so is an entry for a vector that passes, is rejected
  or does not exist, each in a table of its own. Divergences are recorded,
  not fixed, here.
- **Results.** One Markdown file, `bench/battery01/results.md`, with no
  JSON twin. `python3 bench/battery.py` regenerates it and exits 1 when a
  vector is unexplained; `--check` regenerates it in memory and exits 1,
  printing a unified diff, when it differs from the committed file or a
  vector is unexplained. It is the command of the CI job the decision
  asks for, which this change did not add; a later change added it as
  the `battery` job (see Consequences).

## Grounds

`tests/test_oracle.py`, each test a function over a fake corpus in
`tmp_path` except the last:
`test_crun_defined_report` checks `--defined` with `--report`, the
default detection mode, `--` before an `argv` of `--fuel`, the usage
error and a directory of two units; `test_fetch_battery_refuses` a stray
directory and an empty repository left as they are;
`test_fetch_battery_dirty` a repository with an edited, an added and an
ignored file refused before its head is read and left as it is;
`test_battery_vectors`
the vector schema's defaults, an unknown key and `env`;
`test_battery_patterns` thirteen regexes as the corpus's engine reads
them and seventeen refused, the four classes among them since ADR 0039; `test_battery_outcomes` every outcome, the
locations, the UB report's columns, the counts and both fractions, and an
`atoi` out of range in a vector not marked, a pass in the UB report;
`test_battery_rc` exits 0, 255 and `exit(256)` against vectors expecting
0, 255, 256 and -1;
`test_battery_explain` a failing vector the builds agree with as
`compilers`, a trapping one as `divergence` with its id in the docs text
and unexplained without it, a missing entry, a `compilers` entry for a
divergence, entries for a passing, a rejected and a missing vector, a test
case only warning built and one failing to build explaining nothing, an
exact pattern with no `is_regex`, and `--check` exiting 0 on an unchanged
file, 1 after one byte changes and 1 with an unexplained vector;
`test_battery_results`, offline over the committed files, the last line
`unexplained: 0`, the summary's counts against the vector table, the
commit against the fetch script's, every `causes.json` key against its
row and the docs, and README.md's two fractions.

At the pinned commit, `bench/battery01/results.md`: 43 test cases, 221
vectors, 13 marked `has_ub`; 139 pass, 70 rejected, 12 `has_ub`, one test
case with no vectors, and none failing, trapping or out of fuel, so no
vector needs an explanation and `causes.json` is empty: 139/208 (66.8%)
of the vectors not marked `has_ub` pass, and 139/139 (100.0%) of those
of accepted test cases; all 27 accepted test cases with such a vector
pass every one, 27/27 (100.0%), the line ADR 0039 adds. The rejections are floating types (`RejectFloat`,
`math.h`, and two typedefs of a struct or union with a `double` member,
each `RejectFloat` after the typedef's name), `RejectVLA`, `sizeof e` in
an array length, `alloca.h`, `iso646.h` and `fread`.
`031_disjoint_arrays`'s `int out[len]` is a variable length array
(6.7.6.2p4); `037_cast_to_char_ptr_int_no_strict_aliasing`'s
`char raw[sizeof(x)]` is not, `sizeof(x)` being an integer constant
expression (6.6p6), but `sizeof e` is not yet read as one, a gap left for
a later item. The UB report gives a trap for each of the twelve `has_ub`
vectors that run, beside its `has_ub` text, and for one vector not
marked, `009_stack_buffer_overflow`'s `test08_overflow_int1.json`, whose
`atoi` of 9000000000 traps `convRange` (7.22.1p1, J.2 119).

## Consequences

The 80 library test cases, whose vectors drive a harness in another
language over each library's functions, go with the plan's function-level
harness, which generates a C caller per harness. No library function
lands here: a function a vector needs is a rejection reason in the
results (`fread` today) and a later item. The CI job came in a later
change: `scripts/ci_local.sh` and `.github/workflows/ci.yml` have a
`battery` job running `bash scripts/fetch_battery.sh && python3
bench/battery.py --check`, which fails when the regenerated results
differ from `bench/battery01/results.md` or a vector is unexplained, so a
change to the semantics that changes a vector's outcome fails CI. The
corpus checkout is cached by its pinned commit, in the fetch script's
cache directory locally and by `actions/cache` keyed on that commit in
the workflow. `test_battery_results` still checks the committed files
offline in the pytest job. No step changes and the semantics version
stays 21.

## Alternatives considered

The decision record's two: vendoring the 43 programs, which their MIT
license allows with the notice, but the vectors would then be a copy
that can drift from the tag, and the corpus's program-level programs
already cover the same idioms with the five-build oracle; and
interpreting the library harnesses, whose call bodies are arbitrary code
in another language (vector allocation, raw pointers, structs), so a
generic interpreter would be a front end for that language. A JSON twin
of the results: the runner counts the unexplained itself and the check
compares the regenerated text, so a twin would be a second copy to keep
in step.

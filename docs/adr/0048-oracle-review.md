# 0048 The migration oracle's review: inputs, defect keys, bytes as text, a smaller report

Status: accepted, 2026-12-27; changes 0047's inputs, policy kinds, defects'
keys and files, and withdraws 0046

## Context

An independent review of ADR 0047's work found seven things to change, and
the owner decided the open ones, 2026-12-22. Most programs got far fewer
than 1,000 distinct inputs: of 1,005 files, a state of one `int` got about
300, as the generator draws zero, small and edge values again and again, and
no public vector was an input. `kimi`'s `017_signed_length_confusion_lib`
fails its public vector at `data` = 99 and no seeded input came near. A
defect of the semantics was keyed by its field alone, so S2, a NaN's bits in
`to_barycentric_lib`'s `returns`, would have explained any difference there.
Translations that print U+FFFD where the C prints a byte that is not UTF-8
had no entry to name them. The tolerance was worded as a relative 1e-6,
which it is not. The `wrap-panic` kind excused a panic where any unsigned
arithmetic of the function had wrapped, and no entry used it. And the files
were large: a reproducer of 69,684 lines, one number a line, and test case
files of 4.8 MB, mostly lists of exact inputs.

## Decision

- **Inputs.** A test case's inputs are, in order, the input state of each
  public vector, named `vec_<file>`, the runner's zero state and its four
  patterns, then the seeded files, until it has `_COUNT`, 1,000, distinct
  inputs. The files are `draw_files`'s stream: its first thousand are 0047's
  files, byte for byte, and it goes on in the same parts, so the generator
  is still `_VERSION` 1. Where the runner's state has no more than 1,000
  states (`space`), the files are every state in turn (`every`). A vector
  whose state its bytes do not give, a name that is not a word, and fewer
  than 1,000 distinct inputs in `_DRAWS` times 1,000 files stop the command.
  The report's summary gives the version, the seed and the count, and each
  test case's file its state space.
- **Defects by field and kind.** `find_wrong` keys a difference of the state
  by the first field that differs, and one in a NaN's bits alone by every
  field whose bits differ, then `nan bits`, each as `_what` writes a path:
  `returns.y, nan bits`. An entry for a NaN's bits explains no other
  difference in the field.
- **Bytes as text.** The kind `bytes-text`: each stream of the
  translation is the C's bytes decoded as UTF-8 with each invalid sequence
  replaced by U+FFFD, as Rust's `String::from_utf8_lossy` does, and the
  outcome and the state are the C's. Python's `"replace"` handler replaces
  the same maximal subparts. Of an input's two environments, one not
  excused is the worse. Its entry, P2, goes into the policy file when the
  results are written again: the report's columns are the file's entries,
  and the committed results have none for it.
- **The tolerance** stays the runner's rule, now worded as it is: the
  difference, rounded to the field's type, at most 1e-6, or at most the
  type's machine epsilon times the larger magnitude, which is
  `approx::Relative::default().epsilon(1e-6)`.
- **No kind before it is needed.** `wrap-panic` and its evidence are gone:
  `Obs.wraps`, `wrapsE`, `noteWraps`, `crun`'s `wraps` key, the fixture
  `tests/locations/wraps.c` and its checks. `stepExprs` stays, as
  `stepFoot` uses it. The other kinds the code named only to refuse,
  `sentinel-err` and `null-panic`, are no longer named; any kind but the two
  is unknown. A kind is implemented when a project first needs one, with a
  condition tied to the place of the difference: for a wrap, the statement
  the panic is at, not any wrap in the function.
- **Smaller files.** `_dump` writes an array on one line, and an array of
  objects an object a line. A test case's file has no exact list, which is
  the rest of the inputs given; it has the classes most translations run
  have once, and a translation's own only where they differ, the first of
  those most have when two are as many; and each accepted, undefined or
  unjudged input on one line, with what the compiled C did.

## Grounds

Distinct inputs are what the oracle compares, so the count is of them, and a
vector is the input a translation was made for. Keeping the generator's
first thousand keeps the earlier inputs among the new ones. A key by field
alone was written for one cause; a key that says what differs makes a new
kind of difference unexplained, which stops the command until someone reads
it. The policy's kinds are the owner's; each has a condition the run checks,
and one with a condition wider than the difference it names excuses too
much. The report recomputes the exact inputs, so storing them told nothing.

## Consequences

The committed results are of the earlier inputs and are written again from
these, with P2 and with S2's defects under their new keys, in a change of
their own. The inputs made here for the 80 test cases are 1,000 distinct
each, but for the two that have one state. Of the five groups the review
named, the two of `003_string_slicing_lib` print U+FFFD for the C's 0x80,
and a run here with the entry accepted them by P2. The three of
`027_ctype_ascii_lib` are not: the C prints `tolower`'s byte 0xff, and the
translation prints U+00FF, the byte read as Latin-1, whose UTF-8 is c3 bf,
not U+FFFD. They stay divergences; another kind would need the owner.
Written again, 2026-12-28: 133,412 files gave 78,002 distinct inputs; P2
accepts the 90 inputs of `003_string_slicing_lib`'s two groups; S2's defects
are `returns.x, nan bits` and `returns.y, nan bits`; and `kimi`'s
`017_signed_length_confusion_lib` diverges on `vec_test05`.
`crun --report` and the outcome file no longer have `wraps`, and a run in
detection mode no longer looks at each step's expressions a second time.

## Alternatives considered

More files a test case with the old shares: the duplicates come from the
shares, so a one-`int` state would need some 3,500 files for 1,000 inputs
anyway, and a fixed count is either too few for it or many more than a
string needs. All the vectors after the seeded files: a vector whose state a
file had first would be named after the file. Keying a NaN difference by its
first field alone, as a group is: a second field's bits would then be
explained by the first's entry. Accepting any U+FFFD where the C's byte is
not UTF-8, line by line: the condition would not say how many. Keeping the
wrap note for later: its condition would still accept a panic anywhere in a
function that wrapped once.

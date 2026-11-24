#!/usr/bin/env bash
# Translation-validation harness: bash scripts/translation_validate.sh [name ...]
# For each corpus program, renders the golden JSON as identity (no elab) and
# as elaborated C, runs every baseline input through the oracle, and compares
# output byte-for-byte against the committed baseline transcript; a
# program-level program's render is its main.c, its inputs vectors.
# Exits nonzero if any comparison fails; divergences are REAL findings.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_DIR="$REPO/tests/golden"
BASELINE_DIR="$REPO/bench/baseline"
CORPUS_DIR="$REPO/bench/corpus"

# every program in bench/corpus, sorted by name, or only the ones named
mapfile -t PROGRAMS < <(find "$CORPUS_DIR" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)
if [ $# -gt 0 ]; then PROGRAMS=("$@"); fi

pass=0
fail=0

for name in "${PROGRAMS[@]}"; do
  golden="$GOLDEN_DIR/${name}.json"
  baseline="$BASELINE_DIR/${name}.txt"
  corpus_prog="$CORPUS_DIR/${name}/prog.c"
  # a program-level program: main.c, its inputs vectors
  is_main=0; [[ -f "$CORPUS_DIR/${name}/main.c" ]] && is_main=1
  header=""; [[ $is_main -eq 0 ]] && header=$(head -1 "$corpus_prog")

  for mode in identity elab; do
    progdir=$(mktemp -d)

    # Render prog.c: original header comment + rendered C body; a program's
    # main.c, the render alone
    if [[ $is_main -eq 1 ]]; then
      (cd "$REPO" && lake exe elabcheck "$golden" "$mode") > "$progdir/main.c"
    else
      { printf '%s\n' "$header"
        (cd "$REPO" && lake exe elabcheck "$golden" "$mode")
      } > "$progdir/prog.c"
    fi

    prog_ok=1
    while IFS=$'\t' read -r input expected || [[ -n "${input-}" ]]; do
      # Skip comment lines (e.g. "# seed=... count=N")
      [[ "${input:0:1}" == '#' ]] && continue

      # gcc only: clang -Werror rejects some renders for their shape, not
      # their meaning — -Wparentheses-equality on the renderer's own
      # "((a == b))" conditions (9 identity, 11 elaborated renders), and
      # -Wsometimes-uninitialized on the switch lowering's "k <= i" guards
      # (2 elaborated renders).
      # an elaborated render can leave a variable unused: one only sizeof
      # read, whose size the elaborator put in its place
      flags=""; [[ $mode == elab ]] && flags="-Wno-unused-variable"
      if [[ $is_main -eq 1 ]]; then
        # the input a vector's path from the repo root
        actual=$(bash "$REPO/oracle/run_native.sh" gcc "$flags" "$progdir" \
                      "$REPO/$input" 2>&1 || true)
      else
        printf '%s\n' "$input" > "$progdir/input.txt"
        actual=$(bash "$REPO/oracle/run_native.sh" gcc "$flags" "$progdir" \
                      "$progdir/input.txt" 2>&1 || true)
      fi

      if [[ "$actual" != "$expected" ]]; then
        printf 'FAIL: %s [%s] input=%s expected=%s got=%s\n' \
          "$name" "$mode" "$input" "$expected" "$actual"
        prog_ok=0
      fi
    done < "$baseline"

    if [[ $prog_ok -eq 1 ]]; then
      printf 'PASS: %s [%s]\n' "$name" "$mode"
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
    fi

    rm -rf "$progdir"
  done
done

printf '\nResults: %d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

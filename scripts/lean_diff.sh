#!/usr/bin/env bash
# Lean differential gate: compare Lean runner output against gcc baselines.
# Covers every program in bench/corpus.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_DIR="$REPO/tests/golden"
BASELINE_DIR="$REPO/bench/baseline"
FUEL="${LEAN_DIFF_FUEL:-100000}"

# every program in bench/corpus, sorted by name
mapfile -t PROGRAMS < <(find "$REPO/bench/corpus" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)

pass=0
fail=0

for name in "${PROGRAMS[@]}"; do
  golden="$GOLDEN_DIR/${name}.json"
  baseline="$BASELINE_DIR/${name}.txt"
  # a program-level program runs main on its vectors
  fn="$name"; [[ -f "$REPO/bench/corpus/${name}/main.c" ]] && fn=main

  lean_out=$(cd "$REPO" && lake exe lean_diff "$golden" "$baseline" "$fn" "$FUEL")
  expected=$(grep -v '^#' "$baseline" | awk -F'\t' '{print $2}')

  if [[ "$lean_out" == "$expected" ]]; then
    printf 'PASS: %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'FAIL: %s\n' "$name"
    diff <(echo "$expected") <(echo "$lean_out") | head -20 || true
    fail=$((fail + 1))
  fi
done

printf '\nResults: %d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

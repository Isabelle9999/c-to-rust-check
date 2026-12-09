#!/usr/bin/env bash
# Performance baseline: runs every corpus program through the Lean runner
# (via `lake exe crun --steps`) on its first committed DEFINED baseline
# input, a program-level program's main on its first DEFINED vector,
# recording steps executed and wall time per program plus a total.
# Not a CI gate; a committed reference for future performance work.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"

BASELINE_DIR="bench/baseline"
OUT="bench/perf-baseline.txt"

# every program in bench/corpus, sorted by name
mapfile -t PROGRAMS < <(find bench/corpus -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort)

lake build crun >/dev/null

{
  echo "# perf baseline"
  # no kernel or vendor strings
  echo "# machine: $(uname -sm), $(nproc) cores"
  echo "# lean: $(lean --version)"
  echo "# gcc: $(gcc -dumpfullversion)"
  echo "# clang: $(clang -dumpversion)"
  echo "# generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "# program  steps  wall_ms"
} > "$OUT"

STDIN_FILE=$(mktemp)
OUTCOME=$(mktemp)
trap 'rm -f "$STDIN_FILE" "$OUTCOME"' EXIT

total_ms=0
for name in "${PROGRAMS[@]}"; do
  input=$(grep -v '^#' "$BASELINE_DIR/${name}.txt" | head -1 | cut -f1)
  if [[ -f "bench/corpus/${name}/main.c" ]]; then
    # a program: main on the vector's argv, its stdin in a file
    python3 -c 'import json, sys; sys.stdout.write(json.load(open(sys.argv[1]))["stdin"])' \
      "$input" > "$STDIN_FILE"
    mapfile -d '' argv < <(python3 -c \
      'import json, sys; sys.stdout.write("".join(a + "\0" for a in json.load(open(sys.argv[1]))["argv"]))' \
      "$input")
    start=$EPOCHREALTIME
    : >"$OUTCOME"
    lake exe crun "bench/corpus/${name}" main --outcome "$OUTCOME" --stdin "$STDIN_FILE" "${argv[@]}" \
      >/dev/null 2>&1 || true
    end=$EPOCHREALTIME
    # the steps in main's outcome, apart from its own output
    err=$(cat "$OUTCOME")
    steps=$(printf '%s\n' "$err" | sed -n 's/^.*"steps":\([0-9][0-9]*\).*$/\1/p')
  else
    start=$EPOCHREALTIME
    err=$(lake exe crun "bench/corpus/${name}" "$name" --steps $input 2>&1 >/dev/null) || true
    end=$EPOCHREALTIME
    steps=$(printf '%s\n' "$err" | sed -n 's/^.*STEPS \([0-9][0-9]*\)$/\1/p' | tail -1)
  fi
  ms=$(awk -v s="$start" -v e="$end" 'BEGIN { printf "%.1f", (e - s) * 1000 }')
  total_ms=$(awk -v t="$total_ms" -v m="$ms" 'BEGIN { printf "%.1f", t + m }')
  if [[ -z "$steps" ]]; then
    steps="n/a (${err})"
  fi
  printf '%-20s %8s %10s\n' "$name" "$steps" "$ms" >> "$OUT"
  printf '%-20s steps=%-8s wall_ms=%s\n' "$name" "$steps" "$ms"
done

printf '%-20s %8s %10s\n' "TOTAL" "-" "$total_ms" >> "$OUT"
printf 'TOTAL wall_ms=%s\n' "$total_ms"
echo "written to $OUT"

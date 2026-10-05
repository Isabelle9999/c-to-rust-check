#!/usr/bin/env bash
# Performance baseline: runs every corpus program through the Lean runner
# (via `lake exe crun --steps`) on its first committed DEFINED baseline
# input, recording steps executed and wall time per program plus a total.
# Not a CI gate; a committed reference for future performance work.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"

BASELINE_DIR="bench/baseline"
OUT="bench/perf-baseline.txt"

PROGRAMS=(max2 clamp01 abs_i fact gcd min3 weekday sum_array bin_search accumulate pow2sum
          popcount32 next_pow2_32 clz32 ctz32 reverse_bits8 is_digit_c is_alpha_c fls32
          ffs32 ffs_linear u8_wrap_add u16_mul_wrap cast_narrow_chain enum_weekday_next
          sum_widen_long gcd_rec fact_rec const_scale mixed_width_promote hex_digit_value)

lake build crun >/dev/null

{
  echo "# perf baseline"
  echo "# machine: $(uname -srmo)"
  echo "# lean: $(lean --version)"
  echo "# gcc: $(gcc --version | head -1)"
  echo "# generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "# program  steps  wall_ms"
} > "$OUT"

total_ms=0
for name in "${PROGRAMS[@]}"; do
  input=$(grep -v '^#' "$BASELINE_DIR/${name}.txt" | head -1 | cut -f1)
  start=$EPOCHREALTIME
  err=$(lake exe crun "bench/corpus/${name}/prog.c" "$name" --steps $input 2>&1 >/dev/null) || true
  end=$EPOCHREALTIME
  steps=$(printf '%s\n' "$err" | sed -n 's/^STEPS //p')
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

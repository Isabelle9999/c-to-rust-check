#!/usr/bin/env bash
# Lean differential gate: compare Lean runner output against gcc baselines.
# Add program names to PROGRAMS when more corpus entries become runnable
# (currently: no loops, no calls, no arrays).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_DIR="$REPO/tests/golden"
BASELINE_DIR="$REPO/bench/baseline"
FUEL="${LEAN_DIFF_FUEL:-100000}"

# programs currently runnable by the Lean semantics
PROGRAMS=(max2 clamp01 abs_i fact gcd min3 weekday sum_array bin_search accumulate pow2sum
          popcount32 next_pow2_32 clz32 ctz32 reverse_bits8 is_digit_c is_alpha_c fls32
          ffs32 ffs_linear u8_wrap_add u16_mul_wrap cast_narrow_chain enum_weekday_next
          sum_widen_long gcd_rec fact_rec const_scale mixed_width_promote hex_digit_value
          conv_sites ternary_switch_conv operator_types)

pass=0
fail=0

for name in "${PROGRAMS[@]}"; do
  golden="$GOLDEN_DIR/${name}.json"
  baseline="$BASELINE_DIR/${name}.txt"

  lean_out=$(cd "$REPO" && lake exe lean_diff "$golden" "$baseline" "$name" "$FUEL")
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

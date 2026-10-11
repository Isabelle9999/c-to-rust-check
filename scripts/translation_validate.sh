#!/usr/bin/env bash
# Translation-validation harness.
# For each corpus program, renders the golden JSON as identity (no elab) and
# as elaborated C, runs every baseline input through the oracle, and compares
# output byte-for-byte against the committed baseline transcript.
# Exits nonzero if any comparison fails; divergences are REAL findings.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_DIR="$REPO/tests/golden"
BASELINE_DIR="$REPO/bench/baseline"
CORPUS_DIR="$REPO/bench/corpus"

PROGRAMS=(abs_i accumulate bin_search clamp01 fact gcd max2 min3 pow2sum sum_array weekday
          popcount32 next_pow2_32 clz32 ctz32 reverse_bits8 is_digit_c is_alpha_c fls32
          ffs32 ffs_linear u8_wrap_add u16_mul_wrap cast_narrow_chain enum_weekday_next
          sum_widen_long gcd_rec fact_rec const_scale mixed_width_promote hex_digit_value
          conv_sites ternary_switch_conv operator_types)

pass=0
fail=0

for name in "${PROGRAMS[@]}"; do
  golden="$GOLDEN_DIR/${name}.json"
  baseline="$BASELINE_DIR/${name}.txt"
  corpus_prog="$CORPUS_DIR/${name}/prog.c"
  header=$(head -1 "$corpus_prog")

  for mode in identity elab; do
    progdir=$(mktemp -d)

    # Render prog.c: original header comment + rendered C body
    { printf '%s\n' "$header"
      (cd "$REPO" && lake exe elabcheck "$golden" "$mode")
    } > "$progdir/prog.c"

    prog_ok=1
    while IFS=$'\t' read -r input expected || [[ -n "${input-}" ]]; do
      # Skip comment lines (e.g. "# seed=... count=N")
      [[ "${input:0:1}" == '#' ]] && continue

      printf '%s\n' "$input" > "$progdir/input.txt"
      actual=$(bash "$REPO/oracle/run_native.sh" gcc "" "$progdir" \
                    "$progdir/input.txt" 2>&1 || true)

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

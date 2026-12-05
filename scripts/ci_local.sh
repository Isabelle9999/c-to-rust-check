#!/usr/bin/env bash
# Runs the jobs of .github/workflows/ci.yml on this machine, in its order,
# each with the commands its steps run: bash scripts/ci_local.sh [job ...].
# Setup steps are this machine's own (checkout, Python with requirements.txt,
# Lean from lean-toolchain, lean-action's build and test as lake build and
# lake test). The pinned-toolchain job checks that gcc and clang are the
# pinned majors (VERSIONS.md) and that glibc is the upstream version
# bench/baseline/oracle-env.json records; its gates are lean-build's and
# translation-validation's, which run with those same compilers here.
# One line per job, its output in a log; exits nonzero if any job fails.
set -uo pipefail
cd "$(dirname "$0")/.."

lean-build() { lake build && lake test; }

no-sorry() { ! grep -rnE '\b(sorry|admit)\b' --include='*.lean' --exclude-dir=.lake .; }

python-lint() {
  ruff check frontend/ tests/ bench/ oracle/ &&
    ruff format --check frontend/ tests/ bench/ oracle/ &&
    pyright frontend/ tests/ bench/ oracle/
}

python-test() { pytest tests/ -v; }

oracle-smoke() {
  local out
  out=$(printf '3 5\n' | bash oracle/run_native.sh gcc "" bench/corpus/max2)
  [ "$out" = "5" ] || { echo "max2: expected 5, got $out"; return 1; }
  out=$(printf '5  2 4 6 8 10\n' | bash oracle/run_native.sh gcc "" bench/corpus/sum_array)
  [ "$out" = "30" ] || { echo "sum_array: expected 30, got $out"; return 1; }
  out=$(printf '3\n' | bash oracle/run_native.sh gcc "" bench/corpus/pow2sum)
  [ "$out" = "7" ] || { echo "pow2sum: expected 7, got $out"; return 1; }
}

# regenerate every baseline; a changed or new transcript is drift; the
# tree is put back afterwards
baseline-check() {
  clang --version
  echo 'int main(void){return 0;}' | clang -fsanitize=undefined,address -fno-sanitize-recover=all -x c -o /dev/null - ||
    return 1
  echo "ubsan+asan runtime: ok"
  echo 'int main(void){return 0;}' | clang -fsanitize=memory -fno-sanitize-recover=all -x c -o /dev/null - ||
    return 1
  echo "msan runtime: ok"
  [ -z "$(git status --porcelain -- bench/baseline)" ] || { echo "bench/baseline has uncommitted changes"; return 1; }
  python3 bench/gen_baselines.py || return 1
  local drift
  drift=$(git status --porcelain -- 'bench/baseline/*.txt')
  git checkout -q -- bench/baseline && git clean -qf -- bench/baseline
  [ -z "$drift" ] || { echo "baseline drift detected:"; echo "$drift"; return 1; }
}

translation-validation() { bash scripts/translation_validate.sh; }

lean-differential() { bash scripts/lean_diff.sh && bash tests/crun_test.sh; }

proofs() { (cd proofs && lake exe cache get && lake build) && cargo test --manifest-path proofs/rust/Cargo.toml; }

pinned-toolchain-gates() {
  gcc --version && clang --version && python3 --version &&
    gcc --version | head -1 | grep -q ' 15\.' && clang --version | head -1 | grep -q 'version 21\.' &&
    python3 bench/gen_baselines.py --check
}

# battery 01's vectors regenerated against the committed results; the corpus
# is fetched once, then read from fetch_battery.sh's cache by commit
battery() { bash scripts/fetch_battery.sh && python3 bench/battery.py --check; }

jobs=(lean-build no-sorry python-lint python-test oracle-smoke baseline-check
  translation-validation lean-differential pinned-toolchain-gates battery proofs)
if [ $# -gt 0 ]; then jobs=("$@"); fi
logs=$(mktemp -d)
fail=0
for j in "${jobs[@]}"; do
  start=$SECONDS
  if "$j" > "$logs/$j.log" 2>&1; then
    echo "PASS $j ($((SECONDS - start)) s)"
  else
    echo "FAIL $j ($((SECONDS - start)) s), last lines of $logs/$j.log:"
    tail -15 "$logs/$j.log" | sed 's/^/  /'
    fail=1
  fi
done
echo "logs: $logs"
if [ $fail -eq 0 ]; then echo "CI LOCAL PASS"; else echo "CI LOCAL FAIL"; exit 1; fi

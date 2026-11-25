#!/usr/bin/env bash
# Smoke test for the crun CLI: three corpus programs, then trapping and
# rejected programs, checking both stdout and exit code.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"

lake build crun >/dev/null

pass=0
fail=0

check() {
  local desc="$1" expected_out="$2" expected_code="$3"
  shift 3
  local actual_out actual_code
  actual_out=$(lake exe crun "$@" 2>&1) && actual_code=0 || actual_code=$?
  if [[ "$actual_out" == "$expected_out" && "$actual_code" == "$expected_code" ]]; then
    printf 'PASS: %s\n' "$desc"
    pass=$((pass + 1))
  else
    printf 'FAIL: %s\n  expected: out=%q code=%s\n  got:      out=%q code=%s\n' \
      "$desc" "$expected_out" "$expected_code" "$actual_out" "$actual_code"
    fail=$((fail + 1))
  fi
}

check "max2(3,5)"      "5"  "0" bench/corpus/max2/prog.c max2 3 5
check "gcd(12,8)"      "4"  "0" bench/corpus/gcd/prog.c gcd 12 8
check "popcount32(7)"  "3"  "0" bench/corpus/popcount32/prog.c popcount32 7
check "div_zero(0) traps" "div_zero.c:3:5: TRAP Trap.divByZero" "5" \
  tests/locations/div_zero.c f 0
check "y used outside its block" 'scope.c:3:3: ValidationError ValidationError.UnboundVar "y" "f"' "3" \
  tests/locations/scope.c f 3
check "comma's left operand type-checked" \
  'comma.c:4:7: TypeError TypeError.NotScalar (CType.ptr (CType.scalar { signed := true, rank := Rank.int_ } false) false)' "2" \
  tests/locations/comma.c f 3
check "and_or(0): || runs bump, && skips it" "1001" "0" tests/locations/and_or.c f 0
check "and_or(1): && runs bump, || skips it" "1112" "0" tests/locations/and_or.c f 1
check "member past the end of an array traps" "member_oob.c:6:9: TRAP Trap.oobDeref" "5" \
  tests/locations/member_oob.c f 1
check "a member of a returned struct is not an lvalue" \
  'member_rvalue.c:4:5: TypeError TypeError.NotLvalue (CExpr.member (CExpr.call "mk" [CExpr.var "a"]) "x" false)' "2" \
  tests/locations/member_rvalue.c f 1
check "a nested anonymous struct has its own layout" "4" "0" tests/locations/anon_nested.c f 1
check "a union result shows its first member" "{i = 7}" "0" tests/locations/union_result.c f 7
check "and_or(2): no bump runs"              "1111" "0" tests/locations/and_or.c f 2
check "and_or(3) traps below the comment" "and_or.c:12:15: TRAP Trap.divByZero" "5" \
  tests/locations/and_or.c f 3
check "--detect: signed overflow traps" "trap_classes.c:16:5: TRAP Trap.signedOverflow" "5" \
  tests/locations/trap_classes.c f --detect 16
check "without --detect it wraps" "-16" "0" tests/locations/trap_classes.c f 16
check "--detect: a misaligned pointer traps at its cast" "trap_classes.c:57:43: TRAP Trap.misaligned" "5" \
  tests/locations/trap_classes.c f --detect 22
check "without --detect it reads the bytes" "369098752" "0" tests/locations/trap_classes.c f 22
# the defined-mode value of this cast is an address, which the allocator's
# layout decides, so only the detection-mode check is pinned
check "--detect: an address too wide for its type traps at its cast" \
  "trap_classes.c:59:45: TRAP Trap.addrTruncated" "5" \
  tests/locations/trap_classes.c f --detect 24
check "--detect: an access through a type 6.5p7 refuses traps" \
  "trap_classes.c:60:55: TRAP Trap.aliasViolation" "5" \
  tests/locations/trap_classes.c f --detect 25
check "without --detect it reads the bytes" "25" "0" tests/locations/trap_classes.c f 25
check "--report: a defined run" '{"outcome":"defined","result":"5","steps":8}' "0" \
  bench/corpus/max2/prog.c max2 --report 3 5
check "--report: undefined, in detection mode" \
  '{"clauses":["6.5"],"j2":[36],"loc":"trap_classes.c:16:5","outcome":"undefined","steps":69,"trap":"signedOverflow"}' "5" \
  tests/locations/trap_classes.c f --report 16
check "--report: the step budget is a resource limit" \
  '{"limit":"fuel","loc":"trap_classes.c:26:9","outcome":"resource","steps":3}' "6" \
  tests/locations/trap_classes.c f --report --fuel 3 1
check "--report: the object size limit is a resource limit" \
  '{"limit":"memory","loc":"trap_classes.c:54:5","outcome":"resource","steps":75}' "8" \
  tests/locations/trap_classes.c f --report 19
check "--detect: a block the run leaves allocated is reported, not a trap" \
  "heap.c:94:24: leak: 4 bytes
11" "0" tests/locations/heap.c f --detect 10
check "without --detect no leak is reported" "11" "0" tests/locations/heap.c f 10
check "--report: the blocks a run left allocated" \
  '{"leaks":[{"bytes":4,"loc":"heap.c:94:24"}],"outcome":"defined","result":"11","steps":39}' "0" \
  tests/locations/heap.c f --report 10
check "a second free traps" "heap.c:101:59: TRAP Trap.doubleFree" "5" \
  tests/locations/heap.c f --detect 13
# upstream's trie_del leaks here
check "--detect: char_trie's fixed trie_del leaves no block allocated" "893202832" "0" \
  bench/corpus/char_trie/prog.c char_trie --detect -1 2147483647
# main: its stdout and stderr apart, its status & 255 crun's exit code
check "main: argv printed, exit(argc + 254) is 257, exit code 1" "./driver
a
bc
done" "1" tests/locations/entry.c main a bc
check "main: no arguments, exit(255)" "./driver
done" "255" tests/locations/entry.c main
out=$(lake exe crun tests/locations/entry.c main x 2>/dev/null) && code=0 || code=$?
if [[ "$out" == $'./driver\nx' && "$code" == "0" ]]; then
  printf 'PASS: %s\n' "main: stdout alone on stdout"
  pass=$((pass + 1))
else
  printf 'FAIL: %s\n  got: out=%q code=%s\n' "main: stdout alone on stdout" "$out" "$code"
  fail=$((fail + 1))
fi
check "--report: main's exit, its status, rc, stdout and stderr" \
  '{"outcome":"exit","rc":1,"status":257,"stderr":"done\n","stdout":"./driver\na\nbc\n","steps":30}' "1" \
  tests/locations/entry.c main --report a bc
check "--report: main's options end at its first argument" \
  '{"outcome":"exit","rc":2,"status":258,"stderr":"done\n","stdout":"./driver\nx\n--fuel\n9\n","steps":37}' "2" \
  tests/locations/entry.c main --report x --fuel 9

printf '\nResults: %d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

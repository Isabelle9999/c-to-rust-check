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
check "--report: where unsigned arithmetic wrapped, in the order it ran" \
  '{"outcome":"defined","result":"1","steps":125,"wraps":["wraps.c:150:9","wraps.c:10:5"]}' "0" \
  tests/locations/wraps.c f --report 35
check "--detect: no line for a wrap" "1" "0" tests/locations/wraps.c f --detect 35
check "--report --defined: no wraps" '{"outcome":"defined","result":"1","steps":125}' "0" \
  tests/locations/wraps.c f --report --defined 35
# main: its stdout, stderr and exit code the program's alone, byte for
# byte; the run's outcome in the --outcome file, the exit code its status
# & 255 only when it says exit
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
check_main() {
  local desc="$1" want_code="$2" want_outcome="$3"
  printf '%b' "$4" >"$T/want_out"
  printf '%b' "$5" >"$T/want_err"
  shift 5
  local code outcome
  rm -f "$T/outcome"
  lake exe crun "$1" main --outcome "$T/outcome" "${@:2}" >"$T/out" 2>"$T/err" && code=0 || code=$?
  outcome=$(cat "$T/outcome" 2>/dev/null || true)
  if cmp -s "$T/out" "$T/want_out" && cmp -s "$T/err" "$T/want_err" &&
      [[ "$code" == "$want_code" && "$outcome" == "$want_outcome" ]]; then
    printf 'PASS: %s\n' "$desc"
    pass=$((pass + 1))
  else
    printf 'FAIL: %s\n  expected: code=%s outcome=%s out=%q err=%q\n  got:      code=%s outcome=%s out=%q err=%q\n' \
      "$desc" "$want_code" "$want_outcome" "$(cat "$T/want_out")" "$(cat "$T/want_err")" \
      "$code" "$outcome" "$(cat "$T/out")" "$(cat "$T/err")"
    fail=$((fail + 1))
  fi
}
check_main "main: argv printed, exit(argc + 254) is 257, exit code 1" "1" \
  '{"outcome":"exit","rc":1,"status":257,"steps":30}' './driver\na\nbc\n' 'done\n' \
  tests/locations/entry.c a bc
check_main "main: no arguments, exit(255)" "255" \
  '{"outcome":"exit","rc":255,"status":255,"steps":16}' './driver\n' 'done\n' tests/locations/entry.c
check_main "main: exit(261) is exit code 5, an exit" "5" \
  '{"outcome":"exit","rc":5,"status":261,"steps":58}' './driver\na\nb\nc\nd\ne\nf\n' 'done\n' \
  tests/locations/entry.c a b c d e f
check_main "main: a trap exits 5 too, its outcome undefined and its stderr the program's alone" "5" \
  '{"clauses":["6.5.6"],"j2":[46],"loc":"main_mode.c:8:3","outcome":"undefined","steps":6,"trap":"ptrArithOOB"}' \
  '' 'so far\n' tests/locations/main_mode.c
check_main "main: an order note in the outcome, not on stderr" "0" \
  '{"order":[{"calls":["putchar","puts"],"loc":"main_mode.c:6:17"}],"outcome":"exit","rc":0,"status":0,"steps":9}' \
  'ab\n' '' tests/locations/main_mode.c x
check_main "main: a wrap in the outcome, not on stderr" "3" \
  '{"outcome":"exit","rc":3,"status":3,"steps":5,"wraps":["wraps.c:174:9"]}' \
  '' '' tests/locations/wraps.c --detect
check_main "main: its options end at its first argument" "2" \
  '{"outcome":"exit","rc":2,"status":258,"steps":37}' './driver\nx\n--fuel\n9\n' 'done\n' \
  tests/locations/entry.c x --fuel 9
check_main "main: a rejection before the run is its outcome, nothing on stdout or stderr" "3" \
  '{"message":"scope.c:3:3: ValidationError ValidationError.UnboundVar \"y\" \"f\"","outcome":"rejected"}' \
  '' '' tests/locations/scope.c
check "main: without --outcome nothing runs" "crun: main needs --outcome <file>" "1" \
  tests/locations/entry.c main a
check "main: --steps and --report are the outcome file's" \
  "crun: main writes its steps and report to --outcome" "1" \
  tests/locations/entry.c main --outcome /dev/null --steps a
check "--outcome is main's alone" "crun: --outcome is main's" "1" \
  bench/corpus/max2/prog.c max2 --outcome /dev/null 3 5

printf '\nResults: %d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

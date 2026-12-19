#!/usr/bin/env bash
# oracle/run_native.sh <compiler> <san-flags> <bench-dir> [<input-file>]
#
# Generates a C harness for bench-dir/prog.c, compiles it and the directory's
# other .c files with the pinned base flags plus any sanitizer flags, linked
# with -lm, and runs it printing one decimal line.
#
# A bench-dir holding main.c and no prog.c is a program: its fourth argument
# is a vector file, {"argv": [...], "stdin": "..."}. Every .c file in it,
# main.c first, is compiled to driver, with -lm, run as ./driver from its directory
# with the vector's argv and stdin, and the result printed as its baseline
# line gives it: rc=<status & 255>;out=<stdout>;err=<stderr>, escaped as
# bench/gen_baselines.py's _encode_result, whose runner it uses.
#
# <compiler>   required: compiler binary, e.g. gcc or clang
# <san-flags>  required: extra flags string (may be empty ""), e.g.
#              "-fsanitize=undefined,address -fno-sanitize-recover=all -g"
# <bench-dir>  required: directory containing prog.c, or main.c
# <input-file> optional: read input from file instead of stdin; "-" = stdin;
#              for a program, required: the vector file
#
# UBSAN_OPTIONS and ASAN_OPTIONS are exported for sanitizer builds (harmless
# for plain builds); ASAN_OPTIONS turns on the pointer-pair checks.
#
# Exit codes:
#   0  success (output already printed); for a program, it ran, whatever
#      its exit code
#   1  CompileError or RuntimeError (named message on stderr)
set -euo pipefail

if [ $# -lt 3 ] || [ $# -gt 4 ]; then
    echo "usage: run_native.sh <compiler> <san-flags> <bench-dir> [<input-file>]" >&2
    exit 1
fi

COMPILER="$1"
SAN_FLAGS="$2"
BENCH_DIR="$3"
PROG_C="$BENCH_DIR/prog.c"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# a program: main.c, run on a vector
if [ ! -f "$PROG_C" ] && [ -f "$BENCH_DIR/main.c" ]; then
    if [ $# -ne 4 ] || [ ! -f "$4" ]; then
        echo "RunNativeError: a program needs a vector file: $BENCH_DIR" >&2
        exit 1
    fi
    WORKDIR=$(mktemp -d)
    trap 'rm -rf "$WORKDIR"' EXIT
    read -ra san_arr <<< "$SAN_FLAGS"
    # main.c, then the other units, in name order
    mapfile -t units < <(find "$BENCH_DIR" -mindepth 1 -maxdepth 1 -type f -name '*.c' ! -name main.c | LC_ALL=C sort)
    if ! "$COMPILER" -std=c11 -Wall -Wextra -Werror -O0 "${san_arr[@]}" \
            -o "$WORKDIR/driver" "$BENCH_DIR/main.c" "${units[@]}" -lm; then
        echo "CompileError: failed to compile $BENCH_DIR" >&2
        exit 1
    fi
    python3 -c '
import json, sys
sys.path.insert(0, sys.argv[1])
from gen_baselines import _encode_result, _run_program
with open(sys.argv[3]) as f:
    v = json.load(f)
if "env" in v:
    sys.exit("RunNativeError: a vector with env is not supported")
rc, out, err, timed_out = _run_program(sys.argv[2], v["argv"], v["stdin"])
if timed_out:
    sys.exit("RuntimeError: driver timed out")
if rc < 0:
    sys.exit(f"RuntimeError: driver killed by signal {-rc}")
print(_encode_result(rc, out, err))
' "$SCRIPT_DIR/../bench" "$WORKDIR/driver" "$4"
    exit 0
fi

if [ ! -f "$PROG_C" ]; then
    echo "RunNativeError: no prog.c in $BENCH_DIR" >&2
    exit 1
fi

# redirect fd 0 from a real file path when one is given (not absent, not "-")
if [ $# -eq 4 ] && [ "$4" != "-" ]; then
    if [ ! -e "$4" ]; then
        echo "RunNativeError: input file not found: $4" >&2
        exit 1
    fi
    exec 0< "$4"
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

HARNESS="$WORKDIR/harness.c"
BINARY="$WORKDIR/prog"

python3 "$SCRIPT_DIR/gen_harness.py" "$PROG_C" "$WORKDIR" > "$HARNESS"

# split san-flags into an array (word-splitting is correct for these flags)
read -ra san_arr <<< "$SAN_FLAGS"

# the program's other units, in name order
mapfile -t units < <(find "$BENCH_DIR" -mindepth 1 -maxdepth 1 -type f -name '*.c' ! -name prog.c | LC_ALL=C sort)

if ! "$COMPILER" -std=c11 -Wall -Wextra -Werror -O0 "${san_arr[@]}" \
        -o "$BINARY" "$HARNESS" "${units[@]}" -lm; then
    echo "CompileError: failed to compile harness for $PROG_C" >&2
    exit 1
fi

export UBSAN_OPTIONS="report_error_type=1:print_summary=1"
export ASAN_OPTIONS="detect_invalid_pointer_pairs=2"

"$BINARY" || {
    status=$?
    echo "RuntimeError: binary exited with code $status" >&2
    exit "$status"
}

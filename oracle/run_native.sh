#!/usr/bin/env bash
# oracle/run_native.sh <bench-dir> [<input-file>]
#
# Generates a C harness for bench-dir/prog.c, compiles it with the pinned gcc
# invocation, and runs it with the input tuple read from stdin, printing one
# decimal line.
#
# Input source: stdin by default.  Pass a file path as the optional second
# argument to read from that file instead; pass "-" to force stdin explicitly.
# Only a real path argument (not absent, not "-") is stat-checked for existence.
#
# Exit codes:
#   0  success (output already printed)
#   1  CompileError or RuntimeError (named message on stderr)
set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: run_native.sh <bench-dir> [<input-file>]" >&2
    exit 1
fi

BENCH_DIR="$1"
PROG_C="$BENCH_DIR/prog.c"

if [ ! -f "$PROG_C" ]; then
    echo "RunNativeError: no prog.c in $BENCH_DIR" >&2
    exit 1
fi

# Redirect fd 0 from a real file path when one is given (not absent, not "-").
if [ $# -eq 2 ] && [ "$2" != "-" ]; then
    if [ ! -e "$2" ]; then
        echo "RunNativeError: input file not found: $2" >&2
        exit 1
    fi
    exec 0< "$2"
fi
# From here fd 0 is the input source, whether inherited stdin or the file.

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

HARNESS="$WORKDIR/harness.c"
BINARY="$WORKDIR/prog"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
python3 "$SCRIPT_DIR/gen_harness.py" "$PROG_C" "$WORKDIR" > "$HARNESS"

if ! gcc -std=c11 -Wall -Wextra -Werror -O0 -o "$BINARY" "$HARNESS"; then
    echo "CompileError: failed to compile harness for $PROG_C" >&2
    exit 1
fi

"$BINARY" || {
    status=$?
    echo "RuntimeError: binary exited with code $status" >&2
    exit "$status"
}

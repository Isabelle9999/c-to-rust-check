#!/usr/bin/env bash
# standalone runner for the evalExpr arithmetic differential test
# runs the full test suite; the arith-diff output is included in the report
# full 12×12 matrix (all 144 type pairs): LEAN_FULL_MATRIX=1 bash tests/arith_diff.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
(cd "$REPO" && lake test)

#!/usr/bin/env bash
# standalone runner for the evalExpr arithmetic differential test
# runs the full test suite; the arith-diff output is included in the report
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
(cd "$REPO" && lake test)

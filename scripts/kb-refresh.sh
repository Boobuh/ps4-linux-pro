#!/usr/bin/env bash
# Refresh code graph, then merge local markdown headings + rebuild FTS.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
cd "$REPO"
if command -v graphify >/dev/null 2>&1; then
  graphify update . >/dev/null
fi
python3 "$REPO/scripts/kb-index.py"

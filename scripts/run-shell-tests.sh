#!/usr/bin/env bash
# Run shell unit tests: bats suite + existing regression scripts.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$PATH"

if ! command -v bats >/dev/null 2>&1; then
  bash "$REPO/scripts/macos-install-shell-linters.sh"
  export PATH="$REPO/tools/bin:$PATH"
fi
command -v bats >/dev/null 2>&1 || { echo "FAIL: bats missing"; exit 1; }

fail=0
echo "=== bats test/shell ==="
if ! bats "$REPO/test/shell"; then
  fail=1
fi

echo "=== python unit tests (test/python) ==="
if ! python3 -m unittest discover -s "$REPO/test/python" -t "$REPO/test/python"; then
  fail=1
fi

for t in "$REPO"/scripts/test-*.sh; do
  [[ -f "$t" ]] || continue
  echo "=== $(basename "$t") ==="
  if ! bash "$t"; then
    echo "FAIL $(basename "$t")"
    fail=1
  fi
done

if ((fail)); then
  echo "FAILED shell tests"
  exit 1
fi
echo "OK shell tests"

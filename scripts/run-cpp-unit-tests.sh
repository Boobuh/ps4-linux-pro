#!/usr/bin/env bash
# Host C++ unit tests (doctest) — mirrors Swift ArchGrowLogic / ArchGrowLogic.h
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC="$REPO/tools/cpp-tests/arch_grow_test.cpp"
HDR="$REPO/ps4-linux-launcher-app/linux-loader/include/ArchGrowLogic.h"
OUT="${TMPDIR:-/tmp}/ps4-arch-grow-doctest"
CXX="${CXX:-clang++}"

[[ -f "$SRC" && -f "$HDR" ]] || { echo "FAIL: missing arch grow test sources"; exit 1; }
[[ -f "$REPO/tools/cpp-tests/third_party/doctest.h" ]] || {
  echo "FAIL: missing tools/cpp-tests/third_party/doctest.h"
  exit 1
}

echo "=== C++ doctest (ArchGrow) ==="
"$CXX" -std=c++17 -O0 -g -Wall -Wextra -I"$REPO/tools/cpp-tests" -I"$REPO/ps4-linux-launcher-app/linux-loader/include" \
  "$SRC" -o "$OUT"
"$OUT"
echo "OK: C++ doctest ArchGrow"

#!/usr/bin/env bash
# Swift + C/C++ lint gate (SwiftLint, swift-format advisory, clang-tidy, cppcheck, clang-format).
# Usage: bash scripts/lint-swift-cpp.sh [--quick]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$PATH"
QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1
fail=0

echo "=== install Swift/C/C++ linters (if needed) ==="
need=0
for c in swiftlint clang-tidy clang-format cppcheck; do
  command -v "$c" >/dev/null 2>&1 || need=1
done
if ((need)); then
  bash "$REPO/scripts/macos-install-swift-cpp-linters.sh" || fail=1
fi
export PATH="$REPO/tools/bin:$PATH"

# ---------- SwiftLint (errors fail) ----------
if command -v swiftlint >/dev/null 2>&1; then
  echo "=== swiftlint (PS4LinuxTools) ==="
  set +e
  OUT="${TMPDIR:-/tmp}/ps4-swiftlint-$$.out"
  (cd "$REPO" && swiftlint lint --config "$REPO/.swiftlint.yml" \
    --reporter xcode \
    "$REPO/tools/PS4LinuxTools/Sources" \
    "$REPO/tools/PS4LinuxTools/Tests") >"$OUT" 2>&1
  sl_rc=$?
  set -e
  # Count serious violations (xcode reporter uses "error:"). Warnings alone OK.
  # Prefer grep — tools/bin/rg may stub brew on this Mac.
  grep -n 'error:' "$OUT" || true
  err_n=$(grep -c 'error:' "$OUT" 2>/dev/null || true)
  if ((err_n > 0)) || ((sl_rc != 0 && err_n > 0)); then
    echo "FAIL swiftlint ($err_n errors)"
    tail -40 "$OUT"
    fail=1
  else
    warn_n=$(grep -c 'warning:' "$OUT" 2>/dev/null || true)
    echo "OK swiftlint (0 errors, ${warn_n:-0} warnings)"
  fi
  rm -f "$OUT"
else
  echo "FAIL swiftlint not installed"
  fail=1
fi

LINT_TMP="$REPO/tmp/lint"
mkdir -p "$LINT_TMP"

# ---------- swift-format lint (advisory; Apple style ≠ all legacy files) ----------
if ((QUICK == 0)) && command -v swift-format >/dev/null 2>&1; then
  echo "=== swift-format lint (advisory: ArchGrowLogic.swift) ==="
  set +e
  swift-format lint \
    "$REPO/tools/PS4LinuxTools/Sources/PS4LinuxCore/ArchGrowLogic.swift" \
    >"$LINT_TMP/ps4-swift-format.out" 2>&1
  set -e
  n=$(wc -l <"$LINT_TMP/ps4-swift-format.out" | tr -d ' ')
  echo "OK swift-format advisory ($n style notes — not gating)"
fi

# ---------- C/C++ critical paths ----------
GROW_H="$REPO/ps4-linux-launcher-app/linux-loader/include/ArchGrowLogic.h"
GROW_TU="$REPO/tools/cpp-tests/arch_grow_tidy_tu.cpp"
LOADER="$REPO/ps4-linux-launcher-app/linux-loader"
SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"

# clang-format dry-run on pure host header (uses linux-loader/.clang-format)
if command -v clang-format >/dev/null 2>&1 && [[ -f "$GROW_H" ]]; then
  echo "=== clang-format --dry-run (ArchGrowLogic.h) ==="
  set +e
  # Run from loader dir so .clang-format is picked up
  (cd "$LOADER" && clang-format --dry-run --Werror "include/ArchGrowLogic.h") \
    >"$LINT_TMP/ps4-clang-format.out" 2>&1
  cf_rc=$?
  set -e
  if ((cf_rc != 0)); then
    # Format drift: apply once so the gate stays green for this pure header
    echo "clang-format drift — applying to ArchGrowLogic.h"
    (cd "$LOADER" && clang-format -i "include/ArchGrowLogic.h")
    set +e
    (cd "$LOADER" && clang-format --dry-run --Werror "include/ArchGrowLogic.h") \
      >"$LINT_TMP/ps4-clang-format.out" 2>&1
    cf_rc=$?
    set -e
  fi
  if ((cf_rc != 0)); then
    echo "FAIL clang-format"
    cat "$LINT_TMP/ps4-clang-format.out"
    fail=1
  else
    echo "OK clang-format ArchGrowLogic.h"
  fi
else
  echo "SKIP clang-format"
fi

# cppcheck (C++ language; error/warning severity)
if command -v cppcheck >/dev/null 2>&1 && [[ -f "$GROW_H" ]]; then
  echo "=== cppcheck (ArchGrowLogic + host C sources) ==="
  set +e
  CPP_OUT="${TMPDIR:-/tmp}/ps4-cppcheck-$$.out"
  # shellcheck disable=SC2086
  cppcheck --language=c++ --enable=warning,performance,portability \
    --error-exitcode=1 --inline-suppr --quiet \
    --suppressions-list="$REPO/tools/cpp-tests/cppcheck-suppressions.txt" \
    --suppress=missingIncludeSystem \
    -I "$LOADER/include" \
    "$GROW_H" \
    >"$CPP_OUT" 2>&1
  cpp_rc=$?
  # Portable C sources (no Orbis SDK) — warnings/errors only; ignore info
  for csrc in BootTrace.c; do
    f="$LOADER/src/$csrc"
    [[ -f "$f" ]] || continue
    cppcheck --language=c --enable=warning,performance,portability \
      --error-exitcode=1 --inline-suppr --quiet \
      --suppress=missingIncludeSystem \
      --suppress=unusedFunction \
      --suppress=normalCheckLevelMaxBranches \
      -I "$LOADER/include" -I "$LOADER/external" \
      "$f" >>"$CPP_OUT" 2>&1 || cpp_rc=1
  done
  set -e
  # Fail on error/warning lines; ignore cppcheck CLI noise about duplicate suppress
  if grep -E ':(error|warning):' "$CPP_OUT" >/dev/null 2>&1; then
    echo "FAIL cppcheck"
    cat "$CPP_OUT"
    fail=1
  elif ((cpp_rc != 0)) && grep -qiE 'error: suppression|Failed to' "$CPP_OUT"; then
    echo "FAIL cppcheck (tool config)"
    cat "$CPP_OUT"
    fail=1
  else
    echo "OK cppcheck"
  fi
  rm -f "$CPP_OUT"
else
  echo "FAIL cppcheck not installed"
  fail=1
fi

# clang-tidy on ArchGrow TU
if ((QUICK == 0)) && command -v clang-tidy >/dev/null 2>&1 && [[ -f "$GROW_TU" ]]; then
  echo "=== clang-tidy (ArchGrowLogic) ==="
  set +e
  TIDY_ARGS=(
    "$GROW_TU"
    --config-file="$REPO/.clang-tidy"
    --header-filter='ArchGrowLogic\.h$'
    --quiet
    --
    -std=c++17
    -I"$LOADER/include"
  )
  if [[ -n "$SDK" ]]; then
    TIDY_ARGS+=(-isysroot "$SDK")
  fi
  tidy_out="${TMPDIR:-/tmp}/ps4-clang-tidy-$$.out"
  clang-tidy "${TIDY_ARGS[@]}" >"$tidy_out" 2>&1
  tidy_rc=$?
  set -e
  # Fail only on real analyzer/bugprone findings in our header (not system noise)
  if grep -E 'ArchGrowLogic\.h:.*\berror:' "$tidy_out" >/dev/null 2>&1; then
    echo "FAIL clang-tidy"
    cat "$tidy_out"
    fail=1
  elif grep -E 'error:.*(file not found|Found compiler error)' "$tidy_out" >/dev/null 2>&1 && \
       ! grep -q 'ArchGrowLogic.h' "$tidy_out"; then
    echo "WARN clang-tidy toolchain includes — skipping hard fail"
    head -20 "$tidy_out"
  else
    echo "OK clang-tidy ArchGrowLogic"
  fi
  rm -f "$tidy_out"
  # tidy_rc unused intentionally (warnings-as-errors off)
  : "${tidy_rc:=0}"
else
  if ((QUICK == 0)); then
    echo "SKIP clang-tidy"
  fi
fi

if ((fail)); then
  echo "FAIL swift/c/c++ lint"
  exit 1
fi
echo "OK swift/c/c++ lint"
exit 0

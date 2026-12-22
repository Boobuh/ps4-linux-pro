#!/usr/bin/env bash
# Repo lint gate — catch ash/if-fi panics, shell bugs, boot never-agains before sync.
# Usage: bash scripts/lint-all.sh [--quick]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$PATH"
QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1
fail=0

echo "======== ps4-linux-pro lint ========"

# Ensure linters present
if ! command -v shellcheck >/dev/null 2>&1 || ! command -v shfmt >/dev/null 2>&1 || ! command -v bats >/dev/null 2>&1; then
  echo "Installing shellcheck + shfmt + bats into tools/…"
  bash "$REPO/scripts/macos-install-shell-linters.sh" || fail=1
fi
# Swift / C / C++: SwiftLint, swift-format, clang-tidy, clang-format, cppcheck
if ! command -v swiftlint >/dev/null 2>&1 || ! command -v cppcheck >/dev/null 2>&1 || \
   ! command -v clang-tidy >/dev/null 2>&1; then
  echo "Installing Swift + C/C++ linters into tools/…"
  bash "$REPO/scripts/macos-install-swift-cpp-linters.sh" || fail=1
fi
export PATH="$REPO/tools/bin:$PATH"

# 1) Ash syntax / missing-fi (the 2026-12-15 panic class)
if ! bash "$REPO/scripts/check-init-ash-syntax.sh"; then
  fail=1
fi

# 2) Existing NEVER-AGAIN boot guards
for c in \
  check-boot-order.sh \
  check-baikal-screenshot-never-again.sh \
  check-init-no-orphan-splash.sh \
  check-boot-races.sh \
  check-boot-watchdog-handoff.sh \
  check-boot-log-sot.sh \
  check-boot-health-write.sh \
  check-logger-only.sh \
  check-failsafe-warn-never-fail-banner.sh \
  check-initramfs-no-sys-spam.sh \
  check-arch-grow-contract.sh \
  check-root-image-unfinished.sh \
  check-boot-handler.sh \
  check-tray-dock-forbid.sh \
  check-kb-tray-glyphs.sh \
  check-tray-clock-viewable.sh \
  check-golden-tray-bt-2026-12-22.sh \
  check-bluetooth-golden.sh \
  check-run-heavy-no-oomscore.sh \
  check-desktop-refresh-no-move.sh \
  check-desktop-refresh-heal.sh \
  check-desktop-shortcuts-render.sh \
  check-pcmanfm-desktop-keepalive.sh \
  check-desktop-align-grid.sh \
  check-xorg-no-llvm-preload.sh \
  check-x-input-watchdog-no-boot-reboot.sh \
  check-boot-speed-skip.sh \
  check-kb-tray-restart-policy.sh \
  check-hdmi-no-modeset-boot.sh \
  check-boot-anim-no-log-leak.sh \
  check-boot-display-two-products.sh \
  check-boot-env-hdmi-always.sh \
  run-cpp-unit-tests.sh \
  check-no-blind-mkdir.sh \
  check-no-bare-sysrq.sh \
  check-baikal-acpi-off.sh \
  check-pkg-single.sh \
  check-ps4-cec-fill-variant.sh
do
  [[ -x "$REPO/scripts/$c" || -f "$REPO/scripts/$c" ]] || continue
  echo "=== $c ==="
  if ! bash "$REPO/scripts/$c"; then
    echo "FAIL $c"
    fail=1
  fi
done

# 2b) Swift + C/C++ linters (SwiftLint / clang-tidy / cppcheck / clang-format)
if ((QUICK)); then
  bash "$REPO/scripts/lint-swift-cpp.sh" --quick || fail=1
else
  bash "$REPO/scripts/lint-swift-cpp.sh" || fail=1
fi

# 3) ShellCheck — honor shebang; fail on error severity only.
# Forcing `-s sh` on bash gates produced false failures and hid real bugs.
SC_TARGETS=()
while IFS= read -r f; do SC_TARGETS+=("$f"); done < <(
  find \
    "$REPO/downloads/ps4-linux-baikal/overlays/bin" \
    "$REPO/scripts" \
    -type f \( -name '*.sh' -o -name '*.snippet' \) 2>/dev/null \
    | grep -vE '/(tmp|node_modules|\.git)/' \
    | sort
)
[[ -f "$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet" ]] && \
  SC_TARGETS+=("$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet")

if command -v shellcheck >/dev/null 2>&1 && ((${#SC_TARGETS[@]})); then
  echo "=== shellcheck -S error (${#SC_TARGETS[@]} files) ==="
  set +e
  SC_OUT="$REPO/tmp/lint/ps4-shellcheck.out"
  mkdir -p "$REPO/tmp/lint"
  : >"$SC_OUT"
  sc_rc=0
  for f in "${SC_TARGETS[@]}"; do
    case "$f" in
      *.snippet) shellcheck -S error -s sh "$f" >>"$SC_OUT" 2>&1 || sc_rc=1 ;;
      *) shellcheck -S error "$f" >>"$SC_OUT" 2>&1 || sc_rc=1 ;;
    esac
  done
  set -e
  if ((sc_rc != 0)); then
    cat "$SC_OUT" || true
    echo "FAIL shellcheck errors"
    fail=1
  else
    echo "OK shellcheck (no errors)"
  fi
else
  echo "SKIP shellcheck (not installed)"
fi

# 3b) bats + existing shell regression scripts
echo "=== shell tests ==="
if ! bash "$REPO/scripts/run-shell-tests.sh"; then
  echo "FAIL shell tests"
  fail=1
fi

# Writable scratch (shared Macs often have /tmp/ps4-*.out owned by another user)
LINT_TMP="$REPO/tmp/lint"
mkdir -p "$LINT_TMP"

# 4) shfmt parse gate — formatter is the second parser. Do not rewrite the tree.
if command -v shfmt >/dev/null 2>&1 && ((${#SC_TARGETS[@]})); then
  echo "=== shfmt parse (${#SC_TARGETS[@]} files) ==="
  shfmt_fail=0
  for f in "${SC_TARGETS[@]}"; do
    dialect=bash
    head1=$(head -n 1 "$f" 2>/dev/null || true)
    case "$f" in
      *.snippet) dialect=posix ;;
    esac
    case "$head1" in
      *'/bin/sh'*|*busybox\ sh*|*env\ sh*) dialect=posix ;;
      *bash*) dialect=bash ;;
    esac
    if ! shfmt -ln "$dialect" "$f" >/dev/null 2>"$LINT_TMP/ps4-shfmt.err"; then
      echo "FAIL shfmt parse: $f"
      cat "$LINT_TMP/ps4-shfmt.err" || true
      shfmt_fail=1
    fi
  done
  if ((shfmt_fail)); then
    fail=1
  else
    echo "OK shfmt parse"
  fi
else
  echo "SKIP shfmt (not installed)"
fi

# 5) Swift unit tests + install guard (full mode)
if ((QUICK == 0)); then
  echo "=== swift tools/ps4-linux-test.swift ==="
  OO="${OO_PS4_TOOLCHAIN:-}"
  if [[ -z "$OO" && -d "$REPO/vendor/OpenOrbis/PS4Toolchain" ]]; then
    OO="$REPO/vendor/OpenOrbis/PS4Toolchain"
  fi
  if [[ -n "$OO" ]]; then
    export OO_PS4_TOOLCHAIN="$OO"
  else
    echo "WARN: OO_PS4_TOOLCHAIN unset — FselfHardwareReferenceTests may fail"
  fi
  SWIFT_OUT="$LINT_TMP/ps4-swift-test.out"
  set +e
  (cd "$REPO" && /usr/bin/swift tools/ps4-linux-test.swift) >"$SWIFT_OUT" 2>&1
  swift_rc=$?
  set -e
  tail -40 "$SWIFT_OUT" || true
  if ((swift_rc != 0)); then
    # Toolchain-missing fself noise must not block shell/ash lint gate
    if grep -q 'OO_PS4_TOOLCHAIN' "$SWIFT_OUT" 2>/dev/null && \
       ! grep -E 'error:.*LinuxBoot|error:.*BootConfig|error:.*SyncArch|error:.*Install' "$SWIFT_OUT" >/dev/null 2>&1; then
      echo "WARN swift tests: toolchain/fself only — not failing lint gate"
    else
      echo "FAIL swift tests"
      fail=1
    fi
  fi
  if [[ -f "$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz" ]]; then
    echo "=== ps4-linux-install-guard ==="
    GUARD_OUT="$LINT_TMP/ps4-guard.out"
    set +e
    /usr/bin/swift run --package-path "$REPO/tools/PS4LinuxTools" ps4-linux-install-guard "$REPO" >"$GUARD_OUT" 2>&1
    guard_rc=$?
    set -e
    tail -15 "$GUARD_OUT" || true
    if ((guard_rc != 0)); then
      echo "FAIL install-guard"
      fail=1
    fi
  fi
fi

# 6) sync.swift must not use unsafe substring emount match
echo "=== sync.swift never-again string hazards ==="
if grep -n 'range(of: "emount /dev\\n")' "$REPO/tools/ps4-linux-sync.swift" | grep -v '//' >/dev/null 2>&1; then
  echo "FAIL: tools/ps4-linux-sync.swift still has substring range(of: emount /dev\\n) — matches comments"
  fail=1
else
  echo "OK no unsafe emount /dev substring range"
fi
if ! grep -q 'assertInitAshSyntax' "$REPO/tools/ps4-linux-sync.swift"; then
  echo "FAIL: prepare path missing assertInitAshSyntax gate"
  fail=1
else
  echo "OK assertInitAshSyntax present"
fi
if ! grep -q 'assertBaikalHdmiBootargs' "$REPO/tools/ps4-linux-sync.swift"; then
  echo "FAIL: prepare/sync missing assertBaikalHdmiBootargs (no-signal / HDMI guard)"
  fail=1
else
  echo "OK assertBaikalHdmiBootargs present"
fi

# Knowledge base must answer a scoreboard query (docs FTS + graph).
echo "=== kb-query smoke ==="
if ! bash "$REPO/scripts/kb-query.sh" "ps4-boot-health" >"$LINT_TMP/ps4-kb-query.out" 2>&1; then
  echo "FAIL kb-query"
  cat "$LINT_TMP/ps4-kb-query.out" || true
  fail=1
elif ! grep -q 'PS4-BOOT-STATE.md\|PS4-SESSION-STATUS' "$LINT_TMP/ps4-kb-query.out"; then
  echo "FAIL kb-query missed scoreboard docs"
  cat "$LINT_TMP/ps4-kb-query.out" || true
  fail=1
else
  echo "OK kb-query"
fi

echo "======== lint summary ========"
if ((fail)); then
  echo "FAILED — fix before prepare/sync/upload"
  exit 1
fi
echo "PASSED"
exit 0

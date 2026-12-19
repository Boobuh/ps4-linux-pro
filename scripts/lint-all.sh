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
if ! command -v shellcheck >/dev/null 2>&1 || ! command -v shfmt >/dev/null 2>&1; then
  echo "Installing shellcheck + shfmt into tools/bin…"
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
  check-tray-dock-forbid.sh \
  check-kb-tray-glyphs.sh \
  check-tray-clock-viewable.sh \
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

# 3) shellcheck — errors only on critical paths (warnings don't block)
SC_TARGETS=()
while IFS= read -r f; do SC_TARGETS+=("$f"); done < <(
  find \
    "$REPO/downloads/ps4-linux-baikal/overlays/bin" \
    "$REPO/scripts" \
    -type f \( -name '*.sh' -o -name '*.snippet' \) 2>/dev/null \
    | grep -vE '/(tmp|node_modules|\.git)/' \
    | sort
)
# init snippet is not always .sh
[[ -f "$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet" ]] && \
  SC_TARGETS+=("$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet")

if command -v shellcheck >/dev/null 2>&1 && ((${#SC_TARGETS[@]})); then
  echo "=== shellcheck -S error (${#SC_TARGETS[@]} files) ==="
  # SC1090/1091: dynamic source; SC2086 common in busybox; we only fail on error severity
  # Critical dirs only (postinstall has many legacy bashisms — advisory later)
  SC_CRIT=()
  for f in "${SC_TARGETS[@]}"; do
    case "$f" in
      */overlays/bin/*|*/scripts/check-*|*/scripts/lint-*|*/scripts/test-*|*/scripts/macos-*) SC_CRIT+=("$f") ;;
    esac
  done
  if ((${#SC_CRIT[@]})); then
    set +e
    # Prefer repo tmp — /tmp/ps4-shellcheck.out is often root/other-owned on shared Macs
    SC_OUT="${TMPDIR:-/tmp}/ps4-shellcheck-$$.out"
    mkdir -p "$(dirname "$SC_OUT")" 2>/dev/null || true
    shellcheck -S error -e SC1090,SC1091,SC2148 -s sh "${SC_CRIT[@]}" >"$SC_OUT" 2>&1
    sc_rc=$?
    set -e
    cat "$SC_OUT" || true
    rm -f "$SC_OUT" 2>/dev/null || true
    if ((sc_rc != 0)); then
      echo "FAIL shellcheck errors on critical scripts"
      fail=1
    else
      echo "OK shellcheck (critical, no errors)"
    fi
  fi
else
  echo "SKIP shellcheck (not installed)"
fi

# Writable scratch (shared Macs often have /tmp/ps4-*.out owned by another user)
LINT_TMP="$REPO/tmp/lint"
mkdir -p "$LINT_TMP"

# 4) shfmt parse check (does not rewrite; -d would diff)
if ((QUICK == 0)) && command -v shfmt >/dev/null 2>&1; then
  echo "=== shfmt -d (style drift; advisory on postinstall) ==="
  SHFMT_CRIT=(
    "$REPO/scripts/check-init-ash-syntax.sh"
    "$REPO/scripts/lint-all.sh"
    "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-e2fsck-arch.sh"
  )
  for f in "${SHFMT_CRIT[@]}"; do
    [[ -f "$f" ]] || continue
    if ! shfmt -d -ln=posix -i 2 -ci "$f" >"$LINT_TMP/ps4-shfmt.diff" 2>"$LINT_TMP/ps4-shfmt.err"; then
      # parse failure vs style diff
      if grep -qiE 'parse|error' "$LINT_TMP/ps4-shfmt.err" 2>/dev/null; then
        echo "FAIL shfmt parse: $f"
        cat "$LINT_TMP/ps4-shfmt.err"
        fail=1
      fi
    fi
  done
  echo "OK shfmt parse (critical)"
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

echo "======== lint summary ========"
if ((fail)); then
  echo "FAILED — fix before prepare/sync/upload"
  exit 1
fi
echo "PASSED"
exit 0

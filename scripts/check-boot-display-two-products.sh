#!/usr/bin/env bash
# Logs vs animation are separate HDMI products; ps4-boot.log SoT is shared.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

PATHS="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
DISP="$REPO/scripts/linux-postinstall/ps4-boot-display.sh"
BLOG="$REPO/scripts/linux-postinstall/ps4-boot-log.sh"
HUSH="$REPO/scripts/linux-postinstall/ps4-hush-console.sh"

grep -q 'ps4_boot_resolve_mode' "$PATHS" || bad "boot-paths missing ps4_boot_resolve_mode"
grep -q 'ps4_boot_is_logs' "$PATHS" || bad "boot-paths missing ps4_boot_is_logs"
grep -q 'ps4_boot_is_anim' "$PATHS" || bad "boot-paths missing ps4_boot_is_anim"

grep -q 'apply_logs' "$DISP" || bad "boot-display missing apply_logs"
grep -q 'apply_anim' "$DISP" || bad "boot-display missing apply_anim"
grep -q 'arch-pre-logs' "$DISP" || bad "boot-display missing arch-pre-logs"
grep -q 'arch-pre-anim' "$DISP" || bad "boot-display missing arch-pre-anim"
grep -q 'ps4_boot_resolve_mode' "$DISP" || bad "boot-display must delegate resolve to boot-paths"

# Logs product must not start splash animator
if grep -q 'init-splash.sh animate' "$DISP" && grep -A40 '^apply_logs()' "$DISP" | grep -q 'init-splash.sh animate'; then
  bad "apply_logs must not call init-splash animate"
fi
# Anim apply must not call start-logs
if awk '/^apply_anim\(\)/,/^}/' "$DISP" | grep -qE 'start-logs|continue-logs'; then
  bad "apply_anim must not call boot-log start/continue-logs"
fi
if ! awk '/^apply_anim\(\)/,/^}/' "$DISP" | grep -q 'ps4-init-splash.sh fill'; then
  bad "apply_anim must call splash fill before early close (black HDMI)"
fi
# apply_logs clears anim product stamp
grep -q 'rm -f /run/ps4-anim-product-active' "$DISP" || bad "apply_logs must clear anim-product stamp"
# NEVER-AGAIN 2026-12-19: P2 apply is foreground — sync start-logs stalls UFS / HDMI.
if awk '/^apply_logs\(\)/,/^}/' "$DISP" | grep -vE '^\s*#' | grep -qE 'start-logs[^-]|start-logs$'; then
  bad "apply_logs must use start-logs-bg, never sync start-logs"
fi
if ! awk '/^apply_logs\(\)/,/^}/' "$DISP" | grep -vE '^\s*#' | grep -q 'start-logs-bg'; then
  bad "apply_logs must kick start-logs-bg"
fi

grep -q 'ps4_boot_is_logs' "$BLOG" || bad "boot-log must delegate ps4_blog_is_logs to ps4_boot_is_logs"
grep -q 'ps4-boot-paths' "$HUSH" || bad "hush-console must source boot-paths"

PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
grep -q 'ps4-boot-display.sh' "$PRE" || bad "desktop-pre must call ps4-boot-display for HDMI"
grep -q 'arch-pre-logs' "$PRE" || bad "desktop-pre must use arch-pre-* hooks"

SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
grep -q 'ps4-boot-display.sh resolve' "$SNIP" || bad "init must resolve via ps4-boot-display"
grep -q 'ps4-boot-display.sh' "$SNIP" || bad "init heal must seed ps4-boot-display.sh"

if [[ "$fail" -ne 0 ]]; then
  echo "check-boot-display-two-products: FAILED"
  exit 1
fi
echo "OK check-boot-display-two-products"
exit 0
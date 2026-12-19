#!/usr/bin/env bash
# Gate: Boot animation must not treat ps4-no-boot-anim as logs mode or refuse anim splash wrongly.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
need() {
  local f=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  fi
}
forbid() {
  local f=$1 pat=$2 msg=$3
  if grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  fi
}

HUSH="$REPO/scripts/linux-postinstall/ps4-hush-console.sh"
BLOG="$REPO/scripts/linux-postinstall/ps4-boot-log.sh"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
SPL="$REPO/scripts/linux-postinstall/ps4-boot-splash.sh"

forbid "$HUSH" 'ps4-no-boot-anim.*MODE=logs' "hush must not map no-boot-anim to logs mode"
need "$BLOG" 'ps4-anim-product-active' "boot-log must suppress HDMI when anim product active"
need "$PRE" 'ps4-boot-display.sh' "desktop-pre must branch HDMI via boot-display (anim vs logs)"
need "$SNIP" 'Boot animation' "init heal must install anim printk-quiet path"
need "$SNIP" 'PS4_BOOT_DISPLAY:-animation}' "handoff default must be animation not logs"
need "$SNIP" 'ps4-anim-product-active /newroot' "anim handoff must stamp anim-product (not logger-only)"
need "$BLOG" 'ps4_boot_is_logs' "boot-log must honor products via ps4_boot_is_logs (anim = inverse)"
need "$REPO/scripts/linux-postinstall/ps4-boot-paths.sh" 'ps4_boot_is_anim' "boot-paths must define ps4_boot_is_anim"
need "$REPO/scripts/linux-postinstall/ps4-boot-paths.sh" 'ps4_boot_resolve_mode' "boot-paths must define ps4_boot_resolve_mode"
need "$REPO/scripts/linux-postinstall/ps4-boot-paths.sh" 'ps4_boot_is_logs' "boot-paths must define ps4_boot_is_logs"
need "$SPL" 'PS4_SPLASH_FAST' "Arch boot-splash must use fast spin path"
need "$SPL" 'desktop-startup-splash-armed' "fb splash stops when X cover arms"
need "$BLOG" 'SoT/file only' "ps4_blog_emit must not HDMI-print on anim"
need "$REPO/scripts/linux-postinstall/ps4-anim-hdmi-guard.sh" 'ps4-boot-splash' "anim hdmi guard must recover splash"
need "$SPL" 'ps4-anim-hdmi-guard' "Arch splash loop must call anim hdmi guard"
need "$SNIP" 'ln -sf /dev/null /newroot/etc/systemd/system/ps4-hush-console-early.service' "anim heal must mask hush-console-early"

if [[ "$fail" -ne 0 ]]; then
  echo "check-boot-anim-no-log-leak: FAILED"
  exit 1
fi
echo "OK: check-boot-anim-no-log-leak"
exit 0
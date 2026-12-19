#!/usr/bin/env bash
# Unified boot handler must be SoT + error wrapper on initramfs pack list.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
H="$REPO/scripts/linux-postinstall/ps4-boot-handler.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
SYNC="$REPO/tools/ps4-linux-sync.swift"
fail=0
need() {
  local f=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  fi
}
[[ -f "$H" ]] || { echo "FAIL: missing $H"; exit 1; }
need "$H" 'ps4_boot_catch' "handler must catch errors immediately"
need "$H" 'ps4_boot_classify' "handler must classify type and severity"
need "$H" 'ps4_boot_heal' "handler must dispatch heal tools"
need "$H" 'ps4_boot_restore_helpers' "handler must restore boot files"
need "$H" 'ps4_boot_run_e2fsck' "handler must run HDD check"
need "$H" 'ps4_boot_log' "handler must log via SoT"
need "$H" 'ps4_health_set|ps4_boot_handler_health' "handler must stamp health"
need "$H" 'ps4-boot-fail-reason.txt' "handler must write fail reason stamp"
need "$H" 'ps4_boot_root_state' "handler must classify root image"
need "$H" 'PS4_BOOT_HANDLER_SOURCED' "handler CLI must not run when sourced"
if grep -q 'PS4_BOOT_HANDLER_SOURCED' "$H" && ! grep -q 'PS4_BOOT_HANDLER_SOURCED:-' "$H"; then
  echo "FAIL: handler must skip CLI when PS4_BOOT_HANDLER_SOURCED=1"
  fail=1
fi
if grep -q 'while true; do' "$H" && grep -q 'sleep 60' "$H"; then
  echo "FAIL: handler still has STOPPED sleep-60 halt"
  fail=1
fi
need "$SNIP" 'ps4-boot-handler.sh' "init must source unified handler"
need "$SNIP" 'ps4_boot_catch' "init must catch errors through the handler"
if grep -q 'while true; do sleep 60' "$SNIP"; then
  echo "FAIL: init snippet still STOPPED-halts"
  fail=1
fi
need "$SYNC" 'ps4-boot-handler.sh' "sync must pack handler into initramfs"
OV="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-handler.sh"
if [[ -f "$OV" ]] && ! cmp -s "$H" "$OV"; then
  echo "FAIL: overlays/bin/ps4-boot-handler.sh drifted from scripts SoT"
  fail=1
fi
need "$REPO/downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh" 'ps4-boot-handler.sh' "install-HDD must source unified handler"
need "$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh" 'ps4-boot-handler.sh' "watchdog must source unified handler"
# Functional: zeros vs ext
# shellcheck disable=SC1091
PS4_BOOT_HANDLER_SOURCED=1
. "$H"
_td=$(mktemp -d)
dd if=/dev/zero of="$_td/z.img" bs=1024 count=2 >/dev/null 2>&1
# slot helper may be missing on Mac — root-state then returns unreadable
if [[ -f "$REPO/scripts/linux-postinstall/ps4-linux-slot.sh" ]]; then
  # shellcheck disable=SC1091
  . "$REPO/scripts/linux-postinstall/ps4-linux-slot.sh"
  _st=$(ps4_boot_root_state "$_td/z.img")
  if [[ "$_st" != "none" ]]; then
    echo "FAIL: handler root-state zeros=$_st expected none"
    fail=1
  fi
  ps4_boot_classify unfinished_root
  if [[ "${PS4_BOOT_ERR_ACTION:-}" != "install" ]]; then
    echo "FAIL: unfinished_root action=${PS4_BOOT_ERR_ACTION:-} expected install"
    fail=1
  fi
  ps4_boot_classify mount_root
  if [[ "${PS4_BOOT_ERR_ACTION:-}" != "e2fsck" ]]; then
    echo "FAIL: mount_root action=${PS4_BOOT_ERR_ACTION:-} expected e2fsck"
    fail=1
  fi
  ps4_boot_classify e2fsck_clean
  if [[ "${PS4_BOOT_ERR_SEV:-}" != "skip" ]]; then
    echo "FAIL: e2fsck_clean sev=${PS4_BOOT_ERR_SEV:-} expected skip"
    fail=1
  fi
fi
rm -rf "$_td"
if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — boot handler contract"
  exit 1
fi
echo "OK — unified boot handler"

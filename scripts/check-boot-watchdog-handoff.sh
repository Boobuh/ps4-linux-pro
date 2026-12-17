#!/usr/bin/env bash
# NEVER-AGAIN: initramfs watchdog must not false-TIMEOUT after switch_root.
#
# GoldHEN root cause (2026-12-15): leftover WD after switch_root lost
# /bin/busybox, spammed "busybox: not found", hit TIMEOUT → FAILED → LKG thrash.
# Frozen HDMI "booting… (15s)" was the last splash frame after handoff.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
OVL="$REPO/downloads/ps4-linux-baikal/overlays"
# Prefer scripts/linux-postinstall (SoT); overlay is pack fallback
WD="$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh"
[[ -f "$WD" ]] || WD="$OVL/bin/ps4-boot-watchdog.sh"
BP="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
[[ -f "$BP" ]] || BP="$OVL/bin/ps4-boot-paths.sh"
SNIP="$OVL/init-auto-install.snippet"
fail=0

need() {
  local file=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$file"; then
    echo "FAIL: $msg"
    echo "  missing /$pat/ in $file"
    fail=1
  fi
}

forbid_code() {
  local file=$1 pat=$2 msg=$3
  # Ignore full-line comments
  if grep -nE "$pat" "$file" | grep -vE '^[0-9]+:[[:space:]]*#' | grep -q .; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$file" | grep -vE '^[0-9]+:[[:space:]]*#' | head -8
    fail=1
  fi
}

# --- Watchdog script ---
need "$WD" 'ps4_wd_should_handoff' "WD must self-exit when initramfs/systemd root detected"
need "$WD" 'ps4_wd_cancelled' "WD must honor durable cancel paths"
need "$WD" 'CANCEL_HDD|ps4hdd/system/boot/ps4-boot-watchdog-cancel' "WD must check UFS cancel (survives /run wipe)"
need "$WD" 'sleep broken|handoff exit' "WD must not TIMEOUT when sleep/tools break"
need "$WD" 'TIMEOUT window hit but handoff' "WD must re-check handoff before FAILED"

# Hot loop must NEVER invoke /bin/busybox (symlink targets vanish at switch_root)
# Allow comments and force_reboot path is also forbidden for sleep — sleep helper only.
if grep -nE '/bin/busybox[[:space:]]+(sleep|usleep)' "$WD" | grep -vE '^[0-9]+:[[:space:]]*#' | grep -q .; then
  echo "FAIL: WD must not call /bin/busybox sleep|usleep (post-switch_root spam)"
  grep -nE '/bin/busybox[[:space:]]+(sleep|usleep)' "$WD" | head -5
  fail=1
fi
forbid_code "$WD" 'SLEEP=.*busybox' "WD must not bind SLEEP to busybox for the whole run"

# --- boot-paths helpers ---
for fn in ps4_watchdog_handoff_kill ps4_watchdog_cancel_touch ps4_watchdog_cancel_clear; do
  need "$BP" "${fn}\\(\\)" "boot-paths missing $fn"
done
need "$BP" 'kill -9' "handoff_kill must SIGKILL leftover WD"
need "$BP" 'ps4hdd/system/boot/ps4-boot-watchdog-cancel' "cancel must be mirrored to UFS"

# --- Snippet: hard handoff before switch_root ---
need "$SNIP" 'ps4_watchdog_handoff_kill' "snippet must hard-kill WD before switch_root"
# Anim status line is in boot-display handoff-anim (product split); snippet logs WD kill.
BD="$OVL/bin/ps4-boot-display.sh"
if ! grep -q 'starting Arch desktop' "$BD" 2>/dev/null && ! grep -q 'starting Arch desktop' "$SNIP"; then
  echo "FAIL: boot-display or snippet must paint handoff status before splash stop"
  fail=1
fi
need "$SNIP" 'initramfs WD handoff' "snippet must log proven WD handoff for GoldHEN"

# At least one handoff_kill must run AFTER the switch_root blog (pre-exec kill)
switch_line=$(grep -n 'ps4_blog "switch_root to Arch' "$SNIP" | head -1 | cut -d: -f1 || true)
post_kill=
if [[ -n "$switch_line" ]]; then
  while IFS=: read -r ln _; do
    if [[ "$ln" -gt "$switch_line" ]]; then
      post_kill=$ln
      break
    fi
  done < <(grep -n 'ps4_watchdog_handoff_kill' "$SNIP")
fi
if [[ -z "$post_kill" ]]; then
  echo "FAIL: need ps4_watchdog_handoff_kill after switch_root blog (line ${switch_line:-?})"
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — watchdog handoff guardrails incomplete"
  exit 1
fi
echo "OK — watchdog handoff guardrails present"
exit 0

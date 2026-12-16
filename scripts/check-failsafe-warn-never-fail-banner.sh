#!/usr/bin/env bash
# NEVER-AGAIN: splash `warn` must not call show_error / FAILED banner (FAIL-then-continue).
# Failsafe must not cmp LKG against /ps4hdd mirror alone (false live==LKG).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

SPLASH="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-init-splash.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"

if [[ -f "$SPLASH" ]]; then
  # Extract warn block roughly and ensure show_error is absent
  if awk '
    BEGIN{w=0}
    /MODE.*=.*warn/ {w=1}
    w && /show_error/ {exit 2}
    w && /^fi$/ {exit 0}
  ' "$SPLASH"; then
    echo "OK — warn mode has no show_error"
  else
    echo "FAIL: ps4-init-splash.sh warn still calls show_error (FAILED banner + continue)"
    fail=1
  fi
else
  echo "FAIL: missing $SPLASH"
  fail=1
fi

if [[ -f "$SNIP" ]]; then
  if grep -n 'cmp -s "\$LKG" /ps4hdd/system/boot/initramfs.cpio.gz' "$SNIP" >/dev/null; then
    echo "FAIL: failsafe still cmps LKG vs /ps4hdd mirror (false live==LKG)"
    fail=1
  else
    echo "OK — failsafe does not cmp LKG vs /ps4hdd mirror alone"
  fi
  if grep -n 'init-splash.sh warn "continuing' "$SNIP" >/dev/null; then
    echo "FAIL: failsafe still calls splash warn for desktop continue (can flash FAILED)"
    fail=1
  else
    echo "OK — desktop continue uses quiet status only"
  fi
else
  echo "FAIL: missing $SNIP"
  fail=1
fi

exit "$fail"

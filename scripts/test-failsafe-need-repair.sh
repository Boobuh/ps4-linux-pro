#!/usr/bin/env bash
# Regression: SUCCESS clears stale NEED_REPAIR; initramfs must not LKG-wipe mid-boot.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
[[ -f "$SNIP" ]] || { echo "missing snippet"; exit 1; }

fail=0

# SUCCESS still clears a stale NEED_REPAIR stamp (must not override later SUCCESS).
if ! grep -q 'PREV_HEALTH" = "SUCCESS"' "$SNIP"; then
  echo "FAIL: no SUCCESS NEED_REPAIR clear"
  fail=1
elif ! grep -A2 'PREV_HEALTH" = "SUCCESS"' "$SNIP" | grep -q 'NEED_REPAIR'; then
  echo "FAIL: SUCCESS block must rm NEED_REPAIR"
  fail=1
fi

# 2026-12-16: initramfs must not restore LKG and reboot Orbis during Boot.
if grep -q 'restore LKG + reboot' "$SNIP"; then
  echo "FAIL: snippet still restores LKG and reboots Orbis mid-boot"
  fail=1
fi
if grep -q 'LKG restored but reboot failed' "$SNIP"; then
  echo "FAIL: snippet still hard-STOPs when Orbis reboot fails"
  fail=1
fi
if ! grep -q 'no LKG step' "$SNIP"; then
  echo "FAIL: snippet missing the no-LKG-step health handoff"
  fail=1
fi

CPIO="$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"
if [[ -f "$CPIO" ]]; then
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  gzip -dc "$CPIO" | (cd "$TMP" && cpio -id init 2>/dev/null || true)
  if [[ -f "$TMP/init" ]]; then
    if grep -q 'restore LKG + reboot' "$TMP/init"; then
      echo "FAIL: built init still restores LKG and reboots Orbis mid-boot"
      fail=1
    fi
    if grep -q 'LKG restored but reboot failed' "$TMP/init"; then
      echo "FAIL: built init still hard-STOPs on reboot fail"
      fail=1
    fi
  fi
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAILSAFE NEED_REPAIR REGRESSION FAILED"
  exit 1
fi
echo "OK — SUCCESS clears NEED_REPAIR; initramfs does not LKG-wipe mid-boot"
exit 0

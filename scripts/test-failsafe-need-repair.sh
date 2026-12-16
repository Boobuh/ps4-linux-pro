#!/usr/bin/env bash
# Regression: SUCCESS + stale NEED_REPAIR must NOT LKG-wipe / hard-STOP on reboot fail.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
[[ -f "$SNIP" ]] || { echo "missing snippet"; exit 1; }

fail=0
# Must clear NEED_REPAIR when prev=SUCCESS
grep -q 'PREV_HEALTH" = "SUCCESS"' "$SNIP" || { echo "FAIL: no SUCCESS NEED_REPAIR clear"; fail=1; }
grep -A2 'PREV_HEALTH" = "SUCCESS"' "$SNIP" | grep -q 'NEED_REPAIR' || {
  echo "FAIL: SUCCESS block must rm NEED_REPAIR"; fail=1
}

# LKG restore branch must NOT key off NEED_REPAIR alone
# Find the restore elif line
restore_line=$(grep -n 'restore LKG + reboot Orbis' "$SNIP" | head -1 | cut -d: -f1)
[[ -n "$restore_line" ]] || { echo "FAIL: missing restore log line"; fail=1; }
# Condition is a few lines above
cond=$(sed -n "$((restore_line - 3)),${restore_line}p" "$SNIP")
if echo "$cond" | grep -q 'NEED_REPAIR'; then
  echo "FAIL: LKG restore still triggered by NEED_REPAIR alone:"
  echo "$cond"
  fail=1
fi
if ! echo "$cond" | grep -q 'BOOTING'; then
  echo "FAIL: LKG restore missing BOOTING condition"
  fail=1
fi

# Reboot-fail must continue, not hard-STOP with the old message
if grep -q 'LKG restored but reboot failed — power-cycle' "$SNIP"; then
  echo "FAIL: still hard-STOPs when Orbis reboot fails"
  fail=1
fi
grep -q 'Orbis reboot unavailable' "$SNIP" || {
  echo "FAIL: missing continue-on-reboot-fail path"
  fail=1
}
grep -q 'continuing boot' "$SNIP" || {
  echo "FAIL: missing continuing boot messaging"
  fail=1
}

# Built initramfs if present
CPIO="$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"
if [[ -f "$CPIO" ]]; then
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  gzip -dc "$CPIO" | (cd "$TMP" && cpio -id init 2>/dev/null || true)
  if [[ -f "$TMP/init" ]]; then
    if grep -q 'LKG restored but reboot failed — power-cycle' "$TMP/init"; then
      echo "FAIL: built init still hard-STOPs on reboot fail"
      fail=1
    fi
    if grep 'restore LKG + reboot' -B3 "$TMP/init" | grep -q 'NEED_REPAIR'; then
      echo "FAIL: built init LKG restore still uses NEED_REPAIR alone"
      fail=1
    fi
  fi
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAILSAFE NEED_REPAIR REGRESSION FAILED"
  exit 1
fi
echo "OK — SUCCESS+NEED_REPAIR no longer LKG-wipes; reboot-fail continues"
exit 0

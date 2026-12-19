#!/usr/bin/env bash
# Align to grid must use align-grid mode (force lattice), not no-op once/deadband.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
need() { grep -qF "$2" "$1" || { echo "FAIL: missing $3 in $1"; fail=1; }; }

SNAP="$REPO/scripts/linux-postinstall/ps4-desktop-icon-snap.sh"
DESK="$REPO/scripts/linux-postinstall/assets/file-manager-actions/ps4-align-icons-snap.desktop"

need "$SNAP" 'do_align_grid' "align-grid handler"
need "$SNAP" 'PS4_SNAP_ALIGN_ALL' "forced lattice snap"
need "$SNAP" 'align-grid|align|grid' "align-grid CLI mode"
grep -q 'align_all = align_all == "1"' "$SNAP" || {
  echo "FAIL: snap python missing align_all flag"
  fail=1
}
need "$DESK" 'align-grid' "DES-EMA Align to grid action"

if [[ "$fail" -ne 0 ]]; then
  echo "check-desktop-align-grid: FAILED"
  exit 1
fi
echo "OK: check-desktop-align-grid"
exit 0
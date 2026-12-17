#!/usr/bin/env bash
# Contract: grow outcomes must leave an unambiguous VERDICT (not cur_mb archaeology).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
bad() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
ON="$REPO/scripts/linux-postinstall/ps4-arch-grow-online.sh"
DS="$REPO/scripts/linux-postinstall/ps4-disk-space.py"

[[ -f "$E2" ]] || { echo "missing $E2"; exit 1; }
grep -q 'grow_status_write' "$E2" || bad "e2fsck must define grow_status_write"
grep -q 'VERDICT:' "$E2" || bad "e2fsck must emit VERDICT lines"
grep -q 'GROW_DEFAULT_GB' "$E2" || bad "e2fsck must default target when SoT missing"
grep -q 'ps4-arch-grow-status' "$E2" || bad "e2fsck must write ps4-arch-grow-status"
grep -q 'write_grow_status\|ps4-arch-grow-status' "$ON" || bad "online grow must write status stamp"
grep -q 'grow_status' "$DS" || bad "disk-space UI must show grow_status"
grep -q 'ignore older cur_mb' "$E2" || bad "e2fsck end banner must warn against old cur_mb"

if [[ "$fail" -ne 0 ]]; then
  echo "check-arch-grow-status: FAILED"
  exit 1
fi
echo "check-arch-grow-status: OK"
exit 0

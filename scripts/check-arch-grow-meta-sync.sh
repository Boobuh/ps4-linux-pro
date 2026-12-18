#!/usr/bin/env bash
# NEVER-AGAIN: grow DONE must sync installed.meta arch_gb + dual-write /data stamps.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
need() {
  local file=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$file"; then
    echo "FAIL: $msg"
    fail=1
  fi
}
forbid() {
  local file=$1 pat=$2 msg=$3
  if grep -nE "$pat" "$file" | grep -v 'NEVER-AGAIN' | grep -q .; then
    echo "FAIL: $msg"
    fail=1
  fi
}

E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
ON="$REPO/scripts/linux-postinstall/ps4-arch-grow-online.sh"
DET="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxInstallDetect.cpp"
HDR="$REPO/ps4-linux-launcher-app/linux-loader/include/ArchGrowLogic.h"

need "$E2" 'grow_meta_arch_gb_write' "e2fsck must define grow_meta_arch_gb_write"
need "$E2" 'ps4-linux-installed\.meta' "e2fsck meta sync must write installed.meta"
need "$E2" '/data/linux/boot' "e2fsck meta/status must include /data/linux/boot"
need "$E2" 'DONE\|SKIP_ALREADY' "e2fsck must sync meta on DONE/SKIP_ALREADY"
need "$ON" 'ps4-linux-installed\.meta' "online grow must sync installed.meta on DONE"
need "$ON" '/data/linux/boot' "online grow status/meta must hit /data"
need "$DET" 'applyDurableArchImageGb' "detect must apply durable GB over stale meta"
need "$DET" 'synced meta arch_gb' "mirrorInstallMeta must rewrite stale arch_gb"
need "$HDR" '/data/linux/boot/ps4-arch-grow-status' "Orbis grow-status paths must list /data first"

# mirrorInstallMeta must not bail solely because meta already exists (old bug).
if grep -A20 'void mirrorInstallMeta' "$DET" | grep -q 'anyReadable'; then
  echo "FAIL: mirrorInstallMeta still has anyReadable early-return (stale arch_gb forever)"
  fail=1
fi

# /data before /user in Orbis path tables
data_line=$(grep -n '"/data/linux/boot/ps4-arch-grow-status"' "$HDR" | head -1 | cut -d: -f1)
user_line=$(grep -n '"/user/system/boot/ps4-arch-grow-status"' "$HDR" | head -1 | cut -d: -f1)
if [[ -z "$data_line" || -z "$user_line" || "$data_line" -gt "$user_line" ]]; then
  echo "FAIL: ArchGrowLogic.h must list /data grow-status before /user (Orbis sandbox)"
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "check-arch-grow-meta-sync: FAILED"
  exit 1
fi
echo "check-arch-grow-meta-sync: OK"
exit 0

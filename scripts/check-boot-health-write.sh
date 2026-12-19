#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-19: Boot logs could not create ps4-boot-health.
# GoldHEN 550'd /user/system/boot/ps4-boot-health until DELE; init then
# redirected onto a stuck UFS node and ash painted "can't create".
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
PATHS="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
SYNC="$REPO/tools/ps4-linux-sync.swift"
WD="$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh"
fail=0
bad() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

grep -q 'ps4_health_set()' "$PATHS" || bad "ps4-boot-paths.sh missing ps4_health_set"
grep -q '/ps4hdd/data/linux/boot/ps4-boot-health' "$PATHS" || bad "health_set must write UFS /data path"
grep -q 'ps4_parent_ready' "$PATHS" || bad "ps4_write must refuse redirect without parent"
grep -q 'ps4_health_set' "$SNIP" || bad "init snippet must call ps4_health_set"
if grep -q "printf 'BOOTING" "$SNIP"; then
  bad "init snippet still has bare printf BOOTING health redirect"
else
  ok "snippet has no bare BOOTING health redirect"
fi
grep -q 'ps4_health_set' "$WD" || bad "watchdog must use ps4_health_set"
grep -q 'DELE then retry' "$SYNC" || bad "sync must DELE+retry stuck /user health"
grep -q '/data health is SoT' "$SYNC" || bad "sync mirror check must treat /data health as SoT"

bash "$REPO/scripts/test-boot-paths-ensure.sh" || bad "test-boot-paths-ensure failed"

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
echo "OK — boot health write guards"

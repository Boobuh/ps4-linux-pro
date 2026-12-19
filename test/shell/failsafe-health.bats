#!/usr/bin/env bats
# Health handoff: SUCCESS clears NEED_REPAIR; Boot must not LKG-wipe.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
}

@test "SUCCESS clears stale NEED_REPAIR" {
  grep -q 'PREV_HEALTH" = "SUCCESS"' "$SNIP"
  grep -A2 'PREV_HEALTH" = "SUCCESS"' "$SNIP" | grep -q 'NEED_REPAIR'
}

@test "initramfs does not restore LKG and reboot during Boot" {
  ! grep -q 'restore LKG + reboot' "$SNIP"
  ! grep -q 'LKG restored but reboot failed' "$SNIP"
  grep -q 'no LKG step' "$SNIP"
}

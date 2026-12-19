#!/usr/bin/env bats
# Boot must not wipe a usable Arch.img. Errors self-heal; STOP is not an option.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
  INST="$REPO/downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh"
  H="$REPO/scripts/linux-postinstall/ps4-boot-handler.sh"
}

@test "confirmed unfinished root resumes installer" {
  grep -q 'resume installer' "$SNIP"
  grep -q 'root image unfinished' "$SNIP"
  grep -q 'ps4_boot_catch' "$SNIP"
}

@test "install-HDD Boot resume only when zeros confirmed" {
  grep -q 'Boot intent — resume unfinished root (confirmed no ext superblock)' "$INST"
  grep -q 'boot intent + replace mode must not rm Arch.img' "$INST"
  grep -q 'refusing installer' "$INST"
}

@test "unreadable superblock never mkfs" {
  grep -q 'cannot read root image' "$SNIP"
  grep -q 'REFUSE mkfs' "$INST"
}

@test "handler classifies and heals instead of STOP" {
  grep -q 'ps4_boot_classify' "$H"
  grep -q 'ps4_boot_heal' "$H"
  grep -q 'ps4_boot_catch' "$H"
  ! grep -q 'sleep 60' "$H"
}

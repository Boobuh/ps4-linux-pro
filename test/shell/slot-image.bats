#!/usr/bin/env bats
# Slot image helpers: size must use stat, not a full-file read.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  # shellcheck source=/dev/null
  . "$REPO/scripts/linux-postinstall/ps4-linux-slot.sh"
  TMP="$BATS_TEST_TMPDIR/slot"
  mkdir -p "$TMP"
}

@test "image size uses stat and matches the file length" {
  dd if=/dev/zero of="$TMP/img" bs=1024 count=64 >/dev/null 2>&1
  got=$(ps4_slot_image_bytes "$TMP/img")
  [ "$got" = "65536" ]
}

@test "zeros image is unfinished, not ext" {
  dd if=/dev/zero of="$TMP/zeros.img" bs=1024 count=2 >/dev/null 2>&1
  [ "$(ps4_slot_image_magic_state "$TMP/zeros.img")" = "none" ]
}

@test "ext magic is recognized" {
  dd if=/dev/zero of="$TMP/ext.img" bs=1024 count=2 >/dev/null 2>&1
  printf '\123\357' | dd of="$TMP/ext.img" bs=1 seek=1080 conv=notrunc >/dev/null 2>&1
  [ "$(ps4_slot_image_magic_state "$TMP/ext.img")" = "ext" ]
}

@test "short image is unreadable, not zeros" {
  dd if=/dev/zero of="$TMP/short.img" bs=512 count=1 >/dev/null 2>&1
  [ "$(ps4_slot_image_magic_state "$TMP/short.img")" = "unreadable" ]
}

@test "slot helper does not size images by reading stdin" {
  ! grep -q 'wc -c <"$_img"' "$REPO/scripts/linux-postinstall/ps4-linux-slot.sh"
}

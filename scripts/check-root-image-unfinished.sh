#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-19: aborted replace left Arch.img as 100G zeros.
# Boot mounted loop0 → I/O STOPPED. Guard the resume-installer path.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
INST="$REPO/downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh"
SLOT="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-linux-slot.sh"
SLOT_SOT="$REPO/scripts/linux-postinstall/ps4-linux-slot.sh"
E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
WD="$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh"
fail=0

need() {
  local file=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$file"; then
    echo "FAIL: $msg"
    echo "  missing /$pat/ in $file"
    fail=1
  fi
}

need "$SLOT" 'ps4_slot_image_has_ext_magic' "slot helper must probe ext magic"
need "$SLOT" 'ps4_slot_image_magic_state' "slot helper must distinguish unreadable from zeros"
need "$SLOT" 'ps4_slot_image_usable' "slot helper must require usable image"
need "$SLOT_SOT" 'ps4_slot_image_has_ext_magic' "SoT slot helper must probe ext magic"
need "$SLOT_SOT" 'ps4_slot_image_magic_state' "SoT slot helper must distinguish unreadable from zeros"
need "$SNIP" 'ps4_start_installer' "init must share one installer entry (watchdog + stamp)"
need "$SNIP" 'root image unfinished' "init must detect an unfinished root image"
need "$SNIP" 'resume installer' "confirmed unfinished root must resume installer"
need "$SNIP" 'ps4_boot_catch' "init errors must go through the unified boot handler"
need "$SNIP" 'cannot read root image' "init must not mkfs on unreadable superblock"
need "$SNIP" 'ps4_watchdog_start_postufs 7200' "installer path must re-arm a long watchdog"
need "$INST" 'INSTALL_HDD_SCRIPT_REV=16' "install-HDD rev must be 16"
if ! grep -qF 'Boot intent — resume unfinished root (confirmed no ext superblock)' "$INST"; then
  echo "FAIL: install-HDD Boot may resume only confirmed zeros"
  fail=1
fi
need "$INST" 'refusing installer' "install-HDD must refuse Boot when superblock is not confirmed unfinished"
need "$INST" 'REFUSE mkfs' "install-HDD must refuse mkfs on ext or unreadable image"
need "$INST" 'resume unfinished' "install-HDD must resume zeros image"
need "$INST" 'skip allocate' "install-HDD must not re-dd a sized unfinished image"
need "$INST" 'ps4-install-active' "install-HDD must stamp long watchdog"
need "$INST" 'ps4_slot_resolve_size_gb' "install-HDD must resolve size from SoT MAX"
need "$INST" 'ps4-arch-size-gb' "install-HDD must honor ps4-arch-size-gb"
need "$SLOT" 'ps4_slot_resolve_size_gb' "slot helper must resolve size SoT MAX"
need "$SLOT_SOT" 'ps4_slot_resolve_size_gb' "SoT slot helper must resolve size SoT MAX"
need "$E2" 'unfinished image — align size to SoT' "e2fsck must align unfinished images to size SoT"
need "$E2" 'ps4_slot_extend_image_gb' "e2fsck must UFS-extend unfinished images to size SoT"
need "$SLOT" 'ps4_slot_extend_image_gb' "slot helper must UFS-extend images to size SoT"
need "$SLOT_SOT" 'ps4_slot_extend_image_gb' "SoT slot helper must UFS-extend images to size SoT"
need "$SNIP" 'align unfinished root image to size SoT' "init must align unfinished image size before installer"
need "$INST" 'never shrink' "install-HDD must extend undersized unfinished images to size SoT"
need "$WD" 'ps4-install-active' "watchdog must allow 7200s during install"
need "$WD" '_wd_cap=7200' "watchdog install cap must be 7200"

# Boot intent must not wipe a usable image (wipe only install|reinstall).
if ! grep -q 'NEVER-AGAIN 2026-12-19: boot intent + replace mode must not rm Arch.img' "$INST"; then
  echo "FAIL: install-HDD missing boot-intent wipe ban comment"
  fail=1
fi

if ! cmp -s "$SLOT" "$SLOT_SOT"; then
  echo "FAIL: overlays/bin/ps4-linux-slot.sh drifted from scripts/linux-postinstall"
  fail=1
fi

# NEVER-AGAIN 2026-12-19: UFS-first install-gb default 100 ignored a 160G partition.
if grep -q 'for f in /ps4hdd/system/boot/ps4-install-gb.txt /data/linux/boot/ps4-install-gb.txt' "$INST"; then
  echo "FAIL: install-HDD still prefers UFS install-gb first (stale 100 shadows 160)"
  fail=1
fi

SYNC="$REPO/tools/ps4-linux-sync.swift"
need "$SYNC" 'installGBExplicit' "sync must not stomp console size unless --install-gb"
need "$SYNC" 'ps4-arch-size-gb' "sync must mirror size SoT with install-gb"
need "$SYNC" 'try "16' "sync initramfs stamp must be rev 16"
need "$SYNC" 'ps4-boot-handler.sh' "sync must pack unified boot handler"
need "$SLOT" 'stat -c %s' "slot image size must use stat, not a full-file read"
need "$SLOT_SOT" 'stat -c %s' "SoT slot helper must size images with stat"
if grep -q 'wc -c <"$_img"' "$SLOT" || grep -q 'wc -c <"$_img"' "$SLOT_SOT"; then
  echo "FAIL: slot helper still sizes Arch.img by reading every byte"
  fail=1
fi
need "$SYNC" 'applyResolvedInstallGB' "sync must resolve install-gb from console SoT"

LAUNCH="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxLoaderView.cpp"
need "$LAUNCH" 'launch intent write failed — refusing kexec' "Boot must abort if intent stamp write fails"

# Functional probe: zeros are unfinished; ext magic is usable; a short read is not zeros.
# shellcheck disable=SC1091
. "$SLOT_SOT"
_td=$(mktemp -d)
dd if=/dev/zero of="$_td/zeros.img" bs=1024 count=2 >/dev/null 2>&1
_zst=$(ps4_slot_image_magic_state "$_td/zeros.img")
if [[ "$_zst" != "none" ]]; then
  echo "FAIL: zeros image magic state=$_zst expected none"
  fail=1
fi
dd if=/dev/zero of="$_td/ext.img" bs=1024 count=2 >/dev/null 2>&1
printf '\123\357' | dd of="$_td/ext.img" bs=1 seek=1080 conv=notrunc >/dev/null 2>&1
_est=$(ps4_slot_image_magic_state "$_td/ext.img")
if [[ "$_est" != "ext" ]]; then
  echo "FAIL: ext image magic state=$_est expected ext"
  fail=1
fi
dd if=/dev/zero of="$_td/short.img" bs=512 count=1 >/dev/null 2>&1
_sst=$(ps4_slot_image_magic_state "$_td/short.img")
if [[ "$_sst" != "unreadable" ]]; then
  echo "FAIL: short image magic state=$_sst expected unreadable"
  fail=1
fi
rm -rf "$_td"

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — unfinished root-image guardrails incomplete"
  exit 1
fi
echo "OK — unfinished zeros resume installer; unreadable/ext never mkfs"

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
need "$SLOT" 'ps4_slot_image_usable' "slot helper must require usable image"
need "$SLOT_SOT" 'ps4_slot_image_has_ext_magic' "SoT slot helper must probe ext magic"
need "$SNIP" 'ps4_start_installer' "init must share one installer entry (watchdog + stamp)"
need "$SNIP" 'root image unfinished' "init must resume installer when image has no superblock"
need "$SNIP" 'ps4_watchdog_start_postufs 7200' "installer path must re-arm a long watchdog"
need "$INST" 'INSTALL_HDD_SCRIPT_REV=12' "install-HDD rev must be 12"
need "$INST" 'resume unfinished' "install-HDD must resume zeros image"
need "$INST" 'skip allocate' "install-HDD must not re-dd a sized unfinished image"
need "$INST" 'ps4-install-active' "install-HDD must stamp long watchdog"
need "$INST" 'ps4_slot_resolve_size_gb' "install-HDD must resolve size from SoT MAX"
need "$INST" 'ps4-arch-size-gb' "install-HDD must honor ps4-arch-size-gb"
need "$SLOT" 'ps4_slot_resolve_size_gb' "slot helper must resolve size SoT MAX"
need "$SLOT_SOT" 'ps4_slot_resolve_size_gb' "SoT slot helper must resolve size SoT MAX"
need "$E2" 'no ext superblock magic' "e2fsck/grow must skip unfinished images"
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
need "$SYNC" 'try "12' "sync initramfs stamp must be rev 12"
need "$SYNC" 'applyResolvedInstallGB' "sync must resolve install-gb from console SoT"

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — unfinished root-image guardrails incomplete"
  exit 1
fi
echo "OK — unfinished root image resumes installer (no loop0 STOPPED on zeros)"

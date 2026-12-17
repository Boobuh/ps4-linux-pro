#!/usr/bin/env bash
# NEVER-AGAIN: /ps4hdd and Arch / must stay full read-write.
# UFS onerror=lock flips the mount RO after inode-bitmap noise; remount RW every time.
# Prefer overwriting existing files on UFS (new inodes often I/O-error when CG0 is dirty).
set -euo pipefail

ensure_root_rw() {
  mount -o remount,rw,errors=continue / 2>/dev/null || mount -o remount,rw / 2>/dev/null || true
}

ensure_ps4hdd_rw() {
  if ! findmnt -n /ps4hdd >/dev/null 2>&1 && [[ ! -d /ps4hdd/system ]] && [[ ! -d /ps4hdd/home ]]; then
    echo "ensure-ps4hdd-rw: /ps4hdd not mounted — skip"
    return 0
  fi
  # Explicit rw remount; keep whatever onerror= the live mount already has (do NOT switch to panic).
  mount -o remount,rw /ps4hdd 2>/dev/null || true
  mount -o remount,rw,ufstype=ufs2 /ps4hdd 2>/dev/null || true
}

[[ "$(id -u)" -eq 0 ]] || exec sudo -n "$0" "$@"

ensure_root_rw
ensure_ps4hdd_rw

opts_root="$(findmnt -no OPTIONS / 2>/dev/null || true)"
opts_hdd="$(findmnt -no OPTIONS /ps4hdd 2>/dev/null || true)"
echo "root:  ${opts_root:-unknown}"
echo "ps4hdd:${opts_hdd:-unknown}"

case ",${opts_root}," in
  *,ro,*) echo "WARN: / still shows ro — check fstab errors=continue"; exit 1 ;;
esac
case ",${opts_hdd}," in
  *,ro,*) echo "WARN: /ps4hdd still shows ro after remount"; exit 1 ;;
esac

# Overwrite-existing probe (avoids ufs_new_inode on corrupted CG)
if [[ -f /ps4hdd/system/boot/ps4-boot-health ]]; then
  if printf 'BOOTING\n' >/ps4hdd/system/boot/ps4-boot-health 2>/dev/null; then
    echo "ps4hdd_OVERWRITE_OK"
  else
    echo "WARN: /ps4hdd remounted rw but overwrite still fails (UFS CG corruption?)"
    exit 1
  fi
fi
echo "PS4HDD_RW_OK"

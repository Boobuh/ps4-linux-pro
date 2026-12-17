#!/usr/bin/env bash
# Fix forever: systemd-remount-fs.service failing with
#   mount: /: can't find LABEL=ps4linux
#
# Root cause on psxitarch/PS4:
#   - /etc/fstab pointed at LABEL=ps4linux + ext4
#   - real root is /ps4hdd/home/Arch.img → /dev/loop0, TYPE=ext2, no label
#   - a bad sed once put options into the fstype column (ext4,errors=remount-ro)
#   - errors=remount-ro on known-dirty Arch.img → RO root → X/heal freeze (use continue)
#
# Safe to re-run. Installs itself to /usr/local/sbin for harden scripts.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

install -m755 "$0" /usr/local/sbin/ps4-fix-fstab-remount.sh 2>/dev/null || \
  cp -f "$0" /usr/local/sbin/ps4-fix-fstab-remount.sh 2>/dev/null || true
chmod 755 /usr/local/sbin/ps4-fix-fstab-remount.sh 2>/dev/null || true

ROOT_DEV="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
# Prefer backing loop UUID
if [[ -b /dev/loop0 ]] && findmnt -n / | grep -q loop0; then
  ROOT_DEV=/dev/loop0
fi
[[ -n "$ROOT_DEV" ]] || { echo "cannot detect root device" >&2; exit 1; }

ROOT_UUID="$(blkid -s UUID -o value "$ROOT_DEV" 2>/dev/null || true)"
ROOT_TYPE="$(blkid -s TYPE -o value "$ROOT_DEV" 2>/dev/null || findmnt -n -o FSTYPE / || echo ext2)"
[[ -n "$ROOT_UUID" ]] || { echo "cannot read UUID for $ROOT_DEV" >&2; exit 1; }

NEED_REWRITE=0
if ! grep -qE "^UUID=${ROOT_UUID}[[:space:]]+/[[:space:]]" /etc/fstab 2>/dev/null; then
  NEED_REWRITE=1
fi
if grep -qE 'LABEL=ps4linux|ext4,errors=remount-ro|errors=remount-ro' /etc/fstab 2>/dev/null; then
  NEED_REWRITE=1
fi
# Detect options wrongly glued into fstype field (3rd column contains a comma)
if awk '$1 !~ /^#/ && $2=="/" && $3 ~ /,/ { exit 0 } END { exit 1 }' /etc/fstab 2>/dev/null; then
  NEED_REWRITE=1
fi

if [[ "$NEED_REWRITE" -eq 1 ]]; then
  cp -a /etc/fstab "/etc/fstab.bak-remount-fix-$(date +%Y%m%d%H%M%S)"
  {
    echo "# PS4 Arch root = Arch.img (loop). Managed by ps4-fix-fstab-remount.sh"
    echo "# Do NOT use LABEL=ps4linux — image has no label; type is ${ROOT_TYPE}."
    echo "# errors=continue: bitmap noise must NOT remount-ro (SSH/X die)."
    echo "UUID=${ROOT_UUID}  /  ${ROOT_TYPE}  rw,relatime,errors=continue  0 1"
    echo "tmpfs  /tmp  tmpfs  defaults,nosuid,nodev  0 0"
    if findmnt -n /ps4hdd >/dev/null 2>&1 || [[ -b /dev/mapper/ps4hdd ]]; then
      echo "# /ps4hdd usually mounted by PS4 linux init; nofail avoids boot hangs."
      echo "/dev/mapper/ps4hdd  /ps4hdd  ufs  rw,relatime,ufstype=ufs2,onerror=lock,nofail,x-systemd.device-timeout=1s  0 0"
    fi
  } >/etc/fstab
  echo "Wrote /etc/fstab for UUID=${ROOT_UUID} (${ROOT_TYPE}) errors=continue"
else
  echo "fstab already correct for UUID=${ROOT_UUID}"
fi

mount -o remount,rw,errors=continue / 2>/dev/null || mount -o remount,rw / || true
# NEVER-AGAIN: UFS often lands RO (onerror=lock) — force full RW every run.
if findmnt -n /ps4hdd >/dev/null 2>&1 || [[ -d /ps4hdd/system ]]; then
  mount -o remount,rw /ps4hdd 2>/dev/null || true
fi
if [[ -x /usr/local/sbin/ps4-ensure-ps4hdd-rw.sh ]]; then
  /usr/local/sbin/ps4-ensure-ps4hdd-rw.sh || true
elif [[ -x "$(dirname "$0")/ensure-ps4hdd-rw.sh" ]]; then
  bash "$(dirname "$0")/ensure-ps4hdd-rw.sh" || true
fi

systemctl reset-failed systemd-remount-fs.service 2>/dev/null || true
if systemctl start systemd-remount-fs.service; then
  systemctl is-active systemd-remount-fs.service
  echo "REMOUNT_FS_OK"
else
  systemctl status systemd-remount-fs.service --no-pager -l | tail -25 >&2
  exit 1
fi

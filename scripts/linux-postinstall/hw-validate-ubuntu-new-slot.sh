#!/usr/bin/env bash
# Hardware validate: allocate Ubuntu.img new_slot from ubuntu.tar.xz without
# touching Arch.img. Run on PS4 as root (from Arch SSH) or via:
#   bash scripts/linux-postinstall/hw-validate-ubuntu-new-slot.sh psxita@10.0.1.11 [gb]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOST="${1:-}"
GB="${2:-50}"
SSH_KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
LOCAL_TAR="${ROOT}/downloads/ps4-linux-baikal/ubuntu.tar.xz"

REMOTE_BODY=$(cat <<'EOS'
set -euo pipefail
GB="${1:-50}"
ARCH=/ps4hdd/home/Arch.img
TARGET=/ps4hdd/home/Ubuntu.img
TAR=/ps4hdd/system/boot/ubuntu.tar.xz
META=/ps4hdd/system/boot/ps4-linux-ubuntu.meta
test -f "$ARCH"
test -f "$TAR"
ARCH_BEFORE=$(stat -c%s "$ARCH")
echo "Arch.img before=$ARCH_BEFORE"
echo "ubuntu.tar.xz=$(stat -c%s "$TAR") bytes"

if [ ! -f "$TARGET" ]; then
  echo "dd sparse Ubuntu.img ${GB}G…"
  dd if=/dev/null of="$TARGET" bs=1073741824 seek="$GB"
fi
LOOP=$(losetup -f)
losetup "$LOOP" "$TARGET"
if ! tune2fs -l "$LOOP" >/dev/null 2>&1; then
  echo "mkfs.ext2…"
  mkfs.ext2 -F "$LOOP"
fi
MNT=/mnt/ubuntu-slot-validate
mkdir -p "$MNT"
mount "$LOOP" "$MNT"
if [ ! -e "$MNT/sbin/init" ] && [ ! -e "$MNT/usr/lib/systemd/systemd" ] && [ ! -e "$MNT/lib/systemd/systemd" ]; then
  echo "extracting ubuntu.tar.xz…"
  tar -xJf "$TAR" -C "$MNT"
fi
mkdir -p "$MNT/etc/ps4-linux"
echo pending >"$MNT/etc/ps4-linux/first-boot"
if [ ! -e "$MNT/sbin/init" ] && [ -x "$MNT/usr/lib/systemd/systemd" ]; then
  mkdir -p "$MNT/sbin"
  ln -sf ../usr/lib/systemd/systemd "$MNT/sbin/init"
fi
if [ ! -e "$MNT/sbin/init" ] && [ -x "$MNT/lib/systemd/systemd" ]; then
  mkdir -p "$MNT/sbin"
  ln -sf ../lib/systemd/systemd "$MNT/sbin/init"
fi
test -e "$MNT/sbin/init" || test -e "$MNT/usr/lib/systemd/systemd"
# Spot-check Ubuntu identity
grep -qi '^ID=ubuntu' "$MNT/etc/os-release"
sync
umount "$MNT"
losetup -d "$LOOP"

{
  echo distro=ubuntu
  echo slot=ubuntu
  echo image="$TARGET"
  echo arch_gb="$GB"
  echo install_complete=1
} >"$META"
printf 'ubuntu\n' >/ps4hdd/system/boot/ps4-linux-active-slot.txt
printf 'ubuntu\n' >/ps4hdd/system/boot/ps4-linux-distro.txt
printf 'new_slot\n' >/ps4hdd/system/boot/ps4-linux-install-mode.txt
printf 'boot\n' >/ps4hdd/system/boot/ps4-linux-launch-intent.txt

ARCH_AFTER=$(stat -c%s "$ARCH")
UBU=$(stat -c%s "$TARGET")
echo "Arch.img after=$ARCH_AFTER Ubuntu.img=$UBU"
ls -lh "$ARCH" "$TARGET"
[ "$ARCH_BEFORE" = "$ARCH_AFTER" ] || { echo FATAL_ARCH_CHANGED; exit 1; }
echo HW_VALIDATE_NEW_SLOT_OK
EOS
)

if [[ -z "$HOST" ]]; then
  # Local (already on PS4 as root)
  bash -c "$REMOTE_BODY" -- "$GB"
  exit 0
fi

[[ -f "$LOCAL_TAR" ]] || { echo "missing $LOCAL_TAR"; exit 1; }
SSH=(ssh -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no "$HOST")
SCP=(scp -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no)

echo "=== upload ubuntu.tar.xz ==="
LOCAL_SZ=$(stat -f%z "$LOCAL_TAR" 2>/dev/null || stat -c%s "$LOCAL_TAR")
REMOTE_SZ=$("${SSH[@]}" "stat -c%s /ps4hdd/system/boot/ubuntu.tar.xz 2>/dev/null || echo 0")
if [[ "$REMOTE_SZ" != "$LOCAL_SZ" ]]; then
  "${SCP[@]}" "$LOCAL_TAR" "${HOST}:/tmp/ubuntu.tar.xz"
  "${SSH[@]}" "sudo mv /tmp/ubuntu.tar.xz /ps4hdd/system/boot/ubuntu.tar.xz && sudo chmod 644 /ps4hdd/system/boot/ubuntu.tar.xz"
else
  echo "remote archive already matches ($REMOTE_SZ B)"
fi

# Stage helpers
for f in ubuntu-baikal-firstboot-ps4.sh ps4-linux-slot.sh; do
  "${SCP[@]}" "$ROOT/scripts/linux-postinstall/$f" "${HOST}:/tmp/$f"
  "${SSH[@]}" "sudo mv /tmp/$f /ps4hdd/system/boot/$f && sudo chmod 755 /ps4hdd/system/boot/$f"
done
"${SCP[@]}" "$ROOT/downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh" "${HOST}:/tmp/install-HDD.sh"
"${SSH[@]}" "sudo mv /tmp/install-HDD.sh /ps4hdd/system/boot/install-HDD.sh && sudo chmod 755 /ps4hdd/system/boot/install-HDD.sh"

echo "=== new_slot validate ==="
"${SSH[@]}" "sudo bash -s -- $GB" <<<"$REMOTE_BODY"

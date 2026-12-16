#!/bin/bash
# Run ON the PS4 (root): customize noble cloud → ubuntu.tar.xz + new_slot Ubuntu.img.
# Does NOT delete or resize Arch.img.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

GB="${1:-50}"
REMOTE_WORK=/ps4hdd/system/boot/ubuntu-build
CLOUD="${REMOTE_WORK}/noble-root.tar.xz"
# Work on Arch ext2 root (/var) — Orbis UFS extract is extremely slow.
ROOTFS=/var/tmp/ubuntu-baikal-rootfs
OUT=/ps4hdd/system/boot/ubuntu.tar.xz

test -f "$CLOUD"
test -f /ps4hdd/home/Arch.img
ARCH_BEFORE=$(stat -c%s /ps4hdd/home/Arch.img)

rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
echo "=== extract cloud rootfs into $ROOTFS (ext2) ==="
set +e
tar -xJf "$CLOUD" -C "$ROOTFS" \
  --exclude=./dev --exclude=./proc --exclude=./sys --exclude=./run --exclude=./tmp
tar_ec=$?
set -e
test -f "$ROOTFS/etc/os-release"
echo "extract ok (tar exit=$tar_ec)"
mkdir -p "$ROOTFS"/{dev,proc,sys,run,tmp}

rm -f "$ROOTFS/etc/resolv.conf"
printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' >"$ROOTFS/etc/resolv.conf"

mount --bind /dev "$ROOTFS/dev"
mount --bind /proc "$ROOTFS/proc"
mount --bind /sys "$ROOTFS/sys"
cleanup() { umount -l "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys" 2>/dev/null || true; }
trap cleanup EXIT

echo "=== apt lean XFCE + essentials (native) ==="
# Prefer a fresh dpkg status if a previous run left locks/I/O errors.
rm -f "$ROOTFS/var/lib/dpkg/lock" "$ROOTFS/var/lib/dpkg/lock-frontend" \
  "$ROOTFS/var/cache/apt/archives/lock" 2>/dev/null || true
chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive bash -s <<'CHROOT'
set -euo pipefail
apt-get update -qq
# Lean desktop — full xfce4 meta pulls cups/sane/codecs and stressed Arch.img I/O.
apt-get install -y -qq \
  network-manager openssh-server sudo \
  xorg xserver-xorg-core xinit \
  xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-terminal \
  dbus-x11 nano curl ca-certificates locales
apt-get install -y -qq xserver-xorg-video-amdgpu mesa-vulkan-drivers || true
locale-gen en_US.UTF-8 || true
update-locale LANG=en_US.UTF-8 || true
systemctl disable cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true
systemctl mask cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true
id ps4linux >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,video,audio,netdev ps4linux
echo 'ps4linux:ps4linux' | chpasswd
echo 'ps4linux ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/ps4linux
chmod 440 /etc/sudoers.d/ps4linux
mkdir -p /etc/systemd/system/getty@tty1.service.d
cat >/etc/systemd/system/getty@tty1.service.d/override.conf <<'GETTY'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ps4linux --noclear %I $TERM
GETTY
cat >/home/ps4linux/.xinitrc <<'XINIT'
#!/bin/sh
exec startxfce4
XINIT
chmod 755 /home/ps4linux/.xinitrc
chown -R ps4linux:ps4linux /home/ps4linux
cat >/home/ps4linux/.bash_profile <<'PROF'
case "$(tty 2>/dev/null)" in
/dev/tty1)
  [ -z "${DISPLAY:-}" ] && [ -f "$HOME/.xinitrc" ] && exec startx
  ;;
esac
PROF
chown ps4linux:ps4linux /home/ps4linux/.bash_profile
systemctl enable NetworkManager.service || true
systemctl enable ssh.service || true
systemctl set-default multi-user.target || true
mkdir -p /etc/ps4-linux
echo pending >/etc/ps4-linux/first-boot
echo ubuntu-baikal >/etc/ps4-linux/distro-id
if [ ! -e /sbin/init ] && [ -x /usr/lib/systemd/systemd ]; then
  mkdir -p /sbin
  ln -sf ../usr/lib/systemd/systemd /sbin/init
fi
if [ ! -e /sbin/init ] && [ -x /lib/systemd/systemd ]; then
  mkdir -p /sbin
  ln -sf ../lib/systemd/systemd /sbin/init
fi
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
CHROOT

if [ -f /ps4hdd/system/boot/ubuntu-baikal-firstboot-ps4.sh ]; then
  mkdir -p "$ROOTFS/usr/local/sbin"
  cp -f /ps4hdd/system/boot/ubuntu-baikal-firstboot-ps4.sh \
    "$ROOTFS/usr/local/sbin/ubuntu-baikal-firstboot-ps4.sh"
  chmod 755 "$ROOTFS/usr/local/sbin/ubuntu-baikal-firstboot-ps4.sh"
fi

echo "=== pack ubuntu.tar.xz ==="
tar -C "$ROOTFS" \
  --exclude=./dev/* --exclude=./proc/* --exclude=./sys/* --exclude=./run/* --exclude=./tmp/* \
  -c . | xz -T0 -6 >"${OUT}.tmp"
mv -f "${OUT}.tmp" "$OUT"
sha256sum "$OUT" | awk '{print $1}' >"${OUT}.sha256"
ls -lh "$OUT"
echo "PACK_OK"

echo "=== new_slot Ubuntu.img (${GB}G) — Arch.img untouched ==="
TARGET=/ps4hdd/home/Ubuntu.img
META=/ps4hdd/system/boot/ps4-linux-ubuntu.meta
if [ ! -f "$TARGET" ]; then
  echo "allocating sparse Ubuntu.img…"
  dd if=/dev/null of="$TARGET" bs=1073741824 seek="$GB"
fi
LOOP=$(losetup -f)
losetup "$LOOP" "$TARGET"
if ! tune2fs -l "$LOOP" >/dev/null 2>&1; then
  echo "mkfs.ext2…"
  mkfs.ext2 -F "$LOOP"
fi
MNT=/mnt/ubuntu-slot
mkdir -p "$MNT"
mount "$LOOP" "$MNT"
if [ ! -e "$MNT/sbin/init" ] && [ ! -e "$MNT/usr/lib/systemd/systemd" ] && [ ! -e "$MNT/lib/systemd/systemd" ]; then
  echo "extracting into Ubuntu.img…"
  tar -xJf "$OUT" -C "$MNT"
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
cp "$META" /ps4hdd/system/boot/ps4-linux-installed.meta
printf 'ubuntu\n' >/ps4hdd/system/boot/ps4-linux-active-slot.txt
printf 'ubuntu\n' >/ps4hdd/system/boot/ps4-linux-distro.txt
printf 'new_slot\n' >/ps4hdd/system/boot/ps4-linux-install-mode.txt
printf 'boot\n' >/ps4hdd/system/boot/ps4-linux-launch-intent.txt

ARCH_AFTER=$(stat -c%s /ps4hdd/home/Arch.img)
UBU=$(stat -c%s /ps4hdd/home/Ubuntu.img)
echo "Arch.img before=$ARCH_BEFORE after=$ARCH_AFTER"
echo "Ubuntu.img=$UBU"
ls -lh /ps4hdd/home/Arch.img /ps4hdd/home/Ubuntu.img
if [ "$ARCH_BEFORE" != "$ARCH_AFTER" ]; then
  echo "FATAL: Arch.img size changed"
  exit 1
fi
echo "NEW_SLOT_OK"

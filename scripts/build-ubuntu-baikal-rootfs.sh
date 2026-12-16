#!/usr/bin/env bash
# Build Ubuntu 24.04 (noble) XFCE rootfs tarball for PS4 Baikal internal install.
# Output: downloads/ps4-linux-baikal/ubuntu.tar.xz (+ .sha256)
#
# Requires: Docker (linux/amd64). Run on Mac:
#   bash scripts/build-ubuntu-baikal-rootfs.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${ROOT}/downloads/ps4-linux-baikal"
OUT_TAR="${OUT_DIR}/ubuntu.tar.xz"
WORK_HOST="${OUT_DIR}/ubuntu-rootfs-work"
IMG="${PS4_UBUNTU_DOCKER_IMAGE:-ubuntu:24.04}"
SUITE=noble
MIRROR="${PS4_UBUNTU_MIRROR:-http://archive.ubuntu.com/ubuntu}"

mkdir -p "$OUT_DIR"
rm -rf "$WORK_HOST"
mkdir -p "$WORK_HOST"

INNER="$WORK_HOST/build-inner.sh"
cat >"$INNER" <<'INNER'
#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
SUITE="${SUITE:-noble}"
MIRROR="${MIRROR:-http://archive.ubuntu.com/ubuntu}"

apt-get update -qq
apt-get install -y -qq debootstrap xz-utils ca-certificates

ROOT=/work/rootfs
rm -rf "$ROOT"
mkdir -p "$ROOT"

echo "debootstrap $SUITE…"
debootstrap --arch=amd64 --variant=minbase "$SUITE" "$ROOT" "$MIRROR"

cat >"$ROOT/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main restricted universe multiverse
deb $MIRROR $SUITE-updates main restricted universe multiverse
deb $MIRROR $SUITE-security main restricted universe multiverse
EOF

mount --bind /dev "$ROOT/dev"
mount --bind /proc "$ROOT/proc"
mount --bind /sys "$ROOT/sys"
cleanup() { umount -l "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" 2>/dev/null || true; }
trap cleanup EXIT

chroot "$ROOT" env DEBIAN_FRONTEND=noninteractive bash -s <<'CHROOT'
set -euo pipefail
apt-get update -qq
apt-get install -y -qq \
  linux-firmware \
  network-manager openssh-server sudo \
  xfce4 xfce4-terminal xfce4-session \
  xorg xserver-xorg-video-amdgpu mesa-vulkan-drivers \
  dbus-x11 pulseaudio papirus-icon-theme \
  nano curl ca-certificates locales
locale-gen en_US.UTF-8
update-locale LANG=en_US.UTF-8

id ps4linux >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,video,audio,netdev ps4linux
echo "ps4linux:ps4linux" | chpasswd
echo "ps4linux ALL=(ALL) NOPASSWD:ALL" >/etc/sudoers.d/ps4linux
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

apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
CHROOT

if [ ! -e "$ROOT/sbin/init" ] && [ -x "$ROOT/lib/systemd/systemd" ]; then
  mkdir -p "$ROOT/sbin"
  ln -sf ../lib/systemd/systemd "$ROOT/sbin/init"
fi

echo "packing ubuntu.tar.xz…"
tar -C "$ROOT" -c . | xz -T0 -9 >/work/ubuntu.tar.xz
sha256sum /work/ubuntu.tar.xz | awk '{print $1}' >/work/ubuntu.tar.xz.sha256
ls -lh /work/ubuntu.tar.xz
INNER
chmod +x "$INNER"

echo "=== build Ubuntu ${SUITE} XFCE rootfs for Baikal ==="
echo "docker image: $IMG"
echo "output: $OUT_TAR"

docker run --rm --platform=linux/amd64 --privileged \
  -v "$WORK_HOST:/work" \
  -e SUITE="$SUITE" \
  -e MIRROR="$MIRROR" \
  "$IMG" \
  bash /work/build-inner.sh

cp -f "$WORK_HOST/ubuntu.tar.xz" "$OUT_TAR"
cp -f "$WORK_HOST/ubuntu.tar.xz.sha256" "${OUT_TAR}.sha256"
BYTES=$(stat -f%z "$OUT_TAR" 2>/dev/null || stat -c%s "$OUT_TAR")
SHA=$(cat "${OUT_TAR}.sha256")
cat >"${OUT_DIR}/ubuntu.tar.xz.meta.txt" <<META
distro=ubuntu
suite=$SUITE
desktop=xfce
bytes=$BYTES
sha256=$SHA
user=ps4linux
password=ps4linux
notes=Baikal neocine 5.4.247 — Mesa/amdgpu may need newer kernel for full 3D
META
echo "OK ubuntu.tar.xz bytes=$BYTES sha256=$SHA"
echo "Upload with: swift tools/ps4-linux-sync.swift upload  (when GoldHEN FTP is up)"

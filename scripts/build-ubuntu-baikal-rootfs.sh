#!/usr/bin/env bash
# Build Ubuntu 24.04 (noble) XFCE rootfs tarball for PS4 Baikal internal install.
# Output: downloads/ps4-linux-baikal/ubuntu.tar.xz (+ .sha256)
#
# Prefer cloud-image base (reliable under Docker Desktop / Rosetta). Debootstrap
# under qemu often dies with "tar failed" during package extract.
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
CLOUD_URL="${PS4_UBUNTU_CLOUD_URL:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64-root.tar.xz}"
METHOD="${PS4_UBUNTU_ROOTFS_METHOD:-fast}" # fast | cloud | debootstrap
CONTAINER_NAME="${PS4_UBUNTU_CONTAINER:-ps4-ubuntu-rootfs}"

mkdir -p "$OUT_DIR"
rm -rf "$WORK_HOST"
mkdir -p "$WORK_HOST"

# Reuse a previously downloaded cloud image if present next to work dir.
CLOUD_CACHE="${OUT_DIR}/ubuntu-cloud-work/noble-root.tar.xz"
CLOUD_URL="${PS4_UBUNTU_CLOUD_URL:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64-root.tar.xz}"
if [ -f "$CLOUD_CACHE" ] && [ "$(stat -f%z "$CLOUD_CACHE" 2>/dev/null || echo 0)" -gt 100000000 ]; then
  echo "reusing cached cloud image: $CLOUD_CACHE"
  cp -f "$CLOUD_CACHE" "$WORK_HOST/noble-root.tar.xz"
elif [ ! -f "$WORK_HOST/noble-root.tar.xz" ]; then
  echo "downloading cloud image…"
  mkdir -p "$(dirname "$CLOUD_CACHE")"
  curl -L --fail -o "$CLOUD_CACHE" "$CLOUD_URL"
  cp -f "$CLOUD_CACHE" "$WORK_HOST/noble-root.tar.xz"
fi

cp -f "${ROOT}/scripts/linux-postinstall/ubuntu-baikal-firstboot-ps4.sh" \
  "$WORK_HOST/ubuntu-baikal-firstboot-ps4.sh"

# Fast path: file customize only (no apt under Rosetta). XFCE via firstboot on console.
if [ "$METHOD" = fast ]; then
  cat >"$WORK_HOST/build-inner.sh" <<'FAST'
#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq xz-utils
ROOT=/rootfs
rm -rf "$ROOT"
mkdir -p "$ROOT"
set +e
tar -xJf /work/noble-root.tar.xz -C "$ROOT" --exclude=./dev --exclude=./proc --exclude=./sys --exclude=./run --exclude=./tmp
ec=$?
set -e
test -f "$ROOT/etc/os-release"
mkdir -p "$ROOT"/{dev,proc,sys,run,tmp}
rm -f "$ROOT/etc/resolv.conf"
printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' >"$ROOT/etc/resolv.conf"
mount --bind /dev "$ROOT/dev"
mount --bind /proc "$ROOT/proc"
mount --bind /sys "$ROOT/sys"
cleanup(){ umount -l "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" 2>/dev/null || true; }
trap cleanup EXIT
chroot "$ROOT" bash -s <<'CHROOT'
set -euo pipefail
id ps4linux >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo,video,audio,netdev ps4linux || useradd -m -s /bin/bash ps4linux
echo 'ps4linux:ps4linux' | chpasswd
echo 'ps4linux ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/ps4linux
chmod 440 /etc/sudoers.d/ps4linux
mkdir -p /etc/systemd/system/getty@tty1.service.d
cat >/etc/systemd/system/getty@tty1.service.d/override.conf <<'GETTY'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ps4linux --noclear %I $TERM
GETTY
systemctl enable ssh.service 2>/dev/null || systemctl enable sshd.service 2>/dev/null || true
systemctl enable systemd-networkd.service 2>/dev/null || true
systemctl disable cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true
systemctl mask cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true
mkdir -p /etc/ps4-linux /usr/local/sbin /etc/systemd/network
echo pending >/etc/ps4-linux/first-boot
echo ubuntu-baikal >/etc/ps4-linux/distro-id
cat >/etc/systemd/network/20-wired.network <<'NET'
[Match]
Name=e* en* eth*
[Network]
DHCP=yes
NET
if [ ! -e /sbin/init ] && [ -x /usr/lib/systemd/systemd ]; then
  mkdir -p /sbin; ln -sf ../usr/lib/systemd/systemd /sbin/init
fi
cat >/home/ps4linux/.xinitrc <<'XINIT'
#!/bin/sh
command -v startxfce4 >/dev/null 2>&1 && exec startxfce4
exec bash
XINIT
chmod 755 /home/ps4linux/.xinitrc
chown -R ps4linux:ps4linux /home/ps4linux 2>/dev/null || true
CHROOT
cp -f /work/ubuntu-baikal-firstboot-ps4.sh "$ROOT/usr/local/sbin/ubuntu-baikal-firstboot-ps4.sh"
chmod 755 "$ROOT/usr/local/sbin/ubuntu-baikal-firstboot-ps4.sh"
tar -C "$ROOT" --exclude=./dev/* --exclude=./proc/* --exclude=./sys/* --exclude=./run/* --exclude=./tmp/* -c . | xz -T0 -6 >/work/ubuntu.tar.xz
sha256sum /work/ubuntu.tar.xz | awk '{print $1}' >/work/ubuntu.tar.xz.sha256
ls -lh /work/ubuntu.tar.xz
echo BUILD_OK
FAST
  chmod +x "$WORK_HOST/build-inner.sh"
  echo "=== build Ubuntu ${SUITE} (fast cloud customize) for Baikal ==="
  docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
  docker run --name "$CONTAINER_NAME" --platform=linux/amd64 --privileged \
    -v "$WORK_HOST:/work" "$IMG" bash /work/build-inner.sh
  ec=$(docker inspect -f '{{.State.ExitCode}}' "$CONTAINER_NAME" 2>/dev/null || echo 1)
  if [ "$ec" != "0" ] || [ ! -f "$WORK_HOST/ubuntu.tar.xz" ]; then
    echo "BUILD_FAIL exit=$ec"; docker logs "$CONTAINER_NAME" 2>&1 | tail -40; exit 1
  fi
  cp -f "$WORK_HOST/ubuntu.tar.xz" "$OUT_TAR"
  cp -f "$WORK_HOST/ubuntu.tar.xz.sha256" "${OUT_TAR}.sha256"
  BYTES=$(stat -f%z "$OUT_TAR" 2>/dev/null || stat -c%s "$OUT_TAR")
  SHA=$(cat "${OUT_TAR}.sha256")
  cat >"${OUT_DIR}/ubuntu.tar.xz.meta.txt" <<META
distro=ubuntu
suite=$SUITE
desktop=xfce-firstboot
method=fast
bytes=$BYTES
sha256=$SHA
user=ps4linux
password=ps4linux
notes=Cloud base; lean XFCE on firstboot. Baikal neocine Mesa caveats apply
META
  echo "OK ubuntu.tar.xz bytes=$BYTES sha256=$SHA"
  docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
  exit 0
fi

INNER="$WORK_HOST/build-inner.sh"
cat >"$INNER" <<'INNER'
#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
SUITE="${SUITE:-noble}"
MIRROR="${MIRROR:-http://archive.ubuntu.com/ubuntu}"
METHOD="${METHOD:-cloud}"
CLOUD_URL="${CLOUD_URL:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64-root.tar.xz}"

apt-get update -qq
apt-get install -y -qq xz-utils ca-certificates curl
if [ "$METHOD" = debootstrap ]; then
  apt-get install -y -qq debootstrap
fi

# Extract on container-local disk (NOT the Mac bind mount). virtiofs/osxfs
# cannot mknod device nodes and often breaks ownership on special files.
ROOT=/rootfs
rm -rf "$ROOT"
mkdir -p "$ROOT"

if [ "$METHOD" = cloud ]; then
  if [ ! -f /work/noble-root.tar.xz ]; then
    echo "downloading cloud rootfs…"
    curl -L --fail -o /work/noble-root.tar.xz "$CLOUD_URL"
  fi
  echo "extracting cloud rootfs into container FS…"
  # Skip /dev nodes (we bind-mount host /dev for chroot). Tolerate snapd void quirks.
  set +e
  tar -xJf /work/noble-root.tar.xz -C "$ROOT" \
    --exclude=./dev \
    --exclude=./proc \
    --exclude=./sys \
    --exclude=./run \
    --exclude=./tmp
  tar_ec=$?
  set -e
  if [ ! -f "$ROOT/etc/os-release" ]; then
    echo "FATAL: cloud extract produced no /etc/os-release (tar exit=$tar_ec)"
    exit 1
  fi
  echo "cloud extract ok (tar exit=$tar_ec); os-release present"
  mkdir -p "$ROOT"/{dev,proc,sys,run,tmp}
else
  echo "debootstrap $SUITE…"
  debootstrap --arch=amd64 --variant=minbase "$SUITE" "$ROOT" "$MIRROR"
fi

cat >"$ROOT/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main restricted universe multiverse
deb $MIRROR $SUITE-updates main restricted universe multiverse
deb $MIRROR $SUITE-security main restricted universe multiverse
EOF

# Ensure DNS for chroot apt (cloud images may ship empty/broken resolv.conf symlink)
rm -f "$ROOT/etc/resolv.conf"
printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' >"$ROOT/etc/resolv.conf"

mount --bind /dev "$ROOT/dev"
mount --bind /proc "$ROOT/proc"
mount --bind /sys "$ROOT/sys"
cleanup() { umount -l "$ROOT/dev" "$ROOT/proc" "$ROOT/sys" 2>/dev/null || true; }
trap cleanup EXIT

chroot "$ROOT" env DEBIAN_FRONTEND=noninteractive bash -s <<'CHROOT'
set -euo pipefail
apt-get update -qq
# Lean XFCE stack (avoid full xfce4 meta → cups/scanner/codec bloat + I/O stress).
apt-get install -y -qq \
  network-manager openssh-server sudo \
  xorg xserver-xorg-core xinit \
  xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-terminal \
  dbus-x11 \
  nano curl ca-certificates locales
# Optional GPU userspace — ignore failure on constrained kernels/images.
apt-get install -y -qq xserver-xorg-video-amdgpu mesa-vulkan-drivers || true
locale-gen en_US.UTF-8 || true
update-locale LANG=en_US.UTF-8 || true

# Drop cloud-init first-boot noise; PS4 boots from loop-mounted image.
systemctl disable cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true
systemctl mask cloud-init cloud-init-local cloud-config cloud-final 2>/dev/null || true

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

# First-boot hook placeholder (apt path gated by os-release on console)
mkdir -p /usr/local/sbin
cat >/usr/local/sbin/ps4-ubuntu-firstboot.sh <<'FB'
#!/bin/sh
# Lightweight marker; full apt postinstall lives in overlays/scripts.
[ -f /etc/ps4-linux/first-boot ] || exit 0
rm -f /etc/ps4-linux/first-boot
touch /etc/ps4-linux/first-boot-done
FB
chmod 755 /usr/local/sbin/ps4-ubuntu-firstboot.sh

apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
CHROOT

if [ ! -e "$ROOT/sbin/init" ] && [ -x "$ROOT/lib/systemd/systemd" ]; then
  mkdir -p "$ROOT/sbin"
  ln -sf ../lib/systemd/systemd "$ROOT/sbin/init"
fi

echo "packing ubuntu.tar.xz…"
# Exclude host bind mounts / ephemeral
tar -C "$ROOT" \
  --exclude=./dev/* \
  --exclude=./proc/* \
  --exclude=./sys/* \
  --exclude=./run/* \
  --exclude=./tmp/* \
  -c . | xz -T0 -6 >/work/ubuntu.tar.xz
sha256sum /work/ubuntu.tar.xz | awk '{print $1}' >/work/ubuntu.tar.xz.sha256
ls -lh /work/ubuntu.tar.xz
echo BUILD_OK
INNER
chmod +x "$INNER"

echo "=== build Ubuntu ${SUITE} XFCE rootfs for Baikal ==="
echo "method: $METHOD"
echo "docker image: $IMG"
echo "output: $OUT_TAR"

docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
docker run --name "$CONTAINER_NAME" --platform=linux/amd64 --privileged \
  -v "$WORK_HOST:/work" \
  -e SUITE="$SUITE" \
  -e MIRROR="$MIRROR" \
  -e METHOD="$METHOD" \
  -e CLOUD_URL="$CLOUD_URL" \
  "$IMG" \
  bash /work/build-inner.sh

ec=$(docker inspect -f '{{.State.ExitCode}}' "$CONTAINER_NAME" 2>/dev/null || echo 1)
docker logs "$CONTAINER_NAME" 2>&1 | tail -40
if [ "$ec" != "0" ] || [ ! -f "$WORK_HOST/ubuntu.tar.xz" ]; then
  echo "BUILD_FAIL exit=$ec"
  exit 1
fi

cp -f "$WORK_HOST/ubuntu.tar.xz" "$OUT_TAR"
cp -f "$WORK_HOST/ubuntu.tar.xz.sha256" "${OUT_TAR}.sha256"
BYTES=$(stat -f%z "$OUT_TAR" 2>/dev/null || stat -c%s "$OUT_TAR")
SHA=$(cat "${OUT_TAR}.sha256")
cat >"${OUT_DIR}/ubuntu.tar.xz.meta.txt" <<META
distro=ubuntu
suite=$SUITE
desktop=xfce
method=$METHOD
bytes=$BYTES
sha256=$SHA
user=ps4linux
password=ps4linux
notes=Baikal neocine 5.4.247 — Mesa/amdgpu may need newer kernel for full 3D
META
echo "OK ubuntu.tar.xz bytes=$BYTES sha256=$SHA"
echo "Upload with: swift tools/ps4-linux-sync.swift upload  (when GoldHEN FTP is up)"
docker rm -f "$CONTAINER_NAME" 2>/dev/null || true

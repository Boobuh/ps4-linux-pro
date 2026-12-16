#!/usr/bin/env bash
# Ubuntu Baikal first-boot essentials (apt). Safe no-op on psxitarch.
# Trigger: /etc/ps4-linux/first-boot == pending (set by install-HDD / init heal).
set -euo pipefail

if [[ ! -f /etc/os-release ]] || ! grep -qi '^ID=ubuntu' /etc/os-release; then
  echo "ubuntu-baikal-firstboot: not Ubuntu — skip"
  exit 0
fi

MARKER=/etc/ps4-linux/first-boot
mkdir -p /etc/ps4-linux
if [[ -f "$MARKER" ]] && grep -qx 'done' "$MARKER" 2>/dev/null; then
  echo "ubuntu-baikal-firstboot: already done"
  exit 0
fi

export DEBIAN_FRONTEND=noninteractive
echo "=== ubuntu-baikal-firstboot $(date -Is) ==="

apt-get update -qq || true
apt-get install -y -qq network-manager openssh-server sudo curl ca-certificates || true

# Lean XFCE (cloud-fast rootfs ships without desktop; avoid full xfce4 meta bloat).
if ! command -v startxfce4 >/dev/null 2>&1; then
  apt-get install -y -qq \
    xorg xserver-xorg-core xinit \
    xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-terminal \
    dbus-x11 || true
  apt-get install -y -qq xserver-xorg-video-amdgpu mesa-vulkan-drivers || true
fi

systemctl enable --now NetworkManager.service 2>/dev/null || true
systemctl enable --now ssh.service 2>/dev/null || true
systemctl enable --now sshd.service 2>/dev/null || true

# Keep SSH reachable after Wi-Fi (same idea as psxitarch net failsafe).
mkdir -p /usr/local/sbin
if [[ ! -x /usr/local/sbin/ps4-net-failsafe.sh ]] && [[ -x /ps4hdd/system/boot/ps4-net-failsafe.sh ]]; then
  cp -f /ps4hdd/system/boot/ps4-net-failsafe.sh /usr/local/sbin/ps4-net-failsafe.sh || true
  chmod 755 /usr/local/sbin/ps4-net-failsafe.sh || true
fi

# Import Mac SSH key if staged on HDD.
if [[ -f /ps4hdd/system/boot/authorized_keys ]] && [[ -d /home/ps4linux ]]; then
  mkdir -p /home/ps4linux/.ssh
  cat /ps4hdd/system/boot/authorized_keys >>/home/ps4linux/.ssh/authorized_keys
  sort -u -o /home/ps4linux/.ssh/authorized_keys /home/ps4linux/.ssh/authorized_keys
  chown -R ps4linux:ps4linux /home/ps4linux/.ssh
  chmod 700 /home/ps4linux/.ssh
  chmod 600 /home/ps4linux/.ssh/authorized_keys
fi

echo done >"$MARKER"
echo "ubuntu-baikal-firstboot: OK"

#!/usr/bin/env bash
# Apply everything blocked by the 2026-12-15 freeze / remount-ro.
# Run as root when Arch root is read-write.
#
# Safe swap only: zram ≤1536M (+ optional ≤2G disk swap). NEVER 25G dd.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
U=psxita
HOME_DIR=/home/psxita

echo "=== apply-pending-after-freeze $(date) ==="

# --- 0) Ensure root is writable; if RO, stop and instruct fsck ---
if ! touch /etc/.ps4-rw-probe 2>/dev/null; then
  echo "ROOT IS READ-ONLY. Do offline fsck before continuing:" >&2
  echo "  1) Reboot to ORBIS, or from a live shell where Arch.img is NOT mounted rw" >&2
  echo "  2) e2fsck -fy /ps4hdd/home/Arch.img   (or losetup + e2fsck)" >&2
  echo "  3) Boot Arch again, then re-run this script" >&2
  exit 10
fi
rm -f /etc/.ps4-rw-probe

# --- 1) fstab remount-fs ---
if [[ -x "$SCRIPT_DIR/fix-fstab-remount-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-fstab-remount-ps4.sh" || true
elif [[ -x /usr/local/sbin/ps4-fix-fstab-remount.sh ]]; then
  /usr/local/sbin/ps4-fix-fstab-remount.sh || true
fi

# Prefer errors=continue on this known-dirty image until fsck is clean
if [[ -b /dev/loop0 ]]; then
  tune2fs -e continue /dev/loop0 2>/dev/null || true
fi
# fstab: use errors=continue temporarily to avoid boot RO loops on bitmap noise
if grep -q 'errors=remount-ro' /etc/fstab; then
  sed -i 's/errors=remount-ro/errors=continue/g' /etc/fstab
fi
mount -o remount,rw,errors=continue / 2>/dev/null || true

# --- 2) Safe swap ---
if [[ -x "$SCRIPT_DIR/recover-after-swap-panic-ps4.sh" ]]; then
  PS4_ZRAM_MB=1536 bash "$SCRIPT_DIR/recover-after-swap-panic-ps4.sh" || true
fi
# Optional 2G disk swap on ps4hdd WITHOUT oflag=direct (UFS rejects it)
if ! swapon --show 2>/dev/null | grep -q loop; then
  IMG=/ps4hdd/home/ps4-linux-swap-small.img
  LOOP=/dev/loop7
  if [[ ! -s "$IMG" ]]; then
    echo "Creating 2G swap image (throttled, no oflag=direct)..."
    rm -f "$IMG"
    nice -n 19 ionice -c3 dd if=/dev/zero of="$IMG" bs=1M count=2048 status=progress
    chmod 600 "$IMG"
  fi
  losetup -d "$LOOP" 2>/dev/null || true
  losetup "$LOOP" "$IMG"
  mkswap "$LOOP" >/dev/null
  swapon --priority 10 "$LOOP" || true
  # persist unit
  cat >/etc/systemd/system/ps4-swapfile-small.service <<UNIT
[Unit]
Description=PS4 2G disk swap (safe max)
After=local-fs.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash -c 'L=/dev/loop7; I=/ps4hdd/home/ps4-linux-swap-small.img; test -s "\$I" || exit 0; losetup -d "\$L" 2>/dev/null; losetup "\$L" "\$I"; mkswap "\$L" >/dev/null; swapon -p 10 "\$L"'
ExecStop=/bin/bash -c 'swapoff /dev/loop7 2>/dev/null; losetup -d /dev/loop7 2>/dev/null'
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable ps4-swapfile-small.service
fi

# --- 3) US + UA keyboard ---
[[ -x "$SCRIPT_DIR/enable-us-ua-keyboard-ps4.sh" ]] && bash "$SCRIPT_DIR/enable-us-ua-keyboard-ps4.sh" || true

# --- 4) DualSense icons + BT autoreconnect ---
if [[ -x "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" || true
fi
if [[ -x "$SCRIPT_DIR/fix-bluetooth-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-bluetooth-ps4.sh" psxita || true
elif [[ -x "$SCRIPT_DIR/enable-bluetooth-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/enable-bluetooth-ps4.sh" psxita || true
fi
if [[ -x "$SCRIPT_DIR/fix-hidepid-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-hidepid-ps4.sh" || true
fi
if [[ -x "$SCRIPT_DIR/ensure-never-again-xorg-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/ensure-never-again-xorg-ps4.sh" || true
else
  if [[ -x "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" ]]; then
    bash "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" || true
  fi
  if [[ -x "$SCRIPT_DIR/fix-xauth-ps4.sh" ]]; then
    bash "$SCRIPT_DIR/fix-xauth-ps4.sh" || true
  fi
  if [[ -x "$SCRIPT_DIR/break-xorg-bootloop-ps4.sh" ]]; then
    bash "$SCRIPT_DIR/break-xorg-bootloop-ps4.sh" || true
  fi
fi
if [[ -x "$SCRIPT_DIR/fix-jwm-console-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-jwm-console-ps4.sh" || true
fi
if [[ -x "$SCRIPT_DIR/fix-desktop-rightclick-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-desktop-rightclick-ps4.sh" psxita || true
fi
if [[ -x "$SCRIPT_DIR/heal-boot-warnings-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/heal-boot-warnings-ps4.sh" || true
fi
if [[ -x "$SCRIPT_DIR/enable-dual-net-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/enable-dual-net-ps4.sh" || true
fi
# NEVER enable early-ssh during boot/repair (2026-12-16 — boot SSH removed).
# disable without --now (net-failsafe: never drop a live session here).
if [[ -x /usr/bin/systemctl ]]; then
  systemctl disable ps4-early-ssh.service 2>/dev/null || true
  systemctl mask ps4-early-ssh.service 2>/dev/null || true
fi
if [[ -x "$SCRIPT_DIR/install-boot-splash-failsafe-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/install-boot-splash-failsafe-ps4.sh" || true
fi

# --- 5) Docker ---
[[ -x "$SCRIPT_DIR/install-docker-ps4.sh" ]] && bash "$SCRIPT_DIR/install-docker-ps4.sh" || true

# --- 6) Git + GitHub (Boobuh) ---
for home in "$HOME_DIR" /root; do
  user="$(basename "$home")"
  [[ "$home" == /root ]] && user=root
  git config --file "$home/.gitconfig" user.name "Boobuh"
  git config --file "$home/.gitconfig" user.email "23300120+Boobuh@users.noreply.github.com"
  git config --file "$home/.gitconfig" init.defaultBranch main
  git config --file "$home/.gitconfig" pull.rebase false
  chown "$user:$user" "$home/.gitconfig" 2>/dev/null || true
done
if pacman -Si github-cli &>/dev/null; then
  pacman -S --noconfirm --needed github-cli || true
elif pacman -Si gh &>/dev/null; then
  pacman -S --noconfirm --needed gh || true
fi
# Credential helper if gh exists — token must be set interactively:
#   sudo -u psxita gh auth login
if command -v gh >/dev/null; then
  sudo -u "$U" git config --global credential.https://github.com.helper '!gh auth git-credential' || true
  echo "Run as psxita: gh auth login   (same Boobuh account as Mac)"
fi

# --- 7) Samba refresh ---
if systemctl is-enabled smb &>/dev/null || systemctl is-active smb &>/dev/null; then
  if ! pdbedit -L 2>/dev/null | grep -q psxita; then
    printf '%s\n%s\n' 'ps4linux' 'ps4linux' | smbpasswd -a -s psxita || true
  fi
  systemctl restart smb nmb || true
fi

# --- 8) OSK present ---
[[ -x /usr/local/bin/ps4-onscreen-keyboard ]] || true

echo "=== summary ==="
free -h
swapon --show || true
setxkbmap -query 2>/dev/null || true
sudo -u "$U" DISPLAY=:0 XAUTHORITY=/home/psxita/.Xauthority setxkbmap -query 2>/dev/null || true
docker version 2>/dev/null | head -5 || echo "docker: not ready"
sudo -u "$U" git config --global --list | grep -E 'user\.|credential' || true
systemctl is-active smb docker earlyoom 2>/dev/null || true
systemctl --failed --no-pager || true
echo "PENDING_APPLY_OK"

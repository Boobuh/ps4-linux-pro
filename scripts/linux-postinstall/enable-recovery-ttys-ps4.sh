#!/bin/bash
# PS4_SUDO_ELEVATE
# Install recovery getty drop-ins for tty2/tty3 (Ctrl+Alt+F2 when desktop is dead).
# NEVER start them while X/jwm owns the desktop — active recovery gettys steal seat0
# and kill USB keyboard/mouse in X (proven 2026-12-16).
# Manual rescue: systemctl start getty@tty2
# DualShock cannot send Ctrl+Alt+F2 — use a USB keyboard.
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set -euo pipefail

desktop_up=0
if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1 || pgrep -x Xorg >/dev/null 2>&1; then
  desktop_up=1
fi

for n in 2 3; do
  mkdir -p "/etc/systemd/system/getty@tty${n}.service.d"
  cat >"/etc/systemd/system/getty@tty${n}.service.d/ps4-recovery.conf" <<EOF
[Unit]
Description=PS4 recovery getty on tty${n} (Ctrl+Alt+F${n})
# Do not pull these in automatically while desktop owns seat0.
[Service]
# Root login without password for rescue — same class of risk as early SSH.
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I \$TERM
Type=idle
Restart=always
RestartSec=2
EOF
  systemctl daemon-reload 2>/dev/null || true
  # Keep unit available for manual start; do not enable-on-boot (steals seat0).
  systemctl disable "getty@tty${n}.service" 2>/dev/null || true
  if [ "$desktop_up" = 1 ]; then
    systemctl stop "getty@tty${n}.service" 2>/dev/null || true
  fi
done

# Hint on tty1 console when possible
mkdir -p /etc/issue.d 2>/dev/null || true
if [ -x /usr/local/sbin/ps4-install-power-binaries.sh ]; then
  /usr/local/sbin/ps4-install-power-binaries.sh 2>/dev/null || true
elif [ -x /ps4hdd/system/boot/ps4-install-power-binaries.sh ]; then
  bash /ps4hdd/system/boot/ps4-install-power-binaries.sh 2>/dev/null || true
fi
{
  printf '%s\n' \
    '' \
    'PS4 Linux recovery: SSH root@10.0.1.11 or: systemctl start getty@tty2' \
    '  Orbis reboot: sudo bash /tmp/ps4-orbis-reboot.sh'
} >/etc/issue.d/ps4-recovery.issue 2>/dev/null || true

if [ "$desktop_up" = 1 ]; then
  echo "OK — recovery drop-ins installed; getty@tty2/3 stopped (desktop owns seat0)"
else
  echo "OK — recovery drop-ins installed; start manually: systemctl start getty@tty2"
fi

#!/usr/bin/env bash
# Fix forever: startx / Xorg "xauth" + log-rotate failures on psxitarch (psxita).
#
# Common messages:
#   xauth: file .../.Xauthority does not exist
#   xauth: timeout in locking authority file
#   Authorization required, but no authorization protocol specified
#   Fatal server error: Cannot move old log file ".../Xorg.0.log" to ".../Xorg.0.log.old"
#
# Causes on this console: remount-ro / dirty Arch.img after panic left root RO, so
# Xorg cannot rename its log; also broken ~/.Xauthority /tmp/serverauth.* locks.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${1:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
HOME_DIR="${HOME_DIR:-/home/$U}"

echo "=== fix-xauth-ps4 $(date) user=$U ==="

# Root must be writable (Xorg log rename + xauth both need this)
if ! touch /etc/.ps4-xauth-probe 2>/dev/null; then
  echo "ROOT IS READ-ONLY — remount or e2fsck Arch.img first" >&2
  mount -o remount,rw,errors=continue / 2>/dev/null || true
  touch /etc/.ps4-xauth-probe 2>/dev/null || { echo "still RO" >&2; exit 10; }
fi
rm -f /etc/.ps4-xauth-probe

# Stop a half-dead X before touching logs/locks
pkill -x Xorg 2>/dev/null || true
pkill -x X 2>/dev/null || true
sleep 0.5

# --- Xorg "Cannot move old log file" — FULL perms ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -x "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" || true
elif [[ -x /usr/local/sbin/fix-xorg-log-perms-ps4.sh ]]; then
  bash /usr/local/sbin/fix-xorg-log-perms-ps4.sh || true
else
  umask 000
  mkdir -p /var/log /tmp /home/"$U"/.local/share/xorg 2>/dev/null || true
  chmod 1777 /tmp
  chmod 755 /var/log 2>/dev/null || true
  rm -f /var/log/Xorg.*.log /var/log/Xorg.*.log.old /tmp/Xorg.*.log /tmp/Xorg.*.log.old 2>/dev/null || true
  rm -f "$HOME_DIR"/.local/share/xorg/Xorg.*.log "$HOME_DIR"/.local/share/xorg/Xorg.*.log.old 2>/dev/null || true
fi
touch /var/log/.ps4-xorg-probe /tmp/.ps4-xorg-probe 2>/dev/null || {
  echo "/var/log or /tmp not writable after remount — check mount / df" >&2
  mount | grep ' / '; df -h / /var /tmp 2>/dev/null || true
  exit 11
}
rm -f /var/log/.ps4-xorg-probe /tmp/.ps4-xorg-probe

# Clear stale locks + broken authority files
rm -f /tmp/.X*-lock /tmp/.X11-unix/X*-lock 2>/dev/null || true
rm -f "$HOME_DIR/.Xauthority" "$HOME_DIR/.Xauthority-"*-"$HOSTNAME"* 2>/dev/null || true
rm -f /root/.Xauthority 2>/dev/null || true
# Stale startx cookies (recreated next startx)
rm -f /tmp/serverauth.* 2>/dev/null || true
# xauth lock leftovers
find "$HOME_DIR" /tmp -maxdepth 1 \( -name '.Xauthority-c' -o -name '.Xauthority-l' -o -name '.Xauthority-n' \) 2>/dev/null | xargs -r rm -f

# Fresh empty authority, correct owner (startx will add the cookie)
install -m 600 -o "$U" -g "$U" /dev/null "$HOME_DIR/.Xauthority"
# Ensure home is owned correctly (RO remount often left root-owned scraps)
chown -R "$U:$U" "$HOME_DIR" 2>/dev/null || chown "$U:$U" "$HOME_DIR" "$HOME_DIR/.Xauthority" 2>/dev/null || true

# /tmp must be sticky + world-writable for serverauth
chmod 1777 /tmp 2>/dev/null || true
mkdir -p /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix
chown root:root /tmp/.X11-unix

# xinitrc must end in a WM (JWM)
if [[ ! -f "$HOME_DIR/.xinitrc" ]] || ! grep -q 'jwm\|startxfce\|exec ' "$HOME_DIR/.xinitrc" 2>/dev/null; then
  printf '%s\n' 'exec /usr/bin/jwm' >"$HOME_DIR/.xinitrc"
  chown "$U:$U" "$HOME_DIR/.xinitrc"
fi

# Optional: silence noisy xauth merge failures in startx by ensuring xauth binary works
if command -v runuser >/dev/null; then
  runuser -u "$U" -- bash -lc 'xauth generate :0 . trusted 2>/dev/null || true' || true
fi

# getty autologin → startx path (psxitarch)
if [[ -d /etc/systemd/system/getty@tty1.service.d ]] || systemctl cat getty@tty1.service >/dev/null 2>&1; then
  systemctl restart getty@tty1.service 2>/dev/null || true
fi

echo "OK — cleared Xorg logs + Xauthority; next login/startx should work"
echo "If HDMI still blank: Ctrl+Alt+F1 or: systemctl restart getty@tty1"
ls -la "$HOME_DIR/.Xauthority" /var/log/Xorg* /tmp/.X11-unix 2>&1 | head -15

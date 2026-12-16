#!/usr/bin/env bash
# Fix forever: Xorg "Cannot move old log file" / xauth lock / remount-ro.
# Delegates to ps4-fix-permissions.sh (targeted chown ONLY — never -R).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

echo "=== fix-xorg-log-perms-ps4 $(date) ==="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -x "$SCRIPT_DIR/ps4-fix-permissions.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-fix-permissions.sh" psxita || true
elif [[ -x /usr/local/sbin/ps4-fix-permissions.sh ]]; then
  /usr/local/sbin/ps4-fix-permissions.sh psxita || true
elif [[ -x "$SCRIPT_DIR/ps4-fix-xorg-wrap-devnull.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-fix-xorg-wrap-devnull.sh" psxita || true
fi

if ! touch /etc/.ps4-xorg-rw-probe 2>/dev/null; then
  echo "ROOT STILL READ-ONLY — offline e2fsck Arch.img required" >&2
  exit 10
fi
rm -f /etc/.ps4-xorg-rw-probe

# Persist early prep unit (calls permissions, not chown -R)
install -m 0755 "$SCRIPT_DIR/ps4-fix-permissions.sh" /usr/local/sbin/ps4-fix-permissions.sh 2>/dev/null || true
install -m 0755 "$SCRIPT_DIR/ps4-fix-xorg-wrap-devnull.sh" /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh 2>/dev/null || true
if [[ -f "$SCRIPT_DIR/ps4-xorg-log-prep.sh" ]]; then
  install -m 0755 "$SCRIPT_DIR/ps4-xorg-log-prep.sh" /usr/local/sbin/ps4-xorg-log-prep.sh
fi

cat >/etc/systemd/system/ps4-xorg-log-prep.service <<'EOF'
[Unit]
Description=PS4 Xorg/home permissions before display
DefaultDependencies=no
After=local-fs.target
Before=display-manager.service getty@tty1.service graphical.target
ConditionPathExists=/usr/local/sbin/ps4-xorg-log-prep.sh

[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-xorg-log-prep.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
WantedBy=graphical.target
EOF
systemctl daemon-reload
systemctl enable ps4-xorg-log-prep.service
systemctl start ps4-xorg-log-prep.service 2>/dev/null || true

touch /tmp/Xorg.0.log
mv -f /tmp/Xorg.0.log /tmp/Xorg.0.log.old
rm -f /tmp/Xorg.0.log.old
echo "OK — Xorg log rename works on /tmp (no chown -R)"

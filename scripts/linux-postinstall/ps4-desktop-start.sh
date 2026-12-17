#!/bin/bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# If old oneshot still invokes this: prep only + restart getty. Never runuser startx.
HDD=/ps4hdd/system/boot
# Unified SoT — never truncate (legacy desktop-start.log is a symlink)
: >>"$HDD/ps4-boot.log" 2>/dev/null || true
echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] === legacy desktop-start → desktop-pre ===" >>"$HDD/ps4-boot.log" 2>/dev/null || true
if [ -x /usr/local/sbin/ps4-desktop-pre.sh ]; then
  /usr/local/sbin/ps4-desktop-pre.sh
elif [ -x "$HDD/ps4-desktop-pre.sh" ]; then
  bash "$HDD/ps4-desktop-pre.sh"
fi
[ -x /usr/local/sbin/ps4-desktop-mark-success.sh ] && /usr/local/sbin/ps4-desktop-mark-success.sh || true
exit 0

#!/bin/bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# If old oneshot still invokes this: prep only + restart getty. Never runuser startx.
HDD=/ps4hdd/system/boot
# LOGGER-ONLY — never echo >>ps4-boot.log
# shellcheck disable=SC1091
. /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
if command -v ps4_boot_log >/dev/null 2>&1; then
  ps4_boot_log desktop "=== legacy desktop-start → desktop-pre ==="
elif [ -x /usr/local/sbin/ps4-boot-log.sh ]; then
  PS4_BLOG_STAGE=desktop PS4_BLOG_FORCE=1 /usr/local/sbin/ps4-boot-log.sh info \
    "=== legacy desktop-start → desktop-pre ===" >/dev/null 2>&1 || true
fi
if [ -x /usr/local/sbin/ps4-desktop-pre.sh ]; then
  /usr/local/sbin/ps4-desktop-pre.sh
elif [ -x "$HDD/ps4-desktop-pre.sh" ]; then
  bash "$HDD/ps4-desktop-pre.sh"
fi
[ -x /usr/local/sbin/ps4-desktop-mark-success.sh ] && /usr/local/sbin/ps4-desktop-mark-success.sh || true
exit 0

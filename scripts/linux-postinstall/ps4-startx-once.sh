#!/bin/bash
# Fallback only — preferred path is root ps4-desktop-launch.sh from desktop-pre.
# If sourced from a login profile, escalate to the proven launcher (never bare startx).
_SOT=/ps4hdd/system/boot/ps4-boot.log
_slog() {
  if [ -f /usr/local/lib/ps4-boot-paths.sh ] || [ -f /bin/ps4-boot-paths.sh ]; then
    # shellcheck disable=SC1091
    . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
  fi
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log desktop "$*"
  else
    printf '%s\n' "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] $*" >>"$_SOT" 2>/dev/null || true
    chmod 0666 "$_SOT" 2>/dev/null || true
  fi
}
_slog "startx-once: enter $(date -Is 2>/dev/null || date) tty=$(tty 2>/dev/null) uid=$(id -u 2>/dev/null)"

if [ -n "${DISPLAY:-}" ]; then
  return 0 2>/dev/null || exit 0
fi
if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1; then
  _slog "startx-once: WM already up"
  return 0 2>/dev/null || exit 0
fi

M=/run/user/$(id -u 2>/dev/null || echo 1000)/ps4-startx-attempted
[ -d "$(dirname "$M")" ] || mkdir -p "$(dirname "$M")" 2>/dev/null || M=/tmp/ps4-startx-attempted-1000
if [ -f "$M" ]; then
  _slog "startx-once: already attempted"
  return 0 2>/dev/null || exit 0
fi
touch "$M" 2>/dev/null || true

# NEVER bare startx as psxita — DRM master fails. Use proven root launcher.
_rc=0
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  _slog "startx-once: sudo ps4-desktop-launch.sh"
  /usr/bin/sudo -n /usr/local/sbin/ps4-desktop-launch.sh >>"$_SOT" 2>&1 || _rc=$?
elif [ -x /ps4hdd/system/boot/ps4-desktop-launch.sh ]; then
  _slog "startx-once: sudo HDD ps4-desktop-launch.sh"
  /usr/bin/sudo -n /bin/bash /ps4hdd/system/boot/ps4-desktop-launch.sh >>"$_SOT" 2>&1 || _rc=$?
else
  _slog "startx-once: MISSING ps4-desktop-launch.sh — giving up (no bare startx)"
  _rc=127
fi
chmod 0666 "$_SOT" 2>/dev/null || true
if [ "$_rc" != 0 ] && ! pgrep -x jwm >/dev/null 2>&1; then
  _slog "startx-once: launch failed rc=$_rc — holding tty (no getty respawn loop)"
  # Keep autologin shell alive so tty1 does not re-print recovery issue every second.
  while ! pgrep -x jwm >/dev/null 2>&1; do
    sleep 60
  done
fi
_slog "startx-once: finished rc=$_rc"
return 0 2>/dev/null || exit 0

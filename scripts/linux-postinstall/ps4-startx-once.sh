#!/bin/bash
# Fallback only — preferred path is root ps4-desktop-launch.sh from desktop-pre.
# If sourced from a login profile, escalate to the proven launcher (never bare startx).
_slog() {
  printf '%s\n' "$*" >>/ps4hdd/system/boot/ps4-startx.log 2>/dev/null || true
  printf '%s\n' "$*" >>/tmp/ps4-startx.log 2>/dev/null || true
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
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  _slog "startx-once: sudo ps4-desktop-launch.sh"
  /usr/bin/sudo -n /usr/local/sbin/ps4-desktop-launch.sh >>/tmp/ps4-startx.log 2>&1 \
    || _slog "startx-once: launch failed rc=$?"
elif [ -x /ps4hdd/system/boot/ps4-desktop-launch.sh ]; then
  _slog "startx-once: sudo HDD ps4-desktop-launch.sh"
  /usr/bin/sudo -n /bin/bash /ps4hdd/system/boot/ps4-desktop-launch.sh >>/tmp/ps4-startx.log 2>&1 \
    || _slog "startx-once: launch failed rc=$?"
else
  _slog "startx-once: MISSING ps4-desktop-launch.sh — giving up (no bare startx)"
fi
_slog "startx-once: finished"
return 0 2>/dev/null || exit 0

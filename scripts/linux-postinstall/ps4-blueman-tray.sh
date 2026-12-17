#!/usr/bin/env bash
# JWM Dock needs XEmbed GtkStatusIcon — AppIndicator dies when order-lock
# DestroyWindow clears plugs (Gdk RenderBadPicture). Force StatusIcon path.
set -euo pipefail
uid=$(id -u)
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in /home/psxita/.Xauthority /tmp/serverauth.*; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

# Disable AppIndicator plugin so tray uses GtkStatusIcon (XEmbed-safe)
if command -v gsettings >/dev/null 2>&1; then
  gsettings set org.blueman.general plugin-list "['!AppIndicator']" >/dev/null 2>&1 || true
fi

# Already running?
pgrep -u "$uid" -f '/usr/bin/blueman-tray' >/dev/null 2>&1 && exit 0

exec /usr/bin/blueman-tray "$@"

#!/bin/bash
# Start blueman-applet (DBus manager / pairing). Since 2026-12-22 (user: stock tray) the
# applet's own blueman-tray StatusIcon IS the Bluetooth tray icon in JWM <Dock/>.
# History: it used to be diverted to a noop because it duplicated our custom Bluetooth
# TrayButton (StatusIcon is __unloadable__=False); that button is gone.
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in /tmp/serverauth.* /home/psxita/.Xauthority; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

# 2026-12-22 (user): stock Bluetooth tray icon is back. The name is kept for callers;
# it now only makes sure the REAL /usr/bin/blueman-tray is installed (root) and never
# kills the tray process.
ensure_no_dock_tray() {
  if [[ "$(id -u)" -eq 0 ]] && [[ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]]; then
    /usr/local/sbin/ps4-blueman-divert-tray.sh >/dev/null 2>&1 || true
  fi
}

if command -v gsettings >/dev/null 2>&1; then
  gsettings set org.blueman.network nap-enable false >/dev/null 2>&1 || true
  # AppIndicator crashes on tray reorder DestroyWindow; StatusIcon cannot be
  # unloaded — the real blueman-tray StatusIcon is the stock tray icon (2026-12-22).
  gsettings set org.blueman.general plugin-list "['!AppIndicator']" >/dev/null 2>&1 || true
fi

skip_applet_taskbar() {
  local id
  for id in $(xdotool search --class blueman-applet 2>/dev/null); do
    xprop -id "$id" -f _NET_WM_STATE 32a \
      -set _NET_WM_STATE _NET_WM_STATE_SKIP_TASKBAR 2>/dev/null || true
  done
}

ensure_no_dock_tray

if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
  nohup blueman-applet >/dev/null 2>&1 &
fi

for i in 1 2 3 4; do
  sleep 0.25
  skip_applet_taskbar
  ensure_no_dock_tray
done

# Keep applet alive (it launches the stock blueman-tray icon itself)
if ! pgrep -u "$uid" -f 'ps4-blueman-tray-watch' >/dev/null 2>&1; then
  nohup bash -c '
    # ps4-blueman-tray-watch
    uid=$(id -u)
    export DISPLAY="${DISPLAY:-:0}"
    skip() {
      for id in $(xdotool search --class blueman-applet 2>/dev/null); do
        xprop -id "$id" -f _NET_WM_STATE 32a \
          -set _NET_WM_STATE _NET_WM_STATE_SKIP_TASKBAR 2>/dev/null || true
      done
    }
    while pgrep -u "$uid" -x jwm >/dev/null 2>&1; do
      if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
        gsettings set org.blueman.network nap-enable false >/dev/null 2>&1 || true
        gsettings set org.blueman.general plugin-list "['\''!AppIndicator'\'']" >/dev/null 2>&1 || true
        nohup blueman-applet >/dev/null 2>&1 &
        sleep 1
      fi
      skip
      sleep 5
    done
  ' >/dev/null 2>&1 &
fi
exit 0

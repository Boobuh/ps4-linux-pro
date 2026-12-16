#!/bin/bash
# Start blueman-applet for DBus; suppress blueman-tray Dock icon.
# Always returns quickly (watchdog is nohup'd) so SSH/runuser callers do not hang.
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in /tmp/serverauth.* /home/psxita/.Xauthority; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

skip_applet_taskbar() {
  local id
  for id in $(xdotool search --class blueman-applet 2>/dev/null); do
    xprop -id "$id" -f _NET_WM_STATE 32a \
      -set _NET_WM_STATE _NET_WM_STATE_SKIP_TASKBAR 2>/dev/null || true
  done
}

if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
  nohup blueman-applet >/dev/null 2>&1 &
fi

# Brief reap while StatusIcon spawns tray; hide applet from JWM taskbar
for i in 1 2 3 4 5 6 7 8; do
  sleep 0.3
  pkill -u "$uid" -f blueman-tray 2>/dev/null || true
  skip_applet_taskbar
done

# One watchdog per session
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
      pkill -u "$uid" -f blueman-tray 2>/dev/null || true
      if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
        nohup blueman-applet >/dev/null 2>&1 &
        sleep 1
      fi
      skip
      sleep 5
    done
  ' >/dev/null 2>&1 &
fi
exit 0

#!/bin/bash
# Start blueman-applet for DBus (manager / pairing).
# Tray icon is owned by ps4-tray-order-lock (blueman-tray) — do NOT reap it here.
# Always returns quickly so SSH/runuser callers do not hang.
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in /tmp/serverauth.* /home/psxita/.Xauthority; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

# Avoid blueman "Failed to apply network settings" (dnsmasq/NAP + broken resolv.conf)
if command -v gsettings >/dev/null 2>&1; then
  gsettings set org.blueman.network nap-enable false >/dev/null 2>&1 || true
  # JWM Dock: GtkStatusIcon (XEmbed) — AppIndicator crashes on tray reorder DestroyWindow
  gsettings set org.blueman.general plugin-list "['!AppIndicator']" >/dev/null 2>&1 || true
fi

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

for i in 1 2 3 4; do
  sleep 0.25
  skip_applet_taskbar
done

# Keep applet alive + skip taskbar — never pkill blueman-tray (tray SoT owns it)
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
        nohup blueman-applet >/dev/null 2>&1 &
        sleep 1
      fi
      skip
      sleep 5
    done
  ' >/dev/null 2>&1 &
fi
exit 0

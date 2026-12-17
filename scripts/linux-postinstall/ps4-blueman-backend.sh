#!/bin/bash
# Start blueman-applet for DBus (manager / pairing) — NEVER a Dock tray icon.
#
# Root cause of dual Bluetooth icons:
#   StatusIcon is __unloadable__=False; applet launch()'s /usr/bin/blueman-tray
#   (absolute BIN_DIR) which embeds a GtkStatusIcon in JWM <Dock/> next to our
#   TrayButton. Fix: divert /usr/bin/blueman-tray → ps4-blueman-tray-noop.sh
#   (see ps4-blueman-divert-tray.sh). Order-lock still pkills stray tray procs.
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in /tmp/serverauth.* /home/psxita/.Xauthority; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

# Prefer divert when we can (root); user path still kills tray + warns.
ensure_no_dock_tray() {
  if [[ "$(id -u)" -eq 0 ]] && [[ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]]; then
    /usr/local/sbin/ps4-blueman-divert-tray.sh >/dev/null 2>&1 || true
  elif [[ "$(id -u)" -eq 0 ]]; then
    # Minimal inline divert if enable script not installed yet
    if [[ -f /usr/bin/blueman-tray ]] && ! grep -q 'PS4-NO-DOCK-TRAY' /usr/bin/blueman-tray 2>/dev/null; then
      install -d /usr/lib/ps4
      cp -a /usr/bin/blueman-tray /usr/lib/ps4/blueman-tray.real 2>/dev/null || true
      printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/bin/blueman-tray
      chmod 755 /usr/bin/blueman-tray
    fi
  fi
  # Always reap Dock tray process — never the applet
  pkill -u "$uid" -x blueman-tray 2>/dev/null || true
  pkill -u "$uid" -f '/usr/bin/blueman-tray' 2>/dev/null || true
  pkill -u "$uid" -f '/usr/local/bin/blueman-tray' 2>/dev/null || true
}

if command -v gsettings >/dev/null 2>&1; then
  gsettings set org.blueman.network nap-enable false >/dev/null 2>&1 || true
  # AppIndicator crashes on tray reorder DestroyWindow; StatusIcon cannot be
  # unloaded — divert handles the tray binary instead.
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

# Keep applet alive; keep divert + reap tray (never start blueman-tray)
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
    reap_tray() {
      pkill -u "$uid" -x blueman-tray 2>/dev/null || true
      pkill -u "$uid" -f "/usr/bin/blueman-tray" 2>/dev/null || true
    }
    while pgrep -u "$uid" -x jwm >/dev/null 2>&1; do
      if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
        gsettings set org.blueman.network nap-enable false >/dev/null 2>&1 || true
        gsettings set org.blueman.general plugin-list "['\''!AppIndicator'\'']" >/dev/null 2>&1 || true
        nohup blueman-applet >/dev/null 2>&1 &
        sleep 1
      fi
      skip
      reap_tray
      sleep 5
    done
  ' >/dev/null 2>&1 &
fi
exit 0

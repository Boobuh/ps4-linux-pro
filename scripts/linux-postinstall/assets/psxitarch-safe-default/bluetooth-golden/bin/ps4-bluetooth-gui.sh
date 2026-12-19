#!/bin/bash
# Working Bluetooth Devices UI for PS4 JWM.
# blueman-manager requires blueman-applet DBus — but StatusIcon is unloadable and
# spawns a second (often broken) Dock icon. We keep the applet, kill blueman-tray,
# and open the manager via this launcher / white TrayButton only.
LOG="${XDG_RUNTIME_DIR:-/tmp}/ps4-bluetooth-gui.log"
uid="$(id -u)"
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"

if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /tmp/serverauth.* "$HOME/.Xauthority" /home/psxita/.Xauthority; do
    if [[ -e "$a" ]]; then export XAUTHORITY="$a"; break; fi
  done
fi
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi

{
  echo "=== $(date) ==="
  echo "user=$(id -un) DISPLAY=$DISPLAY XAUTHORITY=${XAUTHORITY:-} DBUS=${DBUS_SESSION_BUS_ADDRESS:-}"
} >>"$LOG" 2>&1

# Reap leftover "Blueman failed" terminals from older launchers
pkill -u "$uid" -f 'Blueman failed' 2>/dev/null || true

raise_devices() {
  local id
  for id in $(xdotool search --name 'Bluetooth Devices' 2>/dev/null); do
    xdotool windowactivate "$id" 2>/dev/null || true
    return 0
  done
  for id in $(xdotool search --class Blueman-manager 2>/dev/null); do
    xdotool windowactivate "$id" 2>/dev/null || true
    return 0
  done
  return 1
}

skip_applet_taskbar() {
  local id
  for id in $(xdotool search --class blueman-applet 2>/dev/null); do
    xprop -id "$id" -f _NET_WM_STATE 32a \
      -set _NET_WM_STATE _NET_WM_STATE_SKIP_TASKBAR 2>/dev/null || true
  done
}

ensure_applet() {
  if pgrep -u "$uid" -f '/usr/bin/blueman-applet' >/dev/null 2>&1; then
    skip_applet_taskbar
    return 0
  fi
  if [[ -x /usr/local/sbin/ps4-blueman-backend.sh ]]; then
    /usr/local/sbin/ps4-blueman-backend.sh >>"$LOG" 2>&1 || true
  else
    nohup blueman-applet >>"$LOG" 2>&1 &
  fi
  local i
  for i in $(seq 1 20); do
    if busctl --user status org.blueman.Applet >/dev/null 2>&1; then
      skip_applet_taskbar
      return 0
    fi
    sleep 0.25
  done
  echo "WARN: org.blueman.Applet not on bus yet" >>"$LOG"
  return 1
}

ensure_applet || true
# Divert may be root-only; always reap Dock tray (never rely on gsettings —
# StatusIcon is unloadable and applet hard-launches /usr/bin/blueman-tray).
pkill -u "$uid" -x blueman-tray 2>/dev/null || true
pkill -u "$uid" -f '/usr/bin/blueman-tray' 2>/dev/null || true
pkill -u "$uid" -f 'blueman-tray' 2>/dev/null || true
skip_applet_taskbar

bluetoothctl power on >/dev/null 2>&1 || true
bluetoothctl pairable on >/dev/null 2>&1 || true
# Sony pads: Alias DualShock 4 / DualSense from Modalias
[[ -x /usr/local/sbin/ps4-bt-alias-playstation.sh ]] && \
  /usr/local/sbin/ps4-bt-alias-playstation.sh >/dev/null 2>&1 || true

if pgrep -u "$uid" -f '/usr/bin/blueman-manager' >/dev/null 2>&1; then
  raise_devices || true
  pkill -u "$uid" -f 'blueman-tray' 2>/dev/null || true
  exit 0
fi

if [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
  blueman-manager "$@" >>"$LOG" 2>&1 &
else
  dbus-launch --exit-with-session blueman-manager "$@" >>"$LOG" 2>&1 &
fi
mgr_pid=$!

ok=0
for i in $(seq 1 24); do
  if ! kill -0 "$mgr_pid" 2>/dev/null; then
    wait "$mgr_pid" 2>/dev/null
    rc=$?
    echo "blueman-manager exited early rc=$rc" >>"$LOG"
    pkill -u "$uid" -f '/usr/bin/blueman-applet' 2>/dev/null || true
    sleep 0.4
    ensure_applet || true
    pkill -u "$uid" -f 'blueman-tray' 2>/dev/null || true
    blueman-manager "$@" >>"$LOG" 2>&1 &
    mgr_pid=$!
    sleep 1.2
    break
  fi
  if xdotool search --name 'Bluetooth Devices' >/dev/null 2>&1 \
     || xdotool search --class Blueman-manager >/dev/null 2>&1; then
    ok=1
    break
  fi
  sleep 0.25
done

raise_devices || true
skip_applet_taskbar
sleep 0.4
pkill -u "$uid" -f 'blueman-tray' 2>/dev/null || true
echo "launch_ok=$ok mgr_pid=$mgr_pid" >>"$LOG"
exit 0

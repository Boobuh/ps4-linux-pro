#!/bin/bash
# DBus/systemd activates blueman-manager with no DISPLAY — tray "Devices" then fails.
# Resolve X11 env, then exec the real manager.
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"

if [[ -z "${XAUTHORITY:-}" ]] || [[ ! -e "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
  for a in /home/psxita/.Xauthority /tmp/serverauth.*; do
    [[ -e $a ]] && export XAUTHORITY=$a && break
  done
fi

if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]]; then
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus
fi

exec /usr/bin/blueman-manager "$@"

#!/usr/bin/env bash
# Launcher for isolated mid-tray clock (see ps4-tray-clock.py).
set -eu
U="${USER:-psxita}"
uid=$(id -u 2>/dev/null || echo 1000)
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export LC_TIME="${LC_TIME:-uk_UA.UTF-8}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "${HOME:-/home/psxita}/.Xauthority" /home/psxita/.Xauthority /tmp/serverauth.*; do
    [[ -e $a ]] || continue
    export XAUTHORITY=$a
    break
  done
fi
exec /usr/bin/python3 /usr/local/bin/ps4-tray-clock.py "$@"

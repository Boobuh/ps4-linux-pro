#!/usr/bin/env bash
# Single-instance Start-button applet (mushroom / PS easter egg).
set -euo pipefail
uid=$(id -u)
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"
bin=/usr/local/bin/ps4-start-tray-applet.py
[[ -x $bin ]] || exit 0
if pgrep -u "$uid" -f 'ps4-start-tray-applet.py' >/dev/null 2>&1; then
  exit 0
fi
exec "$bin" "$@"

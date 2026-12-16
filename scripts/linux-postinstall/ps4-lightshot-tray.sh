#!/bin/bash
# Single-instance Lightshot tray icon (same pattern as ps4-pasystray).
# JWM StartupCommand + tray-order-lock + helpers must not stack N feather icons.
set -euo pipefail

uid="$(id -u)"
bin="${PS4_LIGHTSHOT_TRAY_BIN:-/usr/local/bin/ps4-lightshot-tray-applet.py}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"

if [[ ! -x "$bin" ]]; then
  exit 0
fi

# Count real python applet PIDs only (never match this shell / ssh command line).
alive() {
  local p cmd
  for p in /proc/[0-9]*; do
    [[ -r "$p/cmdline" ]] || continue
    [[ "$(stat -c %u "$p" 2>/dev/null || echo x)" == "$uid" ]] || continue
    cmd=$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true)
    case "$cmd" in
      *python*"ps4-lightshot-tray-applet.py"*|*"ps4-lightshot-tray-applet.py"*) return 0 ;;
    esac
  done
  return 1
}

# Already have a live tray icon → do nothing.
if alive; then
  exit 0
fi

# MUST match applet lock dir — never /tmp vs /run/user (that stacked icons).
lock="$XDG_RUNTIME_DIR/ps4-lightshot-tray.lock"
exec 9>"$lock"
if ! flock -n 9; then
  exit 0
fi
if alive; then
  exit 0
fi

exec "$bin" "$@"

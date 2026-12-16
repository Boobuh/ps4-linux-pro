#!/bin/bash
# Single-instance Wi‑Fi tray icon (custom 48px — nm-applet XEmbed is blank on JWM).
set -euo pipefail

uid="$(id -u)"
bin="${PS4_WIFI_TRAY_BIN:-/usr/local/bin/ps4-wifi-tray-applet.py}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"

if [[ ! -x "$bin" ]]; then
  exit 0
fi

alive() {
  local p cmd
  for p in /proc/[0-9]*; do
    [[ -r "$p/cmdline" ]] || continue
    [[ "$(stat -c %u "$p" 2>/dev/null || echo x)" == "$uid" ]] || continue
    cmd=$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true)
    case "$cmd" in
      *python*"ps4-wifi-tray-applet.py"*|*"ps4-wifi-tray-applet.py"*) return 0 ;;
    esac
  done
  return 1
}

if alive; then
  exit 0
fi

lock="$XDG_RUNTIME_DIR/ps4-wifi-tray.lock"
exec 9>"$lock"
if ! flock -n 9; then
  exit 0
fi
if alive; then
  exit 0
fi

exec "$bin" "$@"

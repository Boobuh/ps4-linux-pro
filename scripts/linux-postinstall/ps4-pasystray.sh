#!/bin/bash
# Single-instance PulseAudio tray icon for psxitarch.
# JWM re-runs StartupCommand on every restart; without this guard each restart
# leaves another pasystray → N volume icons in the tray.
set -euo pipefail

uid="$(id -u)"
bin="${PASYSTRAY_BIN:-/usr/bin/pasystray}"

if [[ ! -x "$bin" ]]; then
  exit 0
fi

# Zoomed volume glyphs live in ~/.icons/Papirus (GTK searches that first).

# Already have a live tray icon → do nothing.
if pgrep -u "$uid" -x pasystray >/dev/null 2>&1; then
  exit 0
fi

lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-pasystray.lock"
# Serialize concurrent starts (JWM StartupCommand + desktop-launch race).
exec 9>"$lock"
if ! flock -n 9; then
  exit 0
fi
if pgrep -u "$uid" -x pasystray >/dev/null 2>&1; then
  exit 0
fi

exec "$bin" "$@"

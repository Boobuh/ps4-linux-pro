#!/bin/bash
# Single-instance NetworkManager tray icon for psxitarch.
# JWM re-runs StartupCommand on every restart; without this guard each restart
# leaves another nm-applet → N Wi‑Fi icons in the tray (same bug as pasystray).
set -euo pipefail

uid="$(id -u)"
bin="${NM_APPLET_BIN:-/usr/bin/nm-applet}"

if [[ ! -x "$bin" ]]; then
  exit 0
fi

# Zoomed wifi glyphs live in ~/.icons/Papirus (GTK searches that first).
# Do NOT prepend /usr/local/share/icons/Papirus with a partial theme — it blanks nm-applet.

# Already have a live tray icon → do nothing.
if pgrep -u "$uid" -x nm-applet >/dev/null 2>&1; then
  exit 0
fi

lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-nm-applet.lock"
# Serialize concurrent starts (JWM StartupCommand + xdg + desktop-launch race).
exec 9>"$lock"
if ! flock -n 9; then
  exit 0
fi
if pgrep -u "$uid" -x nm-applet >/dev/null 2>&1; then
  exit 0
fi

exec "$bin" "$@"

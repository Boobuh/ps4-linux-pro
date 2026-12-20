#!/usr/bin/env bash
# Single-instance Start-menu Easter egg (PS logo overlay while root menu open).
# Keep this thin: flock + Gtk live in the Python process. Do NOT setsid-fork
# while holding a lock (setsid exits → child loses the race and exits 0).
set -euo pipefail
uid="$(id -u)"
bin="${PS4_START_EASTER_BIN:-/usr/local/bin/ps4-start-easter-egg.py}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"
[[ -f "$bin" ]] || exit 0

export DISPLAY="${DISPLAY:-:0}"
# NEVER-AGAIN: empty ~/.Xauthority after reboot — unset so local :0 works.
if [[ -n "${XAUTHORITY:-}" ]] && [[ ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi

# Already running? (real python only — not ssh/bash that mention the name)
if pgrep -u "$uid" -f '/usr/bin/python3 -u /usr/local/bin/ps4-start-easter-egg\.py|/usr/bin/python3 /usr/local/bin/ps4-start-easter-egg\.py|python3 .*/ps4-start-easter-egg\.py' >/dev/null 2>&1; then
  exit 0
fi

# StartupCommand can race X — wait up to ~6s for the socket.
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.4
done

# Survive SIGHUP from JWM StartupCommand / shell teardown.
trap '' HUP
# Preferred: C build (event-driven, ~0% CPU, ~1 MB). Single-instance is flock inside the binary.
cbin="${PS4_START_EASTER_C:-/usr/local/bin/ps4-start-easter-egg-c}"
if [[ -x "$cbin" && -s /usr/local/share/ps4/ps4-start-easter.bgrx ]]; then
  exec "$cbin" "$@"
fi
# Fallback: Python (also event-driven since 2026-12-20).
exec /usr/bin/python3 -u "$bin" "$@"

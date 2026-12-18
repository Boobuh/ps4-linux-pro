#!/usr/bin/env bash
# Single-instance language (EN/UA) StatusIcon for JWM <Dock/>.
# NEVER install this as ps4-kb-tray-applet.py (same trap as tray-clock).
set -euo pipefail

uid="$(id -u)"
bin="${PS4_KB_TRAY_BIN:-/usr/local/bin/ps4-kb-tray-applet.py}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"

[[ -f "$bin" ]] || exit 0

export DISPLAY="${DISPLAY:-:0}"
# NEVER-AGAIN: empty ~/.Xauthority after reboot breaks Gtk StatusIcon.
if [[ -n "${XAUTHORITY:-}" ]] && [[ ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
default_xa="${HOME:-/home/psxita}/.Xauthority"
if [[ -z "${XAUTHORITY:-}" ]] && [[ -f "$default_xa" ]] && [[ ! -s "$default_xa" ]]; then
  unset XAUTHORITY
fi

# Real python applet only (never match this shell / ssh argv).
alive() {
  pgrep -u "$uid" -f '/usr/bin/python3 .*/ps4-kb-tray-applet\.py|python3 .*/ps4-kb-tray-applet\.py' >/dev/null 2>&1
}

if alive; then
  exit 0
fi

for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.4
done

lock="$XDG_RUNTIME_DIR/ps4-kb-tray.lock"
# NEVER-AGAIN 2026-12-18: desktop-ensure holds flock on fd 9 (/run/ps4-desktop-ensure.lock).
# Using fd 9 here stole ensure's lock → "another ensure in progress — skip" forever and
# language StatusIcon never got restarted after Dock races. Keep kb-tray on fd 8.
exec 8>"$lock"
if ! flock -n 8; then
  # Stale holder: lock taken but no python applet → steal so EN/UA cannot stay lost.
  # rm of the path is not enough — must kill the fd holder (fuser -k).
  if ! alive; then
    pkill -u "$uid" -f '/usr/local/bin/ps4-kb-tray$' 2>/dev/null || true
    pkill -u "$uid" -f 'bash /usr/local/bin/ps4-kb-tray' 2>/dev/null || true
    command -v fuser >/dev/null 2>&1 && timeout 2 fuser -k "$lock" >/dev/null 2>&1 || true
    exec 8>&- 2>/dev/null || true
    rm -f "$lock" 2>/dev/null || true
    exec 8>"$lock"
    flock -n 8 || exit 0
  else
    exit 0
  fi
fi
if alive; then
  exit 0
fi

trap '' HUP
exec /usr/bin/python3 -u "$bin" "$@"

#!/bin/bash
# Single-instance Cursor launcher for psxitarch user session (psxita).
# AppImage already at ~/Applications/Cursor.AppImage — this wrapper avoids
# multi-window OOM and focuses an existing instance when possible.
set -euo pipefail

APP="${CURSOR_APPIMAGE:-$HOME/Applications/Cursor.AppImage}"
LOG="${XDG_RUNTIME_DIR:-/tmp}/ps4-cursor.log"
uid="$(id -u)"

export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /tmp/serverauth.* "$HOME/.Xauthority"; do
    [[ -e "$a" ]] && export XAUTHORITY="$a" && break
  done
fi
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi

{
  echo "=== $(date) ==="
  echo "user=$(id -un) DISPLAY=$DISPLAY APP=$APP"
  free -h | head -2
} >>"$LOG" 2>&1

if [[ ! -x "$APP" ]]; then
  echo "Missing Cursor AppImage: $APP" >>"$LOG"
  if command -v zenity >/dev/null 2>&1; then
    zenity --error --text="Cursor AppImage missing:\n$APP" 2>/dev/null || true
  fi
  exit 1
fi

# Already running → raise window (do not spawn a second Electron)
if pgrep -u "$uid" -f 'Cursor\.(AppImage|bin)|/cursor-appimage-extract/squashfs-root' >/dev/null 2>&1 \
   || pgrep -u "$uid" -f 'co\.anysphere\.cursor' >/dev/null 2>&1; then
  if command -v xdotool >/dev/null 2>&1; then
    for id in $(xdotool search --class Cursor 2>/dev/null); do
      xdotool windowactivate "$id" 2>/dev/null || true
    done
    for id in $(xdotool search --name Cursor 2>/dev/null); do
      xdotool windowactivate "$id" 2>/dev/null || true
    done
  fi
  echo "raised existing Cursor" >>"$LOG"
  exit 0
fi

# Soft memory gate — prefer failing loudly over freezing the session
avail_kb="$(awk '/MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null || echo 0)"
if [[ "${avail_kb:-0}" -lt 400000 ]]; then
  msg="Only ${avail_kb} kB MemAvailable — close Chrome/Discord and retry Cursor."
  echo "$msg" >>"$LOG"
  if command -v zenity >/dev/null 2>&1; then
    zenity --warning --text="$msg" 2>/dev/null || true
  fi
  exit 1
fi

# Low-RAM Electron defaults for PS4 (override with CURSOR_EXTRA_ARGS)
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-x11}"
EXTRA=(
  --no-sandbox
  --disable-gpu-sandbox
  --disable-dev-shm-usage
  --js-flags=--max-old-space-size=768
  # Force classic IDE editor (not Agents/Glass window) — desktop shortcut must
  # land in IDE from the start. Override: CURSOR_CLASSIC=0
)
if [[ "${CURSOR_CLASSIC:-1}" == 1 ]]; then
  EXTRA+=(--classic)
fi
# PS4 amdgpu often blacks out Electron GPU compositing — default to software GL.
# Override with CURSOR_SW_RENDER=0 for hardware GL experiments.
if [[ "${CURSOR_SW_RENDER:-1}" == 1 ]]; then
  EXTRA+=(--disable-gpu --disable-software-rasterizer)
fi

# shellcheck disable=SC2086
nohup "$APP" "${EXTRA[@]}" ${CURSOR_EXTRA_ARGS:-} "$@" >>"$LOG" 2>&1 &
echo "started pid=$! args=${EXTRA[*]} ${CURSOR_EXTRA_ARGS:-} $*" >>"$LOG"
exit 0

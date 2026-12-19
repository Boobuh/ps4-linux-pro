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

# NEVER-AGAIN (2026-12-18): hard/sysrq reboots on PS4 ext4 loopback can tear
# SQLite WAL pages in globalStorage/state.vscdb → Cursor "Storage Error" loop.
# Pre-flight quick_check + .recover + rolling .ps4-good backup before Electron.
heal_cursor_state_db() {
  command -v sqlite3 >/dev/null 2>&1 || return 0
  local dir="$HOME/.config/Cursor/User/globalStorage"
  local db="$dir/state.vscdb"
  local good="$dir/state.vscdb.ps4-good"
  [[ -f "$db" ]] || return 0

  # Ensure user ownership (never fail on root-owned stray files)
  [[ -w "$db" ]] || return 0

  local chk
  chk="$(sqlite3 "$db" 'PRAGMA quick_check;' 2>&1 | head -n 1 || true)"
  if [[ "$chk" == "ok" ]]; then
    # Refresh rolling known-good backup every ~6h (atomic .backup)
    local need_bk=0
    if [[ ! -s "$good" ]]; then
      need_bk=1
    else
      local now mtime
      now="$(date +%s)"
      mtime="$(stat -c %Y "$good" 2>/dev/null || echo 0)"
      (( now - mtime >= 21600 )) && need_bk=1
    fi
    if [[ "$need_bk" == 1 ]]; then
      rm -f "$good.tmp"
      if sqlite3 "$db" ".backup '$good.tmp'" >/dev/null 2>&1 && [[ -s "$good.tmp" ]]; then
        mv -f "$good.tmp" "$good"
        echo "state.vscdb: healthy (updated .ps4-good backup)" >>"$LOG"
      else
        rm -f "$good.tmp"
      fi
    fi
    return 0
  fi

  local ts qbase rec
  ts="$(date +%Y%m%d-%H%M%S)"
  qbase="$dir/state.vscdb.corrupt-$ts"
  echo "state.vscdb: CORRUPT ($chk) — quarantining to $(basename "$qbase") and recovering" >>"$LOG"
  mv -f "$db" "$qbase"
  [[ -f "$db-wal" ]] && mv -f "$db-wal" "$qbase-wal" 2>/dev/null || true
  [[ -f "$db-shm" ]] && mv -f "$db-shm" "$qbase-shm" 2>/dev/null || true

  # Prune older corrupt snapshots (keep newest 2)
  # shellcheck disable=SC2012
  ls -1t "$dir"/state.vscdb.corrupt-* 2>/dev/null | grep -vE -- '-(wal|shm)$' | tail -n +3 | while read -r old; do
    rm -f "$old" "$old-wal" "$old-shm" 2>/dev/null || true
  done

  rec="$dir/state.vscdb.recovered-$ts"
  rm -f "$rec"
  if sqlite3 "$qbase" ".recover" 2>>"$LOG" | sqlite3 "$rec" 2>>"$LOG"; then
    local rchk rrows
    rchk="$(sqlite3 "$rec" 'PRAGMA quick_check;' 2>&1 | head -n 1 || true)"
    rrows="$(sqlite3 "$rec" 'SELECT count(*) FROM ItemTable;' 2>/dev/null || echo 0)"
    if [[ "$rchk" == "ok" && "${rrows:-0}" -gt 0 ]]; then
      mv -f "$rec" "$db"
      cp -f "$db" "$good" 2>/dev/null || true
      echo "state.vscdb: RECOVERED ok ($rrows ItemTable rows)" >>"$LOG"
      return 0
    fi
  fi
  rm -f "$rec"

  if [[ -s "$good" ]] && [[ "$(sqlite3 "$good" 'PRAGMA quick_check;' 2>&1 | head -n 1 || true)" == "ok" ]]; then
    cp -f "$good" "$db"
    echo "state.vscdb: restored from .ps4-good backup" >>"$LOG"
    return 0
  fi

  echo "state.vscdb: unrecoverable — letting Cursor create a clean state.vscdb" >>"$LOG"
  return 0
}
heal_cursor_state_db || true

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
# Match Mac→Linux auth sync (peanuts / basic password store on headless PS4).
if [[ "${CURSOR_PASSWORD_STORE:-basic}" == basic ]]; then
  EXTRA+=(--password-store=basic)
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

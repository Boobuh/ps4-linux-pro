#!/usr/bin/env bash
# Windows-like desktop Refresh (IShellView::Refresh / F5 / RMB → Refresh).
#
# What Windows does (and we mirror):
#   - Revalidate the desktop Shell view from underlying storage (Desktop folder)
#   - Redraw icons / labels / wallpaper presentation
#   - Brief blink/repaint is normal
#
# What Windows does NOT do (and we never do):
#   - Restart Explorer / jwm / X
#   - Rearrange icons (no snap / align)
#   - Touch NetworkManager, HDMI, USB, getty
#
# PCManFM has no IShellView API — closest safe equivalent is a soft
# pcmanfm --desktop recycle (same wallpaper + same desktop-items x/y).
set -eu

U="${SUDO_USER:-psxita}"
if [[ "$(id -u)" -eq 0 ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
  UID_U=$(id -u "$U")
else
  U=$(id -un)
  H=${HOME:-/home/psxita}
  UID_U=$(id -u)
fi
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

CFGDIR="$H/.config/pcmanfm/default"
ITEMS="$CFGDIR/desktop-items-0.conf"
DESK="${XDG_DESKTOP_DIR:-$H/Desktop}"
BUSY="/run/user/$UID_U/ps4-desktop-icon-drag.busy"
LOG=/tmp/ps4-desktop-refresh-ui.log
mkdir -p "$CFGDIR" "/run/user/$UID_U" 2>/dev/null || true
: >>"$LOG" 2>/dev/null || true

log() { echo "refresh-ui: $*" | tee -a "$LOG" >&2; }

ensure_xenv() {
  export DISPLAY="${DISPLAY:-:0}"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$UID_U}"
  export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$UID_U/bus}"
  export HOME="$H"
  export XDG_DESKTOP_DIR="$DESK"
  if [[ -z "${XAUTHORITY:-}" ]]; then
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e $a ]] && export XAUTHORITY=$a && break
    done
  fi
}

pointer_busy() {
  # Same as icon-snap: any mouse button held → skip (Windows won't refresh mid-drag).
  python3 - <<'PY' 2>/dev/null
import sys
try:
    from Xlib import display
except ImportError:
    sys.exit(1)
d = display.Display()
mask = int(d.screen().root.query_pointer().mask)
sys.exit(0 if mask & (256 | 512 | 1024 | 2048 | 4096) else 1)
PY
}

wallpaper_path() {
  awk -F= '
    /^\[\*\]/ {in_star=1; next}
    /^\[/ {in_star=0}
    in_star && /^wallpaper=/ {print $2; exit}
  ' "$ITEMS" 2>/dev/null || true
}

# Keep sort=none so refresh never reshuffles (Windows Refresh keeps positions).
ensure_sort_none() {
  [[ -f "$ITEMS" ]] || return 0
  python3 - "$ITEMS" <<'PY' 2>/dev/null || true
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
out, seen = [], False
for line in t.splitlines(True):
    if line.startswith("sort="):
        out.append("sort=none;\n"); seen = True
    else:
        out.append(line)
if not seen and "[*]" in t:
    o2 = []
    for line in out:
        o2.append(line)
        if line.startswith("[*]"):
            o2.append("sort=none;\n")
    out = o2
p.write_text("".join(out), encoding="utf-8")
PY
}

pcmanfm_desktop_pids() {
  pgrep -u "$UID_U" -f 'pcmanfm --desktop' 2>/dev/null || true
}

soft_recycle_desktop() {
  ensure_xenv
  local wp p
  wp=$(wallpaper_path)
  ensure_sort_none

  # Soft recycle — re-enumerate Desktop/ + redraw (Windows view refresh).
  for p in $(pcmanfm_desktop_pids); do
    kill "$p" 2>/dev/null || true
  done
  sleep 0.35

  if [[ "$(id -u)" -eq 0 ]]; then
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
      XDG_RUNTIME_DIR="/run/user/$UID_U" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
      XDG_DESKTOP_DIR="$DESK" \
      ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  else
    pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  fi
  sleep 0.8

  # Re-assert wallpaper if conf had one (avoids brief black like a bad recycle).
  if [[ -n "$wp" && -f "$wp" ]]; then
    if [[ "$(id -u)" -eq 0 ]]; then
      runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
        XDG_RUNTIME_DIR="/run/user/$UID_U" \
        ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
        pcmanfm -w "$wp" --wallpaper-mode=stretch >/dev/null 2>&1 || true
    else
      pcmanfm -w "$wp" --wallpaper-mode=stretch >/dev/null 2>&1 || true
    fi
  fi
}

main() {
  ensure_xenv
  if pointer_busy; then
    log "skip — pointer busy (drag in progress)"
    exit 0
  fi
  log "Windows-like desktop view refresh"
  soft_recycle_desktop
  # Soft tray heal only if helpers exist — never jwm -reload unless needed.
  # (Windows Refresh does not restart the taskbar; we only clear stale Dock plugs.)
  if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-lock-refresh.log 2>&1 || true
  fi
  log "OK"
}

main "$@"
exit 0

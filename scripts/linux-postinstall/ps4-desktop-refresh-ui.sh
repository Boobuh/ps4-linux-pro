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
#
# NEVER-AGAIN 2026-12-18: Refresh killed pcmanfm then called order-lock once as $U.
# runuser failed → language StatusIcon + datetime overlay stayed dead; desktop RMB
# died when pcmanfm --desktop did not remount. Always wait for mapped desktop and
# re-arm language/clock after recycle.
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

suppress_icon_snap() {
  # Block icon-snap for a few seconds across soft recycle (mtime / restart noise).
  local until
  until=$(( $(date +%s 2>/dev/null || echo 0) + 8 ))
  echo "$until" >"/run/user/$UID_U/ps4-desktop-snap-suppress" 2>/dev/null || true
}

pcmanfm_desktop_pids() {
  pgrep -u "$UID_U" -f 'pcmanfm --desktop' 2>/dev/null || true
}

# True if a large mapped pcmanfm desktop window exists (RMB + icons need this).
desktop_mapped() {
  python3 - <<'PY' 2>/dev/null
import re, subprocess, sys
try:
    out = subprocess.check_output(
        ["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL, timeout=3
    )
except Exception:
    sys.exit(1)
ids = []
for line in out.splitlines():
    if "pcmanfm" not in line.lower():
        continue
    m = re.search(r"^\s+(0x[0-9a-f]+)\s+", line)
    geo = re.search(r"(\d+)x(\d+)\+", line)
    if not m or not geo:
        continue
    w, h = int(geo.group(1)), int(geo.group(2))
    if w >= 800 and h >= 600:
        ids.append(m.group(1))
for wid in ids:
    try:
        info = subprocess.check_output(
            ["xwininfo", "-id", wid], text=True, stderr=subprocess.DEVNULL, timeout=2
        )
    except Exception:
        continue
    if "Map State: IsViewable" in info:
        sys.exit(0)
sys.exit(1)
PY
}

wait_desktop_mapped() {
  local i
  for i in $(seq 1 40); do
    if desktop_mapped && [[ -n "$(pcmanfm_desktop_pids)" ]]; then
      return 0
    fi
    sleep 0.25
  done
  return 1
}

# Force-write sort=none (pcmanfm --desktop often stomps back to sort=mtime).
force_sort_none() {
  [[ -f "$ITEMS" ]] || return 0
  python3 - "$ITEMS" <<'PY' 2>/dev/null || true
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
out, seen, changed = [], False, False
for line in t.splitlines(True):
    if line.startswith("sort="):
        if line.strip() != "sort=none;":
            changed = True
        out.append("sort=none;\n")
        seen = True
    else:
        out.append(line)
if not seen and "[*]" in t:
    o2 = []
    for line in out:
        o2.append(line)
        if line.startswith("[*]"):
            o2.append("sort=none;\n")
            changed = True
    out = o2
if changed or not seen:
    p.write_text("".join(out), encoding="utf-8")
    print("sort=none", flush=True)
PY
}

# Extract only icon x/y (ignore sort=/wallpaper churn) for freeze checks.
items_xy_fingerprint() {
  [[ -f "$ITEMS" ]] || { echo ""; return 0; }
  python3 - "$ITEMS" <<'PY' 2>/dev/null || true
from pathlib import Path
import re, sys
text = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
rows = []
for m in re.finditer(r"^\[([^\]]+)\]\s*$", text, re.M):
    name = m.group(1)
    if name == "*":
        continue
    start = m.end()
    nxt = re.search(r"^\[", text[start:], re.M)
    body = text[start : start + (nxt.start() if nxt else len(text))]
    kv = {}
    for line in body.splitlines():
        if "=" in line and not line.strip().startswith("#"):
            k, v = line.split("=", 1)
            kv[k.strip()] = v.strip()
    if "x" in kv and "y" in kv:
        rows.append(f"{name}={kv['x']},{kv['y']}")
print("|".join(sorted(rows)))
PY
}

start_pcmanfm_desktop() {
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
}

soft_recycle_desktop() {
  ensure_xenv
  local wp p
  wp=$(wallpaper_path)
  force_sort_none

  # Soft recycle — re-enumerate Desktop/ + redraw (Windows view refresh).
  for p in $(pcmanfm_desktop_pids); do
    kill "$p" 2>/dev/null || true
  done
  sleep 0.35

  start_pcmanfm_desktop
  if ! wait_desktop_mapped; then
    log "WARN desktop not mapped after recycle — retry once"
    for p in $(pcmanfm_desktop_pids); do
      kill -9 "$p" 2>/dev/null || true
    done
    sleep 0.4
    start_pcmanfm_desktop
    wait_desktop_mapped || log "FAIL desktop still UnMapped — RMB/icons may be dead"
  fi

  # NEVER-AGAIN: pcmanfm rewrites sort=mtime on start — that can reshuffle icons.
  # Poll briefly until sort=none sticks (pcmanfm may rewrite a few times after spawn).
  local i sort_now
  for i in 1 2 3 4 5 6 7 8 9 10; do
    force_sort_none
    sort_now=$(awk -F= '/^sort=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
    # Values look like "none;" — treat any none* as good
    case "$sort_now" in
      none*) break ;;
    esac
    sleep 0.25
  done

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
  # Wallpaper helper can touch conf again — freeze sort once more.
  for i in 1 2 3 4; do
    force_sort_none
    sort_now=$(awk -F= '/^sort=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
    case "$sort_now" in
      none*) break ;;
    esac
    sleep 0.2
  done
}

# Re-arm language StatusIcon + datetime overlay (never jwm -reload).
heal_tray_after_refresh() {
  ensure_xenv
  # Soft Dock heal — clear stale plugs + ensure kb-tray/clock (order-lock now
  # passthrough-runuser when invoked as $U from Refresh UI).
  if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
    if [[ "$(id -u)" -eq 0 ]]; then
      /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-lock-refresh.log 2>&1 || true
    else
      /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-lock-refresh.log 2>&1 || true
    fi
  fi
  # Keepalive: language + order-watch (safe if already up).
  if [[ -x /usr/local/sbin/ps4-kb-tray-keepalive.sh ]]; then
    if [[ "$(id -u)" -eq 0 ]]; then
      /usr/local/sbin/ps4-kb-tray-keepalive.sh "$U" >/tmp/ps4-kb-tray-keepalive-refresh.log 2>&1 || true
    else
      # Prefer root for setsid/runuser path; fall back to user keepalive.
      sudo -n /usr/local/sbin/ps4-kb-tray-keepalive.sh "$U" \
        >/tmp/ps4-kb-tray-keepalive-refresh.log 2>&1 \
        || /usr/local/sbin/ps4-kb-tray-keepalive.sh "$U" \
        >/tmp/ps4-kb-tray-keepalive-refresh.log 2>&1 || true
    fi
  elif [[ -x /usr/local/bin/ps4-kb-tray ]]; then
    if ! pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
      ( /usr/local/bin/ps4-kb-tray ) </dev/null >>/tmp/ps4-kb-tray.log 2>&1 &
    fi
  fi
  # Clock: prove viewable, not just pgrep.
  if [[ -x /usr/local/bin/ps4-tray-clock ]]; then
    if ! pgrep -u "$UID_U" -f 'ps4-tray-clock\.py' >/dev/null 2>&1; then
      ( setsid -f /usr/local/bin/ps4-tray-clock ) </dev/null >>/tmp/ps4-tray-clock.log 2>&1 || true
      sleep 0.5
    fi
  fi
}

main() {
  ensure_xenv
  if pointer_busy; then
    log "skip — pointer busy (drag in progress)"
    exit 0
  fi
  # Snapshot icon x/y only — sort=/wallpaper may churn; positions must not.
  local before_xy=""
  before_xy=$(items_xy_fingerprint)
  suppress_icon_snap
  log "Windows-like desktop view refresh (positions frozen)"
  soft_recycle_desktop
  suppress_icon_snap
  heal_tray_after_refresh
  local after_xy sort_now
  after_xy=$(items_xy_fingerprint)
  sort_now=$(awk -F= '/^sort=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  if [[ "$before_xy" != "$after_xy" ]]; then
    log "FAIL icon x/y changed during refresh — positions must stay frozen"
    log " before=$before_xy"
    log " after=$after_xy"
  else
    log "positions unchanged (icon x/y fingerprint stable)"
  fi
  if [[ "$sort_now" != "none;" && "$sort_now" != "none" ]]; then
    log "WARN sort still '$sort_now' — forcing none"
    force_sort_none
  fi
  if desktop_mapped && [[ -n "$(pcmanfm_desktop_pids)" ]]; then
    log "desktop mapped (RMB/icons path OK)"
  else
    log "FAIL desktop not mapped after refresh"
  fi
  if pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    log "language tray applet up"
  else
    log "WARN language tray applet missing after heal"
  fi
  if pgrep -u "$UID_U" -f 'ps4-tray-clock\.py' >/dev/null 2>&1; then
    log "tray clock process up"
  else
    log "WARN tray clock missing after heal"
  fi
  log "OK"
}

main "$@"
exit 0

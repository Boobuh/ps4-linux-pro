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
  [[ -n "${XAUTHORITY:-}" && -f "$XAUTHORITY" ]] || export XAUTHORITY="$H/.Xauthority"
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
    in_star && /^wallpaper=/ && $2 !~ /^$/ {print $2; exit}
  ' "$ITEMS" 2>/dev/null || true
}

wallpaper_mode() {
  local m
  m=$(awk -F= '
    /^\[\*\]/ {in_star=1; next}
    /^\[/ {in_star=0}
    in_star && /^wallpaper_mode=/ {print $2; exit}
  ' "$ITEMS" 2>/dev/null || true)
  if [[ -n "$m" ]]; then
    echo "$m"
    return 0
  fi
  local pcm="$CFGDIR/pcmanfm.conf"
  m=$(awk -F= '/^\[desktop\]/{d=1;next} /^\[/{d=0} d && /^wallpaper_mode=/{print $2; exit}' "$pcm" 2>/dev/null || true)
  echo "${m:-stretch}"
}

sync_pcmanfm_desktop_sort() {
  local pcm="$CFGDIR/pcmanfm.conf"
  [[ -f "$pcm" ]] || return 0
  if grep -q '^\[desktop\]' "$pcm"; then
    if grep -q '^sort=' "$pcm"; then
      sed -i '/^\[desktop\]/,/^\[/ s/^sort=.*/sort=none/' "$pcm" 2>/dev/null || true
    else
      sed -i '/^\[desktop\]/a sort=none' "$pcm" 2>/dev/null || true
    fi
  fi
}

suppress_icon_snap() {
  # Block icon-snap for a few seconds across soft recycle (mtime / restart noise).
  local until
  until=$(( $(date +%s 2>/dev/null || echo 0) + 12 ))
  echo "$until" >"/run/user/$UID_U/ps4-desktop-snap-suppress" 2>/dev/null || true
}

pcmanfm_desktop_pids() {
  pgrep -u "$UID_U" -f 'pcmanfm --desktop' 2>/dev/null || true
}

# Large mapped pcmanfm desktop (Xlib — xwininfo often missing on psxitarch).
desktop_mapped() {
  python3 - <<'PY' 2>/dev/null
import sys
try:
    from Xlib import display, X
    from Xlib.error import BadWindow
except ImportError:
    sys.exit(1)

def walk(w, depth=0):
    if depth > 24:
        return
    try:
        ch = w.query_tree().children
    except BadWindow:
        return
    for c in ch:
        yield c
        yield from walk(c, depth + 1)

d = display.Display()
root = d.screen().root
for win in walk(root):
    try:
        attrs = win.get_attributes()
    except BadWindow:
        continue
    if attrs.map_state != X.IsViewable:
        continue
    w, h = attrs.width, attrs.height
    if w < 800 or h < 600:
        continue
    name = (win.get_wm_name() or b"").decode(errors="replace").lower()
    cls = win.get_wm_class()
    cls_s = " ".join(x.decode(errors="replace").lower() for x in cls) if cls else ""
    if "pcmanfm" in name or "pcmanfm" in cls_s or (w >= 1900 and h >= 1000):
        sys.exit(0)
sys.exit(1)
PY
}

wait_desktop_mapped() {
  local i pids
  for i in $(seq 1 40); do
    pids=$(pcmanfm_desktop_pids)
    if [[ -n "$pids" ]] && desktop_mapped; then
      return 0
    fi
    # Fallback: pcmanfm alive for several beats (xauth/Xlib may be flaky over SSH).
    if [[ -n "$pids" && "$i" -ge 8 ]]; then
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

light_refresh_desktop() {
  ensure_xenv
  # Nudge folder view without killing pcmanfm (no icon/wallpaper teardown).
  touch "$DESK" 2>/dev/null || true
  python3 - "$H" <<'PY' 2>/dev/null || return 1
import os, sys
home = sys.argv[1]
os.environ.setdefault("DISPLAY", ":0")
os.environ.setdefault("HOME", home)
os.environ.setdefault("XAUTHORITY", os.path.join(home, ".Xauthority"))
try:
    from Xlib import display, X
    from Xlib.error import BadWindow
    from Xlib.XK import XK_F5
except ImportError:
    sys.exit(1)

def walk(w, depth=0):
    if depth > 24:
        return
    try:
        ch = w.query_tree().children
    except BadWindow:
        return
    for c in ch:
        yield c
        yield from walk(c, depth + 1)

d = display.Display()
root = d.screen().root
target = None
for win in walk(root):
    try:
        attrs = win.get_attributes()
    except BadWindow:
        continue
    if attrs.map_state != X.IsViewable or attrs.width < 800 or attrs.height < 600:
        continue
    cls = win.get_wm_class()
    cls_s = " ".join(x.decode(errors="replace").lower() for x in cls) if cls else ""
    if "pcmanfm" in cls_s or attrs.width >= 1900:
        target = win
        break
if target is None:
    sys.exit(1)
keycode = d.keysym_to_keycode(XK_F5)
for et in (X.KeyPress, X.KeyRelease):
    target.send_event(et, detail=keycode, state=0)
d.sync()
sys.exit(0)
PY
}

# In-place refresh only — NEVER kill pcmanfm on RMB Refresh (NEVER-AGAIN 2026-12-19:
# soft recycle = icons gone + wallpaper repaint for 3–8s).
view_refresh_in_place() {
  ensure_xenv
  force_sort_none
  sync_pcmanfm_desktop_sort
  suppress_icon_snap

  if [[ -z "$(pcmanfm_desktop_pids)" ]]; then
    log "pcmanfm --desktop missing — starting once (not a recycle)"
    start_pcmanfm_desktop
    wait_desktop_mapped || true
    force_sort_none
    return 0
  fi

  touch "$DESK" 2>/dev/null || true
  if light_refresh_desktop; then
    log "in-place refresh (F5/sort/config — no pcmanfm restart)"
  elif command -v xdotool >/dev/null 2>&1; then
    xdotool key --clearmodifiers F5 2>/dev/null || true
    log "in-place refresh (xdotool F5 — no pcmanfm restart)"
  else
    log "in-place refresh (config/sort only — no pcmanfm restart)"
  fi
  force_sort_none
  sync_pcmanfm_desktop_sort

  if [[ "${PS4_REFRESH_HARD:-}" == 1 ]]; then
    log "PS4_REFRESH_HARD=1 — forced pcmanfm recycle (optional; causes visible gap)"
    hard_recycle_pcmanfm_desktop
  fi
}

hard_recycle_pcmanfm_desktop() {
  local old_pids p
  old_pids=$(pcmanfm_desktop_pids | tr '\n' ' ')
  for p in $old_pids; do
    [[ -n "$p" ]] || continue
    kill "$p" 2>/dev/null || true
  done
  sleep 0.15
  start_pcmanfm_desktop
  wait_desktop_mapped || true
  force_sort_none
  sync_pcmanfm_desktop_sort
}

# Refresh must not run full tray order-lock (seconds of tray/desktop flicker).
tray_quick_if_missing() {
  if ! pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 \
     && [[ -x /usr/local/bin/ps4-kb-tray ]]; then
    ( /usr/local/bin/ps4-kb-tray ) </dev/null >>/tmp/ps4-kb-tray.log 2>&1 &
  fi
  if ! pgrep -u "$UID_U" -f 'ps4-tray-clock\.py' >/dev/null 2>&1 \
     && [[ -x /usr/local/bin/ps4-tray-clock ]]; then
  ( setsid -f /usr/local/bin/ps4-tray-clock ) </dev/null >>/tmp/ps4-tray-clock.log 2>&1 &
  fi
}

main() {
  ensure_xenv
  if [[ "${PS4_REFRESH_FORCE:-}" != 1 ]] && pointer_busy; then
    log "skip — pointer busy (drag in progress)"
    exit 0
  fi
  # Snapshot icon x/y only — sort=/wallpaper may churn; positions must not.
  local before_xy=""
  before_xy=$(items_xy_fingerprint)
  suppress_icon_snap
  log "Windows-like desktop view refresh (in-place only)"
  view_refresh_in_place
  tray_quick_if_missing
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
  if [[ -n "$(pcmanfm_desktop_pids)" ]]; then
    log "desktop pcmanfm up (no restart)"
  else
    log "FAIL pcmanfm --desktop not running after refresh"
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

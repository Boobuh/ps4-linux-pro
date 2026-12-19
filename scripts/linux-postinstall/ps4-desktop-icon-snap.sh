#!/usr/bin/env bash
# Windows / MATE-like desktop icon snap-to-grid for PCManFM.
#
# NEVER-AGAIN 2026-12-17: old watcher rewrote desktop-items + killed pcmanfm
# ~0.5s after any conf mtime change → mid-drag refresh wiped the new position.
#
# Rules:
#   - Never snap/reload while a mouse button is held
#   - On button-up: short settle, then snap to nearest cell (X and Y)
#   - Icons are centered inside each cell (not stuck at cell top-left)
#   - Cell size leaves room for icon + label so neighbors do not overlap
#   - Persist grid cells so reboot remaps to the SAME cells
#   - sort=mtime is forbidden (pcmanfm reorders icons by itself)
#
# Modes: watch | once | status | remap
set -eu

MODE="${1:-watch}"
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
GRIDSTATE="$CFGDIR/ps4-desktop-grid.state"
BUSY="/run/user/$UID_U/ps4-desktop-icon-drag.busy"
# Refresh UI / soft recycle sets this epoch — skip snap until then (NEVER-AGAIN 2026-12-18).
SUPPRESS="/run/user/$UID_U/ps4-desktop-snap-suppress"
LOCK="/run/user/$UID_U/ps4-desktop-icon-snap.lock"
PIDF="/run/user/$UID_U/ps4-desktop-icon-snap.pid"
LOG=/tmp/ps4-desktop-icon-snap.log
mkdir -p "$CFGDIR" "/run/user/$UID_U" 2>/dev/null || true
: >>"$LOG" 2>/dev/null || true

# Grid: invisible snap lattice under desktop icons (stricter = denser cells).
# PCManFM x,y = icon top-left. Place at cell top (no vertical center pad) so
# drop lands where the pointer aimed — NEVER-AGAIN: oy=(ch-ih)/2 pulled icons
# below the cursor after every snap.
# 2026-12-18: tightened 152×140 → 120×112; then half the lattice → 240×224
# (twice fewer invisible snap cells each axis; still clears 48px icon + label).
CELL_W=240
CELL_H=224
ICON_W=64
ICON_H=96
MARGIN_L=12
MARGIN_T=16
MARGIN_R=12
MARGIN_B=40   # room for 2-line labels near bottom edge
# After drag release / conf write — wait this long with idle pointer + stable mtime
SETTLE_MS=700
POLL_MS=200
# Already-on-cell deadband (px). Stricter → smaller drift before re-snap.
SNAP_TOL=2

log() { echo "icon-snap: $*" >>"$LOG" 2>/dev/null || true; echo "icon-snap: $*" >&2; }

ensure_xenv() {
  export DISPLAY="${DISPLAY:-:0}"
  if [[ -z "${XAUTHORITY:-}" ]]; then
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e $a ]] && export XAUTHORITY=$a && break
    done
  fi
}

screen_size() {
  W=1920
  HGT=1080
  ensure_xenv
  dims=$(xdpyinfo 2>/dev/null | awk '/dimensions/{print $2; exit}') || dims=
  case "$dims" in
    *x*) W=${dims%x*}; HGT=${dims#*x} ;;
  esac
  # Top JWM tray (~48px) — keep first row below tray
  if [[ "$MARGIN_T" -lt 56 ]]; then
    MARGIN_T=56
  fi
}

# True if any mouse button is down (do not fight the user).
pointer_busy() {
  ensure_xenv
  python3 - <<'PY' 2>/dev/null
import sys
try:
    from Xlib import display
except ImportError:
    sys.exit(1)
d = display.Display()
root = d.screen().root
mask = int(root.query_pointer().mask)
if mask & (256 | 512 | 1024 | 2048 | 4096):
    sys.exit(0)
sys.exit(1)
PY
}

# Kill sort=mtime (and friends) that reshuffle icons after reboot/refresh.
# Only rewrite when needed — avoid mtime bumps that re-enter snap.
ensure_manual_sort() {
  [[ -f "$ITEMS" ]] || return 0
  python3 - "$ITEMS" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
lines = []
changed = False
for line in t.splitlines(True):
    if line.startswith("sort=") and "mtime" in line:
        lines.append("sort=none;\n")
        changed = True
    elif line.startswith("sort=") and line.strip() in ("sort=", "sort=;"):
        lines.append("sort=none;\n")
        changed = True
    else:
        lines.append(line)
if "sort=" not in t and "[*]" in t:
    out = []
    for line in lines:
        out.append(line)
        if line.startswith("[*]"):
            out.append("sort=none;\n")
            changed = True
    lines = out
if changed:
    p.write_text("".join(lines), encoding="utf-8")
    print("sort=none", flush=True)
PY
}

snap_suppressed() {
  # Refresh UI stamps an epoch (seconds); ignore snap until that time.
  [[ -f "$SUPPRESS" ]] || return 1
  local until now
  until=$(cat "$SUPPRESS" 2>/dev/null || echo 0)
  now=$(date +%s 2>/dev/null || echo 0)
  [[ "$until" =~ ^[0-9]+$ ]] || return 1
  [[ "$now" -lt "$until" ]]
}

# Snap + persist cells. Exit 10 if ITEMS rewritten; 0 unchanged; 11 deferred (busy).
snap_conf() {
  screen_size
  ensure_manual_sort
  if snap_suppressed; then
    log "snap suppressed (Refresh UI / soft recycle) — leave icon x/y alone"
    return 0
  fi
  if pointer_busy; then
    touch "$BUSY" 2>/dev/null || true
    return 11
  fi
  rm -f "$BUSY" 2>/dev/null || true
  FORCE_REMAP="${FORCE_REMAP:-0}"
  ALIGN_ALL="${PS4_SNAP_ALIGN_ALL:-0}"
  python3 - "$ITEMS" "$GRIDSTATE" "$CELL_W" "$CELL_H" "$ICON_W" "$ICON_H" \
    "$MARGIN_L" "$MARGIN_T" "$MARGIN_R" "$MARGIN_B" "$W" "$HGT" "$FORCE_REMAP" \
    "$SNAP_TOL" "$ALIGN_ALL" <<'PY'
import json, os, re, sys, time
(
    path, state_path, cw, ch, iw, ih, ml, mt, mr, mb, sw, sh, force, snap_tol, align_all
) = sys.argv[1:16]
cw, ch, iw, ih, ml, mt, mr, mb, sw, sh, snap_tol = map(
    int, (cw, ch, iw, ih, ml, mt, mr, mb, sw, sh, snap_tol)
)
force = force == "1"
align_all = align_all == "1"
if not os.path.isfile(path):
    sys.exit(0)

text = open(path, encoding="utf-8", errors="replace").read()
sections = []
for m in re.finditer(r"^\[([^\]]+)\]\s*$", text, re.M):
    sections.append((m.start(), m.group(1)))
blocks = []
for i, (start, name) in enumerate(sections):
    end = sections[i + 1][0] if i + 1 < len(sections) else len(text)
    body = text[start:end]
    kv = {}
    for line in body.splitlines()[1:]:
        if "=" in line and not line.strip().startswith("#"):
            k, v = line.split("=", 1)
            kv[k.strip()] = v.strip()
    blocks.append((name, kv, body))

usable_w = max(cw, sw - ml - mr)
usable_h = max(ch, sh - mt - mb)
cols = max(1, usable_w // cw)
rows = max(1, usable_h // ch)

ox = max(0, (cw - iw) // 2)  # center pixmap horizontally in cell only
oy = 0  # top of cell == drop Y (matches cursor / PCManFM top-left)

def clamp_cell(c, r):
    return max(0, min(cols - 1, c)), max(0, min(rows - 1, r))

def cell_to_xy(c, r):
    # Top of cell + horizontal center — WYSIWYG with pointer drop
    return ml + c * cw + ox, mt + r * ch + oy

def xy_to_cell(x, y):
    # Pick the cell under the icon's visual grab point (pixmap center),
    # not a vertically padded slot that snaps one row lower than aimed.
    cx = x + iw // 2
    cy = y + 24  # ~half of typical 48px desktop pixmap
    return clamp_cell(int((cx - ml) // cw), int((cy - mt) // ch))

state = {"screen": [0, 0], "cells": {}, "cell": [0, 0]}
if os.path.isfile(state_path):
    try:
        state = json.load(open(state_path, encoding="utf-8"))
    except Exception:
        pass
scr = state.get("screen") if isinstance(state.get("screen"), list) else [0, 0]
try:
    old_sw, old_sh = int(scr[0]), int(scr[1])
except Exception:
    old_sw, old_sh = 0, 0
old_cell = state.get("cell") if isinstance(state.get("cell"), list) else [0, 0]
try:
    old_cw, old_ch = int(old_cell[0]), int(old_cell[1])
except Exception:
    old_cw, old_ch = 0, 0
cells_saved = state.get("cells") if isinstance(state.get("cells"), dict) else {}
cell_geom_changed = (old_cw, old_ch) != (cw, ch) and old_cw and old_ch
# Screen resolution change may remount saved cells → pixels. Cell-*pitch* change
# alone must NEVER mass-rewrite x/y (NEVER-AGAIN 2026-12-18: denser 120×112
# yanked the bottom row up; Refresh UI then showed the rewrite).
screen_res_changed = bool(
    old_sw and old_sh and (old_sw != sw or old_sh != sh)
)
screen_changed = force or screen_res_changed

icons = []
for name, kv, _body in blocks:
    if name == "*":
        continue
    if "x" not in kv or "y" not in kv:
        continue
    try:
        x, y = int(float(kv["x"])), int(float(kv["y"]))
    except ValueError:
        continue
    icons.append((name, x, y))

if not icons:
    sys.exit(0)

# Pitch/constants changed: bookkeep new cell map from current pixels, leave x/y.
if cell_geom_changed and not force and not align_all:
    newcells = {}
    for name, x, y in icons:
        c, r = xy_to_cell(x, y)
        newcells[name] = [c, r]
    state_out = {
        "screen": [sw, sh],
        "cells": newcells,
        "cell": [cw, ch],
        "icon": [iw, ih],
        "margin": [ml, mt, mr, mb],
        "ts": int(time.time()),
        "note": "cell_geom_changed_preserve_xy",
    }
    tmp_s = state_path + ".tmp"
    with open(tmp_s, "w", encoding="utf-8") as f:
        json.dump(state_out, f, indent=0, sort_keys=True)
        f.write("\n")
    os.replace(tmp_s, state_path)
    print(
        f"preserve_xy cell_geom {old_cw}x{old_ch}->{cw}x{ch} "
        f"icons={len(icons)} (no desktop-items rewrite)",
        flush=True,
    )
    sys.exit(0)

occupied = {}
newpos = {}
newcells = {}
changes = []

def take_cell(prefer, name):
    c, r = prefer
    found = None
    for rad in range(0, max(cols, rows) + 2):
        for dc in range(-rad, rad + 1):
            for dr in range(-rad, rad + 1):
                if rad and max(abs(dc), abs(dr)) != rad:
                    continue
                nc, nr = clamp_cell(c + dc, r + dr)
                if (nc, nr) not in occupied:
                    found = (nc, nr)
                    break
            if found:
                break
        if found:
            break
    if not found:
        found = clamp_cell(c, r)
    occupied[found] = name
    return found

ordered = []
for name, x, y in icons:
    sc = None
    # Saved cells only if grid geometry unchanged (same cell size)
    if (
        name in cells_saved
        and isinstance(cells_saved[name], (list, tuple))
        and len(cells_saved[name]) >= 2
    ):
        try:
            sc = int(cells_saved[name][0]), int(cells_saved[name][1])
        except Exception:
            sc = None
    ordered.append((0 if sc is not None else 1, name, x, y, sc))

def _ord_key(t):
    prio, name, x, y, sc = t
    if sc is not None:
        return (prio, sc[1], sc[0], name)
    return (prio, y, x, name)

ordered.sort(key=_ord_key)

for _prio, name, x, y, sc in ordered:
    if align_all:
        # Desktop RMB / Start "Align to grid" — snap every icon to shared lattice
        # from current pixels (ignore stale cell map + snap deadband).
        prefer = xy_to_cell(x, y)
    elif screen_changed and sc is not None:
        prefer = clamp_cell(sc[0], sc[1])
    else:
        prefer = xy_to_cell(x, y)
        if not align_all:
            gx, gy = cell_to_xy(*prefer)
            # Already on this cell (tight deadband) and free → keep
            if (
                abs(gx - x) <= snap_tol
                and abs(gy - y) <= snap_tol
                and prefer not in occupied
            ):
                pass
    cell = take_cell(prefer, name)
    nx, ny = cell_to_xy(*cell)
    newpos[name] = (nx, ny)
    newcells[name] = [cell[0], cell[1]]
    if nx != x or ny != y:
        changes.append((name, x, y, nx, ny))

state_out = {
    "screen": [sw, sh],
    "cells": newcells,
    "cell": [cw, ch],
    "icon": [iw, ih],
    "margin": [ml, mt, mr, mb],
    "ts": int(time.time()),
}
tmp_s = state_path + ".tmp"
with open(tmp_s, "w", encoding="utf-8") as f:
    json.dump(state_out, f, indent=0, sort_keys=True)
    f.write("\n")
os.replace(tmp_s, state_path)

if not changes:
    print(
        f"unchanged screen={sw}x{sh} icons={len(icons)} "
        f"grid={cw}x{ch} centered=1",
        flush=True,
    )
    sys.exit(0)

out = []
for name, kv, body in blocks:
    if name in newpos:
        nx, ny = newpos[name]
        kv = dict(kv)
        kv["x"] = str(nx)
        kv["y"] = str(ny)
        lines = [f"[{name}]"]
        if "x" in kv:
            lines.append(f"x={kv.pop('x')}")
        if "y" in kv:
            lines.append(f"y={kv.pop('y')}")
        for k, v in kv.items():
            lines.append(f"{k}={v}")
        out.append("\n".join(lines) + "\n")
    else:
        out.append(body if body.endswith("\n") else body + "\n")

tmp = path + ".snap-tmp"
with open(tmp, "w", encoding="utf-8") as f:
    f.write("\n".join(s.rstrip() + "\n" for s in out if s.strip()))
os.replace(tmp, path)
for name, x, y, nx, ny in changes:
    print(f"snap {name}: ({x},{y}) -> ({nx},{ny})", flush=True)
print(
    f"changed={len(changes)} screen={sw}x{sh} grid={cw}x{ch} centered=1",
    flush=True,
)
sys.exit(10)
PY
}

# Soft desktop refresh — only when not dragging.
reload_desktop() {
  if pointer_busy; then
    log "skip reload — pointer busy"
    touch "$BUSY" 2>/dev/null || true
    return 0
  fi
  ensure_xenv
  # Prefer failsafe once (keeps wallpaper + tray); never jwm -restart here
  if [[ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ]]; then
    /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/tmp/ps4-desktop-icons-failsafe.log 2>&1 || true
    return 0
  fi
  local p
  for p in $(pgrep -u "$UID_U" -f 'pcmanfm --desktop' 2>/dev/null || true); do
    kill "$p" 2>/dev/null || true
  done
  sleep 0.35
  if [[ "$(id -u)" -eq 0 ]]; then
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
      XDG_RUNTIME_DIR="/run/user/$UID_U" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
      ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  else
    pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  fi
  sleep 1.0
}

# User chose "Align to grid" — force every icon onto shared vertical/horizontal cells.
do_align_grid() {
  set +e
  rm -f "$SUPPRESS" 2>/dev/null || true
  PS4_SNAP_ALIGN_ALL=1 snap_conf
  rc=$?
  set -e
  log "align-grid rc=$rc"
  if [[ $rc -eq 10 ]]; then
    local i
    for i in $(seq 1 40); do
      pointer_busy || break
      sleep 0.1
    done
    reload_desktop
  fi
  return 0
}

do_once() {
  set +e
  snap_conf
  rc=$?
  set -e
  if [[ $rc -eq 10 ]]; then
    local i
    for i in $(seq 1 40); do
      pointer_busy || break
      sleep 0.1
    done
    reload_desktop
    return 0
  fi
  return 0
}

do_status() {
  screen_size
  echo "items=$ITEMS"
  echo "gridstate=$GRIDSTATE"
  echo "grid=${CELL_W}x${CELL_H} icon=${ICON_W}x${ICON_H} tol=${SNAP_TOL} margins=L$MARGIN_L,T$MARGIN_T screen=${W}x${HGT} centered=1"
  if [[ -f "$GRIDSTATE" ]]; then
    echo "--- grid state ---"
    cat "$GRIDSTATE"
  fi
  if [[ -f "$ITEMS" ]]; then
    echo "--- items ---"
    awk -F= '
      /^\[/ {sec=$0; gsub(/[\[\]]/,"",sec)}
      /^x=/ {x=$2}
      /^y=/ {y=$2; if(sec!="*") printf "  %s @ %s,%s\n", sec, x, y}
    ' "$ITEMS"
  fi
}

# Sleep SETTLE_MS using bash + sleep (busybox-safe tenths)
settle_wait() {
  # ~700ms default
  sleep 0.7
}

do_watch() {
  exec 9>"$LOCK"
  flock -n 9 || exit 0
  echo $$ >"$PIDF"
  ensure_manual_sort || true
  # Boot: apply new grid geometry / center once
  FORCE_REMAP=0 do_once || true
  local last=0 m now_ms stable_ms=0 was_busy=0 need_snap=0
  [[ -f "$ITEMS" ]] && last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
  while pgrep -u "$UID_U" -x jwm >/dev/null 2>&1 || pgrep -u "$UID_U" -f 'pcmanfm --desktop' >/dev/null 2>&1; do
    sleep 0.2
    if pointer_busy; then
      touch "$BUSY" 2>/dev/null || true
      was_busy=1
      stable_ms=0
      need_snap=0
      continue
    fi
    rm -f "$BUSY" 2>/dev/null || true

    # Mouse just released → schedule snap (Windows drop-to-grid)
    if [[ "$was_busy" -eq 1 ]]; then
      was_busy=0
      need_snap=1
      stable_ms=$(date +%s%3N 2>/dev/null || date +%s)
      log "pointer released — settle then snap"
    fi

    [[ -f "$ITEMS" ]] || continue
    m=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    if [[ "$m" != "$last" ]]; then
      last=$m
      if snap_suppressed; then
        # Refresh UI / soft recycle touched conf — do not rearrange icons
        need_snap=0
        continue
      fi
      need_snap=1
      stable_ms=$(date +%s%3N 2>/dev/null || date +%s)
      continue
    fi

    [[ "$need_snap" -eq 1 ]] || continue
    if snap_suppressed; then
      need_snap=0
      continue
    fi

    # Settle: conf stable + pointer idle
    settle_wait
    if pointer_busy; then
      was_busy=1
      need_snap=0
      continue
    fi
    # Conf changed again during settle?
    m=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    if [[ "$m" != "$last" ]]; then
      last=$m
      continue
    fi

    need_snap=0
    set +e
    snap_conf >>"$LOG" 2>&1
    rc=$?
    set -e
    last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    if [[ $rc -eq 10 ]]; then
      log "apply snap (centered grid)"
      if pointer_busy; then
        log "defer reload — pointer busy after snap"
        touch "$BUSY" 2>/dev/null || true
        was_busy=1
        continue
      fi
      reload_desktop
      sleep 0.4
      last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    elif [[ $rc -eq 11 ]]; then
      was_busy=1
      need_snap=1
    fi
  done
}

case "$MODE" in
  once) do_once ;;
  align-grid|align|grid) do_align_grid ;;
  remap) FORCE_REMAP=1 do_once ;;
  status) do_status ;;
  watch) do_watch ;;
  *)
    echo "usage: $0 watch|once|align-grid|remap|status" >&2
    exit 2
    ;;
esac
exit 0

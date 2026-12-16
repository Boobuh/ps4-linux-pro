#!/usr/bin/env bash
# Windows-like desktop icon snap-to-grid for PCManFM.
# Watches desktop-items-0.conf; when you drag an icon, snaps x/y to the grid
# and nudges off occupied cells (no free-float scatter).
#
# Modes:
#   watch   — background daemon (default from StartupCommand)
#   once    — snap current positions once and exit
#   status  — print grid + current icon cells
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
LOCK="/run/user/$UID_U/ps4-desktop-icon-snap.lock"
PIDF="/run/user/$UID_U/ps4-desktop-icon-snap.pid"
mkdir -p "$CFGDIR" "/run/user/$UID_U" 2>/dev/null || true

# Match ps4-align-desktop-icons.sh grid
CELL_W=120
CELL_H=100
MARGIN_L=24
MARGIN_T=24
MARGIN_R=24
MARGIN_B=64

screen_size() {
  W=1920
  HGT=1080
  export DISPLAY="${DISPLAY:-:0}"
  if [[ -z "${XAUTHORITY:-}" ]]; then
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e $a ]] && export XAUTHORITY=$a && break
    done
  fi
  dims=$(xdpyinfo 2>/dev/null | awk '/dimensions/{print $2; exit}') || dims=
  case "$dims" in
    *x*) W=${dims%x*}; HGT=${dims#*x} ;;
  esac
}

snap_conf() {
  screen_size
  python3 - "$ITEMS" "$CELL_W" "$CELL_H" "$MARGIN_L" "$MARGIN_T" "$MARGIN_R" "$MARGIN_B" "$W" "$HGT" <<'PY'
import os, re, sys
path, cw, ch, ml, mt, mr, mb, sw, sh = sys.argv[1:10]
cw, ch, ml, mt, mr, mb, sw, sh = map(int, (cw, ch, ml, mt, mr, mb, sw, sh))
if not os.path.isfile(path):
    sys.exit(0)

text = open(path, encoding="utf-8", errors="replace").read()
# Parse sections manually to preserve [*] and unknown keys
sections = []  # list of (name, dict, original_block_or_None)
pos = 0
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

def clamp_cell(c, r):
    return max(0, min(cols - 1, c)), max(0, min(rows - 1, r))

def xy_to_cell(x, y):
    return clamp_cell(int(round((x - ml) / float(cw))), int(round((y - mt) / float(ch))))

def cell_to_xy(c, r):
    return ml + c * cw, mt + r * ch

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

occupied = {}
newpos = {}
changes = []
for name, x, y in sorted(icons, key=lambda t: (t[2], t[1], t[0])):
    c, r = xy_to_cell(x, y)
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
    nx, ny = cell_to_xy(*found)
    newpos[name] = (nx, ny)
    if nx != x or ny != y:
        changes.append((name, x, y, nx, ny))

if not changes:
    sys.exit(0)

out = []
for name, kv, body in blocks:
    if name in newpos:
        nx, ny = newpos[name]
        kv = dict(kv)
        kv["x"] = str(nx)
        kv["y"] = str(ny)
        lines = [f"[{name}]"]
        # keep stable key order: x, y, then others
        if "x" in kv:
            lines.append(f"x={kv.pop('x')}")
        if "y" in kv:
            lines.append(f"y={kv.pop('y')}")
        for k, v in kv.items():
            lines.append(f"{k}={v}")
        out.append("\n".join(lines) + "\n")
    else:
        # keep [*] / other blocks as-is (trim trailing extra blanks later)
        out.append(body if body.endswith("\n") else body + "\n")

tmp = path + ".snap-tmp"
with open(tmp, "w", encoding="utf-8") as f:
    f.write("\n".join(s.rstrip() + "\n" for s in out if s.strip()))
os.replace(tmp, path)
for name, x, y, nx, ny in changes:
    print(f"snap {name}: ({x},{y}) -> ({nx},{ny})", flush=True)
print(f"changed={len(changes)}", flush=True)
sys.exit(10)
PY
}

reload_desktop() {
  export DISPLAY="${DISPLAY:-:0}"
  if [[ -z "${XAUTHORITY:-}" ]]; then
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e $a ]] && export XAUTHORITY=$a && break
    done
  fi
  # Prefer dedicated failsafe (waits until desktop IsViewable — never leave UnMapped).
  if [[ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ]]; then
    /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/tmp/ps4-desktop-icons-failsafe.log 2>&1 || true
    return 0
  fi
  # Soft fallback: kill by PID only, then start and wait briefly for map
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
  sleep 1.5
}

do_once() {
  set +e
  snap_conf
  rc=$?
  set -e
  if [[ $rc -eq 10 ]]; then
    reload_desktop
    return 0
  fi
  return 0
}

do_status() {
  screen_size
  echo "items=$ITEMS"
  echo "grid=${CELL_W}x${CELL_H} margins=L$MARGIN_L,T$MARGIN_T screen=${W}x${HGT}"
  if [[ -f "$ITEMS" ]]; then
    awk -F= '
      /^\[/ {sec=$0; gsub(/[\[\]]/,"",sec)}
      /^x=/ {x=$2}
      /^y=/ {y=$2; if(sec!="*") printf "  %s @ %s,%s\n", sec, x, y}
    ' "$ITEMS"
  fi
}

do_watch() {
  exec 9>"$LOCK"
  flock -n 9 || exit 0
  echo $$ >"$PIDF"
  # initial snap
  do_once || true
  local last=0 m now
  [[ -f "$ITEMS" ]] && last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
  while pgrep -u "$UID_U" -x jwm >/dev/null 2>&1 || pgrep -u "$UID_U" -f 'pcmanfm --desktop' >/dev/null 2>&1; do
    sleep 0.6
    [[ -f "$ITEMS" ]] || continue
    m=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    [[ "$m" == "$last" ]] && continue
    # debounce: wait until writes settle (drag drop)
    sleep 0.45
    now=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    [[ "$now" != "$m" ]] && continue
    last=$now
    # ignore our own rewrite storm
    set +e
    snap_conf >/tmp/ps4-desktop-icon-snap.log 2>&1
    rc=$?
    set -e
    last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    if [[ $rc -eq 10 ]]; then
      reload_desktop
      sleep 0.8
      last=$(stat -c %Y "$ITEMS" 2>/dev/null || echo 0)
    fi
  done
}

case "$MODE" in
  once) do_once ;;
  status) do_status ;;
  watch) do_watch ;;
  *)
    echo "usage: $0 watch|once|status" >&2
    exit 2
    ;;
esac
exit 0

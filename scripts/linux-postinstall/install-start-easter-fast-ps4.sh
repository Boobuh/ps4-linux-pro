#!/usr/bin/env bash
# Replace the polling Start-menu Easter egg (Python, ~40% CPU, 8.6 MB RSS) with the event-driven
# C build, and refresh the Python fallback + wrapper (also in the boot dirs that boot-heal restores from).
#
# Usage: sudo bash install-start-easter-fast-ps4.sh [user]
# Needs gcc + libx11/libxext headers (present on the console) and Pillow (to bake the icon once).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
SRC="$(cd "$(dirname "$0")" && pwd)"
U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6); [[ -d "$H" ]] || H=/home/$U
UID_N=$(id -u "$U")

echo "=== install-start-easter-fast-ps4 $(date -Is) ==="

# --- 1) build the binary ------------------------------------------------------------
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
gcc -Os -s -Wall -o "$BUILD/ps4-start-easter-egg-c" "$SRC/ps4-start-easter-egg.c" -lX11 -lXext
install -m 755 "$BUILD/ps4-start-easter-egg-c" /usr/local/bin/ps4-start-easter-egg-c
ls -l /usr/local/bin/ps4-start-easter-egg-c

# --- 2) bake the icon: PS logo composited on the tray background, raw BGRX 48x48 ---------
install -d /usr/local/share/ps4
python3 - <<'PY'
import os, sys
from PIL import Image
CELL, BG = 48, (0x29, 0x35, 0x3B, 255)
home = "/home/psxita"
cands = [f"{home}/.icons/jwm/psxita-tray-start-active.png",
         "/usr/local/share/icons/psxita-tray-start-active.png",
         "/usr/local/share/ps4/psxita-tray-start-active.png",
         "/ps4hdd/system/boot/psxita-tray-start-active.png"]
src = next((p for p in cands if os.path.isfile(p) and os.path.getsize(p) > 200), None)
if not src:
    sys.exit("no psxita-tray-start-active.png found")
im = Image.open(src).convert("RGBA")
if im.size != (CELL, CELL):
    im = im.resize((CELL, CELL), Image.LANCZOS)
bg = Image.new("RGBA", (CELL, CELL), BG)
bg.alpha_composite(im)
rgba = bg.tobytes()
out = bytearray(CELL * CELL * 4)
for i in range(CELL * CELL):
    o = i * 4
    out[o], out[o + 1], out[o + 2], out[o + 3] = rgba[o + 2], rgba[o + 1], rgba[o], 0
for d in ("/usr/local/share/ps4", "/ps4hdd/system/boot", "/ps4hdd/data/linux/boot"):
    if os.path.isdir(d):
        open(f"{d}/ps4-start-easter.bgrx", "wb").write(bytes(out)); print("icon ->", d)
print("source:", src)
PY

# --- 3) wrapper + python fallback (live + boot-heal sources) --------------------------------
install -m 755 "$SRC/ps4-start-easter-egg.py"  /usr/local/bin/ps4-start-easter-egg.py
install -m 755 "$SRC/ps4-start-easter-egg.sh"  /usr/local/bin/ps4-start-easter-egg
for d in /ps4hdd/system/boot /ps4hdd/data/linux/boot; do
  [[ -d "$d" ]] || continue
  install -m 755 "$SRC/ps4-start-easter-egg.py" "$d/ps4-start-easter-egg.py"
  install -m 755 "$SRC/ps4-start-easter-egg.sh" "$d/ps4-start-easter-egg.sh"
  # boot-heal source for the wrapper is "ps4-start-easter-egg" in system/boot
  [[ "$d" == /ps4hdd/system/boot ]] && install -m 755 "$SRC/ps4-start-easter-egg.sh" "$d/ps4-start-easter-egg"
done

# --- 3b) order-lock cleanup must not destroy the overlay (all copies it is read from) --------
python3 - <<'PY2'
from pathlib import Path
old = '    if title in ("desktop", "pcmanfm"):\n        continue\n'
new = old + '    # Start-menu Easter egg overlay (48x48 at 0,0) is not a dock plug\n    if "ps4-start-easter" in title:\n        continue\n'
for f in ("/usr/local/sbin/ps4-tray-order-lock.sh", "/ps4hdd/system/boot/ps4-tray-order-lock.sh",
          "/ps4hdd/data/linux/boot/ps4-tray-order-lock.sh"):
    p = Path(f)
    if not p.is_file(): continue
    t = p.read_text()
    if 'ps4-start-easter" in title' in t: print("already", f); continue
    if old not in t: print("SKIP", f); continue
    p.write_text(t.replace(old, new, 1)); print("patched", f)
old2 = "  if pgrep -u \"$uid\" -f 'python.*ps4-start-easter-egg\\.py' >/dev/null 2>&1; then\n    return 0\n  fi\n"
new2 = "  if pgrep -u \"$uid\" -x ps4-start-easte >/dev/null 2>&1 ||\n    pgrep -u \"$uid\" -f 'python.*ps4-start-easter-egg\\.py' >/dev/null 2>&1; then\n    return 0\n  fi\n"
for f in ("/usr/local/sbin/ps4-tray-order-lock.sh", "/ps4hdd/system/boot/ps4-tray-order-lock.sh",
          "/ps4hdd/data/linux/boot/ps4-tray-order-lock.sh"):
    p = Path(f)
    if not p.is_file(): continue
    t = p.read_text()
    if "-x ps4-start-easte" in t: print("already(ensure)", f); continue
    if old2 not in t: print("SKIP(ensure)", f); continue
    p.write_text(t.replace(old2, new2, 1)); print("patched(ensure)", f)
PY2

# --- 4) swap running instance: stop the old one by the PID it wrote into its lock ----------
LOCK="/run/user/$UID_N/ps4-start-easter.lock"
if [[ -s "$LOCK" ]]; then
  OLD=$(head -1 "$LOCK" | tr -dc '0-9')
  if [[ -n "$OLD" && -r /proc/$OLD/cmdline ]] && tr '\0' ' ' </proc/$OLD/cmdline | grep -q 'ps4-start-easter-egg'; then
    kill "$OLD" 2>/dev/null || true
    for _i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$OLD" 2>/dev/null || break; sleep 0.2; done
    kill -9 "$OLD" 2>/dev/null || true
    echo "stopped old instance $OLD"
  fi
fi
runuser -u "$U" -- env HOME="$H" DISPLAY=:0 XDG_RUNTIME_DIR="/run/user/$UID_N" \
  setsid nohup /usr/local/bin/ps4-start-easter-egg >/dev/null 2>&1 &
sleep 1.5
pid=$(pgrep -u "$U" -x ps4-start-easte | head -1 || true)
echo "running: ${pid:-NOT RUNNING}"
[[ -n "$pid" ]] && grep -E '^(Rss|Pss|Private_Dirty):' /proc/"$pid"/smaps_rollup
echo "OK"

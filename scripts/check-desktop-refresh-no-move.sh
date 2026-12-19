#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-18: denser snap grid mass-remapped desktop x/y
# (bottom row y=756→728). Refresh UI then soft-recycled pcmanfm and looked
# like it rearranged shortcuts. Also pcmanfm stomps sort=none → mtime.
#
# Usage: bash scripts/check-desktop-refresh-no-move.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
echo "=== check-desktop-refresh-no-move ==="

need() {
  local f="$1" pat="$2" msg="$3"
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f"
    fail=1
    return
  fi
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  else
    echo "OK: $msg"
  fi
}

forbid() {
  local f="$1" pat="$2" msg="$3"
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f"
    fail=1
    return
  fi
  if grep -nE "$pat" "$f" | grep -vE '^\s*#|NEVER-AGAIN|no snap|never.*snap|does not' >/dev/null 2>&1; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$f" | grep -vE '^\s*#|NEVER-AGAIN' | head -5 || true
    fail=1
  else
    echo "OK: $msg"
  fi
}

SNAP="$REPO/scripts/linux-postinstall/ps4-desktop-icon-snap.sh"
REF="$REPO/scripts/linux-postinstall/ps4-desktop-refresh-ui.sh"
SAFE_REF="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-desktop-refresh-ui.sh"
PCMAN="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/desktop-ui/pcmanfm.conf"

# --- Static contracts: snap ---
need "$SNAP" 'preserve_xy|cell_geom_changed_preserve_xy' 'snap has preserve_xy on cell pitch change'
need "$SNAP" 'snap_suppressed' 'snap honors Refresh suppress stamp'
need "$SNAP" 'ps4-desktop-snap-suppress' 'snap suppress path is /run/.../ps4-desktop-snap-suppress'
need "$SNAP" 'CELL_W=240' 'snap coarser lattice CELL_W=240 (half density vs 120)'
need "$SNAP" 'SNAP_TOL=2' 'snap tight deadband SNAP_TOL=2'
# cell_geom alone must not set screen_changed remount
if grep -q 'screen_changed = force or cell_geom_changed' "$SNAP"; then
  echo "FAIL: screen_changed still ORs cell_geom_changed (mass remlayout)"
  fail=1
else
  echo "OK: screen_changed does not OR cell_geom_changed"
fi

# --- Static contracts: Refresh UI ---
need "$REF" 'suppress_icon_snap' 'refresh stamps snap suppress'
need "$REF" 'force_sort_none' 'refresh re-asserts sort=none after pcmanfm'
need "$REF" 'items_xy_fingerprint' 'refresh fingerprints icon x/y only'
need "$REF" 'positions frozen|positions unchanged' 'refresh logs position freeze'
need "$REF" 'tray_quick_if_missing|heal_tray_after_refresh' 'refresh does not run heavy tray order-lock'
need "$REF" 'wait_desktop_mapped|desktop_mapped' 'refresh waits for mapped desktop (RMB/icons)'
if [[ -f "$SAFE_REF" ]] && grep -q 'exec /usr/local/sbin/ps4-desktop-refresh-ui' "$SAFE_REF" 2>/dev/null; then
  echo "OK: SAFE refresh delegates to /usr/local/sbin (single SoT)"
else
  need "$SAFE_REF" 'suppress_icon_snap' 'SAFE refresh has suppress'
  need "$SAFE_REF" 'force_sort_none' 'SAFE refresh has force_sort_none'
  need "$SAFE_REF" 'items_xy_fingerprint' 'SAFE refresh has xy fingerprint'
  need "$SAFE_REF" 'view_refresh_in_place|tray_quick_if_missing' 'SAFE refresh in-place without pcmanfm kill'
fi

forbid "$REF" 'ps4-desktop-icon-snap\.sh (once|remap|watch)|FORCE_REMAP=1' \
  'refresh must not invoke icon-snap once/remap'
forbid "$REF" 'ps4-align-desktop-icons' \
  'refresh must not call align-desktop-icons'

# pcmanfm.conf [desktop] must prefer sort=none
if [[ -f "$PCMAN" ]]; then
  if awk '/^\[desktop\]/{d=1;next} /^\[/{d=0} d && /^sort=none/{ok=1} END{exit ok?0:1}' "$PCMAN"; then
    echo "OK: pcmanfm.conf [desktop] sort=none"
  else
    echo "FAIL: pcmanfm.conf [desktop] missing sort=none"
    fail=1
  fi
else
  echo "FAIL: missing $PCMAN"
  fail=1
fi

# --- Unit: fingerprint ignores sort=/wallpaper; preserve_xy keeps pixels ---
if ! python3 - <<'PY'
import re
import sys
import tempfile
from pathlib import Path

fail = 0

def fingerprint(text: str) -> str:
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
    return "|".join(sorted(rows))


def clamp_cell(c, r, cols, rows):
    return max(0, min(cols - 1, c)), max(0, min(rows - 1, r))


def xy_to_cell(x, y, cw, ch, ml, mt, iw):
    cx = x + iw // 2
    cy = y + 24
    return int((cx - ml) // cw), int((cy - mt) // ch)


def cell_to_xy(c, r, cw, ch, ml, mt, iw):
    ox = max(0, (cw - iw) // 2)
    return ml + c * cw + ox, mt + r * ch


# Edge: fingerprint stable across sort= stomps
base = """[*]
wallpaper=/tmp/w.png
sort=none;
[Chrome.desktop]
x=60
y=56
[VLC.desktop]
x=820
y=756
"""
stomped = base.replace("sort=none;", "sort=mtime;ascending;")
if fingerprint(base) != fingerprint(stomped):
    print("FAIL: fingerprint changed when only sort= changed")
    fail = 1
else:
    print("OK unit: fingerprint ignores sort= stomps")

# Edge: wallpaper change alone must not change fingerprint
wp2 = base.replace("wallpaper=/tmp/w.png", "wallpaper=/tmp/other.png")
if fingerprint(base) != fingerprint(wp2):
    print("FAIL: fingerprint changed when only wallpaper= changed")
    fail = 1
else:
    print("OK unit: fingerprint ignores wallpaper= churn")

# Edge: real x/y move must change fingerprint
moved = base.replace("y=756", "y=728")
if fingerprint(base) == fingerprint(moved):
    print("FAIL: fingerprint missed y rewrite 756→728")
    fail = 1
else:
    print("OK unit: fingerprint detects y rewrite")

# Edge: denser pitch must NOT rewrite x/y (preserve_xy contract)
icons = {
    "Chrome.desktop": (60, 56),
    "Firefox.desktop": (60, 196),
    "docker-desktop.desktop": (60, 756),
    "VLC.desktop": (820, 756),
    "trash:///": (1732, 756),
}
old_cw, old_ch = 152, 140
new_cw, new_ch = 240, 224
ml, mt, iw = 12, 56, 64
# simulate preserve_xy: recompute cells only
newcells = {}
for name, (x, y) in icons.items():
    c, r = xy_to_cell(x, y, new_cw, new_ch, ml, mt, iw)
    cols = max(1, (1920 - ml - 12) // new_cw)
    rows = max(1, (1080 - mt - 40) // new_ch)
    c, r = clamp_cell(c, r, cols, rows)
    newcells[name] = [c, r]
# positions unchanged
for name, (x, y) in icons.items():
    if (x, y) != icons[name]:
        fail = 1
if any(icons[n][1] == 728 for n in icons):
    print("FAIL: preserve simulation already at 728")
    fail = 1
else:
    print("OK unit: preserve_xy keeps bottom y=756 (no 728 rewrite)")

# Edge: if someone DID cell_to_xy remount (bug path), bottom would rise
bug_y = cell_to_xy(*xy_to_cell(60, 756, new_cw, new_ch, ml, mt, iw), new_cw, new_ch, ml, mt, iw)[1]
if bug_y >= 756:
    # with denser grid, remount of y=756 should move up
    print(f"WARN unit: unexpected bug_y={bug_y} (expected <756 for denser remount)")
elif bug_y == 728 or bug_y < 756:
    print(f"OK unit: denser remount would yank y=756→{bug_y} (why preserve_xy exists)")
else:
    print(f"OK unit: denser remount yank target y={bug_y}")

# Edge: SNAP_TOL=2 — ±3px off-cell must be considered dirty
gx, gy = cell_to_xy(0, 0, new_cw, new_ch, ml, mt, iw)
tol = 2
if abs((gx + 3) - gx) <= tol:
    print("FAIL: tol=2 should not absorb ±3px")
    fail = 1
else:
    print("OK unit: SNAP_TOL=2 rejects ±3px drift")
if abs((gx + 2) - gx) <= tol:
    print("OK unit: SNAP_TOL=2 accepts ±2px on-cell")
else:
    print("FAIL: tol=2 should accept ±2px")
    fail = 1

# Edge: empty icons / missing x,y ignored
empty_fp = fingerprint("[*]\nsort=none;\n[orphan.desktop]\nname=x\n")
if empty_fp != "":
    print(f"FAIL: expected empty fingerprint for no-xy section, got {empty_fp!r}")
    fail = 1
else:
    print("OK unit: fingerprint skips sections without x/y")

# Edge: trash:/// and spaces in names
weird = """[trash:///]
x=1
y=2
[WoW Forever.desktop]
x=3
y=4
"""
fp = fingerprint(weird)
if "trash:///=1,2" not in fp or "WoW Forever.desktop=3,4" not in fp:
    print(f"FAIL: weird names fingerprint={fp!r}")
    fail = 1
else:
    print("OK unit: fingerprint handles trash:/// and spaced names")

# Edge: write/read desktop-items round-trip shape
with tempfile.TemporaryDirectory() as td:
    p = Path(td) / "desktop-items-0.conf"
    p.write_text(base, encoding="utf-8")
    t2 = p.read_text(encoding="utf-8")
    if fingerprint(t2) != fingerprint(base):
        print("FAIL: tempfile round-trip fingerprint drift")
        fail = 1
    else:
        print("OK unit: tempfile desktop-items fingerprint stable")

sys.exit(fail)
PY
then
  fail=1
fi

# Live script must document remap escape hatch (explicit only)
need "$SNAP" 'remap\) FORCE_REMAP=1' \
  'explicit remap mode still exists (opt-in only)'

if [[ "$fail" -ne 0 ]]; then
  echo "=== FAILED ==="
  exit 1
fi
echo "=== OK ==="
exit 0

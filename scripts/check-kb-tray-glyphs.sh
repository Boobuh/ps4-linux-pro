#!/usr/bin/env bash
# NEVER-AGAIN: EN/UA language StatusIcon glyphs must not be FILL-normalized or
# shredded by GdkPixbuf pad tricks.
#
# Root cause 2026-12-18:
#   1) ps4-kb-tray-{en,ua}.png were in SHORTCUT_ICONS → FILL=0.82 crush
#   2) Crushed glyphs frozen into golden snapshot / boot heal
#   3) StatusIcon Pixbuf.fill+copy_area pad shredded AA letterforms further
#   → after every reboot the language switch looked "distorted"
#
# Usage: bash scripts/check-kb-tray-glyphs.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

NORM="$REPO/scripts/linux-postinstall/ps4-tray-normalize-shortcut-icons.py"
APPLET="$REPO/scripts/linux-postinstall/ps4-kb-tray-applet.py"

echo "=== check-kb-tray-glyphs ==="

# 1) Normalizer must never list language PNGs in SHORTCUT_ICONS
if [[ -f "$NORM" ]]; then
  if ! python3 - "$NORM" <<'PY'
import ast, sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
tree = ast.parse(src)
shortcut = text = None
for node in tree.body:
    if isinstance(node, ast.Assign):
        for t in node.targets:
            if isinstance(t, ast.Name) and t.id == "SHORTCUT_ICONS":
                shortcut = ast.literal_eval(node.value)
            if isinstance(t, ast.Name) and t.id == "TEXT_LANG_ICONS":
                text = ast.literal_eval(node.value)
if shortcut is None:
    print("FAIL: SHORTCUT_ICONS missing"); sys.exit(2)
if text is None:
    print("FAIL: TEXT_LANG_ICONS missing"); sys.exit(2)
overlap = set(shortcut) & set(text)
langish = {n for n in shortcut if "kb-tray" in n or n == "ps4-lang-tray.png"}
if overlap or langish:
    print(f"FAIL: language glyphs still FILL-normalized: overlap={sorted(overlap)} langish={sorted(langish)}")
    sys.exit(1)
print("OK normalizer: language glyphs excluded from SHORTCUT_ICONS")
PY
  then
    fail=1
  fi
else
  echo "FAIL: missing $NORM" >&2
  fail=1
fi

# 2) Applet must not use Pixbuf.fill + copy_area pad path (shreds AA letterforms)
if [[ -f "$APPLET" ]]; then
  # Ignore comments — only code tokens
  if grep -vE '^\s*#' "$APPLET" | grep -qE 'pb\.fills\(|\.copy_area\('; then
    echo "FAIL: $APPLET still uses Pixbuf fill/copy_area pad (shreds EN/UA)" >&2
    fail=1
  else
    echo "OK applet: no fill/copy_area pad"
  fi
  if ! grep -q 'new_from_file_at_size' "$APPLET"; then
    echo "FAIL: $APPLET should load icons via new_from_file_at_size(48)" >&2
    fail=1
  fi
  if ! grep -q '_on_size_changed' "$APPLET"; then
    echo "FAIL: $APPLET missing size-changed guard (Dock stretch)" >&2
    fail=1
  fi
else
  echo "FAIL: missing $APPLET" >&2
  fail=1
fi

# 3) Glyph PNG quality (repo assets + golden safe-default)
if ! python3 - "$REPO" <<'PY'
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    print("WARN: Pillow missing — skip PNG metrics")
    sys.exit(0)

repo = Path(sys.argv[1])
paths = [
    repo / "assets/tray/ps4-kb-tray-en.png",
    repo / "assets/tray/ps4-kb-tray-ua.png",
    repo / "scripts/linux-postinstall/assets/psxitarch-safe-default/tray-icons/ps4-kb-tray-en.png",
    repo / "scripts/linux-postinstall/assets/psxitarch-safe-default/tray-icons/ps4-kb-tray-ua.png",
]
rc = 0
for p in paths:
    if not p.is_file():
        print(f"FAIL missing {p}")
        rc = 1
        continue
    im = Image.open(p).convert("RGBA")
    if im.size != (48, 48):
        print(f"FAIL {p}: size={im.size}")
        rc = 1
        continue
    xs, ys, bright = [], [], 0
    for y in range(48):
        for x in range(48):
            r, g, b, a = im.getpixel((x, y))
            if a > 40 and r + g + b > 180:
                xs.append(x)
                ys.append(y)
                bright += 1
    if not xs:
        print(f"FAIL {p}: no bright ink")
        rc = 1
        continue
    bw = max(xs) - min(xs) + 1
    bh = max(ys) - min(ys) + 1
    aspect = bw / max(1, bh)
    bad = []
    if p.stat().st_size < 600:
        bad.append(f"bytes={p.stat().st_size}<600")
    if bh < 18:
        bad.append(f"bh={bh}<18 (FILL-crush?)")
    if bw < 24:
        bad.append(f"bw={bw}<24")
    if not (1.1 <= aspect <= 2.4):
        bad.append(f"aspect={aspect:.2f}")
    if bright < 180 or bright > 1200:
        bad.append(f"bright={bright}")
    if bad:
        print(f"FAIL {p}: {', '.join(bad)}")
        rc = 1
    else:
        print(f"OK {p.relative_to(repo)} bh={bh} aspect={aspect:.2f} bright={bright}")
sys.exit(rc)
PY
then
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL check-kb-tray-glyphs" >&2
  exit 1
fi
echo "OK — language tray glyphs guarded"
exit 0

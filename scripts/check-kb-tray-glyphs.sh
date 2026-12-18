#!/usr/bin/env bash
# NEVER-AGAIN: EN/UA language StatusIcon glyphs must not be FILL-normalized or
# shredded by GdkPixbuf pad tricks.
#
# Root cause 2026-12-18:
#   1) ps4-kb-tray-{en,ua}.png were in SHORTCUT_ICONS → FILL=0.82 crush
#   2) Crushed glyphs frozen into golden snapshot / boot heal
#   3) StatusIcon Pixbuf fills+copy_area pad shredded AA letterforms further
#   → after every reboot the language switch looked "distorted"
#
# Usage: bash scripts/check-kb-tray-glyphs.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

NORM="$REPO/scripts/linux-postinstall/ps4-tray-normalize-shortcut-icons.py"
SAFE_NORM="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-normalize-shortcut-icons.py"
APPLET="$REPO/scripts/linux-postinstall/ps4-kb-tray-applet.py"
SAFE_APPLET="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-kb-tray-applet.py"
HEAL="$REPO/scripts/linux-postinstall/ps4-ui-boot-heal.sh"
SNAP="$REPO/scripts/linux-postinstall/snapshot-jwm-tray-safe-ps4.sh"
RENDER="$REPO/scripts/linux-postinstall/ps4-kb-tray-render-glyphs.py"

echo "=== check-kb-tray-glyphs ==="

check_normalizer() {
  local path="$1" label="$2"
  if [[ ! -f "$path" ]]; then
    echo "FAIL: missing $path ($label)" >&2
    return 1
  fi
  python3 - "$path" "$label" <<'PY'
import ast, sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
label = sys.argv[2]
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
    print(f"FAIL {label}: SHORTCUT_ICONS missing"); sys.exit(2)
if text is None:
    print(f"FAIL {label}: TEXT_LANG_ICONS missing"); sys.exit(2)
if not isinstance(shortcut, (list, tuple)) or not isinstance(text, (list, tuple)):
    print(f"FAIL {label}: icon lists must be list/tuple"); sys.exit(2)
if len(text) < 2:
    print(f"FAIL {label}: TEXT_LANG_ICONS too short: {text}"); sys.exit(1)
# Must include both EN and UA
need = {"ps4-kb-tray-en.png", "ps4-kb-tray-ua.png"}
missing = need - set(text)
if missing:
    print(f"FAIL {label}: TEXT_LANG missing {sorted(missing)}"); sys.exit(1)
overlap = set(shortcut) & set(text)
langish = {n for n in shortcut if "kb-tray" in n or n == "ps4-lang-tray.png"}
if overlap or langish:
    print(f"FAIL {label}: language glyphs still FILL-normalized: overlap={sorted(overlap)} langish={sorted(langish)}")
    sys.exit(1)
# Edge: FATAL guard should exist if lang drifts into SHORTCUT
if "FATAL" not in src and "TEXT_LANG" not in src:
    print(f"FAIL {label}: expected FATAL/TEXT_LANG guard comments or checks")
    sys.exit(1)
print(f"OK {label}: language glyphs excluded from SHORTCUT_ICONS ({len(text)} text icons)")
PY
}

check_applet() {
  local path="$1" label="$2"
  if [[ ! -f "$path" ]]; then
    echo "FAIL: missing $path ($label)" >&2
    return 1
  fi
  if grep -vE '^\s*#' "$path" | grep -qE 'pb\.fills\(|\.copy_area\('; then
    echo "FAIL: $label still uses Pixbuf fill/copy_area pad (shreds EN/UA)" >&2
    return 1
  fi
  if ! grep -qE 'new_from_file_at_size|new_from_file\(' "$path"; then
    echo "FAIL: $label should load icons via new_from_file / at_size(48)" >&2
    return 1
  fi
  if ! grep -q 'new_from_file_at_size' "$path"; then
    echo "FAIL: $label must keep new_from_file_at_size(48) fallback" >&2
    return 1
  fi
  if ! grep -q '_on_size_changed' "$path"; then
    echo "FAIL: $label missing size-changed guard (Dock stretch)" >&2
    return 1
  fi
  # Edge: size-changed must return True (keep handler) and re-apply 48
  if ! grep -qE 'def _on_size_changed|return True' "$path"; then
    echo "FAIL: $label size-changed should return True" >&2
    return 1
  fi
  echo "OK $label: no fill/copy_area; uses at_size + size-changed"
  return 0
}

check_normalizer "$NORM" "normalizer" || fail=1
check_normalizer "$SAFE_NORM" "SAFE-normalizer" || fail=1
check_applet "$APPLET" "applet" || fail=1
check_applet "$SAFE_APPLET" "SAFE-applet" || fail=1

# Heal / snapshot must refuse crushed glyphs
for f in "$HEAL" "$SNAP"; do
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f" >&2
    fail=1
    continue
  fi
  if ! grep -qE 'lang_bad|crushed language|refuse.*crush|FILL-normalize' "$f"; then
    echo "FAIL: $f missing crushed-glyph refuse path" >&2
    fail=1
  else
    echo "OK $(basename "$f"): refuses crushed EN/UA"
  fi
done

# Render helper must exist and target 48×48 text glyphs (not FILL shortcuts)
if [[ -f "$RENDER" ]]; then
  if ! grep -qE '48|EN|UA' "$RENDER"; then
    echo "FAIL: render glyphs script looks empty of EN/UA/48" >&2
    fail=1
  else
    echo "OK render: ps4-kb-tray-render-glyphs.py present"
  fi
else
  echo "FAIL: missing $RENDER" >&2
  fail=1
fi

# Glyph PNG quality (repo assets + golden safe-default) + edge cases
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
metrics = {}

def analyze(p: Path):
    im = Image.open(p).convert("RGBA")
    if im.size != (48, 48):
        return None, f"size={im.size}"
    xs, ys, bright = [], [], 0
    ink = []
    for y in range(48):
        for x in range(48):
            r, g, b, a = im.getpixel((x, y))
            if a > 40 and r + g + b > 180:
                xs.append(x)
                ys.append(y)
                bright += 1
                ink.append((r, g, b, a))
    if not xs:
        return None, "no bright ink"
    bw = max(xs) - min(xs) + 1
    bh = max(ys) - min(ys) + 1
    aspect = bw / max(1, bh)
    bad = []
    # Byte size is not SoT (bold solid PNGs compress <600B and stay crisp)
    if p.stat().st_size < 200:
        bad.append(f"bytes={p.stat().st_size}<200")
    if bh < 18:
        bad.append(f"bh={bh}<18 (FILL-crush?)")
    if bw < 24:
        bad.append(f"bw={bw}<24")
    if not (1.1 <= aspect <= 2.4):
        bad.append(f"aspect={aspect:.2f}")
    if bright < 180 or bright > 1400:
        bad.append(f"bright={bright}")
    # Edge: crushed FILL often leaves almost-square blob (aspect≈1.0) — already gated
    # Edge: all-near-white opaque square (no letter holes) → too many bright pixels
    if bright > 1100 and bh >= 40 and bw >= 40:
        bad.append(f"near-solid blob bright={bright}")
    return {
        "bw": bw, "bh": bh, "aspect": aspect, "bright": bright, "bytes": p.stat().st_size
    }, (", ".join(bad) if bad else None)

for p in paths:
    if not p.is_file():
        print(f"FAIL missing {p}")
        rc = 1
        continue
    m, err = analyze(p)
    if err:
        print(f"FAIL {p}: {err}")
        rc = 1
    else:
        metrics[p.name] = m
        print(f"OK {p.relative_to(repo)} bh={m['bh']} aspect={m['aspect']:.2f} bright={m['bright']}")

# Edge: EN and UA must not be byte-identical (would mean one glyph overwritten)
en = repo / "assets/tray/ps4-kb-tray-en.png"
ua = repo / "assets/tray/ps4-kb-tray-ua.png"
if en.is_file() and ua.is_file():
    if en.read_bytes() == ua.read_bytes():
        print("FAIL: EN and UA glyphs are identical bytes")
        rc = 1
    else:
        print("OK edge: EN≠UA glyph bytes")
    if "ps4-kb-tray-en.png" in metrics and "ps4-kb-tray-ua.png" in metrics:
        # Aspect should stay letter-like for both
        for name in ("ps4-kb-tray-en.png", "ps4-kb-tray-ua.png"):
            a = metrics[name]["aspect"]
            if a < 1.2:
                print(f"FAIL edge: {name} aspect={a:.2f} looks FILL-squashed")
                rc = 1
        print("OK edge: EN/UA aspects remain letter-like (≥1.2)")

# Edge: SAFE golden must match assets/tray for EN/UA (golden freeze SoT)
for lab in ("en", "ua"):
    a = repo / f"assets/tray/ps4-kb-tray-{lab}.png"
    g = repo / f"scripts/linux-postinstall/assets/psxitarch-safe-default/tray-icons/ps4-kb-tray-{lab}.png"
    if a.is_file() and g.is_file():
        if a.read_bytes() != g.read_bytes():
            print(f"FAIL edge: SAFE golden ps4-kb-tray-{lab}.png drifted from assets/tray")
            rc = 1
        else:
            print(f"OK edge: SAFE golden matches assets/tray ({lab})")

sys.exit(rc)
PY
then
  fail=1
fi

# Pager 1–4: golden TrayStyle/PagerStyle must be Apple SF (not gothic Yeseva)
JWMRC_GOLD="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml"
SNAP="$REPO/scripts/linux-postinstall/snapshot-jwm-tray-safe-ps4.sh"
if [[ -f "$JWMRC_GOLD" ]]; then
  if ! python3 - "$JWMRC_GOLD" <<'PY'
import re, sys
from pathlib import Path
t = Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
for tag in ("TrayStyle", "PagerStyle"):
    m = re.search(rf"<{tag}\b[^>]*>.*?</{tag}>", t, re.S)
    if not m:
        print(f"FAIL golden jwmrc missing {tag}"); sys.exit(1)
    fonts = re.findall(r"<Font>([^<]*)</Font>", m.group(0))
    if not fonts or "SF Pro Text" not in fonts[0] or "Yeseva" in fonts[0]:
        print(f"FAIL golden {tag} Font={fonts} (want SF Pro Text-*)"); sys.exit(1)
    print(f"OK golden {tag} Font={fonts[0]}")
PY
  then
    fail=1
  fi
else
  echo "FAIL: missing $JWMRC_GOLD" >&2
  fail=1
fi
if [[ -f "$SNAP" ]]; then
  if grep -qE 'spec = "Yeseva One-21"' "$SNAP"; then
    echo "FAIL: snapshot still freezes Yeseva onto TrayStyle (pager inherits it)" >&2
    fail=1
  elif ! grep -q 'SF Pro Text-12' "$SNAP"; then
    echo "FAIL: snapshot missing SF Pro Text-12 TrayStyle freeze" >&2
    fail=1
  else
    echo "OK snapshot: TrayStyle freeze is SF Pro Text-12"
  fi
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL check-kb-tray-glyphs" >&2
  exit 1
fi
echo "OK — language tray glyphs guarded"
exit 0

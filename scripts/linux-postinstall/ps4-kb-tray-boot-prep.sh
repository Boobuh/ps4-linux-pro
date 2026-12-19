#!/usr/bin/env bash
# Pre-X / pre-desktop: prerender EN/UA glyphs, install golden kb-tray, normalize jwmrc
# StartupCommand (ps4-kb-tray before order-lock once). NEVER-AGAIN tray prerendered
# without language switcher on first HDMI frame.
set -eu
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U=psxita
H=/home/psxita
HDD=/ps4hdd/system/boot
DATA=/data/linux/boot
ICONDIR="$H/.icons/jwm"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
SAFE=/usr/local/share/ps4-linux-pro
SAFE_BIN="$SAFE/bin"
GOLDEN_BIN="$SCRIPT_DIR/assets/psxitarch-safe-default/bin"
[[ -d "$GOLDEN_BIN" ]] || GOLDEN_BIN="$SCRIPT_DIR/../assets/psxitarch-safe-default/bin"

log() { echo "kb-tray-boot-prep: $*"; }

glyph_bad() {
  local f=$1
  [[ -f "$f" ]] || return 0
  python3 - "$f" <<'PY' 2>/dev/null || return 0
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA")
xs, ys = [], []
bright = 0
for y in range(im.height):
    for x in range(im.width):
        r, g, b, a = im.getpixel((x, y))
        if a > 40 and r + g + b > 180:
            xs.append(x); ys.append(y); bright += 1
if not xs:
    raise SystemExit(0)
bw = max(xs) - min(xs) + 1
bh = max(ys) - min(ys) + 1
aspect = bw / max(1, bh)
bad = bh < 18 or bw < 24 or bright < 180 or aspect < 1.15 or aspect > 2.6
raise SystemExit(0 if bad else 1)
PY
}

need_prerender() {
  for lab in en ua; do
    glyph_bad "$ICONDIR/ps4-kb-tray-${lab}.png" && return 0
  done
  [[ -f "$ICONDIR/ps4-kb-tray-en.png" ]] || return 0
  return 1
}

prerender_glyphs() {
  need_prerender || { log "glyphs OK — skip render"; return 0; }
  local render=
  for r in \
    /usr/local/sbin/ps4-kb-tray-render-glyphs.py \
    "$HDD/ps4-kb-tray-render-glyphs.py" \
    "$DATA/ps4-kb-tray-render-glyphs.py" \
    "$SCRIPT_DIR/ps4-kb-tray-render-glyphs.py" \
    "$GOLDEN_BIN/ps4-kb-tray-render-glyphs.py"; do
    [[ -f "$r" ]] && render=$r && break
  done
  if [[ -z "$render" ]]; then
    log "WARN no render-glyphs script — copy golden PNGs only"
    for lab in en ua; do
      for src in \
        "$SAFE/tray-icons/ps4-kb-tray-${lab}.png" \
        "$HDD/ps4-kb-tray-${lab}.png" \
        "$DATA/ps4-kb-tray-${lab}.png"; do
        [[ -f "$src" ]] || continue
        mkdir -p "$ICONDIR" /usr/local/share/icons
        cp -f "$src" "$ICONDIR/ps4-kb-tray-${lab}.png"
        cp -f "$src" /usr/local/share/icons/ps4-kb-tray-${lab}.png
        cp -f "$src" "$HDD/ps4-kb-tray-${lab}.png" 2>/dev/null || true
        break
      done
    done
  else
    command -v python3 >/dev/null 2>&1 || { log "WARN python3 missing"; return 0; }
    mkdir -p "$ICONDIR"
    log "prerender EN/UA → $ICONDIR"
    python3 "$render" --out-dir "$ICONDIR" >/tmp/ps4-kb-tray-render.log 2>&1 || true
    for lab in en ua; do
      [[ -f "$ICONDIR/ps4-kb-tray-${lab}.png" ]] || continue
      cp -f "$ICONDIR/ps4-kb-tray-${lab}.png" /usr/local/share/icons/ 2>/dev/null || true
      cp -f "$ICONDIR/ps4-kb-tray-${lab}.png" "$HDD/ps4-kb-tray-${lab}.png" 2>/dev/null || true
      cp -f "$ICONDIR/ps4-kb-tray-${lab}.png" "$DATA/ps4-kb-tray-${lab}.png" 2>/dev/null || true
    done
  fi
  if [[ -f "$ICONDIR/ps4-kb-tray-en.png" ]]; then
    cp -f "$ICONDIR/ps4-kb-tray-en.png" "$ICONDIR/ps4-kb-tray.png" 2>/dev/null || true
    cp -f "$ICONDIR/ps4-kb-tray-en.png" "$ICONDIR/ps4-lang-tray.png" 2>/dev/null || true
  fi
  chown -R "$U:$U" "$H/.icons" 2>/dev/null || true
}

install_one() {
  local name=$1 dest=$2
  shift 2
  local src=
  for s in "$@"; do
    [[ -f "$s" ]] || continue
    src=$s
    break
  done
  [[ -n "$src" ]] || return 0
  if [[ ! -f "$dest" ]] || ! cmp -s "$src" "$dest" 2>/dev/null; then
    install -m755 "$src" "$dest"
    log "installed $dest"
  fi
  cp -f "$dest" "$HDD/$(basename "$dest")" 2>/dev/null || true
  cp -f "$dest" "$DATA/$(basename "$dest")" 2>/dev/null || true
}

install_golden_bins() {
  mkdir -p /usr/local/bin "$HDD" "$DATA" 2>/dev/null || true
  install_one ps4-kb-tray-applet.py /usr/local/bin/ps4-kb-tray-applet.py \
    "$SCRIPT_DIR/ps4-kb-tray-applet.py" \
    "$GOLDEN_BIN/ps4-kb-tray-applet.py" \
    "$HDD/ps4-kb-tray-applet.py" \
    "$DATA/ps4-kb-tray-applet.py"
  install_one ps4-kb-tray /usr/local/bin/ps4-kb-tray \
    "$SCRIPT_DIR/ps4-kb-tray.sh" \
    "$GOLDEN_BIN/ps4-kb-tray" \
    "$HDD/ps4-kb-tray" \
    "$DATA/ps4-kb-tray.sh"
  install_one ps4-kb-layout.sh /usr/local/bin/ps4-kb-layout.sh \
    "$SCRIPT_DIR/ps4-kb-layout.sh" \
    "$HDD/ps4-kb-layout.sh" \
    "$DATA/ps4-kb-layout.sh"
  install_one ps4-kb-tray-render-glyphs.py /usr/local/sbin/ps4-kb-tray-render-glyphs.py \
    "$SCRIPT_DIR/ps4-kb-tray-render-glyphs.py" \
    "$GOLDEN_BIN/ps4-kb-tray-render-glyphs.py" \
    "$HDD/ps4-kb-tray-render-glyphs.py"
}

normalize_jwmrc_startup() {
  local sot= jwm=$H/.jwmrc
  for s in \
    /usr/local/sbin/ps4-tray-jwmrc-sot.py \
    "$SCRIPT_DIR/ps4-tray-jwmrc-sot.py" \
    "$HDD/ps4-tray-jwmrc-sot.py"; do
    [[ -f "$s" ]] && sot=$s && break
  done
  [[ -f "$jwm" ]] || return 0
  [[ -n "$sot" ]] || return 0
  python3 "$sot" "$jwm" >/tmp/ps4-kb-tray-jwmrc-sot.log 2>&1 || true
  chown "$U:$U" "$jwm" 2>/dev/null || true
  log "jwmrc startup normalized (kb-tray before order-lock)"
}

log "begin"
mkdir -p "$ICONDIR" 2>/dev/null || true
install_golden_bins
prerender_glyphs
normalize_jwmrc_startup
log "done"
exit 0
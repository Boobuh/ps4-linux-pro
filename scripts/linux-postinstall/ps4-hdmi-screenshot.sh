#!/bin/bash
# Capture what the desktop session shows. Prefer Lightshot/scrot (real X11);
# fb0 is kept as a fallback but is often black on PS4 amdgpudrmfb.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo root only >&2; exit 1; }

FB=/dev/fb0
OUT=/tmp/ps4-fb.raw
PNG=/tmp/ps4-hdmi.png
X11=/tmp/ps4-x11.png
LIGHT=/tmp/lightshot-now.png

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
_USER_HELPER="/usr/local/bin/ps4-hdmi-screenshot-user.sh"
[[ -x "$_USER_HELPER" ]] || _USER_HELPER="$SCRIPT_DIR/ps4-hdmi-screenshot-user.sh"

if [[ -x "$_USER_HELPER" ]] && "$_USER_HELPER" "$LIGHT"; then
  :
elif [[ -x "$_USER_HELPER" ]]; then
  echo "ps4-hdmi-screenshot-user failed — falling back to fb0" >&2
  echo "  install: sudo /usr/local/sbin/install-hdmi-screenshot-deps-ps4.sh" >&2
else
  echo "missing ps4-hdmi-screenshot-user.sh — falling back to fb0" >&2
fi

# Always dump fb0 too (debug / plane compare)
if [[ -r "$FB" ]]; then
  VS="$(tr ',' ' ' < /sys/class/graphics/fb0/virtual_size)"
  BPP="$(cat /sys/class/graphics/fb0/bits_per_pixel)"
  read -r W H <<<"$VS"
  BYTES=$((W * H * BPP / 8))
  echo "fb0: ${W}x${H} ${BPP}bpp -> ${BYTES} bytes"
  if ! head -c "$BYTES" "$FB" >"$OUT" 2>/dev/null; then
    dd if="$FB" of="$OUT" bs="$BYTES" count=1 2>/dev/null || true
  fi
  [[ -f "$OUT" ]] && chmod a+r "$OUT" && echo "wrote $OUT ($(wc -c <"$OUT") bytes)"
fi

if [[ -f "$X11" ]]; then
  echo "OK primary capture: $X11"
else
  echo "On Mac: scp root@\$PS4:/tmp/ps4-fb.raw tmp/ && python3 tools/ps4-linux-fb-to-png.py tmp/ps4-fb.raw"
  echo "WARN: no X11 PNG — remote view may be black if only fb0 is used."
fi

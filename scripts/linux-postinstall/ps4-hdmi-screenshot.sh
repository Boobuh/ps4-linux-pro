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

AUTH=$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)
export DISPLAY=:0
[[ -n "${AUTH:-}" ]] && export XAUTHORITY="$AUTH"

capture_x11() {
  local dest="$1"
  if command -v lightshot >/dev/null 2>&1; then
    lightshot "$dest" >/dev/null
    return 0
  fi
  # ImageMagick import — reliable on psxitarch when Lightshot binary is missing.
  if command -v import >/dev/null 2>&1; then
    runuser -u psxita -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME=/home/psxita \
      timeout 20 import -window root "$dest" >/dev/null 2>&1 && return 0
  fi
  if command -v scrot >/dev/null 2>&1; then
    runuser -u psxita -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME=/home/psxita \
      scrot -z -o "$dest"
    return 0
  fi
  return 1
}

if capture_x11 "$LIGHT"; then
  cp -f "$LIGHT" "$X11"
  cp -f "$LIGHT" "$PNG"
  chmod a+r "$LIGHT" "$X11" "$PNG"
  echo "lightshot/scrot -> $LIGHT ($(wc -c <"$LIGHT") bytes)"
  echo "also $X11 $PNG"
else
  echo "lightshot/scrot unavailable — falling back to fb0" >&2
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

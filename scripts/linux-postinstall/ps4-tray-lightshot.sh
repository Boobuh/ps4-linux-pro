#!/bin/bash
# Tray Lightshot — capture what the TV shows (X11). Logs every click.
# Never touches wallpaper / pcmanfm.
set -u

LOG=/tmp/ps4-lightshot-tray.log
OUT="${LIGHTSHOT_OUT:-/tmp/lightshot-now.png}"
PIC_DIR="${HOME:-/home/psxita}/Pictures"
PIC="$PIC_DIR/Lightshot-$(date +%Y%m%d-%H%M%S).png"
ERR=/tmp/ps4-lightshot.err

export DISPLAY="${DISPLAY:-:0}"
uid="$(id -u 2>/dev/null || echo 1000)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"

if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "${HOME:-/home/psxita}/.Xauthority" /home/psxita/.Xauthority /tmp/serverauth.*; do
    [[ -e "$a" ]] || continue
    export XAUTHORITY="$a"
    break
  done
fi

{
  echo "$(date -Is 2>/dev/null || date) click uid=$(id -u) user=$(id -un) DISPLAY=$DISPLAY XAUTH=${XAUTHORITY:-}"
} >>"$LOG" 2>/dev/null || true

mkdir -p "$PIC_DIR" 2>/dev/null || true
: >"$ERR"
TMP="${OUT}.tmp.$$"
ok=0

# Prefer scrot (same as /usr/local/bin/lightshot); then ImageMagick import
if command -v scrot >/dev/null 2>&1; then
  if scrot -z -o "$TMP" 2>>"$ERR"; then
    ok=1
  fi
fi
if [[ "$ok" -ne 1 ]] && command -v import >/dev/null 2>&1; then
  if import -window root "$TMP" 2>>"$ERR"; then
    ok=1
  fi
fi
# Last resort: existing lightshot helper
if [[ "$ok" -ne 1 ]] && command -v lightshot >/dev/null 2>&1; then
  if lightshot "$TMP" >>"$ERR" 2>&1; then
    ok=1
  fi
fi

if [[ "$ok" -ne 1 || ! -s "$TMP" ]]; then
  rm -f "$TMP"
  echo "FAIL $(date -Is 2>/dev/null || date)" >>"$LOG" 2>/dev/null || true
  notify-send -u critical -t 4000 "Lightshot" "Capture failed — see $LOG" 2>/dev/null || true
  exit 1
fi

cp -f "$TMP" "$OUT"
chmod a+r "$OUT" 2>/dev/null || true
cp -f "$TMP" "$PIC" 2>/dev/null || true
chmod a+r "$PIC" 2>/dev/null || true
rm -f "$TMP"

echo "OK $OUT $PIC ($(wc -c <"$OUT" 2>/dev/null || echo 0) bytes)" >>"$LOG" 2>/dev/null || true
notify-send -t 2500 "Lightshot" "Saved $(basename "$PIC")" 2>/dev/null || true
exit 0

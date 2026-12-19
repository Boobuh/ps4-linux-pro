#!/usr/bin/env bash
# Capture full desktop to /tmp/lightshot-now.png (psxita or root). No pacman required
# if ImageMagick import / scrot / lightshot is already installed.
#
# Usage:
#   ps4-hdmi-screenshot-user.sh [dest.png]
#   DISPLAY=:0 XAUTHORITY=~/.Xauthority ps4-hdmi-screenshot-user.sh
set -euo pipefail

OUT="${1:-/tmp/lightshot-now.png}"
X11=/tmp/ps4-x11.png
PNG=/tmp/ps4-hdmi.png
LIGHT=/tmp/lightshot-now.png

[[ "$OUT" != "$LIGHT" ]] && LIGHT="$OUT"

uid=$(id -u)
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export HOME="${HOME:-/home/psxita}"

if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "$HOME/.Xauthority" /home/psxita/.Xauthority; do
    [[ -f "$a" ]] && export XAUTHORITY="$a" && break
  done
  if [[ -z "${XAUTHORITY:-}" ]]; then
    AUTH=$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)
    [[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
  fi
fi

run_x() {
  if [[ "$(id -u)" -eq 0 ]]; then
    runuser -u psxita -- env DISPLAY="$DISPLAY" ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      HOME=/home/psxita XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/1000}" "$@"
  else
    "$@"
  fi
}

capture() {
  local dest="$1"
  if command -v /usr/local/bin/ps4-tray-lightshot.sh >/dev/null 2>&1; then
    LIGHTSHOT_OUT="$dest" /usr/local/bin/ps4-tray-lightshot.sh >>/tmp/ps4-hdmi-screenshot-user.log 2>&1 \
      && [[ -s "$dest" ]] && return 0
  fi
  if command -v lightshot >/dev/null 2>&1; then
    run_x lightshot "$dest" >/dev/null 2>&1 && [[ -s "$dest" ]] && return 0
  fi
  if command -v import >/dev/null 2>&1; then
    run_x timeout 25 import -window root "$dest" >/dev/null 2>&1 && [[ -s "$dest" ]] && return 0
  fi
  if command -v scrot >/dev/null 2>&1; then
    run_x scrot -z -o "$dest" >/dev/null 2>&1 && [[ -s "$dest" ]] && return 0
  fi
  return 1
}

if ! capture "$LIGHT"; then
  echo "ps4-hdmi-screenshot-user: no capture tool (need imagemagick and/or scrot)" >&2
  echo "  run: sudo bash /usr/local/sbin/install-hdmi-screenshot-deps-ps4.sh" >&2
  exit 1
fi

cp -f "$LIGHT" "$X11" 2>/dev/null || true
cp -f "$LIGHT" "$PNG" 2>/dev/null || true
chmod a+r "$LIGHT" "$X11" "$PNG" 2>/dev/null || true
echo "OK $LIGHT ($(wc -c <"$LIGHT" | tr -d ' ') bytes)"
echo "also $X11 $PNG"
#!/bin/bash
# One-shot HDMI retrain — proven Bravia / no-signal fix (2026-12-16):
# drop to 720p, then back to 1080p. NEVER ask for a cable unplug.
# Bound to Space+Enter by ps4-hdmi-space-enter.sh. Not a loop.
# NEVER xrandr --off. NEVER debugfs force.
set -u
export DISPLAY="${DISPLAY:-:0}"
# Empty/missing Xauthority breaks clients; Xorg here often has no -auth.
if [[ -n "${XAUTHORITY:-}" && ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /home/psxita/.Xauthority /root/.Xauthority; do
    [[ -s "$a" ]] && export XAUTHORITY="$a" && break
  done
fi
# Prefer no XAUTHORITY over a zero-byte file
[[ -n "${XAUTHORITY:-}" && -s "${XAUTHORITY}" ]] || unset XAUTHORITY

XRANDR=(timeout 8 xrandr)
XRANDR_SET=(timeout 12 xrandr)

mkdir -p /var/lib/ps4-linux-pro /tmp
# Prefer durable state dir; fall back to /tmp (chmod so user+root both work)
# Root and the desktop user both run this (wake-bounce runs it as the user). A lock/ts file owned by the
# other one must never stop the bounce (2026-12-22: root-owned lock made every user bounce exit silently).
STATE_DIR=/var/lib/ps4-linux-pro
if [[ ! -w "$STATE_DIR" ]] || { [[ -e "$STATE_DIR/ps4-hdmi-mode-bounce.lock" ]] && [[ ! -w "$STATE_DIR/ps4-hdmi-mode-bounce.lock" ]]; }; then
  STATE_DIR=/tmp/ps4-hdmi-bounce-$(id -u)
  mkdir -p "$STATE_DIR"
fi
LOCK=$STATE_DIR/ps4-hdmi-mode-bounce.lock
TS=$STATE_DIR/ps4-hdmi-mode-bounce.ts
touch "$LOCK" "$TS" 2>/dev/null && chmod 666 "$LOCK" "$TS" 2>/dev/null
LOG=/tmp/ps4-hdmi-mode-bounce.log
touch "$LOG" 2>/dev/null || true
chmod a+rw "$LOG" 2>/dev/null || true

if ! exec 9>"$LOCK"; then
  exec 9>"/tmp/ps4-hdmi-mode-bounce-$(id -u).lock"
fi
flock -n 9 || { echo "bounce busy" | tee -a "$LOG"; exit 0; }

log() { echo "$(date '+%H:%M:%S') $*" | tee -a "$LOG" | logger -t ps4-hdmi-bounce; }

now=$(date +%s)
last=$(cat "$TS" 2>/dev/null || echo 0)
[[ "$last" =~ ^[0-9]+$ ]] || last=0
# Allow PS4_BOUNCE_FORCE=1 to skip rate limit (agent recovery)
if [[ "${PS4_BOUNCE_FORCE:-0}" != "1" && $((now - last)) -lt 8 ]]; then
  log "rate-limited"
  exit 0
fi
echo "$now" >"$TS" 2>/dev/null || echo "$now" >/tmp/ps4-hdmi-mode-bounce.ts

out=$("${XRANDR[@]}" 2>/dev/null | awk '/ connected/{print $1; exit}')
if [[ -z "$out" ]]; then
  # Retry once without auth env
  unset XAUTHORITY
  out=$("${XRANDR[@]}" 2>/dev/null | awk '/ connected/{print $1; exit}')
fi
if [[ -z "$out" ]]; then
  log "no connected output (xrandr hung or X dead)"
  exit 1
fi

# Prefer EDID-native 1280x720 if present, else modeline
mode720="1280x720"
if ! "${XRANDR[@]}" 2>/dev/null | grep -qE '[[:space:]]1280x720([[:space:]]|$)'; then
  mode720="1280x720_60.00"
  "${XRANDR_SET[@]}" --newmode "1280x720_60.00" 74.50 1280 1344 1472 1664 720 723 728 748 -hsync +vsync 2>/dev/null || true
  "${XRANDR_SET[@]}" --addmode "$out" "1280x720_60.00" 2>/dev/null || true
fi

log "start output=$out → ${mode720} then 1920x1080"
if ! "${XRANDR_SET[@]}" --output "$out" --mode "$mode720" --primary; then
  log "720p failed — try restore 1080p"
  "${XRANDR_SET[@]}" --output "$out" --mode 1920x1080 --rate 60 --primary 2>/dev/null || true
  exit 1
fi
sleep 2
if ! "${XRANDR_SET[@]}" --output "$out" --mode 1920x1080 --rate 60 --primary; then
  # Some EDID lists 1920x1080 without --rate
  if ! "${XRANDR_SET[@]}" --output "$out" --mode 1920x1080 --primary; then
    log "1080p restore failed"
    exit 1
  fi
fi
# Soft stay-on after bounce
timeout 3 xset -dpms s off dpms force on >/dev/null 2>&1 || true
log "done output=$out mode=1920x1080"
echo "OK — HDMI mode bounce"

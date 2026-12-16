#!/bin/bash
# One-shot HDMI retrain that restored the picture after a Bravia input switch
# on 2026-12-16: drop to 720p, then back to 1080p.
# Bound to Space+Enter by ps4-hdmi-space-enter.sh. Not a loop.
# NEVER xrandr --off. NEVER debugfs force.
set -u
export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done

exec 9>/tmp/ps4-hdmi-mode-bounce.lock
flock -n 9 || exit 0

LOG=/tmp/ps4-hdmi-mode-bounce.log
log() { echo "$(date '+%H:%M:%S') $*" | tee -a "$LOG" | logger -t ps4-hdmi-bounce; }

now=$(date +%s)
last=$(cat /tmp/ps4-hdmi-mode-bounce.ts 2>/dev/null || echo 0)
[[ "$last" =~ ^[0-9]+$ ]] || last=0
if [[ $((now - last)) -lt 8 ]]; then
  log "rate-limited"
  exit 0
fi
echo "$now" >/tmp/ps4-hdmi-mode-bounce.ts

out=$(xrandr 2>/dev/null | awk '/ connected/{print $1; exit}')
if [[ -z "$out" ]]; then
  log "no connected output"
  exit 1
fi

log "start output=$out → 720p then 1080p"
xrandr --newmode "1280x720_60.00" 74.50 1280 1344 1472 1664 720 723 728 748 -hsync +vsync 2>/dev/null || true
xrandr --addmode "$out" "1280x720_60.00" 2>/dev/null || true
if ! xrandr --output "$out" --mode "1280x720_60.00" --primary; then
  log "720p failed — restore 1080p"
  xrandr --output "$out" --mode 1920x1080 --rate 60 --primary 2>/dev/null || true
  exit 1
fi
sleep 2
if ! xrandr --output "$out" --mode 1920x1080 --rate 60 --primary; then
  log "1080p restore failed"
  exit 1
fi
log "done output=$out mode=1920x1080"
echo "OK — HDMI mode bounce"

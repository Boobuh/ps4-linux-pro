#!/usr/bin/env bash
# Quick watch-only preview: ffmpeg x11grab on PS4 → ffplay on Mac over SSH.
# Heavier than x11vnc; good as a fallback check.
# Usage: bash scripts/macos-ps4-ffmpeg-preview.sh [--host 10.0.1.7] [--secs 8]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
HOST="${PS4_HOST:-10.0.1.7}"
SECS=8
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
USER="${PS4_SSH_USER:-psxita}"
OUT="${REPO}/tmp/ps4-ffmpeg-preview.mp4"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST=$2; shift 2 ;;
    --secs) SECS=$2; shift 2 ;;
    *) echo "Unknown: $1" >&2; exit 2 ;;
  esac
done

SSH=(ssh -i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o ConnectTimeout=12)
mkdir -p "$REPO/tmp"

echo "=== ${SECS}s x11grab on $HOST → $OUT ==="
# Scale down + low fps to spare Jaguar
"${SSH[@]}" "$USER@$HOST" \
  "DISPLAY=:0 XAUTHORITY=/home/psxita/.Xauthority ffmpeg -y -loglevel error \
    -f x11grab -video_size 1920x1080 -framerate 5 -i :0.0 \
    -t $SECS -vf scale=960:-2 -c:v libx264 -preset ultrafast -crf 28 -an \
    /tmp/ps4-ffmpeg-preview.mp4" \
  || { echo "FAIL ffmpeg on console" >&2; exit 1; }

scp -q -i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no \
  "$USER@$HOST:/tmp/ps4-ffmpeg-preview.mp4" "$OUT"
ls -la "$OUT"
echo "OK wrote $OUT — open with QuickTime / ffplay"
open "$OUT" 2>/dev/null || true

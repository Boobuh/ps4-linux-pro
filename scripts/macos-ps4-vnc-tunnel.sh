#!/usr/bin/env bash
# Mac: SSH tunnel to PS4 x11vnc, then open Screen Sharing.
# Usage:
#   bash scripts/macos-ps4-vnc-tunnel.sh [--host 10.0.1.7] [--port 5900] [--no-open]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
HOST="${PS4_HOST:-10.0.1.7}"
PORT=5900
OPEN=1
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
USER="${PS4_SSH_USER:-psxita}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST=$2; shift 2 ;;
    --port) PORT=$2; shift 2 ;;
    --no-open) OPEN=0; shift ;;
    -h|--help)
      echo "Usage: $0 [--host IP] [--port 5900] [--no-open]"
      exit 0
      ;;
    *) echo "Unknown: $1" >&2; exit 2 ;;
  esac
done

SSH=(ssh -i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o ConnectTimeout=12)

echo "=== ensure x11vnc on $HOST ==="
# Push + start server script
scp -q -i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no \
  "$REPO/scripts/linux-postinstall/ps4-x11vnc-stream.sh" \
  "$USER@$HOST:/tmp/ps4-x11vnc-stream.sh"
"${SSH[@]}" "$USER@$HOST" 'sudo install -m755 /tmp/ps4-x11vnc-stream.sh /usr/local/sbin/ps4-x11vnc-stream.sh && sudo /usr/local/sbin/ps4-x11vnc-stream.sh start'

# Kill any stale local forward on this port
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "local :$PORT already listening — reusing"
else
  echo "=== SSH -L $PORT:127.0.0.1:$PORT ==="
  "${SSH[@]}" -f -N -L "$PORT:127.0.0.1:$PORT" "$USER@$HOST"
  sleep 1
fi

if ! nc -z 127.0.0.1 "$PORT" 2>/dev/null; then
  echo "FAIL: localhost:$PORT not open after tunnel" >&2
  exit 1
fi
echo "OK tunnel localhost:$PORT → $HOST:127.0.0.1:$PORT"

if ((OPEN)); then
  echo "Opening Screen Sharing → vnc://127.0.0.1:$PORT"
  open "vnc://127.0.0.1:$PORT" || true
fi

echo "Stop later: ssh $USER@$HOST 'sudo ps4-x11vnc-stream.sh stop'"
echo "           pkill -f 'ssh.*-L $PORT:127.0.0.1:$PORT'  # local tunnel"

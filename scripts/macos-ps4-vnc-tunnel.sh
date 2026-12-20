#!/usr/bin/env bash
# Mac: watch/control the PS4 Arch desktop (:0) in macOS Screen Sharing through an SSH tunnel.
#
#   bash scripts/macos-ps4-vnc-tunnel.sh             # ensure x11vnc, open tunnel, open Screen Sharing
#   bash scripts/macos-ps4-vnc-tunnel.sh --status
#   bash scripts/macos-ps4-vnc-tunnel.sh --stop      # close the local tunnel (x11vnc keeps running)
#   options: --host 10.0.1.7  --local-port 5900  --no-open
#
# Screen Sharing → vnc://127.0.0.1:<local-port>, password: ps4linux (PS4_VNC_PASSWORD on the unit).
# "Не вдалося з'єднатися з 127.0.0.1" = no tunnel listening locally → run this script.
# The tunnel is an ssh ControlMaster (socket in ~/.ssh), so --stop never needs `pkill -f`.
set -euo pipefail
HOST="${PS4_HOST:-10.0.1.7}"
USER_="${PS4_SSH_USER:-psxita}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
LPORT="${PS4_VNC_LOCAL_PORT:-5900}"
RPORT=5900
OPEN=1
MODE=up

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST=$2; shift 2 ;;
    --local-port | --port) LPORT=$2; shift 2 ;;
    --no-open) OPEN=0; shift ;;
    --stop) MODE=stop; shift ;;
    --status) MODE=status; shift ;;
    -h | --help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "Unknown: $1" >&2; exit 2 ;;
  esac
done

CTL="$HOME/.ssh/ps4-vnc-$USER_@$HOST.ctl"
SSH_OPTS=(-i "$KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15
  -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=15 -o ServerAliveCountMax=3)
# shellcheck disable=SC2029
rsh() { ssh "${SSH_OPTS[@]}" "$USER_@$HOST" "$@"; }
tunnel_up() { ssh -S "$CTL" -O check "$USER_@$HOST" >/dev/null 2>&1; }
port_busy() { nc -z -G 1 127.0.0.1 "$1" >/dev/null 2>&1; }
tunnel_port() { cat "$CTL.port" 2>/dev/null || echo "$LPORT"; }

# Read the RFB greeting ("RFB 003.008\n") through the local port — proves the whole path works.
rfb_ok() {
  local banner=""
  exec 3<>"/dev/tcp/127.0.0.1/$1" 2>/dev/null || return 1
  IFS= read -r -t 6 banner <&3 || true
  exec 3>&- 3<&-
  [[ "$banner" == RFB* ]]
}

case "$MODE" in
  stop)
    if tunnel_up; then
      ssh -S "$CTL" -O exit "$USER_@$HOST" 2>/dev/null || true
      echo "tunnel closed"
    else
      echo "no tunnel running"
    fi
    rm -f "$CTL.port"
    exit 0
    ;;
  status)
    if tunnel_up; then
      p=$(tunnel_port)
      rfb_ok "$p" && echo "UP  vnc://127.0.0.1:$p → $HOST:$RPORT (RFB ok)" ||
        echo "tunnel up on :$p but no RFB greeting (x11vnc down on PS4?)"
    else
      echo "DOWN (no tunnel). Direct LAN also works: vnc://$HOST:$RPORT"
    fi
    exit 0
    ;;
esac

echo "=== x11vnc on $HOST ==="
rsh 'bash -s' <<'REMOTE'
set -e
listening() { ss -ltn 2>/dev/null | grep -qE "[:.]5900[[:space:]]"; }
if listening; then echo "x11vnc already listening on 5900"; exit 0; fi
if systemctl cat ps4-x11vnc.service >/dev/null 2>&1; then
  echo "restarting ps4-x11vnc.service"
  sudo -n systemctl restart ps4-x11vnc.service
elif [ -x /usr/local/sbin/ps4-x11vnc-stream.sh ]; then
  sudo -n /usr/local/sbin/ps4-x11vnc-stream.sh start
else
  echo "MISSING: install with scripts/linux-postinstall/enable-x11vnc-ps4.sh" >&2; exit 3
fi
for _ in $(seq 1 20); do listening && { echo "x11vnc up"; exit 0; }; sleep 0.5; done
echo "x11vnc did not start — see /tmp/ps4-x11vnc.log on the PS4" >&2; exit 4
REMOTE

if tunnel_up; then
  LPORT=$(tunnel_port)
  echo "reusing tunnel on :$LPORT"
else
  # Mac Screen Sharing (System Settings → Sharing) owns local 5900 when enabled; pick the next free.
  while port_busy "$LPORT"; do LPORT=$((LPORT + 1)); done
  echo "=== ssh tunnel 127.0.0.1:$LPORT → $HOST:127.0.0.1:$RPORT ==="
  ssh "${SSH_OPTS[@]}" -f -N -M -S "$CTL" -o ExitOnForwardFailure=yes \
    -L "127.0.0.1:$LPORT:127.0.0.1:$RPORT" "$USER_@$HOST"
  echo "$LPORT" >"$CTL.port"
fi

if ! rfb_ok "$LPORT"; then
  echo "FAIL: 127.0.0.1:$LPORT gives no VNC greeting" >&2
  exit 1
fi
echo "OK vnc://127.0.0.1:$LPORT  (password: ps4linux)"

if ((OPEN)); then
  open "vnc://127.0.0.1:$LPORT" || true
fi
echo "Stop: bash scripts/macos-ps4-vnc-tunnel.sh --stop"

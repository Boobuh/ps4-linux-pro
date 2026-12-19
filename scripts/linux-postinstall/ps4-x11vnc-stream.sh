#!/usr/bin/env bash
# Share PS4 X11 desktop (:0) via x11vnc for macOS Screen Sharing.
# Usage: ps4-x11vnc-stream.sh start|stop|status|foreground
#
# Default: listen on all interfaces :5900 (password required) so Mac can open
#   vnc://<ps4-ip>:5900
# Set PS4_VNC_LOCALHOST=1 for 127.0.0.1-only (use SSH -L tunnel).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${PS4_VNC_USER:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
export DISPLAY="${DISPLAY:-:0}"
export XAUTHORITY="${XAUTHORITY:-$H/.Xauthority}"
PIDFILE=/run/ps4-x11vnc.pid
LOG=/tmp/ps4-x11vnc.log
PORT="${PS4_VNC_PORT:-5900}"
PASSFILE=/ps4hdd/system/boot/ps4-x11vnc.pass
PASS_PLAIN="${PS4_VNC_PASSWORD:-ps4linux}"
LOCALHOST="${PS4_VNC_LOCALHOST:-0}"

cmd="${1:-status}"

have_x11vnc() { command -v x11vnc >/dev/null 2>&1; }

ensure_passfile() {
  if [[ ! -f "$PASSFILE" ]]; then
    [ -e "$(dirname "$PASSFILE")" ] || mkdir -p "$(dirname "$PASSFILE")" 2>/dev/null || true
    x11vnc -storepasswd "$PASS_PLAIN" "$PASSFILE" >/dev/null 2>&1 \
      || { echo "FAIL: could not write $PASSFILE" >&2; exit 1; }
    chmod 600 "$PASSFILE" 2>/dev/null || true
  fi
}

build_args() {
  X11VNC_ARGS=(
    -display "$DISPLAY"
    -auth "$XAUTHORITY"
    -rfbport "$PORT"
    -forever
    -shared
    -rfbauth "$PASSFILE"
    -ncache 0
    -threads
    # Baikal X :0 rejects MIT-SHM attach (BadAccess) — x11vnc then exits.
    -noshm
    -o "$LOG"
  )
  if [[ "$LOCALHOST" == "1" || "$LOCALHOST" == "true" ]]; then
    X11VNC_ARGS+=(-localhost)
  fi
}

wait_for_x() {
  local i
  for i in $(seq 1 90); do
    [[ -S /tmp/.X11-unix/X0 ]] && return 0
    sleep 2
  done
  echo "FAIL: X :0 socket missing" >&2
  return 1
}

start_x11vnc() {
  if ! have_x11vnc; then
    echo "FAIL: x11vnc not installed (pacman -S x11vnc)" >&2
    exit 1
  fi
  if [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "already running pid=$(cat "$PIDFILE")"
    echo "VNC password: $PASS_PLAIN"
    exit 0
  fi
  wait_for_x || exit 1
  ensure_passfile
  build_args
  nohup x11vnc "${X11VNC_ARGS[@]}" >/dev/null 2>&1 &
  echo $! >"$PIDFILE"
  sleep 1
  if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    bind="0.0.0.0:$PORT"
    [[ "$LOCALHOST" == "1" || "$LOCALHOST" == "true" ]] && bind="127.0.0.1:$PORT"
    echo "OK x11vnc pid=$(cat "$PIDFILE") $bind  log=$LOG"
    echo "VNC password: $PASS_PLAIN"
  else
    echo "FAIL: x11vnc exited — see $LOG" >&2
    tail -30 "$LOG" 2>/dev/null || true
    rm -f "$PIDFILE"
    exit 1
  fi
}

# systemd Type=simple: run in foreground (do not daemonize)
foreground_x11vnc() {
  if ! have_x11vnc; then
    echo "FAIL: x11vnc not installed" >&2
    exit 1
  fi
  wait_for_x || exit 1
  ensure_passfile
  build_args
  rm -f "$PIDFILE"
  echo $$ >"$PIDFILE"
  exec x11vnc "${X11VNC_ARGS[@]}"
}

stop_x11vnc() {
  if [[ -f "$PIDFILE" ]]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true
    rm -f "$PIDFILE"
  fi
  pkill -x x11vnc 2>/dev/null || true
  echo "stopped"
}

status_x11vnc() {
  if [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "running pid=$(cat "$PIDFILE") port=$PORT localhost=$LOCALHOST"
    ss -ltnp 2>/dev/null | grep ":$PORT" || netstat -ltnp 2>/dev/null | grep ":$PORT" || true
  else
    echo "stopped"
    pgrep -a x11vnc || true
  fi
  have_x11vnc && echo "x11vnc: $(command -v x11vnc)" || echo "x11vnc: MISSING"
  echo "VNC password: $PASS_PLAIN"
}

case "$cmd" in
  start) start_x11vnc ;;
  stop) stop_x11vnc ;;
  status) status_x11vnc ;;
  foreground) foreground_x11vnc ;;
  *)
    echo "Usage: $0 start|stop|status|foreground" >&2
    exit 2
    ;;
esac

#!/usr/bin/env bash
# Mac-side: pull a PS4 Lightshot every N seconds (default 300 = 5 min) so you can
# check HDMI / Battle.net download progress without babysitting SSH.
#
# Usage:
#   bash scripts/watch-ps4-lightshot.sh
#   bash scripts/watch-ps4-lightshot.sh --interval 5m
#   bash scripts/watch-ps4-lightshot.sh --host 10.0.1.7
#   PS4_SSH_HOST=psxita@10.0.1.11 bash scripts/watch-ps4-lightshot.sh
#
# Shots: tmp/lightshot-watch/YYYYMMDD-HHMMSS.png
# Latest also → tmp/ps4-hdmi-screenshot.png
# Log line includes Battle.net proc count + WoW install size / rate when present.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || \
  export PATH="$ROOT/tools/bin:$HOME/.local/bin:$PATH"

KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
USER_HOST="${PS4_SSH_HOST:-psxita@10.0.1.7}"
INTERVAL_SEC="${PS4_LIGHTSHOT_INTERVAL:-300}"
OUT_DIR="${PS4_LIGHTSHOT_DIR:-$ROOT/tmp/lightshot-watch}"
LATEST="$ROOT/tmp/ps4-hdmi-screenshot.png"
WOW_DIR_REMOTE='Games/battlenet/drive_c/Program Files (x86)/World of Warcraft'

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i|--interval)
      INTERVAL_SEC="${2:?}"
      shift 2
      ;;
    --host)
      h="${2:?}"
      if [[ "$h" == *@* ]]; then USER_HOST="$h"; else USER_HOST="psxita@$h"; fi
      shift 2
      ;;
    -h|--help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      echo "unknown arg: $1" >&2
      exit 2
      ;;
  esac
done

if [[ "$INTERVAL_SEC" =~ ^([0-9]+)m$ ]]; then
  INTERVAL_SEC=$((BASH_REMATCH[1] * 60))
elif [[ "$INTERVAL_SEC" =~ ^([0-9]+)s$ ]]; then
  INTERVAL_SEC="${BASH_REMATCH[1]}"
fi

mkdir -p "$OUT_DIR"
ssh_opts=(-o ConnectTimeout=15 -o BatchMode=yes -o StrictHostKeyChecking=accept-new)
[[ -f "$KEY" ]] && ssh_opts+=(-i "$KEY")

pull_shot() {
  local dest="$1"
  # Prefer X11 import as psxita (real HDMI desktop; fb0 often black)
  if ssh "${ssh_opts[@]}" "$USER_HOST" bash -s <<'REMOTE'
set -euo pipefail
export DISPLAY=:0
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
export HOME="${HOME:-/home/psxita}"
# Prefer Lightshot helper if present, else ImageMagick import / scrot
if command -v lightshot >/dev/null 2>&1; then
  lightshot /tmp/lightshot-watch-now.png >/dev/null 2>&1 || true
fi
if [[ ! -s /tmp/lightshot-watch-now.png ]]; then
  if command -v import >/dev/null 2>&1; then
    import -window root /tmp/lightshot-watch-now.png
  elif command -v scrot >/dev/null 2>&1; then
    scrot -z -o /tmp/lightshot-watch-now.png
  else
    exit 1
  fi
fi
cp -f /tmp/lightshot-watch-now.png /tmp/lightshot-now.png
chmod a+r /tmp/lightshot-watch-now.png /tmp/lightshot-now.png
REMOTE
  then
    scp "${ssh_opts[@]}" "$USER_HOST:/tmp/lightshot-watch-now.png" "$dest"
    return 0
  fi
  return 1
}

echo "Lightshot watch → $USER_HOST every ${INTERVAL_SEC}s ($(awk -v s="$INTERVAL_SEC" 'BEGIN{printf "%.1f min", s/60}'))"
echo "  dir:    $OUT_DIR"
echo "  latest: $LATEST"
echo "Ctrl-C to stop"
echo

prev_wow=""
while true; do
  ts=$(date +%Y%m%d-%H%M%S)
  dest="$OUT_DIR/${ts}.png"
  err="$OUT_DIR/${ts}.err"
  status="ok"
  wow_line=""

  if ! pull_shot "$dest" 2>"$err"; then
    status="FAIL"
    bytes=0
    rm -f "$dest"
  else
    bytes=$(wc -c <"$dest" | tr -d ' ')
    cp -f "$dest" "$LATEST"
    # drop empty err files
    [[ -s "$err" ]] || rm -f "$err"
  fi

  wow_bytes=$(ssh "${ssh_opts[@]}" "$USER_HOST" \
    "du -sb \"\$HOME/$WOW_DIR_REMOTE\" 2>/dev/null | awk '{print \$1}'" 2>/dev/null || true)
  if [[ -n "${wow_bytes:-}" && "$wow_bytes" =~ ^[0-9]+$ ]]; then
    wow_gib=$(awk -v b="$wow_bytes" 'BEGIN{printf "%.2f", b/1024/1024/1024}')
    if [[ -n "$prev_wow" && "$prev_wow" =~ ^[0-9]+$ ]]; then
      delta=$((wow_bytes - prev_wow))
      rate=$(awk -v d="$delta" -v t="$INTERVAL_SEC" 'BEGIN{if(t>0) printf "%.2f", d/t/1024/1024; else print "0"}')
      wow_line=" wow=${wow_gib}GiB Δ=${delta}B (~${rate}MB/s avg)"
    else
      wow_line=" wow=${wow_gib}GiB"
    fi
    prev_wow="$wow_bytes"
  fi

  bn=$(ssh "${ssh_opts[@]}" "$USER_HOST" 'pgrep -c -f "Battle.net.exe" 2>/dev/null || echo 0' 2>/dev/null || echo "?")

  printf '%s  %s  %s  bytes=%s  bn=%s%s\n' \
    "$(date '+%Y-%m-%d %H:%M:%S')" "$status" "$(basename "${dest:-none}")" \
    "$bytes" "$bn" "$wow_line"

  sleep "$INTERVAL_SEC"
done

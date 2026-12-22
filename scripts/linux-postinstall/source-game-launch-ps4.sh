#!/usr/bin/env bash
# Launch a Valve Source (2024+ "x64") game on PS4 Linux — proven with Half-Life 2: Deathmatch 2026-12-22.
#
# Why not Steam's Play button: Steam wraps these games in the "sniper" pressure-vessel container,
# which does not get the PS4 GPU driver → software rendering (llvmpipe) → segfault after ~2 min.
# The 2024 Source update also renders through DXVK/Vulkan by default; stock Vulkan hangs this GPU.
# Fix: run the game binary directly on the host (all libs resolve; game needs GLIBC 2.29, host 2.33)
# with `-gl` (ToGL → host radeonsi OpenGL, the same driver the desktop uses). Steam must be running
# for SteamAPI login; we start it silently if needed.
#
# Usage: source-game-launch-ps4.sh [appid] [game-folder] [mod-dir] [extra game args…]
#   default: 320 "Half-Life 2 Deathmatch" hl2mp
set -uo pipefail

APPID="${1:-320}"
FOLDER="${2:-Half-Life 2 Deathmatch}"
MOD="${3:-hl2mp}"
shift $(( $# >= 3 ? 3 : $# ))

export DISPLAY="${DISPLAY:-:0}"
LOG="/tmp/source-game-${APPID}.log"
STEAMROOT="${STEAMROOT:-$HOME/.local/share/Steam}"
G="$STEAMROOT/steamapps/common/$FOLDER"
EXE="$G/${MOD}_linux64"

exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') source-game-launch appid=$APPID mod=$MOD ==="

[[ -x "$EXE" ]] || { echo "FAIL: missing $EXE (install the game in Steam first)"; exit 1; }

# Already running → raise it instead of a second copy.
if pgrep -x "${MOD}_linux64" >/dev/null; then
  echo "already running"
  w=$(xdotool search --name "Half-Life|Counter-Strike|Team Fortress|Source" 2>/dev/null | tail -1)
  [[ -n "$w" ]] && xdotool windowactivate "$w" 2>/dev/null
  exit 0
fi

# Steam client must be up (SteamAPI). -silent = no main window.
if ! pgrep -x steam >/dev/null; then
  echo "starting Steam (silent)"
  setsid steam -silent >/tmp/steam-silent.log 2>&1 </dev/null &
fi
for _ in $(seq 1 90); do
  # steamwebhelper appears once the client is logged in and IPC is ready.
  pgrep -x steamwebhelper >/dev/null && break
  sleep 2
done
pgrep -x steamwebhelper >/dev/null || echo "WARN: Steam not ready after 180 s — trying anyway"
sleep 5

cd "$G" || exit 1
export LD_LIBRARY_PATH="$G/bin/linux64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export SteamAppId="$APPID" SteamGameId="$APPID"
ulimit -n 2048
echo "exec $EXE -game $MOD -steam -gl -novid $*"
exec "$EXE" -game "$MOD" -steam -gl -novid "$@"

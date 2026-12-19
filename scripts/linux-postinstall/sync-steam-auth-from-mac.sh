#!/usr/bin/env bash
# Copy macOS Steam login state → Linux ~/.local/share/Steam (same Steam account).
# Preserves Linux config.vdf (GPU/shader cache); copies loginusers.vdf + userdata config.
#
# Usage: bash scripts/linux-postinstall/sync-steam-auth-from-mac.sh [ssh_host]
#   STEAM_MAC_DIR=…  STEAM_ACCOUNT_ID=96614320  # override
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || true

HOST="${1:-10.0.1.7}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=20 -o BatchMode=yes)
SCP=(scp -i "$KEY" -o StrictHostKeyChecking=no)

MAC_STEAM="${STEAM_MAC_DIR:-$HOME/Library/Application Support/Steam}"
[[ -d "$MAC_STEAM" ]] || { echo "Missing Mac Steam: $MAC_STEAM" >&2; exit 1; }
[[ -f "$MAC_STEAM/config/loginusers.vdf" ]] || { echo "No Mac loginusers.vdf — sign in to Steam on Mac first" >&2; exit 1; }

ACCT="${STEAM_ACCOUNT_ID:-}"
if [[ -z "$ACCT" ]]; then
  ACCT="$(python3 - <<'PY' "$MAC_STEAM/config/loginusers.vdf"
import re, sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
m = re.search(r'"(\d{17})"', text)
if not m:
    raise SystemExit("no SteamID64 in loginusers.vdf")
sid64 = int(m.group(1))
print(sid64 - 76561197960265728)
PY
)"
fi

UD="$MAC_STEAM/userdata/$ACCT"
[[ -d "$UD/config" ]] || { echo "Missing Mac userdata/$ACCT/config — open Steam on Mac once" >&2; exit 1; }

STAGE="$ROOT/tmp/steam-auth-sync"
rm -rf "$STAGE"
mkdir -p "$STAGE/steam/config" "$STAGE/steam/userdata/$ACCT"
cp -f "$MAC_STEAM/config/loginusers.vdf" "$STAGE/steam/config/"
cp -a "$UD/config/." "$STAGE/steam/userdata/$ACCT/config/"
# Legacy Steam Guard machine files (often absent on newer clients)
shopt -s nullglob
for f in "$MAC_STEAM"/ssfn*; do
  cp -f "$f" "$STAGE/steam/"
done
shopt -u nullglob

TAR="$ROOT/tmp/steam-auth-sync.tgz"
tar -C "$STAGE" -czf "$TAR" steam

echo "=== push Steam auth (account $ACCT) → psxita@$HOST — quitting Steam ==="
"${SSH[@]}" psxita@"$HOST" 'steam -shutdown 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x steam >/dev/null || break
    sleep 1
  done
  pkill -x steam 2>/dev/null || true
  sleep 1'

STEAM_ROOT=/home/psxita/.local/share/Steam
"${SSH[@]}" psxita@"$HOST" "mkdir -p '$STEAM_ROOT/config' '$STEAM_ROOT/userdata/$ACCT/config' /tmp/steam-auth-sync"
"${SCP[@]}" "$TAR" psxita@"$HOST":/tmp/steam-auth-sync/bundle.tgz
"${SSH[@]}" psxita@"$HOST" "set -e
STEAM='$STEAM_ROOT'
ACCT='$ACCT'
tar -xzf /tmp/steam-auth-sync/bundle.tgz -C /tmp/steam-auth-sync
cp -f /tmp/steam-auth-sync/steam/config/loginusers.vdf \"\$STEAM/config/loginusers.vdf\"
mkdir -p \"\$STEAM/userdata/\$ACCT/config\"
cp -a /tmp/steam-auth-sync/steam/userdata/\$ACCT/config/. \"\$STEAM/userdata/\$ACCT/config/\"
for f in /tmp/steam-auth-sync/steam/ssfn*; do
  [[ -e \"\$f\" ]] || continue
  cp -f \"\$f\" \"\$STEAM/\"
done
chown -R psxita:psxita \"\$STEAM/config/loginusers.vdf\" \"\$STEAM/userdata/\$ACCT\" \"\$STEAM\"/ssfn* 2>/dev/null || true
test -f \"\$STEAM/config/loginusers.vdf\"
test -f \"\$STEAM/userdata/\$ACCT/config/localconfig.vdf\"
grep -q AccountName \"\$STEAM/config/loginusers.vdf\"
wc -c \"\$STEAM/userdata/\$ACCT/config/localconfig.vdf\"
echo STEAM_AUTH_OK"

echo "done — launch Steam from Desktop/Start (AutoLogin from Mac loginusers.vdf)"
#!/usr/bin/env bash
# Copy macOS Spotify login state → Linux Flatpak config (com.spotify.Client).
# Uses the same prefs/Users layout as the native desktop client (not spotify-web Chromium).
#
# Usage: bash scripts/linux-postinstall/sync-spotify-auth-from-mac.sh [ssh_host]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || true

HOST="${1:-10.0.1.7}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=20 -o BatchMode=yes)
SCP=(scp -i "$KEY" -o StrictHostKeyChecking=no)

MAC_SPOTIFY="${SPOTIFY_MAC_DIR:-$HOME/Library/Application Support/Spotify}"
[[ -d "$MAC_SPOTIFY" ]] || { echo "Missing Mac Spotify: $MAC_SPOTIFY" >&2; exit 1; }

STAGE="$ROOT/tmp/spotify-auth-sync"
rm -rf "$STAGE"
mkdir -p "$STAGE/spotify/Users"
cp -f "$MAC_SPOTIFY/prefs" "$STAGE/spotify/"
[[ -f "$MAC_SPOTIFY/ad-device-state" ]] && cp -f "$MAC_SPOTIFY/ad-device-state" "$STAGE/spotify/" || true
cp -a "$MAC_SPOTIFY/Users/." "$STAGE/spotify/Users/"
# Skip PersistentCache — large; auth lives in prefs + *-user/

TAR="$ROOT/tmp/spotify-auth-sync.tgz"
tar -C "$STAGE" -czf "$TAR" spotify

echo "=== push Spotify auth → psxita@$HOST (quit Spotify first) ==="
"${SSH[@]}" psxita@"$HOST" 'flatpak kill --user com.spotify.Client 2>/dev/null || true; sleep 1'
DEST_CFG='/home/psxita/.var/app/com.spotify.Client/config/spotify'
"${SSH[@]}" psxita@"$HOST" "mkdir -p '$DEST_CFG' /tmp/spotify-auth-sync"
"${SCP[@]}" "$TAR" psxita@"$HOST":/tmp/spotify-auth-sync/bundle.tgz
"${SSH[@]}" psxita@"$HOST" "set -e
BASE=/home/psxita/.var/app/com.spotify.Client/config
DEST='$DEST_CFG'
rm -rf \"\$DEST\"
mkdir -p \"\$BASE\"
tar -xzf /tmp/spotify-auth-sync/bundle.tgz -C \"\$BASE\"
chown -R psxita:psxita /home/psxita/.var/app/com.spotify.Client
test -f \"\$DEST/prefs\"
wc -c \"\$DEST/prefs\"
ls \"\$DEST/Users\" | head -3
echo SPOTIFY_AUTH_OK"

echo "done — launch: spotify  (or Desktop → Spotify)"
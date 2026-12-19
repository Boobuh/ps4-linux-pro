#!/usr/bin/env bash
# Push Cursor User settings, keybindings, and snippets from this Mac to PS4 (psxita).
# Does NOT touch state.vscdb auth — pair with sync-cursor-auth-from-mac.sh.
#
# Usage:
#   bash scripts/linux-postinstall/sync-cursor-settings-from-mac.sh [ssh_host]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || export PATH="$ROOT/tools/bin:$HOME/.local/bin:$PATH"

HOST="${1:-10.0.1.7}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=15 -o BatchMode=yes)
SCP=(scp -i "$KEY" -o StrictHostKeyChecking=no)

MAC_USER="${CURSOR_MAC_USER_DIR:-$HOME/Library/Application Support/Cursor/User}"
STAGE="$ROOT/tmp/cursor-sync-psxita/User"
mkdir -p "$STAGE"

for f in settings.json keybindings.json; do
  [[ -f "$MAC_USER/$f" ]] || { echo "Missing Mac $MAC_USER/$f" >&2; exit 1; }
  cp -f "$MAC_USER/$f" "$STAGE/"
done
if [[ -d "$MAC_USER/snippets" ]]; then
  mkdir -p "$STAGE/snippets"
  rsync -a "$MAC_USER/snippets/" "$STAGE/snippets/"
fi

TAR="$ROOT/tmp/cursor-user-sync.tgz"
tar -C "$ROOT/tmp/cursor-sync-psxita" -czf "$TAR" User

echo "=== push Cursor User bundle → psxita@$HOST ==="
# [m]ount_Cursor — pgrep/grep trick so the matcher does not match its own argv.
"${SSH[@]}" psxita@"$HOST" 'for pid in $(pgrep -u "$(id -u)" -f "[m]ount_Cursor" 2>/dev/null); do kill "$pid" 2>/dev/null || true; done; mkdir -p /tmp/ps4-cursor-user'
"${SCP[@]}" "$TAR" psxita@"$HOST":/tmp/ps4-cursor-user/bundle.tgz
"${SSH[@]}" psxita@"$HOST" 'set -e
DEST=/home/psxita/.config/Cursor
mkdir -p "$DEST"
tar -xzf /tmp/ps4-cursor-user/bundle.tgz -C "$DEST"
chown -R psxita:psxita "$DEST/User"
chmod 600 "$DEST/User/settings.json" "$DEST/User/keybindings.json" 2>/dev/null || true
wc -c "$DEST/User/settings.json" "$DEST/User/keybindings.json"
grep -E "colorTheme|workbench" "$DEST/User/settings.json" | head -3 || true
echo USER_SYNCED'

echo "done"
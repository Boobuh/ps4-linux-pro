#!/usr/bin/env bash
# Copy Cursor login (cursorAuth/*) from this Mac's Cursor to PS4 Arch (psxita).
# Does not copy the multi-GB state.vscdb — only auth ItemTable rows + machineid/storage.json.
#
# Usage:
#   bash scripts/linux-postinstall/sync-cursor-auth-from-mac.sh [ssh_host]
#   CURSOR_MAC_GLOBAL="…/User/globalStorage" …  # override Mac profile dir
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/scripts/lib/repo-path.sh" 2>/dev/null || export PATH="$ROOT/tools/bin:$HOME/.local/bin:$PATH"

HOST="${1:-10.0.1.7}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
SSH=(ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=15 -o BatchMode=yes)
SCP=(scp -i "$KEY" -o StrictHostKeyChecking=no)

MAC_GLOBAL="${CURSOR_MAC_GLOBAL:-$HOME/Library/Application Support/Cursor/User/globalStorage}"
MANIFEST="$ROOT/tmp/cursor-auth-export.json"
PY="$ROOT/tools/ps4-linux-cursor-export-auth.py"

chmod +x "$PY"
python3 "$PY" export --mac-global "$MAC_GLOBAL" -o "$MANIFEST"

echo "=== push auth manifest → psxita@$HOST (stop Cursor first if running) ==="
"${SSH[@]}" psxita@"$HOST" 'for pid in $(pgrep -u "$(id -u)" -f "[m]ount_Cursor" 2>/dev/null); do kill "$pid" 2>/dev/null || true; done; sleep 1; mkdir -p /tmp/ps4-cursor-auth'
"${SCP[@]}" "$MANIFEST" psxita@"$HOST":/tmp/ps4-cursor-auth/manifest.json
"${SCP[@]}" "$PY" psxita@"$HOST":/tmp/ps4-cursor-auth/export-auth.py
"${SSH[@]}" psxita@"$HOST" 'python3 /tmp/ps4-cursor-auth/export-auth.py import /tmp/ps4-cursor-auth/manifest.json --linux-global /home/psxita/.config/Cursor/User/globalStorage; chmod 600 /home/psxita/.config/Cursor/User/globalStorage/state.vscdb /home/psxita/.config/Cursor/User/globalStorage/storage.json 2>/dev/null || true; sqlite3 /home/psxita/.config/Cursor/User/globalStorage/state.vscdb "SELECT count(*) FROM ItemTable WHERE key LIKE '\''cursorAuth/%'\'';" ; echo AUTH_IMPORTED'

echo "=== install IDE desktop + Start (ps4-cursor --classic) ==="
"${SSH[@]}" psxita@"$HOST" 'bash -s' <<'REMOTE'
set -e
sudo install -m755 /usr/local/bin/ps4-cursor /usr/local/bin/ps4-cursor 2>/dev/null || true
ICON=/home/psxita/.local/share/pixmaps/cursor.png
[[ -s "$ICON" ]] || ICON=cursor
mkdir -p /home/psxita/.local/share/applications /home/psxita/Desktop
cat > /home/psxita/.local/share/applications/cursor.desktop <<EOF
[Desktop Entry]
Name=Cursor
Comment=Cursor classic IDE (signed in from Mac)
Exec=/usr/local/bin/ps4-cursor %F
Icon=$ICON
Terminal=false
Type=Application
Categories=Development;IDE;
StartupWMClass=Cursor
StartupNotify=true
EOF
cp -f /home/psxita/.local/share/applications/cursor.desktop /home/psxita/Desktop/Cursor.desktop
chmod 755 /home/psxita/Desktop/Cursor.desktop
chown -R psxita:psxita /home/psxita/.local/share/applications/cursor.desktop /home/psxita/Desktop/Cursor.desktop
export DISPLAY=:0 XAUTHORITY=/home/psxita/.Xauthority
gio set /home/psxita/Desktop/Cursor.desktop metadata::trusted true 2>/dev/null || true
grep -q 'ps4-cursor' /home/psxita/.jwmrc 2>/dev/null || true
echo DESKTOP_OK
REMOTE

echo "done — launch from Desktop or Start → Cursor (uses --classic IDE)"
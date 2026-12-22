#!/usr/bin/env bash
# Install the PS4 launcher for Half-Life 2: Deathmatch (and the generic Source launcher).
# Desktop icon → source-game-launch-ps4.sh (host OpenGL, no sniper container). See docs/PS4-HL2DM.md.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

install -m755 "$SCRIPT_DIR/source-game-launch-ps4.sh" /usr/local/bin/source-game-launch-ps4

DESK_TXT="[Desktop Entry]
Type=Application
Name=Half-Life 2: Deathmatch
Comment=Source on PS4: host OpenGL (-gl), outside Steam's sniper container
Exec=/usr/local/bin/source-game-launch-ps4 320 \"Half-Life 2 Deathmatch\" hl2mp
Icon=steam_icon_320
Terminal=false
Categories=Game;"
for d in "$H/Desktop" "$H/.local/share/applications"; do
  install -d -o "$U" -g "$U" "$d"
  printf '%s\n' "$DESK_TXT" >"$d/Half-Life 2 Deathmatch.desktop"
  chown "$U:$U" "$d/Half-Life 2 Deathmatch.desktop"
  chmod 755 "$d/Half-Life 2 Deathmatch.desktop"
done
echo "OK: Half-Life 2 Deathmatch icon → /usr/local/bin/source-game-launch-ps4 (log /tmp/source-game-320.log)"

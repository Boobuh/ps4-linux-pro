#!/usr/bin/env bash
# Discord 0.0.45 — pinned client that worked on Baikal (full tarball, not bootstrap).
# Launch via ps4-run-heavy 2560M (~2.5G). See docs/PS4-DESKTOP-RESTORE.md
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
APP="$H/Applications/Discord-0.0.45"
# Tarball layout: Discord-0.0.45/Discord/Discord (dir/binary). $APP/Discord alone is the DIRECTORY,
# which passes [[ -x ]] and made a launcher that exec'd a folder (2026-12-22).
BIN="$APP/Discord/Discord"
ICON=$(find "$APP" -name discord.png 2>/dev/null | head -1)
[[ -f "$BIN" && -x "$BIN" ]] || { echo "Missing $BIN — run ps4-restore-desktop-all downloads first" >&2; exit 1; }

BIN_DIR="$H/.local/bin"
DESK="$H/Desktop"
mkdir -p "$BIN_DIR" "$H/.local/share/applications" "$DESK"

cat >"$BIN_DIR/discord" <<EOF
#!/bin/bash
exec /usr/local/bin/ps4-run-heavy 2560M -- "$BIN" --no-sandbox --disable-gpu-sandbox "\$@"
EOF
chmod 755 "$BIN_DIR/discord"

cat >"$H/.local/share/applications/discord.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Discord
Comment=Discord 0.0.45 (2.5G, no occlusion blank)
Exec=$BIN_DIR/discord
Icon=${ICON:-discord}
Terminal=false
Categories=Network;Chat;
StartupWMClass=discord
StartupNotify=true
EOF
cp -f "$H/.local/share/applications/discord.desktop" "$DESK/Discord.desktop"
chmod 755 "$DESK/Discord.desktop"
chown -R "$U:$U" "$BIN_DIR/discord" "$H/.local/share/applications/discord.desktop" "$DESK/Discord.desktop"

bash "$(dirname "$0")/harden-psxitarch-stability-ps4.sh" 2>/dev/null || true
echo "OK Discord 0.0.45 desktop + ~/.local/bin/discord"
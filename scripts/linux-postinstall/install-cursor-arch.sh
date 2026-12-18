#!/bin/bash
# Install Cursor IDE (official AppImage) on psxitarch x86_64.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run: sudo bash $0" >&2
  exit 1
fi

sysctl -w net.ipv6.conf.all.disable_ipv6=1 2>/dev/null || true

DEPS=(
  fuse2
  gtk3
  nss
  alsa-lib
  libxss
  libxtst
  xdg-utils
  wget
  noto-fonts
)
pacman -S --noconfirm --needed "${DEPS[@]}"

CURSOR_USER="${SUDO_USER:-psxita}"
HOME_DIR="$(getent passwd "$CURSOR_USER" | cut -d: -f6)"
APP_DIR="$HOME_DIR/Applications"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
mkdir -p "$APP_DIR" "$BIN_DIR" "$DESKTOP_DIR"
chown -R "$CURSOR_USER:$CURSOR_USER" "$HOME_DIR/Applications" "$HOME_DIR/.local"

APPIMAGE="$APP_DIR/Cursor.AppImage"
API_URL="https://cursor.com/api/download?platform=linux-x64&releaseTrack=stable"

echo "Resolving Cursor AppImage URL…"
URL="$(curl -fsSL "$API_URL" | sed -n 's/.*"downloadUrl":"\([^"]*\)".*/\1/p')"
if [[ -z "$URL" ]]; then
  echo "Failed to resolve downloadUrl from Cursor API" >&2
  exit 1
fi
echo "Downloading Cursor AppImage (x64)…"
runuser -u "$CURSOR_USER" -- curl -fL --retry 3 -o "${APPIMAGE}.part" "$URL"
mv "${APPIMAGE}.part" "$APPIMAGE"
chmod +x "$APPIMAGE"
chown "$CURSOR_USER:$CURSOR_USER" "$APPIMAGE"

# Prefer repo single-instance wrapper when present
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -f "$SCRIPT_DIR/ps4-cursor.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-cursor.sh" /usr/local/bin/ps4-cursor
fi
cat >"$BIN_DIR/cursor" <<'EOF'
#!/bin/bash
exec /usr/local/bin/ps4-cursor "$@"
EOF
chmod +x "$BIN_DIR/cursor"
chown "$CURSOR_USER:$CURSOR_USER" "$BIN_DIR/cursor"
# Ensure wrapper exists even without sibling script (reinstall path)
if [[ ! -x /usr/local/bin/ps4-cursor ]]; then
  cat >/usr/local/bin/ps4-cursor <<EOF
#!/bin/bash
exec "$APPIMAGE" --classic --no-sandbox --disable-gpu-sandbox --disable-dev-shm-usage "\$@" >/dev/null 2>&1 &
EOF
  chmod 755 /usr/local/bin/ps4-cursor
fi


PIXMAP_DIR="$HOME_DIR/.local/share/pixmaps"
mkdir -p "$PIXMAP_DIR"
CURSOR_ICON="$PIXMAP_DIR/cursor.png"
# Prefer real AppImage artwork over theme name "cursor" (Papirus maps that to a gear)
runuser -u "$CURSOR_USER" -- bash -c "
  tmp=\$(mktemp -d)
  cd \"\$tmp\"
  '$APPIMAGE' --appimage-extract 'usr/share/icons/hicolor/256x256/apps/cursor.png' >/dev/null 2>&1 || true
  '$APPIMAGE' --appimage-extract 'co.anysphere.cursor.png' >/dev/null 2>&1 || true
  src=\$(find . -name 'cursor.png' -o -name 'co.anysphere.cursor.png' 2>/dev/null | head -1)
  [[ -n \"\$src\" ]] && cp -f \"\$src\" '$CURSOR_ICON'
  rm -rf \"\$tmp\"
" || true
[[ -s "$CURSOR_ICON" ]] || CURSOR_ICON=cursor
chown -R "$CURSOR_USER:$CURSOR_USER" "$PIXMAP_DIR" 2>/dev/null || true

cat >"$DESKTOP_DIR/cursor.desktop" <<EOF
[Desktop Entry]
Name=Cursor
Comment=Cursor classic IDE (not Agents Window)
Exec=/usr/local/bin/ps4-cursor %F
Icon=$CURSOR_ICON
Terminal=false
Type=Application
Categories=Development;IDE;
StartupWMClass=Cursor
StartupNotify=true
EOF
chown "$CURSOR_USER:$CURSOR_USER" "$DESKTOP_DIR/cursor.desktop"
# Desktop shortcut too
mkdir -p "$HOME_DIR/Desktop"
cp -f "$DESKTOP_DIR/cursor.desktop" "$HOME_DIR/Desktop/Cursor.desktop"
chmod 755 "$HOME_DIR/Desktop/Cursor.desktop"
chown "$CURSOR_USER:$CURSOR_USER" "$HOME_DIR/Desktop/Cursor.desktop"

grep -q '.local/bin' "$HOME_DIR/.bashrc" 2>/dev/null || echo 'export PATH="$HOME/.local/bin:$PATH"' >>"$HOME_DIR/.bashrc"

echo "OK — log in as $CURSOR_USER (same desktop user)."
echo "Launch: Desktop Cursor icon, menu, or: ps4-cursor / cursor"
echo "Single-instance wrapper; earlyoom prefers killing Cursor under pressure."
echo "Note: Arch.img still wants offline fsck when Orbis FTP is available."
#!/bin/bash
# Install low-memory Chromium (Arch) + Desktop shortcuts for Chromium, Firefox, Cursor.
# Root on psxitarch. Prefer chromium over google-chrome (lighter on 1GB VRAM PS4 Linux).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo -i)" >&2; exit 1; }

U="${DESKTOP_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
DESK="$HOME_DIR/Desktop"
APP_LOCAL="$HOME_DIR/.local/share/applications"
BIN_LOCAL="$HOME_DIR/.local/bin"

echo "=== install-lowmem-chrome-desktop-shortcuts-ps4 $(date) ==="

mkdir -p "$DESK" "$APP_LOCAL" "$BIN_LOCAL" /usr/local/bin
chown "$U:$U" "$DESK" "$HOME_DIR/.local" "$APP_LOCAL" "$BIN_LOCAL" 2>/dev/null || true

# --- Chromium (Arch) — low-memory wrapper marketed as "Chrome" on the desktop ---
if ! command -v chromium >/dev/null 2>&1 && ! command -v chromium-browser >/dev/null 2>&1; then
  pacman -S --noconfirm --needed chromium 2>/dev/null || \
    pacman -S --noconfirm --needed chromium --overwrite='*' 2>/dev/null || true
fi

CHROME_BIN=""
for c in /usr/bin/chromium /usr/bin/chromium-browser; do
  [[ -x "$c" ]] && CHROME_BIN="$c" && break
done

cat >/usr/local/bin/ps4-chrome-lowmem <<EOF
#!/bin/bash
# Low-memory Chromium for PS4 Linux (shared GPU RAM).
BIN="${CHROME_BIN:-chromium}"
if [[ ! -x "\$BIN" ]] && ! command -v "\$BIN" >/dev/null 2>&1; then
  echo "chromium not installed" >&2
  exit 1
fi
exec "\$BIN" \\
  --no-sandbox \\
  --disable-dev-shm-usage \\
  --disable-gpu-compositing \\
  --disable-features=TranslateUI,BackForwardCache \\
  --renderer-process-limit=2 \\
  --process-per-site \\
  --disk-cache-size=33554432 \\
  --js-flags="--max-old-space-size=192" \\
  "\$@"
EOF
chmod 755 /usr/local/bin/ps4-chrome-lowmem
# Friendly names
ln -sf /usr/local/bin/ps4-chrome-lowmem /usr/local/bin/chrome
ln -sf /usr/local/bin/ps4-chrome-lowmem "$BIN_LOCAL/chrome"
chown -h "$U:$U" "$BIN_LOCAL/chrome" 2>/dev/null || true

# --- Resolve Firefox + Cursor ---
FIREFOX_BIN=""
for f in /usr/bin/firefox /usr/bin/firefox-esr /usr/lib/firefox/firefox; do
  [[ -x "$f" ]] && FIREFOX_BIN="$f" && break
done
command -v firefox >/dev/null 2>&1 && FIREFOX_BIN="$(command -v firefox)"

CURSOR_BIN=""
for c in "$HOME_DIR/Applications/Cursor.AppImage" \
         "$HOME_DIR/.local/bin/cursor" \
         /usr/local/bin/cursor \
         /opt/cursor/cursor; do
  [[ -e "$c" ]] && CURSOR_BIN="$c" && break
done
# Find any Cursor AppImage
if [[ -z "$CURSOR_BIN" ]]; then
  CURSOR_BIN="$(find "$HOME_DIR" /opt -maxdepth 3 -iname 'Cursor*.AppImage' 2>/dev/null | head -1 || true)"
fi

write_desktop() {
  local path="$1" name="$2" exec_line="$3" icon="$4" comment="$5"
  cat >"$path" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=$name
Comment=$comment
Exec=$exec_line
Icon=$icon
Terminal=false
Categories=Network;WebBrowser;Development;
StartupNotify=true
EOF
  chmod +x "$path"
  chown "$U:$U" "$path"
}

# Menu + Desktop entries
write_desktop "$APP_LOCAL/ps4-chrome-lowmem.desktop" "Chrome (low memory)" \
  "/usr/local/bin/ps4-chrome-lowmem %U" "chromium" "Chromium tuned for PS4 RAM"
write_desktop "$DESK/Chrome.desktop" "Chrome (low memory)" \
  "/usr/local/bin/ps4-chrome-lowmem %U" "chromium" "Chromium tuned for PS4 RAM"

if [[ -n "$FIREFOX_BIN" ]]; then
  write_desktop "$APP_LOCAL/ps4-firefox.desktop" "Firefox" \
    "$FIREFOX_BIN %U" "firefox" "Mozilla Firefox"
  write_desktop "$DESK/Firefox.desktop" "Firefox" \
    "$FIREFOX_BIN %U" "firefox" "Mozilla Firefox"
else
  echo "WARN: firefox binary not found — Desktop shortcut skipped"
fi

if [[ -n "$CURSOR_BIN" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
  [[ -f "$SCRIPT_DIR/ps4-cursor.sh" ]] && install -m755 "$SCRIPT_DIR/ps4-cursor.sh" /usr/local/bin/ps4-cursor
  # Always prefer wrapper: single-instance + --classic IDE + SQLite heal
  if [[ -x /usr/local/bin/ps4-cursor ]]; then
    CURSOR_EXEC="/usr/local/bin/ps4-cursor %F"
  elif [[ "$CURSOR_BIN" == *.AppImage ]]; then
    CURSOR_EXEC="$CURSOR_BIN --no-sandbox --classic %F"
  else
    CURSOR_EXEC="$CURSOR_BIN %F"
  fi
  # Extract real Cursor icon (Icon=cursor resolves to a generic gear on Papirus)
  CURSOR_ICON="$HOME_DIR/.local/share/pixmaps/cursor.png"
  if [[ ! -s "$CURSOR_ICON" && "$CURSOR_BIN" == *.AppImage ]]; then
    mkdir -p "$HOME_DIR/.local/share/pixmaps" "$HOME_DIR/Applications/cursor-appimage-extract"
    chown -R "$U:$U" "$HOME_DIR/.local/share/pixmaps" "$HOME_DIR/Applications/cursor-appimage-extract"
    runuser -u "$U" -- bash -c "
      cd '$HOME_DIR/Applications/cursor-appimage-extract'
      '$CURSOR_BIN' --appimage-extract 'usr/share/icons/hicolor/256x256/apps/cursor.png' >/dev/null 2>&1 || true
      '$CURSOR_BIN' --appimage-extract 'co.anysphere.cursor.png' >/dev/null 2>&1 || true
      src=\$(find squashfs-root -name 'cursor.png' -o -name 'co.anysphere.cursor.png' 2>/dev/null | head -1)
      [[ -n \"\$src\" ]] && cp -f \"\$src\" '$CURSOR_ICON'
    " || true
  fi
  [[ -s "$CURSOR_ICON" ]] || CURSOR_ICON="cursor"
  write_desktop "$APP_LOCAL/ps4-cursor.desktop" "Cursor" \
    "$CURSOR_EXEC" "$CURSOR_ICON" "Cursor AI IDE"
  write_desktop "$DESK/Cursor.desktop" "Cursor" \
    "$CURSOR_EXEC" "$CURSOR_ICON" "Cursor AI IDE"
  # Ensure wrapper exists
  if [[ ! -x "$BIN_LOCAL/cursor" ]]; then
    cat >"$BIN_LOCAL/cursor" <<EOF
#!/bin/bash
exec /usr/local/bin/ps4-cursor "\$@"
EOF
    chmod +x "$BIN_LOCAL/cursor"
    chown "$U:$U" "$BIN_LOCAL/cursor"
  fi
else
  echo "WARN: Cursor not found under $HOME_DIR/Applications — Desktop shortcut skipped"
  echo "      Install with: bash install-cursor-arch.sh"
fi

# Trust desktop icons for pcmanfm (if tool exists)
if command -v gio >/dev/null 2>&1; then
  runuser -u "$U" -- bash -c "cd '$DESK' && for f in *.desktop; do gio set -t string \"\$f\" metadata::trusted true 2>/dev/null || true; done" || true
fi

# Refresh desktop if pcmanfm is running
AUTH="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
if [[ -n "$AUTH" ]] && pgrep -u "$U" pcmanfm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" pcmanfm --desktop-off 2>/dev/null || true
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" pcmanfm --desktop &
fi

echo
echo "Desktop icons → $DESK"
ls -la "$DESK"/*.desktop 2>/dev/null || true
echo "Chrome launcher: /usr/local/bin/ps4-chrome-lowmem (also: chrome)"
command -v chromium >/dev/null && chromium --version 2>/dev/null | head -1 || echo "chromium: not installed yet (pacman may have failed — check mirrors)"
[[ -n "$FIREFOX_BIN" ]] && echo "Firefox: $FIREFOX_BIN"
[[ -n "$CURSOR_BIN" ]] && echo "Cursor: $CURSOR_BIN"

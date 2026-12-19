#!/usr/bin/env bash
# Official Spotify Linux client via Flatpak (real app — not Chromium web wrapper).
# psxitarch glibc 2.33 cannot run current Spotify .deb Electron; Flatpak bundles runtime.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${DESKTOP_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
DESK="$HOME_DIR/Desktop"

if findmnt -n -o OPTIONS / 2>/dev/null | grep -q '\bro\b'; then
  echo "Root is read-only — fix Arch.img before installing." >&2
  exit 1
fi

mkdir -p "$BIN_DIR" "$DESKTOP_DIR" "$DESK"

if ! pacman -Q flatpak &>/dev/null; then
  echo "Installing flatpak…"
  pacman -S --noconfirm --needed flatpak xdg-desktop-portal-gtk || pacman -S --noconfirm --needed flatpak
fi

if ! sudo -u "$U" flatpak --user remote-list --columns=name 2>/dev/null | grep -qx flathub; then
  sudo -u "$U" flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
fi

if ! sudo -u "$U" flatpak --user info com.spotify.Client &>/dev/null; then
  echo "Installing com.spotify.Client from Flathub (user install; may take a few minutes)…"
  sudo -u "$U" flatpak install --user -y flathub com.spotify.Client
else
  echo "Spotify Flatpak already installed"
fi

# Remove legacy Chromium web launcher if present
rm -f "$BIN_DIR/spotify" "$DESKTOP_DIR/spotify.desktop" "$DESK/Spotify.desktop" 2>/dev/null || true

cat >"$BIN_DIR/spotify" <<'EOF'
#!/bin/bash
# Official Spotify (Flatpak). Native client, not browser app-mode.
export DISPLAY="${DISPLAY:-:0}"
CMD=(flatpak run --user --branch=stable com.spotify.Client "$@")
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 1536M -- "${CMD[@]}"
fi
exec nice -n 10 ionice -c3 "${CMD[@]}"
EOF
chmod 755 "$BIN_DIR/spotify"

ICON=com.spotify.Client
cat >"$DESKTOP_DIR/spotify.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Spotify
Comment=Music streaming (official Linux client)
Exec=$BIN_DIR/spotify
Icon=$ICON
Terminal=false
Categories=AudioVideo;Audio;Player;Network;
StartupWMClass=spotify
StartupNotify=true
X-Flatpak=com.spotify.Client
EOF
cp -f "$DESKTOP_DIR/spotify.desktop" "$DESK/Spotify.desktop"
chmod 755 "$DESK/Spotify.desktop"
chown -R "$U:$U" "$BIN_DIR/spotify" "$DESKTOP_DIR/spotify.desktop" "$DESK/Spotify.desktop"

runuser -u "$U" -- env DISPLAY=:0 HOME="$HOME_DIR" \
  gio set -t string "$DESK/Spotify.desktop" metadata::trusted true 2>/dev/null || true

echo "OK — Spotify: Desktop → Spotify (flatpak com.spotify.Client)"
echo "Auth: bash scripts/linux-postinstall/sync-spotify-auth-from-mac.sh [host]"
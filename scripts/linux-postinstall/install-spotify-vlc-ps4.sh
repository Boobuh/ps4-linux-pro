#!/bin/bash
# Spotify (Chromium app-mode) + VLC desktop on psxitarch.
# Native Spotify Electron needs newer glibc than 2.33 (same class as Discord).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${DESKTOP_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
DESK="$HOME_DIR/Desktop"
ICON_DIR="$HOME_DIR/.local/share/icons/hicolor/256x256/apps"
JWM_ICON="$HOME_DIR/.icons/jwm"

if findmnt -n -o OPTIONS / 2>/dev/null | grep -q '\bro\b'; then
  echo "Root is read-only — fsck Arch.img before installing." >&2
  exit 1
fi

mkdir -p "$BIN_DIR" "$DESKTOP_DIR" "$DESK" "$ICON_DIR" "$JWM_ICON"
chown -R "$U:$U" "$HOME_DIR/.local" "$HOME_DIR/.icons" 2>/dev/null || true

# --- VLC (pacman) ---
if ! pacman -Q vlc &>/dev/null; then
  echo "Installing VLC…"
  pacman -S --noconfirm --needed vlc
else
  echo "VLC already installed: $(pacman -Q vlc)"
fi

VLC_ICON=/usr/share/icons/hicolor/256x256/apps/vlc.png
[[ -f "$VLC_ICON" ]] || VLC_ICON=vlc
cat >"$DESKTOP_DIR/vlc.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=VLC media player
GenericName=Media player
Comment=Read, capture and broadcast multimedia streams
Exec=/usr/bin/vlc --started-from-file %U
Icon=$VLC_ICON
Terminal=false
Categories=AudioVideo;Player;Recorder;
MimeType=video/dv;video/mpeg;video/x-mpeg;video/msvideo;video/quicktime;video/x-anim;video/x-avi;video/x-ms-asf;video/x-ms-wmv;video/x-msvideo;video/x-nsv;video/x-flc;video/x-fli;application/ogg;application/x-ogg;application/x-matroska;audio/x-mp3;audio/x-mpeg;audio/mpeg;audio/x-wav;audio/x-mpegurl;audio/x-scpls;audio/x-m4a;audio/x-ms-asf;audio/x-ms-asx;audio/x-ms-wax;application/vnd.rn-realmedia;audio/x-realaudio;audio/x-pn-realaudio;application/x-flac;audio/x-flac;application/x-shockwave-flash;misc/ultravox;audio/vnd.rn-realaudio;audio/x-pn-aiff;audio/x-pn-au;audio/x-pn-wav;audio/x-pn-windows-acm;image/vnd.rn-realpix;video/vnd.rn-realvideo;audio/x-pn-realaudio-plugin;application/x-extension-mp4;audio/mp4;video/mp4;video/mp4v-es;x-content/video-vcd;x-content/video-svcd;x-content/video-dvd;x-content/audio-cdda;x-content/audio-player;
StartupWMClass=vlc
StartupNotify=true
EOF
cp -f "$DESKTOP_DIR/vlc.desktop" "$DESK/VLC.desktop"
chmod 755 "$DESK/VLC.desktop"

# --- Spotify (Chromium app — native client needs newer glibc) ---
if ! command -v chromium >/dev/null; then
  echo "chromium missing — cannot install Spotify web client" >&2
  exit 1
fi

SPOTIFY_ICON="$HOME_DIR/Games/spotify/spotify.png"
mkdir -p "$HOME_DIR/Games/spotify"
# Prefer staged Mac icon via /tmp or Downloads
for c in \
  "${SPOTIFY_ICON_SRC:-}" \
  /tmp/spotify.png \
  "$HOME_DIR/Downloads/spotify.png" \
  /usr/share/pixmaps/spotify.png
do
  [[ -n "$c" && -f "$c" ]] || continue
  cp -f "$c" "$SPOTIFY_ICON"
  break
done
if [[ ! -f "$SPOTIFY_ICON" ]]; then
  # Fallback: pull a public PNG (brand mark)
  curl -fsSL --retry 2 -o "$SPOTIFY_ICON" \
    'https://upload.wikimedia.org/wikipedia/commons/thumb/1/19/Spotify_logo_without_text.svg/512px-Spotify_logo_without_text.svg.png' \
    || SPOTIFY_ICON=applications-multimedia
fi
if [[ -f "$SPOTIFY_ICON" ]]; then
  cp -f "$SPOTIFY_ICON" "$ICON_DIR/spotify.png"
  cp -f "$SPOTIFY_ICON" "$JWM_ICON/spotify.png"
fi

cat >"$BIN_DIR/spotify" <<'EOF'
#!/bin/bash
# psxitarch glibc 2.33: native Spotify Electron is unsafe — Chromium app mode.
set -euo pipefail
BROWSER="/usr/bin/chromium"
URL="https://open.spotify.com"
PROFILE="$HOME/.config/spotify-web"
mkdir -p "$PROFILE"
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 1280M -- "$BROWSER" \
    --app="$URL" \
    --user-data-dir="$PROFILE" \
    --class=spotify \
    --no-first-run \
    --disable-features=TranslateUI \
    "$@"
fi
exec "$BROWSER" --app="$URL" --user-data-dir="$PROFILE" --class=spotify --no-first-run "$@"
EOF
chmod 755 "$BIN_DIR/spotify"

ICON_REF=$SPOTIFY_ICON
[[ -f "$ICON_REF" ]] || ICON_REF=spotify

cat >"$DESKTOP_DIR/spotify.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Spotify
Comment=Music streaming (Chromium app — glibc-safe)
Exec=$BIN_DIR/spotify
Icon=$ICON_REF
Terminal=false
Categories=AudioVideo;Audio;Player;Network;
StartupWMClass=spotify
StartupNotify=true
EOF
cp -f "$DESKTOP_DIR/spotify.desktop" "$DESK/Spotify.desktop"
chmod 755 "$DESK/Spotify.desktop"

chown -R "$U:$U" \
  "$BIN_DIR/spotify" \
  "$DESKTOP_DIR/spotify.desktop" "$DESKTOP_DIR/vlc.desktop" \
  "$DESK/Spotify.desktop" "$DESK/VLC.desktop" \
  "$HOME_DIR/Games/spotify" 2>/dev/null || true

# Trust desktop launchers for pcmanfm
runuser -u "$U" -- env DISPLAY=:0 \
  gio set -t string "$DESK/Spotify.desktop" metadata::trusted true 2>/dev/null || true
runuser -u "$U" -- env DISPLAY=:0 \
  gio set -t string "$DESK/VLC.desktop" metadata::trusted true 2>/dev/null || true

echo "OK — VLC: Desktop → VLC (or: vlc)"
echo "OK — Spotify: Desktop → Spotify (or: spotify)  [open.spotify.com via Chromium]"

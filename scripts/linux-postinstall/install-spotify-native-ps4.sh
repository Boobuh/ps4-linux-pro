#!/usr/bin/env bash
# LEGACY (2026-12-22): Flatpak Spotify logs in then stalls on this console.
# Use install-spotify-snap-ps4.sh (snap --devmode) — that one works. Kept as a fallback.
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

# Startup speed (2026-12-20): the Flatpak runtime's Mesa needs amdgpu DRM >= 3.54 (kernel 6.6+);
# this console has 3.35, so every launch looped on "KMS: DRM_IOCTL_MODE_CREATE_DUMB failed" and GPU
# process restarts (~40 s to a window). Hide /dev/dri from the sandbox + run CEF without GPU.
sudo -u "$U" flatpak override --user --nodevice=dri com.spotify.Client || true

# "Log in" (and every link/file dialog from Flatpak apps) goes through xdg-desktop-portal.
# Portal 1.8 only enables the gtk backend when XDG_CURRENT_DESKTOP matches UseIn=gnome; under
# JWM it is unset, so OpenURI/FileChooser were missing and "Redirecting to browser" did nothing.
U_HOME=$(getent passwd "$U" | cut -d: -f6)
for svc in xdg-desktop-portal xdg-desktop-portal-gtk; do
  d="$U_HOME/.config/systemd/user/$svc.service.d"
  install -d -o "$U" -g "$U" "$d"
  printf '[Service]\nEnvironment=XDG_CURRENT_DESKTOP=GNOME\nEnvironment=DISPLAY=:0\n' >"$d/ps4-jwm.conf"
  chown "$U:$U" "$d/ps4-jwm.conf"
done
install -d -o "$U" -g "$U" "$U_HOME/.config/xdg-desktop-portal"
printf '[preferred]\ndefault=gtk\n' >"$U_HOME/.config/xdg-desktop-portal/portals.conf"   # portal >= 1.17
chown "$U:$U" "$U_HOME/.config/xdg-desktop-portal/portals.conf"

# Remove legacy Chromium web launcher if present
rm -f "$BIN_DIR/spotify" "$DESKTOP_DIR/spotify.desktop" "$DESK/Spotify.desktop" 2>/dev/null || true

cat >"$BIN_DIR/spotify" <<'EOF'
#!/bin/bash
# Official Spotify (Flatpak). Fast interactive launch on PS4:
# - no systemd-run (OOMScoreAdjust / cgroup often fails → silent no-op)
# - no nice/ionice idle (those delay first paint)
# - skip run-heavy entirely for this GUI
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "$HOME/.Xauthority" /home/psxita/.Xauthority; do
    [[ -f "$a" ]] && export XAUTHORITY="$a" && break
  done
fi
# Single instance (2026-12-20):
# - MAIN window visible  → raise it.
# - launch in progress   → do nothing (double-click must not kill a starting client).
# - running but hidden   → clean restart. Spotify sometimes "closes to tray" on X, but JWM has
#   no StatusNotifier host, so the window is unreachable; and an external `xdotool windowmap`
#   only shows a blank white CEF page (MPRIS Raise / second instance do not repaint either).
# NB: `xdotool search --class spotify` also returns a 10x10 helper window; pick the big one.
STAMP="$XDG_RUNTIME_DIR/ps4-spotify-launch.stamp"
# Match the sandboxed client only — this launcher's own comm is also "spotify".
SP_RE='^/app/extra/share/spotify/spotify'
if command -v xdotool >/dev/null 2>&1; then
  wid="" state=""
  for w in $(xdotool search --class spotify 2>/dev/null); do
    read -r area st < <(xwininfo -id "$w" 2>/dev/null |
      awk '/Width:/{a=$2} /Height:/{b=$2} /Map State:/{m=$3} END{print a*b, m}')
    if [[ "${area:-0}" -gt 40000 ]]; then wid="$w" state="$st"; break; fi
  done
  if [[ -n "$wid" && "$state" == IsViewable ]]; then
    xdotool windowraise "$wid" windowactivate "$wid" 2>/dev/null || true
    exit 0
  fi
  if pgrep -u "$uid" -f "$SP_RE" >/dev/null 2>&1; then
    now=$(date +%s) started=$(stat -c %Y "$STAMP" 2>/dev/null || echo 0)
    if [[ -z "$wid" ]] && ((now - started < 45)); then
      exit 0 # still starting up
    fi
    flatpak kill com.spotify.Client 2>/dev/null || pkill -u "$uid" -f "$SP_RE" 2>/dev/null || true
    for _ in $(seq 1 20); do
      pgrep -u "$uid" -f "$SP_RE" >/dev/null 2>&1 || break
      sleep 0.25
    done
    pkill -KILL -u "$uid" -f "$SP_RE" 2>/dev/null || true
  fi
fi
touch "$STAMP" 2>/dev/null || true
LOG=/tmp/ps4-spotify-launch.log
{
  echo "=== $(date) ==="
  echo "DISPLAY=$DISPLAY XAUTH=${XAUTHORITY:-}"
} >>"$LOG" 2>/dev/null || true
# Direct flatpak — do not wrap in ps4-run-heavy (adds delay / used to fail closed)
exec flatpak run --user com.spotify.Client --disable-gpu --disable-gpu-compositing "$@" >>"$LOG" 2>&1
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
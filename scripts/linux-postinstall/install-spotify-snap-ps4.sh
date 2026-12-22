#!/usr/bin/env bash
# Spotify on PS4 Arch (kernel 5.4) — the setup that logs in (proven 2026-12-22 14:21, QR login,
# library + playback on the TV). See docs/PS4-SPOTIFY.md.
#
# Why snap --devmode, not Flatpak or a strict snap:
#   * Flatpak com.spotify.Client (1.2.95 and 1.2.89): QR / phone / Facebook login reach
#     "Login succeeded" in the core, then the client stalls after DeviceCapabilities and the
#     UI never leaves the login page. Same build from the snap does not stall.
#   * Strict snap: snap-confine dies with "cannot attach cgroup program: Operation not
#     permitted" (the PS4 5.4 kernel refuses the device-cgroup BPF program), so the app never
#     opens. --devmode skips that confinement step and the client starts normally.
#   * IPv6 upstream is dead here: fix-spotify-login-ps4.sh turns v6 off and prefers IPv4.
#
# What it does (idempotent, safe to re-run; never touches NetworkManager):
#   1. snapd.socket on, `snap install spotify --devmode` (or switch an existing strict install)
#   2. fix-spotify-login-ps4.sh  (IPv6 off, IPv4 first, spotify: link handler → snap)
#   3. ~/.local/bin/spotify launcher (raise if open, no double start) + Desktop + menu shortcut
#   4. removes the Flatpak Spotify (stalls at login) unless --keep-flatpak
#
# Usage: sudo bash install-spotify-snap-ps4.sh [--keep-flatpak] [user]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

KEEP_FLATPAK=0
if [[ "${1:-}" == --keep-flatpak ]]; then KEEP_FLATPAK=1; shift; fi
U="${1:-${DESKTOP_USER:-${SUDO_USER:-psxita}}}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
BIN_DIR="$HOME_DIR/.local/bin"
APPS_DIR="$HOME_DIR/.local/share/applications"
DESK="$HOME_DIR/Desktop"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ICON=/var/lib/snapd/snap/spotify/current/usr/share/spotify/icons/spotify-linux-128.png

if findmnt -n -o OPTIONS / 2>/dev/null | grep -q '\bro\b'; then
  echo "Root is read-only — fix Arch.img before installing." >&2
  exit 1
fi

# --- 1. snapd + Spotify snap in devmode ------------------------------------------------------
if ! command -v snap >/dev/null 2>&1; then
  echo "snapd is not installed. Build it from the AUR (yay -S snapd), then re-run." >&2
  exit 1
fi
systemctl enable --now snapd.socket >/dev/null 2>&1 || true
systemctl start snapd.service >/dev/null 2>&1 || true

if ! snap list spotify >/dev/null 2>&1; then
  echo "Installing Spotify snap (devmode)…"
  snap install spotify --devmode
elif ! snap list spotify | awk 'NR==2' | grep -qw devmode; then
  echo "Switching Spotify snap to devmode (strict confinement cannot start on this kernel)…"
  snap refresh spotify --devmode
else
  echo "Spotify snap already installed in devmode: $(snap list spotify | awk 'NR==2{print $2}')"
fi

# --- 2. network / link-handler fixes ---------------------------------------------------------
bash "$HERE/fix-spotify-login-ps4.sh" "$U"

# --- 2b. audio: ALSA → PulseAudio inside the snap --------------------------------------------
# Spotify plays through ALSA (libasound), but the snap ships no ALSA plugins and its libasound looks for
# /usr/share/alsa, which core24 lacks; the host /etc/alsa/conf.d symlinks point at host-only files.
# Result before 2026-12-22: Spotify "playing" with no PulseAudio stream at all → silence on TV and pads.
# Fix: Ubuntu 24.04 (noble) pulse ALSA plugins (ABI = snap gnome-46-2404 libpulse 16.1) in snap common,
# plus a private alsa.conf whose host conf.d is swapped for ours; the launcher exports ALSA_CONFIG_*.
# ALSA default = pulse → Spotify follows whatever output is selected (TV / DualSense / DualShock 4).
SP_COMMON="$HOME_DIR/snap/spotify/common"
ALSA_DEB_URL="http://archive.ubuntu.com/ubuntu/pool/universe/a/alsa-plugins/libasound2-plugins_1.2.7.1-1ubuntu5_amd64.deb"
ALSA_DEB_SHA=fa090561fa927de1b6ad134a1a1967167b5e325f2154d2d1eef67976baf726b6
if [[ ! -s "$SP_COMMON/alsa-lib/libasound_module_pcm_pulse.so" ]]; then
  W=$(mktemp -d)
  if curl -sfL --max-time 120 -o "$W/p.deb" "$ALSA_DEB_URL" \
     && echo "$ALSA_DEB_SHA  $W/p.deb" | sha256sum -c --quiet - \
     && (cd "$W" && bsdtar -xf p.deb && tar --zstd -xf data.tar.zst); then
    install -d -o "$U" -g "$U" "$SP_COMMON/alsa-lib"
    install -m644 -o "$U" -g "$U" "$W"/usr/lib/x86_64-linux-gnu/alsa-lib/libasound_module_{pcm,ctl,conf}_pulse.so \
      "$SP_COMMON/alsa-lib/"
    echo "audio: noble pulse ALSA plugins installed"
  else
    echo "WARN: could not fetch/verify noble libasound2-plugins — Spotify will be silent" >&2
  fi
  rm -rf "$W"
fi
install -d -o "$U" -g "$U" "$SP_COMMON/alsa/conf.d"
cat >"$SP_COMMON/alsa/conf.d/99-ps4-pulse.conf" <<EOF
# PS4 Spotify snap → PulseAudio (follows the selected output: TV / DualSense / DualShock 4)
pcm_type.pulse { lib "$SP_COMMON/alsa-lib/libasound_module_pcm_pulse.so" }
ctl_type.pulse { lib "$SP_COMMON/alsa-lib/libasound_module_ctl_pulse.so" }
pcm.!default { type pulse fallback "sysdefault" }
ctl.!default { type pulse fallback "sysdefault" }
EOF
chown -R "$U:$U" "$SP_COMMON/alsa"

# --- 3. launcher + shortcuts ----------------------------------------------------------------
install -d -o "$U" -g "$U" "$BIN_DIR" "$APPS_DIR" "$DESK"
cat >"$BIN_DIR/spotify" <<'EOF'
#!/bin/bash
# Spotify (snap, devmode) launcher for PS4 JWM — written by install-spotify-snap-ps4.sh.
# - main window visible  → raise it
# - launch in progress   → do nothing (a double-click must not kill a starting client)
# - running but hidden   → clean restart (JWM has no StatusNotifier host, so "close to tray"
#   leaves an unreachable window; external windowmap only shows a blank CEF page)
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi
STAMP="$XDG_RUNTIME_DIR/ps4-spotify-launch.stamp"
SP_RE='^/snap/spotify/[^ ]*/usr/share/spotify/spotify'   # the client, not this launcher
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
    if [[ -z "$wid" ]] && ((now - started < 45)); then exit 0; fi
    pkill -u "$uid" -f "$SP_RE" 2>/dev/null || true
    for _ in $(seq 1 20); do
      pgrep -u "$uid" -f "$SP_RE" >/dev/null 2>&1 || break
      sleep 0.25
    done
    pkill -KILL -u "$uid" -f "$SP_RE" 2>/dev/null || true
  fi
fi
# Stale Chromium singleton (after a crash / pid reuse) makes a new launch exit silently.
if ! pgrep -u "$uid" -f "$SP_RE" >/dev/null 2>&1; then
  rm -f "$HOME/snap/spotify/common/.cache/spotify/"Singleton{Lock,Socket,Cookie} 2>/dev/null
fi
touch "$STAMP" 2>/dev/null || true
LOG=/tmp/ps4-spotify-launch.log
echo "=== $(date) snap ===" >>"$LOG" 2>/dev/null || true
# Audio (2026-12-22): private ALSA config → PulseAudio, regenerated each launch from the snap's own
# GNOME platform alsa.conf so it always matches the snap's libasound (see install-spotify-snap-ps4.sh 2b).
C="$HOME/snap/spotify/common/alsa"
src=$(ls -d /var/lib/snapd/snap/gnome-*/current/usr/share/alsa/alsa.conf 2>/dev/null | sort -V | tail -1)
if [[ -n "$src" && -f "$C/conf.d/99-ps4-pulse.conf" ]]; then
  sed "s|\"/etc/alsa/conf.d\"|\"$C/conf.d\"|" "$src" >"$C/alsa.conf.tmp" && mv -f "$C/alsa.conf.tmp" "$C/alsa.conf"
  export ALSA_CONFIG_PATH="$C/alsa.conf"
  export ALSA_CONFIG_DIR=/snap/spotify/current/gnome-platform/usr/share/alsa
  export ALSA_PLUGIN_DIR="$HOME/snap/spotify/common/alsa-lib"
fi
exec /var/lib/snapd/snap/bin/spotify "$@" >>"$LOG" 2>&1
EOF
chmod 755 "$BIN_DIR/spotify"

cat >"$APPS_DIR/spotify.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Spotify
Comment=Music streaming (official Linux client, snap)
Exec=$BIN_DIR/spotify %U
Icon=$ICON
Terminal=false
MimeType=x-scheme-handler/spotify;
Categories=AudioVideo;Audio;Player;Network;
StartupWMClass=spotify
StartupNotify=true
EOF
cp -f "$APPS_DIR/spotify.desktop" "$DESK/Spotify.desktop"
chmod 755 "$DESK/Spotify.desktop"
chown "$U:$U" "$BIN_DIR/spotify" "$APPS_DIR/spotify.desktop" "$DESK/Spotify.desktop"
runuser -u "$U" -- env DISPLAY=:0 HOME="$HOME_DIR" \
  gio set -t string "$DESK/Spotify.desktop" metadata::trusted true 2>/dev/null || true
# spotify: links (open.spotify.com "Open app") go to our launcher
runuser -l "$U" -c "xdg-mime default spotify.desktop x-scheme-handler/spotify" || true

# --- 4. drop the Flatpak copy (logs in, then stalls) -----------------------------------------
if ((KEEP_FLATPAK == 0)) && runuser -u "$U" -- flatpak --user info com.spotify.Client >/dev/null 2>&1; then
  echo "Removing Flatpak Spotify (login stalls there; pass --keep-flatpak to keep it)…"
  runuser -u "$U" -- flatpak kill com.spotify.Client 2>/dev/null || true
  runuser -u "$U" -- flatpak uninstall --user -y --noninteractive com.spotify.Client || true
  runuser -u "$U" -- flatpak uninstall --user -y --noninteractive --unused || true
fi

echo "OK — Spotify $(snap list spotify | awk 'NR==2{print $2, $NF}'): Desktop → Spotify"
echo "     link handler: $(grep -h '^x-scheme-handler/spotify=' "$HOME_DIR/.config/mimeapps.list" 2>/dev/null || echo unset)"

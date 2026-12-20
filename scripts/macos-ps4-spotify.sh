#!/usr/bin/env bash
# Mac → PS4 Arch over SSH: install/repair the official Spotify Flatpak setup and (re)start it.
#
#   bash scripts/macos-ps4-spotify.sh            # fix: push installer, repair, clean restart, screenshot
#   bash scripts/macos-ps4-spotify.sh restart    # clean restart only (fixes a blank white window)
#   bash scripts/macos-ps4-spotify.sh status     # processes / window / portal / keyring
#   bash scripts/macos-ps4-spotify.sh stop
#   options: --host 10.0.1.7  --no-shot
#
# What "fix" repairs (see docs/PS4-SPOTIFY.md):
#   - Flatpak override --nodevice=dri + launcher with --disable-gpu (40 s → 2 s startup)
#   - launcher single-instance logic: hidden/blank instance → clean restart (no blank white page)
#   - xdg-desktop-portal drop-ins so "Log in" opens the browser under JWM
#   - gnome-keyring secrets daemon running (Spotify stores the login token there)
# Remote snippets are single-quoted on purpose (expand on the PS4, not the Mac).
# shellcheck disable=SC2016,SC2029
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
HOST="${PS4_HOST:-10.0.1.7}"
USER_="${PS4_SSH_USER:-psxita}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
SHOT=1
CMD=fix

while [[ $# -gt 0 ]]; do
  case "$1" in
    fix | restart | status | stop) CMD=$1; shift ;;
    --host) HOST=$2; shift 2 ;;
    --no-shot) SHOT=0; shift ;;
    -h | --help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Unknown: $1" >&2; exit 2 ;;
  esac
done

SSH_OPTS=(-i "$KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=20
  -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=15)
rsh() { ssh "${SSH_OPTS[@]}" "$USER_@$HOST" "$@"; }

# Common remote env for talking to the :0 session.
ENV='export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/$(id -u); export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus XAUTHORITY=$HOME/.Xauthority'

remote_status() {
  rsh "$ENV"'
SP="^/app/extra/share/spotify/spotify"
n=$(pgrep -u "$(id -u)" -fc "$SP" || true); echo "spotify processes: $n"
for w in $(xdotool search --class spotify 2>/dev/null); do
  xwininfo -id "$w" | awk -v w="$w" "/Width:/{a=\$2}/Height:/{b=\$2}/Map State:/{m=\$3}END{if(a*b>40000) print \"main window:\", w, a\"x\"b, m}"
done
gdbus introspect --session -d org.freedesktop.portal.Desktop -o /org/freedesktop/portal/desktop 2>/dev/null |
  grep -oE "interface org.freedesktop.portal.(OpenURI|Secret)" | sed "s/^interface /portal: /"
pgrep -x gnome-keyring-d >/dev/null && echo "gnome-keyring: running" || echo "gnome-keyring: NOT running"
[ -s ~/.local/share/keyrings/default ] && echo "keyring default: set" || echo "keyring default: MISSING (first login will prompt)"
echo "logged-in user prefs: $(ls -d ~/.var/app/com.spotify.Client/config/spotify/Users/*-user 2>/dev/null | wc -l)"
tail -3 /tmp/ps4-spotify-launch.log 2>/dev/null | grep -v KMS: | cut -c1-160 || true'
}

remote_stop() {
  rsh "$ENV"'
flatpak kill com.spotify.Client 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -u "$(id -u)" -f "^/app/extra/share/spotify/spotify" >/dev/null || break; sleep 0.25; done
pkill -KILL -u "$(id -u)" -f "^/app/extra/share/spotify/spotify" 2>/dev/null || true
echo stopped'
}

remote_start() {
  # Launch detached via the launcher; wait for the MAIN window to become viewable.
  rsh "$ENV"'
rm -f "$XDG_RUNTIME_DIR/ps4-spotify-launch.stamp"
setsid nohup "$HOME/.local/bin/spotify" >/dev/null 2>&1 </dev/null &
for i in $(seq 1 60); do
  for w in $(xdotool search --class spotify 2>/dev/null); do
    s=$(xwininfo -id "$w" | awk "/Width:/{a=\$2}/Height:/{b=\$2}/Map State:/{m=\$3}END{if(a*b>40000) print m}")
    [ "$s" = IsViewable ] && { echo "window up after ${i}s"; exit 0; }
  done
  sleep 1
done
echo "WARN: no Spotify window after 60s (see /tmp/ps4-spotify-launch.log)"; exit 1'
}

remote_fix() {
  echo "=== push + run installer on $HOST ==="
  scp -q "${SSH_OPTS[@]}" "$REPO/scripts/linux-postinstall/install-spotify-native-ps4.sh" \
    "$USER_@$HOST:/tmp/install-spotify-native-ps4.sh"
  rsh 'sudo -n bash /tmp/install-spotify-native-ps4.sh'
  echo "=== portal + keyring ==="
  rsh "$ENV"'
systemctl --user daemon-reload
for s in xdg-desktop-portal-gtk xdg-desktop-portal; do
  systemctl --user show -p Environment "$s" | grep -q XDG_CURRENT_DESKTOP=GNOME ||
    systemctl --user restart "$s" 2>/dev/null || true
done
gdbus introspect --session -d org.freedesktop.portal.Desktop -o /org/freedesktop/portal/desktop 2>/dev/null |
  grep -q portal.OpenURI || { systemctl --user restart xdg-desktop-portal-gtk xdg-desktop-portal; sleep 2; }
pgrep -x gnome-keyring-d >/dev/null ||
  (setsid nohup gnome-keyring-daemon --start --foreground --components=secrets >/dev/null 2>&1 </dev/null &)
echo ok'
}

shot() {
  ((SHOT)) || return 0
  mkdir -p "$REPO/tmp"
  local out
  out="$REPO/tmp/ps4-spotify-$(date +%H%M%S).png"
  if bash "$REPO/scripts/macos-ps4-hdmi-screenshot.sh" "$HOST" "$out" >/dev/null 2>&1; then
    echo "screenshot: $out"
  fi
}

case "$CMD" in
  status) remote_status ;;
  stop) remote_stop ;;
  restart)
    remote_stop
    remote_start || true
    sleep 8; shot; remote_status
    ;;
  fix)
    remote_fix
    remote_stop
    remote_start || true
    sleep 8; shot; remote_status
    ;;
esac

#!/usr/bin/env bash
# Spotify network/link fixes on PS4 Arch. Called by install-spotify-snap-ps4.sh.
# Root cause 1 (2026-12-22): the router advertises an IPv6 default route but upstream IPv6 is
# dead (100% loss). DNS answers AAAA first, Spotify connects over v6 and hangs (blank "..."
# window). Root cause 2: x-scheme-handler/spotify pointed at chromium, so spotify: callbacks
# looped in the browser. (The Flatpak client still stalled after "Login succeeded" with these
# fixed — the snap --devmode client is what logs in; see docs/PS4-SPOTIFY.md.)
# Safe for the network failsafe: no NetworkManager restart, IPv4 untouched.
# Usage: sudo bash fix-spotify-login-ps4.sh [user]
set -euo pipefail
U="${1:-${SUDO_USER:-psxita}}"
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
H="$(getent passwd "$U" | cut -d: -f6)"

cat >/etc/sysctl.d/98-ps4-no-ipv6.conf <<'EOF'
# PS4: upstream IPv6 is dead (RA gives a default route, 100% loss). Apps that try v6 first
# hang: Spotify login, pacman mirrors. 2026-12-22.
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
# keep ::1 — loopback-only IPv6 is harmless and some apps bind [::1]
net.ipv6.conf.lo.disable_ipv6 = 0
EOF
sysctl -q -p /etc/sysctl.d/98-ps4-no-ipv6.conf

if ! grep -q '^precedence ::ffff:0:0/96' /etc/gai.conf 2>/dev/null; then
  printf '%s\n' '# PS4: prefer IPv4 (IPv6 upstream is dead)' 'precedence ::ffff:0:0/96  100' >>/etc/gai.conf
fi

# spotify: link handler → whichever client is installed (our launcher's .desktop wins)
if [[ -f "$H/.local/share/applications/spotify.desktop" ]]; then
  handler=spotify.desktop
elif [[ -f /var/lib/snapd/desktop/applications/spotify_spotify.desktop ]]; then
  handler=spotify_spotify.desktop
else
  handler=com.spotify.Client.desktop
fi
runuser -l "$U" -c "xdg-mime default $handler x-scheme-handler/spotify" || true

# Stale Chromium singleton (pid reuse) makes a new launch exit silently.
if ! pgrep -u "$U" -f '^(/snap/spotify/|/app/extra/share/spotify/)' >/dev/null; then
  rm -f "$H/snap/spotify/common/.cache/spotify/"Singleton{Lock,Socket,Cookie} \
        "$H/.var/app/com.spotify.Client/cache/spotify/"Singleton{Lock,Socket,Cookie}
fi
echo "OK: IPv6 off, IPv4 preferred, $(grep -h '^x-scheme-handler/spotify=' "$H/.config/mimeapps.list" || echo 'spotify: handler NOT set')"

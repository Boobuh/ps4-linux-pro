#!/usr/bin/env bash
# Spotify (Flatpak) login on PS4 Arch: QR / phone confirm / Facebook never completed.
# Root cause (2026-12-22): the router advertises an IPv6 default route but upstream IPv6 is
# dead (100% loss). DNS answers AAAA first, Spotify's client connects over v6 and hangs:
# blank "..." window, and the login confirmation poll never arrives.
# Also x-scheme-handler/spotify pointed at chromium, so spotify: callbacks looped in the browser.
# Safe for the network failsafe: no NetworkManager restart, IPv4 untouched.
# Usage: sudo bash fix-spotify-login-ps4.sh [user]
set -euo pipefail
U="${1:-${SUDO_USER:-psxita}}"
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

cat >/etc/sysctl.d/98-ps4-no-ipv6.conf <<'EOF'
# PS4: upstream IPv6 is dead (RA gives a default route, 100% loss). Apps that try v6 first
# hang: Spotify login (phone/QR confirm never arrives), pacman mirrors. 2026-12-22.
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
EOF
sysctl -q -p /etc/sysctl.d/98-ps4-no-ipv6.conf

if ! grep -q '^precedence ::ffff:0:0/96' /etc/gai.conf 2>/dev/null; then
  printf '%s\n' '# PS4: prefer IPv4 (IPv6 upstream is dead)' 'precedence ::ffff:0:0/96  100' >>/etc/gai.conf
fi

runuser -l "$U" -c "xdg-mime default com.spotify.Client.desktop x-scheme-handler/spotify" || true
# Stale Chromium singleton (pid namespace reuse) makes a new launch exit silently.
if ! pgrep -u "$U" -f '^/app/extra' >/dev/null; then
  rm -f "/home/$U/.var/app/com.spotify.Client/cache/spotify/"Singleton{Lock,Socket,Cookie}
fi
echo "OK: IPv6 off, IPv4 preferred, $(grep -h '^x-scheme-handler/spotify=' "/home/$U/.config/mimeapps.list" || echo 'spotify: handler NOT set')"

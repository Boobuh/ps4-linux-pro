#!/usr/bin/env bash
# Install Docker Engine on psxitarch (PS4 Arch) and allow user psxita to use it.
# Note: ~4GiB RAM — prefer slim containers; keep zram/swap healthy.
set -euo pipefail

U="${SUDO_USER:-psxita}"

pacman -Sy --noconfirm --needed docker docker-compose docker-buildx 2>/dev/null \
  || pacman -Sy --noconfirm --needed docker docker-compose

# Not WantedBy=multi-user: that put docker on the desktop critical path (~24s).
# The timer starts it once graphical.target is up. Start now for this install.
_timer_src="$(cd "$(dirname "$0")" && pwd)/ps4-docker-after-desktop.timer"
if [[ ! -f "$_timer_src" ]]; then
  echo "missing $_timer_src — refusing to enable docker on multi-user" >&2
  exit 1
fi
install -m 644 "$_timer_src" /etc/systemd/system/ps4-docker-after-desktop.timer
systemctl daemon-reload
systemctl enable ps4-docker-after-desktop.timer
systemctl disable docker.service
unset _timer_src

if id "$U" >/dev/null 2>&1; then
  usermod -aG docker "$U"
fi

# Mild defaults for low-RAM console.
# 2026-12-20: the PS4 kernel has no ip_tables / bridge modules → dockerd died with
# "failed to create NAT chain DOCKER" and systemd retried it ~17× per boot (during desktop
# prep). No iptables + no default bridge → starts in ~2 s; containers use --network host.
mkdir -p /etc/docker
if [[ ! -f /etc/docker/daemon.json ]] || ! grep -q '"iptables": false' /etc/docker/daemon.json; then
  cat >/etc/docker/daemon.json <<'JSON'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true,
  "iptables": false,
  "ip6tables": false,
  "bridge": "none"
}
JSON
fi
systemctl reset-failed docker.service docker.socket 2>/dev/null || true
systemctl restart docker.service || { journalctl -u docker -n 20 --no-pager; exit 1; }

docker version
docker compose version 2>/dev/null || docker-compose version 2>/dev/null || true
echo "Docker OK. User $U is in group docker (re-login / new session for group to apply)."

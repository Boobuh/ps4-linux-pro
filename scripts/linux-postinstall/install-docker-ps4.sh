#!/usr/bin/env bash
# Install Docker Engine on psxitarch (PS4 Arch) and allow user psxita to use it.
# Note: ~4GiB RAM — prefer slim containers; keep zram/swap healthy.
set -euo pipefail

U="${SUDO_USER:-psxita}"

pacman -Sy --noconfirm --needed docker docker-compose docker-buildx 2>/dev/null \
  || pacman -Sy --noconfirm --needed docker docker-compose

systemctl enable --now docker.service

if id "$U" >/dev/null 2>&1; then
  usermod -aG docker "$U"
fi

# Mild defaults for low-RAM console
mkdir -p /etc/docker
if [[ ! -f /etc/docker/daemon.json ]]; then
  cat >/etc/docker/daemon.json <<'JSON'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true
}
JSON
  systemctl restart docker.service
fi

docker version
docker compose version 2>/dev/null || docker-compose version 2>/dev/null || true
echo "Docker OK. User $U is in group docker (re-login / new session for group to apply)."

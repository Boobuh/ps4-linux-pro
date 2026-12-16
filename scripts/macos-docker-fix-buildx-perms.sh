#!/usr/bin/env bash
# Docker buildx lock is often root:staff or Apple:staff while CLI runs as you — causes:
#   ERROR: open ~/.docker/buildx/.lock: permission denied
set -euo pipefail

me="$(whoami)"
buildx="${HOME}/.docker/buildx"
lock="${buildx}/.lock"

if [[ ! -d "$buildx" ]]; then
  echo "OK: no $buildx (buildx not used yet)"
  exit 0
fi

if [[ -w "$lock" ]] 2>/dev/null || [[ ! -e "$lock" ]]; then
  echo "OK: $lock is writable for $me"
  exit 0
fi

owner="$(stat -f '%Su' "$lock" 2>/dev/null || true)"
echo "buildx lock not writable for $me (owner: ${owner:-unknown})" >&2
echo "Fixing ownership of $buildx …" >&2
if chown -R "$me:$(id -gn)" "$buildx" 2>/dev/null; then
  echo "OK — chown without sudo"
  exit 0
fi
echo "Need sudo once:" >&2
sudo chown -R "$me:$(id -gn)" "$buildx"
echo "OK — buildx owned by $me. Retry: bash scripts/macos-docker-ubuntu-build-image.sh"
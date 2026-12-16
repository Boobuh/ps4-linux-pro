#!/usr/bin/env bash
# Put Docker Desktop's CLI on PATH (symlinks). Safe if Docker.app is installed.
set -euo pipefail

DOCKER_APP_BIN="/Applications/Docker.app/Contents/Resources/bin"
LINK_DIR="${LINK_DIR:-$HOME/.local/bin}"

if [[ ! -x "$DOCKER_APP_BIN/docker" ]]; then
  echo "Missing $DOCKER_APP_BIN/docker — install Docker Desktop first." >&2
  exit 1
fi

mkdir -p "$LINK_DIR"
for cmd in docker docker-compose docker-credential-desktop docker-credential-osxkeychain; do
  [[ -x "$DOCKER_APP_BIN/$cmd" ]] || continue
  ln -sf "$DOCKER_APP_BIN/$cmd" "$LINK_DIR/$cmd"
done

REPO_BIN="$(cd "$(dirname "$0")/.." && pwd)/tools/bin"
mkdir -p "$REPO_BIN"
ln -sf "$DOCKER_APP_BIN/docker" "$REPO_BIN/docker"
[[ -x "$DOCKER_APP_BIN/docker-compose" ]] && ln -sf "$DOCKER_APP_BIN/docker-compose" "$REPO_BIN/docker-compose"

echo "OK — docker linked into:"
echo "  $LINK_DIR"
echo "  $REPO_BIN"
echo ""
echo "Add to shell (~/.zshrc):"
echo "  export PATH=\"$LINK_DIR:$REPO_BIN:\$PATH\""
echo ""
export PATH="$LINK_DIR:$REPO_BIN:$PATH"
docker version 2>/dev/null | head -3 || true
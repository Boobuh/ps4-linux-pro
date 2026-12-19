# shellcheck shell=bash
# Source before docker calls (macOS: Docker Desktop + repo tools on PATH).
_docker_env_dir="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
# shellcheck source=repo-path.sh
source "$_docker_env_dir/repo-path.sh"
_docker_repo="$(cd "$_docker_env_dir/../.." && pwd)"

for _d in \
  "/Applications/Docker.app/Contents/Resources/bin" \
  "${HOME}/.docker/bin"
do
  if [[ -x "$_d/docker" ]]; then
    export PATH="$_d:$PATH"
    break
  fi
done
unset _d _docker_env_dir _docker_repo

if command -v docker >/dev/null 2>&1; then
  return 0 2>/dev/null || exit 0
fi

echo "docker: command not found" >&2
echo "Install Docker Desktop, start it, then run:" >&2
echo "  bash scripts/macos-install-docker-cli.sh" >&2
echo "Or once per terminal:" >&2
echo '  export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"' >&2
if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  exit 127
fi
return 127 2>/dev/null || exit 127
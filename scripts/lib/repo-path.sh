# shellcheck shell=bash
# Canonical PATH for this repo (tools/bin, Homebrew, ~/.local). Safe to source anywhere.
_repo_path_lib="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
_repo_path_root="$(cd "$_repo_path_lib/../.." && pwd)"
export PATH="$_repo_path_root/tools/bin:${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
unset _repo_path_lib _repo_path_root
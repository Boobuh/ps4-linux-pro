# shellcheck shell=bash
# Use for shared/cross-user checkouts without touching global git config.
# shellcheck disable=SC2034
REPO_GIT_SAFE=(git -c safe.directory="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)")
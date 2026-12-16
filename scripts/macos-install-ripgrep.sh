#!/usr/bin/env bash
# Put ripgrep (rg) on PATH: repo tools/bin + ~/.local/bin (like docker CLI).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_BIN="$ROOT/tools/bin"
LINK_DIR="${LINK_DIR:-$HOME/.local/bin}"

install_ripgrep() {
	if [[ "$(uname -s)" == Darwin ]] && command -v brew >/dev/null 2>&1; then
		brew list ripgrep >/dev/null 2>&1 || brew install ripgrep
		return 0
	fi
	if command -v apt-get >/dev/null 2>&1; then
		sudo apt-get update -qq && sudo apt-get install -y -qq ripgrep
		return 0
	fi
	return 1
}

RG_SRC=""
for c in /opt/homebrew/bin/rg /usr/local/bin/rg; do
	[[ -x "$c" ]] && RG_SRC="$c" && break
done
if [[ -z "$RG_SRC" ]]; then
	install_ripgrep || {
		echo "Could not install ripgrep. On macOS: brew install ripgrep" >&2
		exit 1
	}
	for c in /opt/homebrew/bin/rg /usr/local/bin/rg; do
		[[ -x "$c" ]] && RG_SRC="$c" && break
	done
fi
[[ -n "$RG_SRC" ]] || { echo "ripgrep installed but rg binary not found" >&2; exit 1; }

mkdir -p "$LINK_DIR" "$REPO_BIN"
chmod +x "$REPO_BIN/rg"
ln -sf "$RG_SRC" "$LINK_DIR/rg"

# shellcheck source=lib/repo-path.sh
source "$ROOT/scripts/lib/repo-path.sh"
export PATH="$REPO_BIN:$LINK_DIR:$PATH"

echo "OK — rg ($("$REPO_BIN/rg" --version | head -1))"
echo "  $REPO_BIN/rg"
echo "  $LINK_DIR/rg -> $RG_SRC"
echo ""
echo "Add to ~/.zshrc (once):"
echo "  export PATH=\"$REPO_BIN:$LINK_DIR:\$PATH\""
#!/usr/bin/env bash
# Append repo tools/bin + ~/.local/bin to ~/.zshrc if not already present.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_BIN="$ROOT/tools/bin"
LINK_DIR="${HOME}/.local/bin"
MARK="# ps4-linux-pro dev PATH"
# tools/bin/git wraps git -c safe.directory= for /Users/Shared ownership
LINE="export PATH=\"$REPO_BIN:$LINK_DIR:\$PATH\""

shell_rc="${ZDOTDIR:-$HOME}/.zshrc"
[[ -f "$shell_rc" ]] || touch "$shell_rc"

if grep -qF "$MARK" "$shell_rc" 2>/dev/null; then
	echo "Already configured in $shell_rc"
else
	{
		echo ""
		echo "$MARK"
		echo "$LINE"
	} >>"$shell_rc"
	echo "Appended to $shell_rc"
fi

mkdir -p "$LINK_DIR" "$REPO_BIN"
chmod +x "$REPO_BIN/rg" 2>/dev/null || true

echo "Run: source $shell_rc   (or open a new terminal)"
echo "Verify: which rg   → $REPO_BIN/rg or $LINK_DIR/rg"
#!/usr/bin/env bash
# Optional: put Homebrew on PATH when it exists (Apple Silicon or Intel).
# PS4 Linux workflows do NOT require Homebrew — ssh/expect/curl are enough.
# Usage: source scripts/macos-brew-path.sh
for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if [[ -x "$brew" ]]; then
    eval "$("$brew" shellenv)"
    return 0 2>/dev/null || exit 0
  fi
done
return 1 2>/dev/null || exit 1
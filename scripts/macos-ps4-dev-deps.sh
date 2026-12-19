#!/usr/bin/env bash
# Mac-side tools for ps4-linux-remote (no Homebrew required).
set -euo pipefail

missing=()
for c in ssh scp curl python3 expect; do
  command -v "$c" >/dev/null || missing+=("$c")
done
if ((${#missing[@]})); then
  echo "Missing: ${missing[*]} — install Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

if ! python3 -c 'import PIL' 2>/dev/null; then
  echo "Installing Pillow for fb→PNG screenshots (pip --user)…"
  python3 -m pip install --user pillow
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
chmod +x "$ROOT/tools/bin/rg" 2>/dev/null || true
if ! "$ROOT/tools/bin/rg" --version >/dev/null 2>&1; then
  echo "Installing ripgrep (rg) for log grepping…"
  bash "$ROOT/scripts/macos-install-ripgrep.sh" || true
fi
# shellcheck source=lib/docker-env.sh
set +e
source "$ROOT/scripts/lib/docker-env.sh" 2>/dev/null
set -e
if command -v rg >/dev/null 2>&1; then
  echo "OK: rg ($(rg --version 2>/dev/null | head -1))"
else
  echo "rg: not ready — run: bash scripts/macos-install-ripgrep.sh" >&2
fi
if command -v docker >/dev/null 2>&1; then
  echo "OK: docker ($(docker version --format '{{.Client.Version}}' 2>/dev/null || echo found))"
else
  echo "Docker CLI: not on PATH — run: bash scripts/macos-install-docker-cli.sh" >&2
  echo "  (Docker Desktop app must be installed under /Applications/Docker.app)" >&2
fi

echo "Installing shellcheck + shfmt + bats (shell lint and tests)…"
bash "$ROOT/scripts/macos-install-shell-linters.sh" || true
if [[ -x "$ROOT/tools/bin/shellcheck" ]]; then
  echo "OK: shellcheck ($("$ROOT/tools/bin/shellcheck" --version | awk '/version:/{print $2}'))"
else
  echo "shellcheck: missing — run: bash scripts/macos-install-shell-linters.sh" >&2
fi
if [[ -x "$ROOT/tools/bin/shfmt" ]]; then
  echo "OK: shfmt ($("$ROOT/tools/bin/shfmt" -version))"
else
  echo "shfmt: missing — run: bash scripts/macos-install-shell-linters.sh" >&2
fi
if [[ -x "$ROOT/tools/bin/bats" ]]; then
  echo "OK: bats ($("$ROOT/tools/bin/bats" --version))"
else
  echo "bats: missing — run: bash scripts/macos-install-shell-linters.sh" >&2
fi

echo "Installing SwiftLint + clang-tidy + cppcheck + clang-format…"
bash "$ROOT/scripts/macos-install-swift-cpp-linters.sh" || true
for c in swiftlint clang-tidy clang-format cppcheck; do
  if [[ -x "$ROOT/tools/bin/$c" ]]; then
    echo "OK: $c"
  else
    echo "$c: missing — run: bash scripts/macos-install-swift-cpp-linters.sh" >&2
  fi
done

echo "OK: ssh, scp, curl, expect, python3 (+ Pillow if needed). Homebrew is optional."
echo "Lint gate: bash scripts/lint-all.sh   (or --quick)"
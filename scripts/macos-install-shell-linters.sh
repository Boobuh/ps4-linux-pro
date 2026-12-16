#!/usr/bin/env bash
# Install shellcheck + shfmt into repo tools/bin (no Homebrew required).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/tools/bin"
mkdir -p "$BIN" "$ROOT/tmp/lint-tools"
cd "$ROOT/tmp/lint-tools"

ARCH=$(uname -m)
SC_VER=0.10.0
SHFMT_VER=3.10.0

if [[ "$(uname -s)" == Darwin ]] && command -v brew >/dev/null 2>&1; then
  brew list shellcheck >/dev/null 2>&1 || brew install shellcheck
  brew list shfmt >/dev/null 2>&1 || brew install shfmt
  for c in /opt/homebrew/bin/shellcheck /usr/local/bin/shellcheck; do
    [[ -x "$c" ]] && cp -f "$c" "$BIN/shellcheck" && break
  done
  for c in /opt/homebrew/bin/shfmt /usr/local/bin/shfmt; do
    [[ -x "$c" ]] && cp -f "$c" "$BIN/shfmt" && break
  done
fi

if [[ ! -x "$BIN/shellcheck" ]]; then
  if [[ "$ARCH" == arm64 ]]; then SC_ARCH=aarch64; else SC_ARCH=x86_64; fi
  curl -fL --progress-bar -o shellcheck.tar.xz \
    "https://github.com/koalaman/shellcheck/releases/download/v${SC_VER}/shellcheck-v${SC_VER}.darwin.${SC_ARCH}.tar.xz"
  tar -xJf shellcheck.tar.xz
  cp -f "shellcheck-v${SC_VER}/shellcheck" "$BIN/shellcheck"
  chmod +x "$BIN/shellcheck"
fi

if [[ ! -x "$BIN/shfmt" ]]; then
  if [[ "$ARCH" == arm64 ]]; then SF_ARCH=arm64; else SF_ARCH=amd64; fi
  curl -fL --progress-bar -o "$BIN/shfmt" \
    "https://github.com/mvdan/sh/releases/download/v${SHFMT_VER}/shfmt_v${SHFMT_VER}_darwin_${SF_ARCH}"
  chmod +x "$BIN/shfmt"
fi

echo "OK — shellcheck ($("$BIN/shellcheck" --version | awk '/version:/{print $2}'))"
echo "OK — shfmt ($("$BIN/shfmt" -version))"
echo "  $BIN/shellcheck"
echo "  $BIN/shfmt"
echo "Add once: export PATH=\"$BIN:\$PATH\""

#!/usr/bin/env bash
# Install Swift + C/C++ linters into tools/ (no Homebrew required).
# Swift: SwiftLint (portable) + Xcode swift-format
# C/C++: clang-format (Xcode), clang-tidy (pip), cppcheck (built from source)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/tools/bin"
SHARE="$ROOT/tools/share/cppcheck"
STAGING="$ROOT/tmp/lint-tools"
mkdir -p "$BIN" "$SHARE" "$STAGING"
export PATH="$BIN:$PATH"

SWIFTLINT_VER=0.65.1
CPPCHECK_VER=2.17.1
CLANG_TIDY_PIP=20.1.0
CLANG_FORMAT_PIP=20.1.8

ARCH=$(uname -m)
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This installer targets macOS (Darwin)." >&2
  exit 1
fi

# --- SwiftLint (portable macOS universal) ---
if [[ ! -x "$BIN/swiftlint" ]] || ! "$BIN/swiftlint" version 2>/dev/null | grep -q "$SWIFTLINT_VER"; then
  echo "Installing SwiftLint ${SWIFTLINT_VER}…"
  curl -fL --progress-bar -o "$STAGING/portable_swiftlint.zip" \
    "https://github.com/realm/SwiftLint/releases/download/${SWIFTLINT_VER}/portable_swiftlint.zip"
  rm -rf "$STAGING/portable-swiftlint"
  mkdir -p "$STAGING/portable-swiftlint"
  unzip -qo "$STAGING/portable_swiftlint.zip" -d "$STAGING/portable-swiftlint"
  cp -f "$STAGING/portable-swiftlint/swiftlint" "$BIN/swiftlint"
  chmod +x "$BIN/swiftlint"
fi

# --- Xcode swift-format ---
XC_BIN="$(xcode-select -p 2>/dev/null)/Toolchains/XcodeDefault.xctoolchain/usr/bin"
if [[ -x "$XC_BIN/swift-format" ]]; then
  ln -sfn "$XC_BIN/swift-format" "$BIN/swift-format"
else
  echo "WARN: Xcode swift-format not found (xcode-select --install?)" >&2
fi

# --- clang-format wrapper (prefer Xcode) ---
cat >"$BIN/clang-format" <<'EOF'
#!/usr/bin/env bash
TOOLS="$(cd "$(dirname "$0")/.." && pwd)"
XC="$(xcode-select -p 2>/dev/null)/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang-format"
if [[ -x "$XC" ]]; then
  exec "$XC" "$@"
fi
if [[ -x "$TOOLS/lint-venv/bin/clang-format" ]]; then
  exec "$TOOLS/lint-venv/bin/clang-format" "$@"
fi
echo "clang-format missing — run: bash scripts/macos-install-swift-cpp-linters.sh" >&2
exit 127
EOF
chmod +x "$BIN/clang-format"

# --- clang-tidy via pip venv ---
VENV="$ROOT/tools/lint-venv"
if [[ ! -x "$VENV/bin/clang-tidy" ]]; then
  echo "Installing clang-tidy ${CLANG_TIDY_PIP} into tools/lint-venv…"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip
  "$VENV/bin/pip" install -q "clang-tidy==${CLANG_TIDY_PIP}" "clang-format==${CLANG_FORMAT_PIP}"
fi
cat >"$BIN/clang-tidy" <<'EOF'
#!/usr/bin/env bash
TOOLS="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$TOOLS/lint-venv/bin/clang-tidy"
[[ -x "$BIN" ]] || { echo "clang-tidy missing — run: bash scripts/macos-install-swift-cpp-linters.sh" >&2; exit 127; }
exec "$BIN" "$@"
EOF
chmod +x "$BIN/clang-tidy"

# --- cppcheck (make build; no cmake/Homebrew) ---
need_cppcheck=0
if [[ ! -x "$BIN/cppcheck" ]]; then
  need_cppcheck=1
elif ! "$BIN/cppcheck" --version 2>/dev/null | grep -q "$CPPCHECK_VER"; then
  need_cppcheck=1
fi
if ((need_cppcheck)); then
  echo "Building cppcheck ${CPPCHECK_VER}…"
  cd "$STAGING"
  curl -fL --progress-bar -o "cppcheck-${CPPCHECK_VER}.tar.gz" \
    "https://github.com/danmar/cppcheck/archive/refs/tags/${CPPCHECK_VER}.tar.gz"
  rm -rf "cppcheck-${CPPCHECK_VER}"
  tar -xzf "cppcheck-${CPPCHECK_VER}.tar.gz"
  cd "cppcheck-${CPPCHECK_VER}"
  make -j"$(sysctl -n hw.ncpu 2>/dev/null || echo 4)" MATCHCOMPILER=yes FILESDIR="$SHARE"
  cp -f cppcheck "$BIN/cppcheck"
  chmod +x "$BIN/cppcheck"
  mkdir -p "$SHARE"
  cp -a cfg "$SHARE/"
  [[ -d platforms ]] && cp -a platforms "$SHARE/" || true
fi

echo "OK — swiftlint ($("$BIN/swiftlint" version))"
if [[ -x "$BIN/swift-format" ]]; then
  echo "OK — swift-format ($("$BIN/swift-format" --version 2>/dev/null | head -1))"
fi
echo "OK — clang-format ($("$BIN/clang-format" --version | head -1))"
echo "OK — clang-tidy ($("$BIN/clang-tidy" --version | head -2 | tr '\n' ' '))"
echo "OK — cppcheck ($("$BIN/cppcheck" --version))"
echo "Add once: export PATH=\"$BIN:\$PATH\""

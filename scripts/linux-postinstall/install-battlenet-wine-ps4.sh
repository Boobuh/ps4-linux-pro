#!/bin/bash
# Battle.net on psxitarch via Wine Staging runner (not system wine 6.15).
# Prefers ~/Games/runners/wine-11.23-staging-amd64. Skips Wine Mono/Gecko prompts.
set -euo pipefail

GAME_USER="${SUDO_USER:-${GAME_USER:-psxita}}"
if [[ "$(id -u)" -eq 0 ]]; then
  exec sudo -u "$GAME_USER" env HOME="$(getent passwd "$GAME_USER" | cut -d: -f6)" bash "$0" "$@"
fi

HOME_DIR="${HOME:-$(getent passwd "$GAME_USER" | cut -d: -f6)}"
GAMEDIR="$HOME_DIR/Games/battlenet"
RUNNER="${WINE_RUNNER:-$HOME_DIR/Games/runners/wine-11.23-staging-amd64}"
SETUP="${BATTLENET_SETUP:-$HOME_DIR/Downloads/Battle.net-Setup.exe}"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
LAUNCHER_REL='Program Files (x86)/Battle.net/Battle.net Launcher.exe'

if [[ ! -x "$RUNNER/bin/wine" ]]; then
  echo "Missing Wine runner: $RUNNER/bin/wine" >&2
  echo "Extract wine-11.23-staging-amd64 under ~/Games/runners/ first." >&2
  exit 1
fi
if [[ ! -f "$SETUP" ]]; then
  echo "Missing installer: $SETUP" >&2
  exit 1
fi

export PATH="$RUNNER/bin:$PATH"
export LD_LIBRARY_PATH="$RUNNER/lib:${LD_LIBRARY_PATH:-}"
export WINEPREFIX="$GAMEDIR"
export WINEARCH=win64
export WINE_SIMULATE_WRITECOPY=1
export WINEDLLOVERRIDES="mscoree,mshtml,locationapi=d"
export WINEDEBUG="${WINEDEBUG:--all}"
export DISPLAY="${DISPLAY:-:0}"

mkdir -p "$GAMEDIR" "$BIN_DIR" "$DESKTOP_DIR"

if [[ ! -f "$GAMEDIR/drive_c/windows/system32/kernel32.dll" ]]; then
  echo "Creating Wine prefix at $GAMEDIR …"
  wine wineboot --init
fi

cp -f "$SETUP" "$GAMEDIR/drive_c/Battle.net-Setup.exe"
LAUNCHER="$GAMEDIR/drive_c/$LAUNCHER_REL"

write_launcher() {
  # Baikal/Mesa: DXVK 3 needs Vulkan 1.3 (unavailable). Disable winevulkan,
  # force llvmpipe, HardwareAcceleration=false in Battle.net.config.
  # That path shows the Login window (email field) without crashing.
  cat >"$BIN_DIR/battlenet" <<'EOF'
#!/bin/bash
set -euo pipefail
WINEBIN="$HOME/Games/runners/wine-11.23-staging-amd64"
export PATH="$WINEBIN/bin:$PATH"
export LD_LIBRARY_PATH="$WINEBIN/lib:${LD_LIBRARY_PATH:-}"
export WINEPREFIX="$HOME/Games/battlenet"
export WINEARCH=win64
export WINEDLLOVERRIDES="mscoree,mshtml,locationapi,winevulkan=d"
export WINEDEBUG="${WINEDEBUG:--all}"
export DISPLAY="${DISPLAY:-:0}"
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_GL_VERSION_OVERRIDE=3.3
export MESA_GLSL_VERSION_OVERRIDE=330
export SDL_VIDEODRIVER=x11
CFG="$WINEPREFIX/drive_c/users/$USER/AppData/Roaming/Battle.net/Battle.net.config"
if [[ -f "$CFG" ]] && command -v python3 >/dev/null; then
  python3 - "$CFG" <<'PY' 2>/dev/null || true
import json, sys
p = sys.argv[1]
try:
    cfg = json.load(open(p))
except Exception:
    raise SystemExit(0)
cfg.setdefault("Client", {})["HardwareAcceleration"] = "false"
json.dump(cfg, open(p, "w"), indent=4)
open(p, "a").write("\n")
PY
fi
LAUNCHER="$WINEPREFIX/drive_c/Program Files (x86)/Battle.net/Battle.net Launcher.exe"
if [[ ! -f "$LAUNCHER" ]]; then
  LAUNCHER=$(find "$WINEPREFIX/drive_c" -iname 'Battle.net Launcher.exe' ! -path '*/.extract/*' 2>/dev/null | head -1 || true)
fi
[[ -n "${LAUNCHER:-}" && -f "$LAUNCHER" ]] || { echo "Battle.net not installed — run install-battlenet-wine-ps4.sh"; exit 1; }
# Virtual desktop: JWM otherwise leaves battle.net.exe UnMapped (tiny/invisible)
CMD=(wine explorer /desktop=BattleNet,1280x800 "$LAUNCHER")
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 2560M -- "${CMD[@]}" "$@"
fi
exec "${CMD[@]}" "$@"
EOF
  chmod 755 "$BIN_DIR/battlenet"
  # Real Battle.net icon extracted from Battle.net.exe (or reuse if present)
ICON_DST="$HOME_DIR/.local/share/icons/hicolor/256x256/apps/battlenet.png"
if [[ ! -f "$ICON_DST" ]]; then
  mkdir -p "$(dirname "$ICON_DST")" "$HOME_DIR/.icons/jwm"
  BNEXE="$GAMEDIR/drive_c/Program Files (x86)/Battle.net/Battle.net.exe"
  if command -v wrestool >/dev/null && command -v icotool >/dev/null && [[ -f "$BNEXE" ]]; then
    tmp=$(mktemp -d)
    wrestool -x -t14 -o "$tmp" "$BNEXE" 2>/dev/null || true
    ico=$(ls "$tmp"/*.ico 2>/dev/null | head -1 || true)
    if [[ -n "$ico" ]]; then
      icotool -x -o "$tmp" "$ico" 2>/dev/null || true
      best=$(ls -S "$tmp"/*256x256*.png "$tmp"/*128x128*.png "$tmp"/*.png 2>/dev/null | head -1 || true)
      [[ -n "$best" ]] && cp -f "$best" "$ICON_DST"
      small=$(ls -S "$tmp"/*48x48*.png 2>/dev/null | head -1 || true)
      [[ -n "$small" ]] && cp -f "$small" "$HOME_DIR/.icons/jwm/battlenet.png"
    fi
    rm -rf "$tmp"
  fi
fi
[[ -f "$ICON_DST" ]] || ICON_DST=applications-games
cat >"$DESKTOP_DIR/battlenet.desktop" <<EOF
[Desktop Entry]
Name=Battle.net
Comment=Blizzard (Wine 11.23 Staging)
Exec=$BIN_DIR/battlenet
Icon=$ICON_DST
Type=Application
Categories=Game;
StartupWMClass=battle.net.exe
Terminal=false
EOF
  mkdir -p "$HOME_DIR/Desktop"
  cp -f "$DESKTOP_DIR/battlenet.desktop" "$HOME_DIR/Desktop/battlenet.desktop"
  chmod 755 "$HOME_DIR/Desktop/battlenet.desktop"
}

write_launcher

if [[ -f "$LAUNCHER" ]]; then
  echo "OK — already installed. Launch: battlenet"
  exit 0
fi

echo "Running Battle.net Setup (GUI). Dismiss Wine Mono if it pops up."
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  /usr/local/bin/ps4-run-heavy 2560M -- wine "$GAMEDIR/drive_c/Battle.net-Setup.exe"
else
  wine "$GAMEDIR/drive_c/Battle.net-Setup.exe"
fi

if [[ ! -f "$LAUNCHER" ]]; then
  echo "Setup finished but Launcher missing: $LAUNCHER" >&2
  exit 1
fi
write_launcher
echo "OK — launch: battlenet  (or Desktop → Battle.net)"

#!/bin/bash
# CurseForge standalone on psxitarch (native Linux AppImage — not Overwolf/Wine).
# Points at the Battle.net WoW Forever tree when present.
set -euo pipefail

GAME_USER="${SUDO_USER:-${GAME_USER:-psxita}}"
if [[ "$(id -u)" -eq 0 ]]; then
  exec sudo -u "$GAME_USER" env HOME="$(getent passwd "$GAME_USER" | cut -d: -f6)" bash "$0" "$@"
fi

HOME_DIR="${HOME:-$(getent passwd "$GAME_USER" | cut -d: -f6)}"
APPDIR="$HOME_DIR/Games/curseforge"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
APPIMAGE_DST="$APPDIR/CurseForge.AppImage"
APPIMAGE_URL="${CURSEFORGE_APPIMAGE_URL:-https://curseforge.overwolf.com/downloads/curseforge-latest-linux.AppImage}"
# Optional pre-staged file (Mac scp / USB)
APPIMAGE_SRC="${CURSEFORGE_APPIMAGE:-$HOME_DIR/Downloads/curseforge-latest-linux.AppImage}"

WOW_FOREVER="$HOME_DIR/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_"
WOW_ADDONS="$WOW_FOREVER/Interface/AddOns"

mkdir -p "$APPDIR" "$BIN_DIR" "$DESKTOP_DIR" "$HOME_DIR/Desktop" "$HOME_DIR/.icons/jwm"

need_fuse() {
  # AppImage needs FUSE; PS4 kernels often lack it — extract instead.
  if command -v fusermount >/dev/null 2>&1 || command -v fusermount3 >/dev/null 2>&1; then
    return 1
  fi
  return 0
}

fetch_appimage() {
  if [[ -f "$APPIMAGE_SRC" ]]; then
    cp -f "$APPIMAGE_SRC" "$APPIMAGE_DST"
    echo "Using staged AppImage: $APPIMAGE_SRC"
    return 0
  fi
  echo "Downloading CurseForge AppImage…"
  curl -fL --retry 3 -o "$APPIMAGE_DST.partial" "$APPIMAGE_URL"
  mv -f "$APPIMAGE_DST.partial" "$APPIMAGE_DST"
}

extract_appimage() {
  # No-FUSE path: --appimage-extract → squashfs-root
  local extract_dir="$APPDIR/squashfs-root"
  rm -rf "$extract_dir"
  chmod +x "$APPIMAGE_DST"
  (
    cd "$APPDIR"
    "$APPIMAGE_DST" --appimage-extract >/dev/null
  )
  [[ -x "$extract_dir/AppRun" ]] || {
    echo "AppImage extract failed (need FUSE or working --appimage-extract)" >&2
    exit 1
  }
}

install_icon() {
  # Prefer Mac-exported PNG staged next to AppImage / Downloads; else AppImage extract.
  local icon_dst="$APPDIR/curseforge.png"
  local staged=(
    "${CURSEFORGE_ICON:-}"
    "$HOME_DIR/Downloads/curseforge.png"
    "$HOME_DIR/Downloads/curseforge-icon.png"
    "$(dirname "$APPIMAGE_SRC")/icons/curseforge.png"
    "$(dirname "$APPIMAGE_SRC")/curseforge.png"
    "$APPDIR/squashfs-root/usr/share/icons/hicolor/512x512/apps/curseforge.png"
    "$APPDIR/squashfs-root/curseforge.png"
  )
  local src=
  for c in "${staged[@]}"; do
    [[ -n "$c" && -f "$c" ]] || continue
    src=$c
    break
  done
  if [[ -z "$src" ]]; then
    echo "WARN: no CurseForge icon found — desktop will use applications-games" >&2
    ICON_REF=applications-games
    return 0
  fi
  cp -f "$src" "$icon_dst"
  mkdir -p "$HOME_DIR/.icons/jwm" \
    "$HOME_DIR/.local/share/icons/hicolor/256x256/apps" \
    "$HOME_DIR/.local/share/icons/hicolor/512x512/apps"
  cp -f "$icon_dst" "$HOME_DIR/.icons/jwm/curseforge.png"
  cp -f "$icon_dst" "$HOME_DIR/.local/share/icons/hicolor/512x512/apps/curseforge.png"
  cp -f "$icon_dst" "$HOME_DIR/.local/share/icons/hicolor/256x256/apps/curseforge.png" 2>/dev/null || true
  ICON_REF=$icon_dst
}

wrap_agent_host() {
  # Electron waits on agent stdout for "Server started at ws://127.0.0.1:PORT/CurseForge".
  # Soft-GL UI often starves that read; wrapper forwards stdin/out and re-emits ready lines.
  local agent_dir="$APPDIR/squashfs-root/resources/app.asar.unpacked/plugins/curse/linux"
  local host="$agent_dir/Curse.Agent.Host"
  local real="$agent_dir/Curse.Agent.Host.real"
  [[ -d "$agent_dir" && -e "$host" ]] || return 0
  if [[ ! -f "$real" ]]; then
    cp -a "$host" "$real"
  fi
  cat >"$host" <<'WRAP'
#!/usr/bin/env python3
import os, sys, socket, threading, time, subprocess
real = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Curse.Agent.Host.real")
args = [real] + sys.argv[1:]
port = to_port = None
for a in sys.argv[1:]:
    if a.startswith("--port="):
        port = int(a.split("=", 1)[1])
    elif a.startswith("--to-port="):
        to_port = int(a.split("=", 1)[1])
proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)

def pump_in():
    try:
        while True:
            b = os.read(0, 4096)
            if not b:
                break
            proc.stdin.write(b)
            proc.stdin.flush()
    except Exception:
        pass
    try:
        proc.stdin.close()
    except Exception:
        pass

def pump_out():
    try:
        while True:
            b = proc.stdout.read(256)
            if not b:
                break
            os.write(1, b)
    except Exception:
        pass

def announce():
    if port is None:
        return
    end = to_port or port
    ready = None
    for _ in range(600):
        for p in range(port, end + 1):
            s = socket.socket()
            s.settimeout(0.05)
            try:
                s.connect(("127.0.0.1", p))
                ready = p
                break
            except Exception:
                pass
            finally:
                try:
                    s.close()
                except Exception:
                    pass
        if ready:
            break
        time.sleep(0.1)
    if not ready:
        return
    line = (
        f"Mods Agent server started on port {ready}\n"
        f"Server started at ws://127.0.0.1:{ready}/CurseForge\n"
    ).encode()
    for _ in range(240):
        try:
            os.write(1, line)
        except Exception:
            break
        time.sleep(0.5)

threading.Thread(target=pump_in, daemon=True).start()
threading.Thread(target=pump_out, daemon=True).start()
threading.Thread(target=announce, daemon=True).start()
sys.exit(proc.wait() or 0)
WRAP
  chmod 755 "$host"
}

write_launcher() {
  wrap_agent_host || true
  cat >"$BIN_DIR/curseforge" <<'EOF'
#!/bin/bash
set -euo pipefail
APPDIR="$HOME/Games/curseforge"
export DISPLAY="${DISPLAY:-:0}"
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_GL_VERSION_OVERRIDE=3.3
export MESA_GLSL_VERSION_OVERRIDE=330
export ELECTRON_OZONE_PLATFORM_HINT=x11
# Do NOT pass --disable-gpu (blank window on Baikal). Prefer SwiftShader.
EXTRA=(--no-sandbox --disable-dev-shm-usage --disable-gpu-sandbox --use-gl=swiftshader --ignore-gpu-blocklist)

CMD=()
if [[ -x "$APPDIR/squashfs-root/AppRun" ]]; then
  CMD=("$APPDIR/squashfs-root/AppRun")
elif [[ -x "$APPDIR/CurseForge.AppImage" ]]; then
  CMD=("$APPDIR/CurseForge.AppImage" --appimage-extract-and-run)
else
  echo "CurseForge not installed — run install-curseforge-ps4.sh" >&2
  exit 1
fi

if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 2560M -- "${CMD[@]}" "${EXTRA[@]}" "$@"
fi
exec "${CMD[@]}" "${EXTRA[@]}" "$@"
EOF
  chmod 755 "$BIN_DIR/curseforge"

  install_icon

  cat >"$DESKTOP_DIR/curseforge.desktop" <<EOF
[Desktop Entry]
Name=CurseForge
Comment=Mods & addons (standalone AppImage)
Exec=$BIN_DIR/curseforge
Icon=${ICON_REF:-applications-games}
Type=Application
Categories=Game;
Terminal=false
StartupWMClass=CurseForge
EOF
  cp -f "$DESKTOP_DIR/curseforge.desktop" "$HOME_DIR/Desktop/curseforge.desktop"
  chmod 755 "$HOME_DIR/Desktop/curseforge.desktop"
  gio set -t string "$HOME_DIR/Desktop/curseforge.desktop" metadata::trusted true 2>/dev/null || true
}

hint_wow_path() {
  if [[ -d "$WOW_ADDONS" ]]; then
    echo "WoW Forever AddOns dir: $WOW_ADDONS"
    echo "In CurseForge → Settings → Game Settings → WoW → set install path to:"
    echo "  $WOW_FOREVER"
  else
    echo "Note: WoW Forever tree not found yet at:"
    echo "  $WOW_FOREVER"
    echo "Install/download WoW via Battle.net first, then point CurseForge at that folder."
  fi
}

fetch_appimage
chmod +x "$APPIMAGE_DST"

# Prefer extract on Baikal (FUSE often missing / flaky)
if need_fuse || [[ "${CURSEFORGE_FORCE_EXTRACT:-1}" == 1 ]]; then
  echo "Extracting AppImage (FUSE-safe)…"
  extract_appimage
fi

write_launcher
hint_wow_path
echo "OK — launch: curseforge  (or Desktop → CurseForge)"

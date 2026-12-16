#!/bin/bash
# Memory-safe Discord install for psxitarch.
# NEVER run updater_bootstrap on the live desktop without MemoryMax + swap.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${DESKTOP_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
APP_ROOT="$HOME_DIR/Applications"
INSTALL_PARENT="$APP_ROOT/Discord"
INSTALL_DIR="$INSTALL_PARENT/Discord"
BIN_DIR="$HOME_DIR/.local/bin"
DESKTOP_DIR="$HOME_DIR/.local/share/applications"
DESK="$HOME_DIR/Desktop"

# Ensure stability pieces exist
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -x "$SCRIPT_DIR/harden-psxitarch-stability-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/harden-psxitarch-stability-ps4.sh" || true
elif [[ -x /usr/local/sbin/harden-psxitarch-stability-ps4.sh ]]; then
  bash /usr/local/sbin/harden-psxitarch-stability-ps4.sh || true
fi

AVAIL=$(awk '/MemAvailable:/{print $2}' /proc/meminfo)
if [[ "${AVAIL:-0}" -lt 400000 ]]; then
  echo "Need >=400MiB MemAvailable (have ${AVAIL:-0} kB). Close Chromium/Cursor and retry." >&2
  exit 1
fi
if findmnt -n -o OPTIONS / 2>/dev/null | grep -q '\bro\b'; then
  echo "Root is read-only — fsck Arch.img before installing Discord." >&2
  exit 1
fi

mkdir -p "$APP_ROOT" "$BIN_DIR" "$DESKTOP_DIR" "$DESK"
chown -R "$U:$U" "$APP_ROOT" "$HOME_DIR/.local"

TMP=$(mktemp -d /tmp/discord-safe.XXXXXX)
chmod 755 "$TMP"
trap 'rm -rf "$TMP"' EXIT

# Prefer a pre-downloaded tarball (Mac can scp it) to avoid live updater OOM
TARBALL="${DISCORD_TARBALL:-}"
if [[ -z "$TARBALL" || ! -f "$TARBALL" ]]; then
  API="https://discord.com/api/download?platform=linux&format=tar.gz"
  URL=$(curl -fsSI "$API" | tr -d '\r' | awk -F': ' 'tolower($1)=="location"{print $2}' | tail -1)
  [[ -n "$URL" ]] || { echo "resolve failed" >&2; exit 1; }
  if [[ "$URL" == *installers/latest* ]]; then
    URL=$(curl -fsSI "$URL" | tr -d '\r' | awk -F': ' 'tolower($1)=="location"{print $2}' | tail -1)
  fi
  echo "Downloading $URL (nice/ionice)…"
  nice -n 15 ionice -c3 curl -fL --retry 3 -o "$TMP/Discord.tar.gz" "$URL"
  TARBALL="$TMP/Discord.tar.gz"
fi

rm -rf "$INSTALL_PARENT"
mkdir -p "$INSTALL_PARENT"
nice -n 15 ionice -c3 tar -xzf "$TARBALL" -C "$INSTALL_PARENT"
chown -R "$U:$U" "$INSTALL_PARENT"

# New Discord ships bootstrap only — run updater under MemoryMax scope, off the GUI if possible
BOOT="$INSTALL_DIR/updater_bootstrap"
if [[ -x "$BOOT" ]]; then
  echo "Fetching full client under MemoryMax=1024M (this takes a few minutes)…"
  # Move real bootstrap aside; our harden script may wrap it later
  cp -a "$BOOT" "${BOOT}.real"
  # systemd-run as root scope so it survives user session
  if ! systemd-run --uid="$U" --gid="$U" --scope \
      -p MemoryMax=1024M -p MemoryHigh=900M -p OOMScoreAdjust=900 \
      --nice=15 \
      --working-directory="$INSTALL_DIR" \
      -- "${BOOT}.real" --no-gui "$INSTALL_DIR" stable --distribution app; then
    echo "WARN: memory-capped updater failed — try archive pacman discord as fallback" >&2
    if pacman -Si discord &>/dev/null; then
      pacman -S --noconfirm --needed discord
    else
      exit 1
    fi
  fi
fi

# Find real binary
BIN=""
for c in "$INSTALL_DIR/Discord" "$INSTALL_DIR/discord" "$INSTALL_PARENT/Discord/Discord"; do
  [[ -f "$c" && -x "$c" ]] && BIN="$c" && break
done
ICON=$(find "$INSTALL_PARENT" -name 'discord.png' 2>/dev/null | head -1 || true)

cat >"$BIN_DIR/discord" <<EOF
#!/bin/bash
exec /usr/local/bin/ps4-run-heavy 1024M -- ${BIN:-/usr/bin/discord} --no-sandbox --disable-gpu-sandbox "\$@"
EOF
chmod 755 "$BIN_DIR/discord"

cat >"$DESKTOP_DIR/discord.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Discord
Comment=Voice and text chat (memory-capped)
Exec=/home/$U/.local/bin/discord
Icon=${ICON:-discord}
Terminal=false
Categories=Network;Chat;
StartupWMClass=discord
StartupNotify=true
EOF
cp -f "$DESKTOP_DIR/discord.desktop" "$DESK/Discord.desktop"
chmod 755 "$DESK/Discord.desktop"
chown -R "$U:$U" "$BIN_DIR/discord" "$DESKTOP_DIR/discord.desktop" "$DESK/Discord.desktop" "$INSTALL_PARENT"

# Re-apply harden so updater stays wrapped
bash "${SCRIPT_DIR}/harden-psxitarch-stability-ps4.sh" 2>/dev/null || true

echo "OK — Discord installed with memory caps. Launch from Desktop or: discord"

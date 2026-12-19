#!/usr/bin/env bash
# Install Windows-like desktop-ready MP3 + player helper.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
DATA=/data/linux/boot
SND_SRC=
for s in \
  "$REPO_ROOT/assets/sounds/ps4-desktop-boot.mp3" \
  "$SCRIPT_DIR/../assets/sounds/ps4-desktop-boot.mp3" \
  "$HDD/ps4-desktop-boot.mp3" \
  "$DATA/ps4-desktop-boot.mp3"; do
  [[ -s "$s" ]] || continue
  SND_SRC=$s
  break
done

install -m755 "$SCRIPT_DIR/ps4-desktop-boot-sound.sh" /usr/local/sbin/ps4-desktop-boot-sound.sh
install -m755 "$0" /usr/local/sbin/enable-desktop-boot-sound-ps4.sh 2>/dev/null || true

mkdir -p /usr/share/ps4-linux/sounds /usr/local/share/ps4-linux-pro/sounds "$HDD" "$DATA"
if [[ -n "$SND_SRC" ]]; then
  install -m644 "$SND_SRC" /usr/share/ps4-linux/sounds/ps4-desktop-boot.mp3
  install -m644 "$SND_SRC" /usr/local/share/ps4-linux-pro/sounds/ps4-desktop-boot.mp3
  cp -f "$SND_SRC" "$HDD/ps4-desktop-boot.mp3" 2>/dev/null || true
  cp -f "$SND_SRC" "$DATA/ps4-desktop-boot.mp3" 2>/dev/null || true
else
  echo "WARN: ps4-desktop-boot.mp3 missing — add assets/sounds/ps4-desktop-boot.mp3" >&2
fi

cp -f /usr/local/sbin/ps4-desktop-boot-sound.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/enable-desktop-boot-sound-ps4.sh "$HDD/" 2>/dev/null || true

echo "OK — desktop boot sound → /usr/share/ps4-linux/sounds/ps4-desktop-boot.mp3"
exit 0
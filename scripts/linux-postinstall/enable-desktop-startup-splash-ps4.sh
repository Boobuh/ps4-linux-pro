#!/usr/bin/env bash
# Install X11 desktop-startup splash (boot anim ~2s while desktop/Start render).
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set -euo pipefail

REPO="${PS4_LINUX_REPO:-/home/psxita/dev/ps4-linux-pro}"
[[ -d "$REPO/scripts/linux-postinstall" ]] || REPO="/Users/Shared/dev/ps4-linux-pro"
SRC="$REPO/scripts/linux-postinstall/ps4-desktop-startup-splash.sh"
ASSETS="$REPO/assets/boot-splash"
SHARE=/usr/share/ps4-linux/boot-splash
HDD=/ps4hdd/system/boot

if [[ ! -r "$SRC" ]]; then
  SRC="$(cd "$(dirname "$0")" && pwd)/ps4-desktop-startup-splash.sh"
fi
[[ -r "$SRC" ]] || { echo "missing ps4-desktop-startup-splash.sh" >&2; exit 1; }

install -d -m 0755 "$SHARE" "$HDD" /usr/local/sbin
install -m 0755 "$SRC" /usr/local/sbin/ps4-desktop-startup-splash.sh
cp -f /usr/local/sbin/ps4-desktop-startup-splash.sh "$HDD/ps4-desktop-startup-splash.sh"
chmod 0755 "$HDD/ps4-desktop-startup-splash.sh"

# GIF frames for mpv (PNG already present on many installs)
for f in \
  ps4-arch-boot-splash-1080p.gif \
  ps4-arch-boot-splash.gif \
  ps4-arch-boot-splash-720p.gif \
  ps4-arch-boot-splash-1080p.png \
  ps4-arch-boot-splash.png
do
  if [[ -r "$ASSETS/$f" ]]; then
    cp -f "$ASSETS/$f" "$SHARE/$f"
    cp -f "$ASSETS/$f" "$HDD/$f" 2>/dev/null || true
  fi
done

# Ensure desktop-launch invokes the cover (idempotent insert after Xorg up)
LAUNCH=/usr/local/sbin/ps4-desktop-launch.sh
HDD_LAUNCH="$HDD/ps4-desktop-launch.sh"
for target in "$LAUNCH" "$HDD_LAUNCH"; do
  [[ -f "$target" ]] || continue
  if grep -q 'ps4-desktop-startup-splash' "$target" 2>/dev/null; then
    continue
  fi
  # Prefer repo copy if launch is being refreshed elsewhere
  :
done

echo "OK: /usr/local/sbin/ps4-desktop-startup-splash.sh (+ GIF under $SHARE); wire via ps4-desktop-launch.sh"

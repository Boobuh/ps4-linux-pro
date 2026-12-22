#!/usr/bin/env bash
# Re-download + reinstall the golden PS4 desktop app set directly on the console.
# All large downloads use curl on Arch (not Mac scp). Frozen Arch archive only.
#
# Usage (SSH on psxitarch):
#   sudo bash ps4-restore-desktop-all-ps4.sh
#   sudo bash ps4-restore-desktop-all-ps4.sh --phase store   # Arch Software only
#   tail -f /tmp/ps4-restore-desktop-all.log
set -euo pipefail

PHASE="${1:-all}"
LOG=/tmp/ps4-restore-desktop-all.log
STAMP=/tmp/ps4-restore-desktop-all.stamp
U="${DESKTOP_USER:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

SCRIPT_DIR="${PS4_SCRIPT_DIR:-}"
if [[ -z "$SCRIPT_DIR" ]]; then
  _self="${BASH_SOURCE[0]:-$0}"
  SCRIPT_DIR="$(cd "$(dirname "$_self")" && pwd)" 2>/dev/null || SCRIPT_DIR=/home/psxita/ps4-restore/linux-postinstall
fi
export PS4_SCRIPT_DIR="$SCRIPT_DIR"
DL="$H/Downloads/ps4-restore"
mkdir -p "$DL" "$H/Desktop" "$H/Applications" "$H/Games/runners" "$H/Games/battlenet"

exec >>"$LOG" 2>&1
echo "=== ps4-restore-desktop-all $(date -Is 2>/dev/null || date) phase=$PHASE ==="

need_root() {
  [[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
}

pin_archive_mirrors() {
  cp -a /etc/pacman.d/mirrorlist "/etc/pacman.d/mirrorlist.bak-restore-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  cat >/etc/pacman.d/mirrorlist <<'MIR'
## PS4 psxitarch — frozen Arch archive only (never rolling mirrors)
Server = https://archive.archlinux.org/repos/2021/09/07/$repo/os/$arch
MIR
  if ! grep -q '^\[community\]' /etc/pacman.conf 2>/dev/null; then
    printf '\n[community]\nInclude = /etc/pacman.d/mirrorlist\n' >>/etc/pacman.conf
  fi
  rm -f /var/lib/pacman/db.lck
  pacman -Sy --noconfirm 2>/dev/null || true
}

mount_hdd() {
  mkdir -p /ps4hdd
  if ! findmnt -n /ps4hdd >/dev/null 2>&1 && [[ -b /dev/mapper/ps4hdd ]]; then
    mount -t ufs -o rw,ufstype=ufs2,onerror=lock /dev/mapper/ps4hdd /ps4hdd 2>/dev/null || true
  fi
}

run_script() {
  local s=$1
  shift || true
  for c in "$SCRIPT_DIR/$s" "/ps4hdd/system/boot/$s" "/usr/local/sbin/$s"; do
    [[ -x "$c" || -f "$c" ]] || continue
    echo ">>> bash $c $*"
    bash "$c" "$@" && return 0
  done
  echo "WARN: missing $s" >&2
  return 1
}

download() {
  local url=$1 dest=$2
  echo ">>> curl -fL $url -> $dest"
  nice -n 15 ionice -c3 curl -fL --retry 3 --connect-timeout 20 -o "${dest}.part" "$url"
  mv -f "${dest}.part" "$dest"
}

trust_desktop() {
  local f
  for f in "$H/Desktop"/*.desktop; do
    [[ -f "$f" ]] || continue
    chmod 755 "$f"
    chown "$U:$U" "$f"
    runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" \
      gio set -t string "$f" metadata::trusted true 2>/dev/null || true
  done
}

phase_store() {
  run_script enable-arch-software-store-ps4.sh "$U"
}

phase_base() {
  mount_hdd
  pin_archive_mirrors
  run_script install-missing-packages-ps4.sh || true
  run_script harden-psxitarch-stability-ps4.sh || true
  phase_store
  run_script enable-us-ua-keyboard-ps4.sh "$U" || true
  run_script install-ukrainian-locale-ps4.sh "$U" || true
  run_script enable-ntp-timezone-ps4.sh "$U" || true
  run_script install-lowmem-chrome-desktop-shortcuts-ps4.sh || true
  run_script install-spotify-snap-ps4.sh || run_script install-spotify-native-ps4.sh || run_script install-spotify-vlc-ps4.sh || true
  run_script enable-my-ps4-pro-desktop-ps4.sh "$U" || true
  run_script enable-sudo-terminal-ps4.sh "$U" || true
  run_script enable-task-manager-ps4.sh "$U" || true
  if [[ -f "$SCRIPT_DIR/ps4-disk-space.py" ]]; then
    install -m755 "$SCRIPT_DIR/ps4-disk-space.py" /usr/local/bin/ps4-disk-space.py
    install -m755 "$SCRIPT_DIR/ps4-disk-space.sh" /usr/local/bin/ps4-disk-space
  fi
  if [[ -f "$SCRIPT_DIR/ps4-disk-space.desktop" ]]; then
    cp -f "$SCRIPT_DIR/ps4-disk-space.desktop" "$H/Desktop/ps4-disk-space.desktop"
    cp -f "$SCRIPT_DIR/ps4-disk-space.desktop" "$H/.local/share/applications/"
    chown "$U:$U" "$H/Desktop/ps4-disk-space.desktop" "$H/.local/share/applications/ps4-disk-space.desktop"
  fi
  run_script install-docker-ps4.sh || true
  pacman -S --noconfirm --needed dbeaver-community 2>/dev/null || echo "WARN: dbeaver not in archive"
}

phase_downloads() {
  # Wine Staging runner (Battle.net / WoW)
  if [[ ! -x "$H/Games/runners/wine-11.23-staging-amd64/bin/wine" ]]; then
    download "https://github.com/Kron4ek/Wine-Builds/releases/download/11.23/wine-11.23-staging-amd64.tar.xz" \
      "$DL/wine-11.23-staging-amd64.tar.xz"
    rm -rf "$H/Games/runners/wine-11.23-staging-amd64"
    tar -xJf "$DL/wine-11.23-staging-amd64.tar.xz" -C "$H/Games/runners"
    chown -R "$U:$U" "$H/Games/runners"
  fi

  # Battle.net installer
  if [[ ! -f "$H/Downloads/Battle.net-Setup.exe" ]]; then
    download "https://downloader.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe" \
      "$H/Downloads/Battle.net-Setup.exe" || \
      download "https://www.battle.net/download/getInstaller?os=win&installer=Battle.net-Setup.exe" \
        "$H/Downloads/Battle.net-Setup.exe" || true
  fi
  chown "$U:$U" "$H/Downloads/Battle.net-Setup.exe" 2>/dev/null || true

  # Cursor AppImage (official API)
  if [[ ! -x "$H/Applications/Cursor.AppImage" ]]; then
    local url
    url=$(curl -fsSL "https://cursor.com/api/download?platform=linux-x64&releaseTrack=stable" \
      | sed -n 's/.*"downloadUrl":"\([^"]*\)".*/\1/p')
    [[ -n "$url" ]] || { echo "FAIL: Cursor API" >&2; return 1; }
    download "$url" "$H/Applications/Cursor.AppImage"
    chmod +x "$H/Applications/Cursor.AppImage"
    chown "$U:$U" "$H/Applications/Cursor.AppImage"
  fi

  # Discord 0.0.45 — proven full client on old image (not bootstrap-only latest)
  if [[ ! -x "$H/Applications/Discord-0.0.45/Discord" && ! -x "$H/Applications/Discord/Discord" ]]; then
    download "https://dl.discordapp.net/apps/linux/0.0.45/discord-0.0.45.tar.gz" "$DL/discord-0.0.45.tar.gz"
    rm -rf "$H/Applications/Discord-0.0.45"
    mkdir -p "$H/Applications"
    tar -xzf "$DL/discord-0.0.45.tar.gz" -C "$H/Applications"
    if [[ -d "$H/Applications/Discord" && ! -d "$H/Applications/Discord-0.0.45" ]]; then
      mv "$H/Applications/Discord" "$H/Applications/Discord-0.0.45"
    fi
    chown -R "$U:$U" "$H/Applications/Discord-0.0.45" 2>/dev/null || chown -R "$U:$U" "$H/Applications/Discord" 2>/dev/null || true
  fi

  # CurseForge AppImage
  if [[ ! -f "$H/Games/curseforge/CurseForge.AppImage" ]]; then
    download "https://curseforge.overwolf.com/downloads/curseforge-latest-linux.AppImage" \
      "$H/Games/curseforge/CurseForge.AppImage"
    chmod +x "$H/Games/curseforge/CurseForge.AppImage"
    chown -R "$U:$U" "$H/Games/curseforge"
  fi
}

phase_apps() {
  DESKTOP_USER="$U" run_script install-cursor-arch.sh || true
  run_script install-discord-0.0.45-ps4.sh "$U" || DISCORD_TARBALL="$DL/discord-0.0.45.tar.gz" run_script install-discord-safe-ps4.sh || true
  runuser -u "$U" -- env HOME="$H" bash "$SCRIPT_DIR/install-battlenet-wine-ps4.sh" 2>/dev/null || \
    runuser -u "$U" -- env HOME="$H" bash "/ps4hdd/system/boot/install-battlenet-wine-ps4.sh" 2>/dev/null || \
    echo "WARN: Battle.net install skipped (run installer from desktop when ready)"
  run_script enable-wow-forever-ps4.sh "$U" || true
  runuser -u "$U" -- env HOME="$H" bash "$SCRIPT_DIR/install-curseforge-ps4.sh" 2>/dev/null || true
}

phase_ui() {
  local safe="$SCRIPT_DIR/assets/psxitarch-safe-default/bin/restore-jwm-safe-default-ps4.sh"
  [[ -f /ps4hdd/system/boot/jwmrc-safe-default.xml ]] && mkdir -p "$H/.ps4-linux-pro-ui-safe" && \
    cp -a /ps4hdd/system/boot/jwmrc-safe-default.xml "$H/.ps4-linux-pro-ui-safe/.jwmrc" 2>/dev/null || true
  [[ -d /ps4hdd/system/boot/desktop-ui ]] && cp -a /ps4hdd/system/boot/desktop-ui "$H/.ps4-linux-pro-ui-safe/" 2>/dev/null || true
  [[ -d /ps4hdd/system/boot/tray-icons ]] && cp -a /ps4hdd/system/boot/tray-icons "$H/.ps4-linux-pro-ui-safe/" 2>/dev/null || true
  if [[ -f "$safe" ]]; then
    RESTART_JWM=0 bash "$safe" "$U" || true
  else
    run_script restore-jwm-safe-default-ps4.sh "$U" || true
  fi
  run_script enable-desktop-icons-failsafe-ps4.sh once "$U" 2>/dev/null || true
  trust_desktop
}

need_root "$@"

case "$PHASE" in
  store) phase_store ;;
  downloads) phase_downloads ;;
  base) phase_base ;;
  apps) phase_apps ;;
  ui) phase_ui ;;
  all)
    phase_base
    phase_downloads
    phase_apps
    phase_ui
    ;;
  *)
    echo "Usage: $0 [all|store|base|downloads|apps|ui]" >&2
    exit 2
    ;;
esac

date -Is >"$STAMP" 2>/dev/null || date >"$STAMP"
echo "OK ps4-restore-desktop-all phase=$PHASE stamp=$STAMP"
echo "Log: $LOG"
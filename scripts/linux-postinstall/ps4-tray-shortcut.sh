#!/usr/bin/env bash
# Tray icon = shortcut only. Opens the real UI/service on click.
# Never owns a StatusIcon / Dock plug — icons come from JWM TrayButton.
set -euo pipefail
id="${1:-}"
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in "$HOME/.Xauthority" /tmp/serverauth.*; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

# Best-effort start backends in background (icon already visible)
_bg() { nohup "$@" >/dev/null 2>&1 & }

case "$id" in
language|kb)
  # Quiet: layout + EN/UA glyph only — never jwm -reload (flashes whole tray)
  if [[ -x /usr/local/bin/ps4-kb-layout.sh ]]; then
    exec /usr/local/bin/ps4-kb-layout.sh toggle-quiet
  fi
  exec setxkbmap -layout us,ua -option grp:alt_shift_toggle
  ;;
freemem|memory)
  # Stop optional apps + drop clean cache so Battle.net/WoW have RAM
  exec /usr/local/bin/ps4-free-memory
  ;;
lightshot)
  if [[ -x /usr/local/bin/ps4-tray-lightshot.sh ]]; then
    exec /usr/local/bin/ps4-tray-lightshot.sh
  fi
  exec /usr/local/bin/lightshot
  ;;
wifi)
  # SSID picker (scan/join) — NOT generic Network Connections (Ethernet/Bridge)
  if [[ -x /usr/local/bin/ps4-wifi-gui.sh ]]; then
    exec /usr/local/bin/ps4-wifi-gui.sh
  fi
  if [[ -x /ps4hdd/system/boot/ps4-wifi-gui.sh ]]; then
    exec /ps4hdd/system/boot/ps4-wifi-gui.sh
  fi
  exec xterm -T "Wi-Fi" -e nmtui-connect
  ;;
lan)
  # Wired Ethernet profiles only
  if command -v nm-connection-editor >/dev/null 2>&1; then
    exec nm-connection-editor --type=802-3-ethernet --show
  fi
  exec nm-connection-editor
  ;;
bluetooth|bt)
  _bg /usr/local/sbin/ps4-blueman-backend.sh 2>/dev/null || _bg blueman-applet
  if [[ -x /usr/local/bin/ps4-bluetooth-tray-menu.py ]]; then
    exec /usr/local/bin/ps4-bluetooth-tray-menu.py --quick
  fi
  if [[ -x /usr/local/bin/ps4-bluetooth-gui ]]; then
    exec /usr/local/bin/ps4-bluetooth-gui
  fi
  exec blueman-manager
  ;;
sound|volume|audio)
  if command -v pavucontrol >/dev/null 2>&1; then
    exec pavucontrol
  fi
  if [[ -x /usr/local/bin/ps4-pasystray ]]; then
    exec /usr/local/bin/ps4-pasystray
  fi
  exec pavucontrol || true
  ;;
*)
  echo "usage: $0 language|freemem|lightshot|wifi|lan|bluetooth|sound" >&2
  exit 2
  ;;
esac

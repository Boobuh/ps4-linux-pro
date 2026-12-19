#!/usr/bin/env bash
# Adapter power / discoverable for tray menus.
set -euo pipefail
cmd="${1:-status}"
case "$cmd" in
  on) bluetoothctl power on ;;
  off) bluetoothctl power off ;;
  discoverable)
    bluetoothctl power on
    bluetoothctl pairable on
    bluetoothctl discoverable on
    ;;
  status)
    bluetoothctl show 2>/dev/null | head -12
    ;;
  *)
    echo "usage: $0 on|off|discoverable|status" >&2
    exit 2
    ;;
esac
#!/usr/bin/env bash
# Tray / JWM: connect, disconnect, or toggle a Bluetooth device by MAC.
set -euo pipefail
mac="${1:-}"
action="${2:-toggle}"
[[ -n "$mac" ]] || { echo "usage: $0 MAC [connect|disconnect|toggle]" >&2; exit 2; }

mac=$(echo "$mac" | tr '[:lower:]' '[:upper:]')
bluetoothctl power on >/dev/null 2>&1 || true

case "$action" in
  connect)
    bluetoothctl connect "$mac"
    ;;
  disconnect)
    bluetoothctl disconnect "$mac"
    ;;
  toggle)
    if bluetoothctl info "$mac" 2>/dev/null | grep -qi 'Connected: yes'; then
      bluetoothctl disconnect "$mac"
    else
      bluetoothctl connect "$mac"
    fi
    ;;
  *)
    echo "unknown action $action" >&2
    exit 2
    ;;
esac
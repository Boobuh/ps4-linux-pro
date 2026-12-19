#!/usr/bin/env bash
# After bluetoothd is up: power adapter, trust Sony pads, try connect.
# DualShock/DualSense must already have a *good* HID bond (UUIDs non-empty).
# Broken bonds → Input/output error — re-run ps4-dualshock-fix.sh (SHARE+PS).
set -euo pipefail

log() { echo "ps4-bt-autoreconnect: $*"; }

rfkill unblock bluetooth 2>/dev/null || true
for _ in $(seq 1 30); do
  if busctl status org.bluez >/dev/null 2>&1; then
    break
  fi
  sleep 0.5
done

bluetoothctl power on >/dev/null 2>&1 || true
bluetoothctl pairable on >/dev/null 2>&1 || true

# Prefer FastConnectable when supported
busctl call org.bluez /org/bluez/hci0 org.freedesktop.DBus.Properties Set \
  ssv org.bluez.Adapter1 FastConnectable b true 2>/dev/null || true

is_sony_pad() {
  local mac="$1" info name alias moda
  info="$(bluetoothctl info "$mac" 2>/dev/null || true)"
  [[ -n "$info" ]] || return 1
  name="$(echo "$info" | awk -F': ' '/^[[:space:]]*Name:/{print $2; exit}')"
  alias="$(echo "$info" | awk -F': ' '/^[[:space:]]*Alias:/{print $2; exit}')"
  moda="$(echo "$info" | awk -F': ' '/Modalias:/{print $2; exit}')"
  case "${name} ${alias} ${moda}" in
    *[Dd]ual[Ss]hock*|*[Dd]ual[Ss]ense*|*Wireless\ Controller*|*054c*|*054C*) return 0 ;;
  esac
  echo "$info" | grep -qi 'Icon: input-gaming' && return 0
  return 1
}

bond_ok() {
  local mac="$1" path uuids
  path="/org/bluez/hci0/dev_${mac//:/_}"
  uuids="$(busctl get-property org.bluez "$path" org.bluez.Device1 UUIDs 2>/dev/null || true)"
  # Empty array as 0 → broken HID SDP (connect → I/O error)
  if echo "$uuids" | grep -q 'as 0'; then
    return 1
  fi
  echo "$uuids" | grep -qi '00001124' && return 0
  # Some stacks list HID under Paired + ServicesResolved
  bluetoothctl info "$mac" 2>/dev/null | grep -q 'Paired: yes' || return 1
  bluetoothctl info "$mac" 2>/dev/null | grep -q 'UUIDs:' || return 1
  return 0
}

connected=0
while read -r _ mac _; do
  [[ -n "${mac:-}" ]] || continue
  is_sony_pad "$mac" || continue
  bluetoothctl trust "$mac" >/dev/null 2>&1 || true
  if ! bond_ok "$mac"; then
    log "SKIP $mac — broken bond (empty HID UUIDs). Re-pair: SHARE+PS + ps4-dualshock-fix.sh"
    continue
  fi
  if bluetoothctl info "$mac" 2>/dev/null | grep -q 'Connected: yes'; then
    log "already connected $mac"
    connected=1
    continue
  fi
  log "connect $mac"
  # Pad must be awake (press PS). Host-initiated while asleep often fails.
  bluetoothctl connect "$mac" >/dev/null 2>&1 || true
  sleep 2
  if bluetoothctl info "$mac" 2>/dev/null | grep -q 'Connected: yes'; then
    log "OK connected $mac"
    connected=1
  else
    log "wait for PS button on $mac (host connect while asleep often fails)"
  fi
done < <(bluetoothctl devices 2>/dev/null)

# Alias pass if helper present
[[ -x /usr/local/sbin/ps4-bt-alias-playstation.sh ]] && \
  /usr/local/sbin/ps4-bt-alias-playstation.sh >/dev/null 2>&1 || true

exit 0

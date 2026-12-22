#!/usr/bin/env bash
# After bluetoothd is up: power adapter, trust EVERY paired device, try connect.
# 2026-12-22: was Sony-pads-only + boot-only; after a Marvell card reset the untrusted DualSense was
# refused ("Refusing connection … unknown device"). Now also event-driven: ps4-bt-heal.sh (controller
# back) and 99-ps4-bt-heal.rules (any device link up → newly paired devices get trusted).
# DualShock/DualSense must already have a *good* HID bond (UUIDs non-empty).
# Broken bonds → Input/output error — re-run ps4-dualshock-fix.sh (SHARE+PS).
# 2026-12-23 (btmon-proven): host-paging a Sony pad COLLIDES with the pad's own reconnect — the user
# pressed PS, the link came up, 99-ps4-bt-heal.rules started this script, `bluetoothctl connect` paged
# the pads and the DualSense "connected and disconnected instantly" (Page Timeout / Connect Failed).
# NEVER-AGAIN: Sony pads are only trusted, never connected from the host (they page US on PS press).
# `--trust-only` (udev link-up path): trust every paired device, page nothing at all.
set -euo pipefail

TRUST_ONLY=0
[[ "${1:-}" == "--trust-only" ]] && TRUST_ONLY=1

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
  timeout 10 bluetoothctl info "$mac" 2>/dev/null | grep -q 'Paired: yes' || continue  # every paired device
  timeout 10 bluetoothctl trust "$mac" >/dev/null 2>&1 || true
  if is_sony_pad "$mac" && ! bond_ok "$mac"; then
    log "SKIP $mac — broken bond (empty HID UUIDs). Re-pair: SHARE+PS + ps4-dualshock-fix.sh"
    continue
  fi
  if bluetoothctl info "$mac" 2>/dev/null | grep -q 'Connected: yes'; then
    log "already connected $mac"
    connected=1
    continue
  fi
  if ((TRUST_ONLY)); then
    continue
  fi
  if is_sony_pad "$mac"; then
    log "pad $mac trusted — waits for PS press (never host-paged: collides with the pad's own reconnect)"
    continue
  fi
  log "connect $mac"
  # Pad must be awake (press PS). Host-initiated while asleep often fails.
  timeout 20 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
  sleep 2
  if bluetoothctl info "$mac" 2>/dev/null | grep -q 'Connected: yes'; then
    log "OK connected $mac"
    connected=1
  else
    log "not reachable now: $mac (pads: press PS — trusted pads reconnect themselves)"
  fi
done < <(bluetoothctl devices 2>/dev/null)

((connected)) && log "at least one device connected" || log "no device connected yet"

# Alias pass if helper present
[[ -x /usr/local/sbin/ps4-bt-alias-playstation.sh ]] && \
  /usr/local/sbin/ps4-bt-alias-playstation.sh >/dev/null 2>&1 || true

exit 0

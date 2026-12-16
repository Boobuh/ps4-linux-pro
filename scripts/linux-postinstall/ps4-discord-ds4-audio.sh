#!/bin/bash
# DualShock 4 → Discord voice I/O on psxitarch.
#
# Reality on Linux 5.4 / BlueZ:
#   • DS4 over Bluetooth advertises HID only (no Audio Sink / Headset / HFP).
#     PulseAudio therefore never creates a sink/source for the pad — Discord
#     cannot list it as mic or speaker while connected over BT.
#   • Workable options:
#       1) Headphones in the DS4 3.5mm jack + USB cable to the console
#          (USB audio class when the kernel exposes it).
#       2) Separate Bluetooth headset/earbuds for Discord; keep DS4 as gamepad.
#
# Usage (user session, Pulse running):
#   bash ps4-discord-ds4-audio.sh status
#   bash ps4-discord-ds4-audio.sh usb-check
#   bash ps4-discord-ds4-audio.sh use-bt-headset [MAC|auto]
#   bash ps4-discord-ds4-audio.sh use-hdmi
set -euo pipefail

MAC_DS4_DEFAULT="48:18:8D:F8:40:CD"

die() { echo "ERROR: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

need_pulse() {
  have pactl || die "pactl missing"
  pactl info >/dev/null 2>&1 || die "PulseAudio not running for this user"
}

ds4_info() {
  local mac="${1:-}"
  [[ -n "$mac" ]] || mac="$(bluetoothctl devices 2>/dev/null | awk '/DualShock|Wireless Controller/{print $2; exit}')"
  [[ -n "$mac" ]] || { echo "(no DualShock in bluetoothctl devices)"; return 1; }
  echo "MAC=$mac"
  bluetoothctl info "$mac" 2>/dev/null | grep -E 'Alias|Connected|Paired|Class|Icon|UUID|Modalias' || true
  if bluetoothctl info "$mac" 2>/dev/null | grep -q 'UUID:.*Audio\|UUID: Headset\|UUID: Handsfree'; then
    echo "AUDIO_UUIDS=yes"
  else
    echo "AUDIO_UUIDS=no  (HID-only — cannot be Discord mic/speaker over Bluetooth)"
  fi
}

cmd_status() {
  need_pulse
  echo "=== DualShock / Discord audio status $(date) ==="
  echo "--- DualShock ---"
  ds4_info || true
  echo "--- Pulse sinks (outputs Discord can use) ---"
  pactl list short sinks || true
  echo "--- Pulse sources (inputs / mics Discord can use) ---"
  pactl list short sources || true
  echo "--- Defaults ---"
  echo -n "default sink: "; pactl get-default-sink 2>/dev/null || true
  echo -n "default source: "; pactl get-default-source 2>/dev/null || true
  echo
  echo "Discord Voice & Video lists whatever Pulse exposes above."
  echo "DS4 Bluetooth alone will not appear until AUDIO_UUIDS=yes (it will not on stock DS4)."
}

# Look for USB DualShock / Sony audio after plugging cable + headphones in jack
cmd_usb_check() {
  need_pulse
  echo "=== USB DualShock audio check ==="
  echo "1) Plug headphones into the DS4 3.5mm jack"
  echo "2) Connect DS4 to the console with a USB data cable (not charge-only)"
  echo "3) Re-run: $0 usb-check"
  echo
  echo "--- lsusb Sony ---"
  lsusb 2>/dev/null | grep -i '054c' || echo "(none)"
  echo "--- ALSA playback ---"
  aplay -l 2>/dev/null || true
  echo "--- ALSA capture ---"
  arecord -l 2>/dev/null || true
  echo "--- Pulse cards ---"
  pactl list cards 2>/dev/null | grep -E 'Name:|alsa\.card|device.description|active profile' || true

  # Heuristic: new non-HDMI sink/source
  local sinks sources
  sinks="$(pactl list short sinks 2>/dev/null | awk '{print $2}' || true)"
  sources="$(pactl list short sources 2>/dev/null | awk '{print $2}' || true)"
  if echo "$sinks" | grep -viE 'hdmi|monitor' | grep -q .; then
    echo
    echo "Found non-HDMI sink(s). Setting default output:"
    local s
    s="$(echo "$sinks" | grep -viE 'hdmi' | head -1)"
    pactl set-default-sink "$s"
    echo "  -> $s"
  else
    echo
    echo "No USB/headset sink yet. Keep HDMI as output for now."
  fi
  if echo "$sources" | grep -viE 'hdmi|monitor|\.monitor$' | grep -q .; then
    local src
    src="$(echo "$sources" | grep -viE 'hdmi|monitor|\.monitor$' | head -1)"
    pactl set-default-source "$src"
    echo "Found capture source; default mic -> $src"
  else
    echo "No separate mic source. Discord will only see HDMI monitor (not a real mic)."
  fi
}

# Connect a real BT headset and make it Discord defaults (DS4 stays gamepad)
cmd_use_bt_headset() {
  need_pulse
  have bluetoothctl || die "bluetoothctl missing"
  local mac="${1:-auto}"
  if [[ "$mac" == "auto" || -z "$mac" ]]; then
    mac="$(bluetoothctl devices 2>/dev/null | awk '
      /[Hh]eadset|[Ee]ar|[Bb]uds|[Ss]peaker|[Aa]irpods|[Ww]ham|[Ss]ony WH|[Ss]ony WF/ {print $2; exit}
    ')"
    # Fallback: any paired device that is NOT DualShock and has Audio UUID
    if [[ -z "$mac" ]]; then
      while read -r _ m rest; do
        [[ "$rest" == *DualShock* || "$rest" == *Wireless\ Controller* ]] && continue
        if bluetoothctl info "$m" 2>/dev/null | grep -qE 'UUID: Audio Sink|UUID: Headset|UUID: Handsfree'; then
          mac="$m"
          break
        fi
      done < <(bluetoothctl devices 2>/dev/null)
    fi
  fi
  [[ -n "$mac" ]] || die "No Bluetooth headset found. Pair earbuds/headset in Blueman first, then re-run."

  echo "Connecting headset $mac …"
  bluetoothctl connect "$mac" || die "connect failed for $mac"
  # Wait for Pulse bluez card
  local i card sink source
  for i in $(seq 1 25); do
    card="$(pactl list cards short 2>/dev/null | awk '/bluez/{print $2; exit}')"
    [[ -n "$card" ]] && break
    sleep 0.4
  done
  [[ -n "$card" ]] || die "Pulse did not create a bluez card — is pulseaudio-bluetooth installed?"

  # Prefer HSP/HFP for mic+output; fall back to A2DP (output only)
  if pactl list cards 2>/dev/null | grep -A80 "Name: $card" | grep -q 'headset_head_unit\|headset-head-unit\|handsfree'; then
    pactl set-card-profile "$card" headset_head_unit 2>/dev/null \
      || pactl set-card-profile "$card" headset-head-unit 2>/dev/null \
      || pactl set-card-profile "$card" handsfree_head_unit 2>/dev/null \
      || true
  else
    pactl set-card-profile "$card" a2dp_sink 2>/dev/null \
      || pactl set-card-profile "$card" a2dp-sink 2>/dev/null \
      || true
  fi
  sleep 1
  sink="$(pactl list short sinks 2>/dev/null | awk '/bluez/{print $2; exit}')"
  source="$(pactl list short sources 2>/dev/null | awk '/bluez/ && $2 !~ /\.monitor$/{print $2; exit}')"
  [[ -n "$sink" ]] && pactl set-default-sink "$sink" && echo "default sink -> $sink"
  [[ -n "$source" ]] && pactl set-default-source "$source" && echo "default source -> $source"
  echo
  echo "In Discord: User Settings → Voice & Video → Input/Output → pick the Bluetooth device"
  echo "(or leave Default — we set Pulse defaults)."
  echo "Keep DualShock connected for gamepad; use the headset only for voice."
}

cmd_use_hdmi() {
  need_pulse
  local sink
  sink="$(pactl list short sinks 2>/dev/null | awk '/hdmi/{print $2; exit}')"
  [[ -n "$sink" ]] || die "no HDMI sink"
  pactl set-default-sink "$sink"
  # Prefer a real mic if any; else leave monitor (not useful for Discord talk)
  local src
  src="$(pactl list short sources 2>/dev/null | awk '$2 !~ /monitor|hdmi/{print $2; exit}')"
  [[ -n "$src" ]] && pactl set-default-source "$src"
  echo "default sink -> $sink"
}

cmd="${1:-status}"
shift || true
case "$cmd" in
  status) cmd_status ;;
  usb-check) cmd_usb_check ;;
  use-bt-headset) cmd_use_bt_headset "${1:-auto}" ;;
  use-hdmi) cmd_use_hdmi ;;
  *)
    echo "Usage: $0 {status|usb-check|use-bt-headset [MAC]|use-hdmi}"
    exit 2
    ;;
esac

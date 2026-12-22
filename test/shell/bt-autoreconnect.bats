#!/usr/bin/env bats
# ps4-bt-autoreconnect.sh must never page Sony pads (2026-12-23 btmon: a host connect fired by the
# pad's own link-up collided with it → DualSense "connected and disconnected instantly").

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  SCRIPT="$REPO/scripts/linux-postinstall/ps4-bt-autoreconnect.sh"
  FAKE="$BATS_TEST_TMPDIR/bin"
  CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$FAKE"
  : >"$CALLS"
  cat >"$FAKE/bluetoothctl" <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$1" in
  devices) printf 'Device 14:3A:9A:FA:47:CA DualSense Wireless Controller\nDevice 48:18:8D:F8:40:CD Wireless Controller\nDevice AA:BB:CC:DD:EE:FF Headphones\n' ;;
  info)
    case "$2" in
      14:*) printf '\tName: DualSense Wireless Controller\n\tPaired: yes\n\tConnected: no\n\tUUIDs: Human Interface Device\n' ;;
      48:*) printf '\tName: Wireless Controller\n\tPaired: yes\n\tConnected: no\n\tUUIDs: Human Interface Device\n' ;;
      AA:*) printf '\tName: Headphones\n\tIcon: audio-headphones\n\tPaired: yes\n\tConnected: no\n\tUUIDs: Audio Sink\n' ;;
    esac ;;
esac
exit 0
SH
  printf '#!/bin/sh\n[ "$1" = get-property ] && echo "as 1 \\"00001124-0000-1000-8000-00805f9b34fb\\""\nexit 0\n' >"$FAKE/busctl"
  printf '#!/bin/sh\nexit 0\n' >"$FAKE/rfkill"
  chmod +x "$FAKE"/*
  export CALLS PATH="$FAKE:$PATH"
}

@test "default pass: pads trusted, never connected; other devices still connected" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx 'trust 14:3A:9A:FA:47:CA' "$CALLS"
  grep -qx 'trust 48:18:8D:F8:40:CD' "$CALLS"
  ! grep -q '^connect 14:' "$CALLS"
  ! grep -q '^connect 48:' "$CALLS"
  grep -qx 'connect AA:BB:CC:DD:EE:FF' "$CALLS"
  [[ "$output" == *"never host-paged"* ]]
}

@test "--trust-only (udev link up): trusts everything, pages nothing" {
  run bash "$SCRIPT" --trust-only
  [ "$status" -eq 0 ]
  grep -qx 'trust AA:BB:CC:DD:EE:FF' "$CALLS"
  ! grep -q '^connect ' "$CALLS"
}

@test "link-up rule starts the trust-only unit, not the reconnect unit" {
  rules="$REPO/scripts/linux-postinstall/99-ps4-bt-heal.rules"
  grep -q 'DEVTYPE}=="link".*ps4-bt-trust.service' "$rules"
  ! grep -q 'DEVTYPE}=="link".*ps4-bt-autoreconnect.service' "$rules"
  grep -q 'ps4-bt-autoreconnect.sh --trust-only' "$REPO/scripts/linux-postinstall/ps4-bt-trust.service"
}

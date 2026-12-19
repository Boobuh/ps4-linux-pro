#!/usr/bin/env bash
# READ-ONLY SMBus dump of MN864729 CEC heuristic window @0x3d (0x50–0x8f).
# Safe with ps4_cec loaded (byte reads only). No writes.
set -euo pipefail
BUS="${PS4_CEC_I2C_BUS:-0}"
ADDR="${PS4_CEC_I2C_ADDR:-0x3d}"

if ! command -v i2cget >/dev/null 2>&1; then
  echo "MISSING i2cget"
  exit 1
fi
if [[ ! -e "/dev/i2c-$BUS" ]]; then
  echo "MISSING /dev/i2c-$BUS"
  exit 1
fi

echo "# SMBus RO window bus=$BUS addr=0x$(printf '%02x' "$ADDR") $(date -Is 2>/dev/null || date)"
for reg in $(seq 0x50 0x8f); do
  v=$(i2cget -y "$BUS" "$ADDR" "0x$(printf '%02x' "$reg")" b 2>/dev/null || echo "ERR")
  printf "0x%02x=%s\n" "$reg" "$v"
done
#!/usr/bin/env bash
# Pre-build gate for -mts-cec: fail before Docker if sources/contract are unclean.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CEC="$ROOT/vendor/ps4-mn864729-cec/driver/ps4_cec.c"
MTS="$ROOT/vendor/ps4-mts-linux-driver/driver/ps4_gbe.c"
KPS4="$ROOT/build/neocine-mts/kernel/drivers/ps4"
CFG="$ROOT/tmp/ps4-running-config"
INNER="$ROOT/scripts/build-neocine-mts-cec-inner.sh"

fail() { echo "FAIL prebuild: $*"; exit 1; }
ok() { echo "OK prebuild: $*"; }

[[ -f "$CEC" ]] || fail "missing $CEC"
[[ -f "$MTS" ]] || fail "missing $MTS"
[[ -d "$KPS4" ]] || fail "missing kernel drivers/ps4 at $KPS4"
[[ -f "$CFG" ]] || fail "missing $CFG"
[[ -f "$INNER" ]] || fail "missing $INNER"
[[ -f "$ROOT/scripts/build-neocine-mts-cec.sh" ]] || fail "missing outer build script"

# No unused-parameter / silence stubs in our CEC driver.
if grep -nE '\(void\)[[:space:]]*[A-Za-z_][A-Za-z0-9_]*' "$CEC" | grep -vE '\(void\)[[:space:]]*$'; then
	fail "ps4_cec.c has (void) cast stubs — use the values for real"
fi

# Required contract strings (also checked post-build via strings on .ko).
grep -q 'MN864729 CEC' "$CEC" || fail "ps4_cec.c missing MN864729 CEC banner"
grep -q 'bound to icc' "$CEC" || fail "ps4_cec.c missing icc bind string"
grep -q 'PS4_CEC_I2C_ADDR' "$CEC" || fail "ps4_cec.c missing I2C addr"
grep -q 'adap_transmit' "$CEC" || fail "ps4_cec.c missing TX path"
grep -q 'ps4_cec_rx_poll' "$CEC" || fail "ps4_cec.c missing RX poll"

# Module params / ops must actually use callback args (no dead unused locals pattern).
grep -q 'priv->log_addr = logical_addr' "$CEC" || fail "log_addr unused"
grep -q 'signal_free_time' "$CEC" || fail "signal_free_time unused"
grep -q 'attempts' "$CEC" || fail "attempts unused"

# CQ RO helper must stay read-only (wired here so CEC builds can't drop it).
bash "$ROOT/scripts/check-ps4-cec-cq-ro.sh"

# Kernel tree drivers/ps4: no leftover unused-var silence macros on hot paths we care about.
if grep -nE '\(void\)[[:space:]]*[A-Za-z_][A-Za-z0-9_]*' \
	"$KPS4"/ps4-apcie*.c "$KPS4"/ps4-bpcie*.c "$KPS4"/baikal.h 2>/dev/null \
	| grep -vE '\(void\)[[:space:]]*\*|/\*|^\s*\*'; then
	fail "drivers/ps4 has (void) cast stubs"
fi

# Firmware / config prerequisites the Docker build needs.
FW="$ROOT/tmp/ps4-extra-firmware"
[[ -d "$FW/mrvl" ]] || FW="$ROOT/downloads/ps4-linux-baikal/initramfs-work/lib/firmware"
[[ -d "$FW" ]] || fail "missing firmware dir (tmp/ps4-extra-firmware or initramfs-work)"

command -v docker >/dev/null || fail "docker not on PATH"

ok "sources + contract"
ok "firmware=$FW"
echo "OK check-ps4-cec-prebuild"

#!/usr/bin/env bash
# Gate: staged -mts-cec artifacts look sane (post Docker build).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/downloads/ps4-linux-baikal}"
BZ="$OUT/bzImage-neocine-1.1-mts-cec"
CFG="$OUT/config-neocine-1.1-mts-cec"
MOD="$OUT/cec-mod"

fail() { echo "FAIL: $*"; exit 1; }

[[ -f "$BZ" ]] || fail "missing $BZ"
[[ -s "$BZ" ]] || fail "empty bzImage"
[[ $(stat -f%z "$BZ" 2>/dev/null || stat -c%s "$BZ") -gt 5000000 ]] || fail "bzImage too small"
[[ -f "$CFG" ]] || fail "missing $CFG"
grep -q 'CONFIG_PS4_CEC=m' "$CFG" || fail "CONFIG_PS4_CEC not =m"
grep -q 'CONFIG_CEC_CORE=m' "$CFG" || fail "CONFIG_CEC_CORE not =m"
grep -q 'CONFIG_PS4_GBE=y' "$CFG" || fail "CONFIG_PS4_GBE not =y"
grep -q 'LOCALVERSION="-neocine-1.1-mts-cec"' "$CFG" || fail "bad LOCALVERSION"
[[ -f "$MOD/ps4-cec.ko" ]] || fail "missing ps4-cec.ko"
[[ -f "$MOD/cec.ko" ]] || fail "missing cec.ko"
strings "$MOD/ps4-cec.ko" | grep -q 'MN864729 CEC' || fail "ps4-cec.ko missing banner string"
strings "$MOD/ps4-cec.ko" | grep -q 'bound to icc' || fail "ps4-cec.ko missing icc bind string"
echo "OK check-ps4-cec-build ($BZ)"

#!/usr/bin/env bash
# Safe CEC TX discovery: tx_mode=1 (fill data+len, NO kick).
# NEVER-AGAIN: do not set tx_mode=2 / tx_hw=1 here — kick @0x8f wedged ICC.
set -euo pipefail
DEV="${PS4_CEC_DEV:-/dev/cec0}"
PHYS="${PS4_CEC_PHYS:-1.0.0.0}"
T="${PS4_CEC_TIMEOUT:-3}"
MODPARAM=/sys/module/ps4_cec/parameters

die() { echo "FAIL: $*"; exit 1; }
[[ -e "$DEV" ]] || die "missing $DEV"
[[ -d "$MODPARAM" ]] || die "ps4_cec not loaded"
[[ -e "$MODPARAM/tx_mode" ]] || die "old module — need rebuild with tx_mode"

echo "BEFORE mode=$(cat "$MODPARAM/tx_mode") tx_hw=$(cat "$MODPARAM/tx_hw" 2>/dev/null || echo n/a)"
echo 1 >"$MODPARAM/tx_mode" || die "cannot set tx_mode=1 (need root)"
echo "ARMED mode=$(cat "$MODPARAM/tx_mode") (fill-only, no kick)"

# Phys only + one Image View On under hard timeout. Parallel killer.
(
  sleep $((T + 2))
  pkill -9 -f "cec-ctl.*${DEV}" 2>/dev/null || true
  echo 0 >"$MODPARAM/tx_mode" 2>/dev/null || true
) &
WD=$!

set +e
timeout "$T" cec-ctl -d "$DEV" --phys-addr="$PHYS"
echo "phys_rc=$?"
timeout "$T" cec-ctl -d "$DEV" --to 0 --image-view-on
echo "ivon_rc=$?"
set -e

echo 0 >"$MODPARAM/tx_mode"
wait "$WD" 2>/dev/null || true
echo "AFTER mode=$(cat "$MODPARAM/tx_mode")"
echo "D_STATE=$(ps -eo stat | awk '/^D/ {c++} END{print c+0}')"
dmesg | grep -iE 'ps4_cec|TX fill|TX kick' | tail -15 || true
echo "DONE fill-probe — if SSH still up and no new D-state, fill path is non-wedging"

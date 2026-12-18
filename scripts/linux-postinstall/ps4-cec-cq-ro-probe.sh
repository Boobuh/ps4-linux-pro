#!/usr/bin/env bash
# READ-ONLY MN864729 CQ probe via /dev/icc. Never kicks CEC TX.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PY="${ROOT}/scripts/linux-postinstall/ps4-cec-cq-ro-probe.py"
OUT="${1:-/tmp/ps4-cec-cq-ro-probe.txt}"

[[ -f "$PY" ]] || { echo "missing $PY"; exit 1; }
# Soft CEC only — do not arm fill/kick during CQ RO
if [[ -e /sys/module/ps4_cec/parameters/tx_mode ]]; then
  echo 0 | sudo tee /sys/module/ps4_cec/parameters/tx_mode >/dev/null || true
fi
# /dev/icc: python mknod (major 73) — bash mknod can EIO on some boots

sudo timeout 30 python3 "$PY" -o "$OUT"
echo "wrote $OUT"
tail -n 40 "$OUT"
# Quick liveness: SSH path still fine if we got here; show D-state count
echo "D_STATE=$(ps -eo stat | awk '/^D/ {c++} END{print c+0}')"
echo "tx_mode=$(cat /sys/module/ps4_cec/parameters/tx_mode 2>/dev/null || echo n/a)"

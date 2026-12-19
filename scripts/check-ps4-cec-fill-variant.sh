#!/usr/bin/env bash
# Gate: H5/H6 fill-only variants stay in tx_mode=1; kick path unchanged/banned live.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DRV="$ROOT/vendor/ps4-mn864729-cec/driver/ps4_cec.c"
INST="$ROOT/scripts/linux-postinstall/ps4-cec-instigate-safe.sh"
FILL="$ROOT/scripts/linux-postinstall/ps4-cec-tx-fill-probe.sh"
DOC="$ROOT/docs/PS4-CEC-TX-GUESS-MAP.md"
fail() { echo "FAIL: $*"; exit 1; }

[[ -f "$DRV" ]] || fail "missing driver"
grep -q 'tx_fill_variant' "$DRV" || fail "driver missing tx_fill_variant"
grep -q 'msg->len | 0x80' "$DRV" || fail "driver missing H5 len|0x80"
grep -q 'tx_aux_reg' "$DRV" || fail "driver missing H6 tx_aux_reg"
grep -q 'tx_fill_variant != 2' "$DRV" || fail "H6 aux must be variant 2 only"

[[ -f "$INST" ]] || fail "missing instigate script"
grep -q 'tx_mode=2' "$INST" && grep -q 'die.*tx_mode=2' "$INST" || fail "instigate must ban tx_mode=2"
grep -q 'Fill-only variant' "$INST" || fail "instigate must run H5/H6 variants"

[[ -f "$FILL" ]] || fail "missing fill probe"
grep -qE 'echo[[:space:]]+2[[:space:]]*>.*tx_mode' "$FILL" && fail "fill-probe must not arm tx_mode=2"

[[ -f "$DOC" ]] || fail "missing guess map"
grep -q 'tx_fill_variant' "$DOC" || fail "guess map must document tx_fill_variant"

grep -q 'PS4_CEC_TX_FILL && tx_fill_variant' "$DRV" || fail "variants must be fill-mode gated"

# Python: framing sanity for CQ probe (offline)
export ROOT
python3 - <<'PY' || fail "CQ framing unit"
import importlib.util
import os
from pathlib import Path
p = Path(os.environ["ROOT"]) / "scripts/linux-postinstall/ps4-cec-cq-ro-probe.py"
spec = importlib.util.spec_from_file_location("cq", p)
cq = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cq)
req = cq.build_cq_read_req([0x7008, 0x7010], 1)
assert req[0] == 4
assert len(req) >= 8
assert req[3] == 2  # count addrs
print("OK unit: build_cq_read_req")
PY

echo "OK check-ps4-cec-fill-variant"
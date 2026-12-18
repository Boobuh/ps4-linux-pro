#!/usr/bin/env bash
# Gate: CQ probe stays READ-only (no kick / WAIT / page-scan hammer).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY="$ROOT/scripts/linux-postinstall/ps4-cec-cq-ro-probe.py"
SH="$ROOT/scripts/linux-postinstall/ps4-cec-cq-ro-probe.sh"
DOC="$ROOT/docs/PS4-HDMI-CEC.md"
fail() { echo "FAIL: $*"; exit 1; }

[[ -f "$PY" ]] || fail "missing $PY"
[[ -f "$SH" ]] || fail "missing $SH"
[[ -f "$DOC" ]] || fail "missing $DOC"

grep -q 'CMD_READ only' "$PY" || fail "$PY must say CMD_READ only"
grep -q 'NEVER-AGAIN' "$PY" || fail "$PY missing NEVER-AGAIN"
# Executable / assigned CQ ops only — forbid implementing writes (comments may name them).
if grep -nE 'CMD_WRITE\s*=' "$PY" "$SH"; then
  fail "CQ probe must not define CMD_WRITE"
fi
if grep -nE 'cq_writereg|CMD_WAIT_SET|CMD_WAIT_CLEAR|WAIT_SET|major\s*=\s*2' "$PY"; then
  fail "CQ probe must not issue WRITE/WAIT CQ ops"
fi
if grep -nE 'echo[[:space:]]+2[[:space:]]*>.*/tx_mode|tx_mode=2[[:space:]]*$' "$PY" "$SH"; then
  fail "CQ probe must not arm tx_mode=2"
fi
# No full page-scan loop over 0x00..0xff
if grep -nE 'for page in range\(0x00,\s*0x100\)|range\(0,\s*256\)' "$PY"; then
  fail "CQ probe must not full page-scan (D-state NEVER-AGAIN)"
fi
grep -q 'CQ page `0x80` ≠ SMBus' "$DOC" || grep -q 'CQ page 0x80 ≠ SMBus' "$DOC" \
  || fail "$DOC missing CQ vs SMBus finding"
grep -q 'ps4-cec-cq-ro-probe' "$DOC" || fail "$DOC missing CQ probe helper"

echo "OK check-ps4-cec-cq-ro"

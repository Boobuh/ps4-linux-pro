#!/usr/bin/env bash
# Safe CEC instigation ladder — READ / fill-only only (NEVER tx_mode=2 / CQ WRITE).
# Runs when Arch is up with a live HDMI link. Logs to tmp/ps4-cec-instigate-*.txt
#
# See: docs/PS4-HDMI-CEC.md, docs/PS4-CEC-TX-GUESS-MAP.md
set -euo pipefail

TS=$(date +%Y%m%d-%H%M%S 2>/dev/null || date)
DIR="${PS4_CEC_INSTIGATE_DIR:-/tmp}"
LOG="$DIR/ps4-cec-instigate-$TS.txt"
exec > >(tee -a "$LOG") 2>&1

echo "=== ps4-cec-instigate-safe $TS ==="
echo "LOG=$LOG"

die() { echo "STOP: $*"; exit 1; }

# Hard ban — do not arm kick from this script
if [[ -d /sys/module/ps4_cec/parameters ]]; then
  cur=$(cat /sys/module/ps4_cec/parameters/tx_mode 2>/dev/null || echo 0)
  [[ "$cur" == "2" ]] && die "tx_mode=2 armed — set 0 first"
fi

step() { echo; echo "--- $* ---"; }

step "HDMI / adapter probe (RO)"
if [[ -x /usr/local/sbin/ps4-hdmi-cec-probe.sh ]]; then
  /usr/local/sbin/ps4-hdmi-cec-probe.sh "$DIR/ps4-hdmi-cec-probe-$TS.txt" || true
elif [[ -f /data/linux/boot/ps4-hdmi-cec-probe.sh ]]; then
  bash /data/linux/boot/ps4-hdmi-cec-probe.sh "$DIR/ps4-hdmi-cec-probe-$TS.txt" || true
else
  bash "$(dirname "$0")/ps4-hdmi-cec-probe.sh" "$DIR/ps4-hdmi-cec-probe-$TS.txt" || true
fi

step "CQ RO anchors (limited window — no page scan)"
if [[ -x /usr/local/sbin/ps4-cec-cq-ro-probe.sh ]]; then
  /usr/local/sbin/ps4-cec-cq-ro-probe.sh -o "$DIR/ps4-cec-cq-ro-$TS.txt" || true
elif [[ -f "$(dirname "$0")/ps4-cec-cq-ro-probe.sh" ]]; then
  bash "$(dirname "$0")/ps4-cec-cq-ro-probe.sh" -o "$DIR/ps4-cec-cq-ro-$TS.txt" || true
fi

step "Load cec stack (tx_mode=0 default)"
if [[ ! -c /dev/cec0 ]]; then
  for m in /lib/modules/"$(uname -r)"/extra/cec.ko \
           /lib/modules/"$(uname -r)"/kernel/drivers/media/cec/cec.ko; do
    [[ -f "$m" ]] && modprobe "$m" 2>/dev/null || insmod "$m" 2>/dev/null || true
  done
  for m in /lib/modules/"$(uname -r)"/extra/ps4-cec.ko; do
    [[ -f "$m" ]] && insmod "$m" tx_mode=0 2>/dev/null || true
  done
fi
[[ -c /dev/cec0 ]] || echo "WARN: no /dev/cec0 — skip fill probes"

if [[ -c /dev/cec0 && -d /sys/module/ps4_cec/parameters ]]; then
  step "SMBus window snapshot before fill"
  if [[ -x /usr/local/sbin/ps4-cec-smbus-ro-window.sh ]]; then
    /usr/local/sbin/ps4-cec-smbus-ro-window.sh >"$DIR/ps4-cec-smbus-before-$TS.txt" || true
  fi

  step "Fill-only baseline (tx_mode=1, variant=0)"
  if [[ -x /usr/local/sbin/ps4-cec-tx-fill-probe.sh ]]; then
    /usr/local/sbin/ps4-cec-tx-fill-probe.sh || true
  else
    bash "$(dirname "$0")/ps4-cec-tx-fill-probe.sh" || true
  fi
  echo 0 >/sys/module/ps4_cec/parameters/tx_fill_variant 2>/dev/null || true

  for v in 1 2; do
    step "Fill-only variant H$v (tx_mode=1 only)"
    echo 1 >/sys/module/ps4_cec/parameters/tx_mode
    echo "$v" >/sys/module/ps4_cec/parameters/tx_fill_variant
    if [[ -x /usr/local/sbin/ps4-cec-tx-fill-probe.sh ]]; then
      PS4_CEC_TIMEOUT=2 /usr/local/sbin/ps4-cec-tx-fill-probe.sh || true
    fi
    echo 0 >/sys/module/ps4_cec/parameters/tx_mode
  done
  echo 0 >/sys/module/ps4_cec/parameters/tx_fill_variant 2>/dev/null || true

  step "SMBus window snapshot after fill variants"
  if [[ -x /usr/local/sbin/ps4-cec-smbus-ro-window.sh ]]; then
    /usr/local/sbin/ps4-cec-smbus-ro-window.sh >"$DIR/ps4-cec-smbus-after-$TS.txt" || true
  fi
fi

step "TV switch helper (soft — may NACK without wire TX)"
if [[ -x /usr/local/sbin/ps4-cec-tv-switch.sh ]]; then
  timeout 5 /usr/local/sbin/ps4-cec-tv-switch.sh image-view-on || true
fi

D=$(ps -eo stat 2>/dev/null | awk '/^D/ {c++} END{print c+0}')
echo "D_STATE=$D"
echo "=== DONE instigate-safe (no kick) ==="
echo "Copy $LOG and $DIR/ps4-cec-*-$TS.txt to Mac tmp/ when SSH stable."
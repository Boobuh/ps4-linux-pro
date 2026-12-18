#!/usr/bin/env bash
# Switch Bravia input to this PS4 via HDMI-CEC (Image View On + Active Source).
# NEVER-AGAIN 2026-12-18: bare cec-ctl --playback hung and wedged the console.
# Every cec-ctl here is under `timeout` + kill leftovers.
set -euo pipefail
DEV="${PS4_CEC_DEV:-/dev/cec0}"
PHYS="${PS4_CEC_PHYS:-1.0.0.0}"
T="${PS4_CEC_TIMEOUT:-4}"

die() { echo "FAIL: $*"; exit 1; }
run() {
  local label=$1; shift
  echo "+ [$label] $*"
  if ! timeout "$T" "$@"; then
    echo "WARN: $label timed out / failed (rc=$?)"
    pkill -9 -f "cec-ctl.*${DEV}" 2>/dev/null || true
    return 1
  fi
  return 0
}

[[ -e "$DEV" ]] || die "missing $DEV — insmod cec + ps4-cec first"
command -v cec-ctl >/dev/null || die "cec-ctl missing (pacman -S v4l-utils)"
command -v timeout >/dev/null || die "timeout missing"

# Show adapter (must not hang)
run status cec-ctl -d "$DEV" || true

# Phys addr only — do NOT run --playback (LA poll wedges when TX map wrong)
run phys cec-ctl -d "$DEV" --phys-addr="$PHYS" || true

# Image View On → TV (LA 0), then Active Source
run ivon cec-ctl -d "$DEV" --to 0 --image-view-on || true
run asrc cec-ctl -d "$DEV" --active-source phys-addr="$PHYS" || true
run tvon cec-ctl -d "$DEV" --to 0 --text-view-on || true

run status2 cec-ctl -d "$DEV" || true
echo "DONE — if TV did not switch: TX map still wrong or need tx_hw=1 on safe module"
echo "  Check: dmesg | grep ps4_cec ; lsmod | grep cec"

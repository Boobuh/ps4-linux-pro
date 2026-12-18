#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-18: mid-tray datetime vanished while ps4-tray-clock PID
# was alive — window left IsUnmapped. Golden heal / desktop-ensure / wrapper
# all treated pgrep as "OK" and skipped restart.
#
# Usage: bash scripts/check-tray-clock-viewable.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
echo "=== check-tray-clock-viewable ==="

need() {
  local f="$1" pat="$2" msg="$3"
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f"
    fail=1
    return
  fi
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  else
    echo "OK: $msg"
  fi
}

forbid() {
  local f="$1" pat="$2" msg="$3"
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f"
    fail=1
    return
  fi
  if grep -nE "$pat" "$f" | grep -v 'NEVER-AGAIN\|#.*pgrep\|viewable\|IsUnmapped' >/dev/null 2>&1; then
    # Allow comments; fail if a live gate looks like pgrep-only early return for clock
    if grep -nE "$pat" "$f" | grep -vE '^\s*#|NEVER-AGAIN|viewable|IsUnmapped|WARN|log ' >/dev/null; then
      echo "WARN/check: $msg — inspect:"
      grep -nE "$pat" "$f" | head -5 || true
    fi
  fi
}

LOCK="$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh"
WRAP="$REPO/scripts/linux-postinstall/ps4-tray-clock.sh"
PY="$REPO/scripts/linux-postinstall/ps4-tray-clock.py"
ENS="$REPO/scripts/linux-postinstall/ps4-desktop-ensure.sh"
REST="$REPO/scripts/linux-postinstall/restore-jwm-safe-default-ps4.sh"
SAFE_LOCK="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-order-lock.sh"
SAFE_PY="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-clock.py"
SAFE_WRAP="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-clock"

need "$LOCK" 'tray_clock_viewable' 'order-lock has tray_clock_viewable'
need "$LOCK" 'window unmapped — restart' 'order-lock restarts unmapped clock'
need "$WRAP" '_clock_viewable' 'wrapper checks viewable before exit 0'
need "$PY" '_ensure_mapped' 'clock.py self-heals mapped state'
need "$ENS" 'ALWAYS invoke|Always invoke|IsUnmapped' 'desktop-ensure not pgrep-only for clock'

# restore must not gate clock start on pgrep alone
if grep -n 'pgrep -f ps4-tray-clock >/dev/null ||' "$REST" >/dev/null 2>&1; then
  echo "FAIL: restore still gates clock on pgrep-only"
  fail=1
else
  echo "OK: restore always invokes clock wrapper"
fi

# Golden SAFE copies must stay in sync with viewable logic
need "$SAFE_LOCK" 'tray_clock_viewable' 'SAFE order-lock has viewable'
need "$SAFE_PY" '_ensure_mapped' 'SAFE clock.py has ensure_mapped'
need "$SAFE_WRAP" '_clock_viewable' 'SAFE wrapper has viewable'

# desktop-ensure must not skip start solely because PID exists
if grep -nE '!\s*pgrep[^
]*ps4-tray-clock' "$ENS" >/dev/null 2>&1; then
  echo "FAIL: desktop-ensure still has ! pgrep tray-clock gate"
  fail=1
else
  echo "OK: desktop-ensure has no ! pgrep tray-clock gate"
fi

if [[ "$fail" -ne 0 ]]; then
  echo "=== FAILED ==="
  exit 1
fi
echo "=== OK ==="
exit 0

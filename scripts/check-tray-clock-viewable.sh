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
need "$LOCK" 'ps4-tray-clock\.lock' 'order-lock clears flock on unmapped restart'
need "$LOCK" 'IsViewable' 'order-lock requires X IsViewable'
need "$LOCK" 'width >= 200|g\.width >= 200' 'order-lock requires width ≥200'
need "$WRAP" '_clock_viewable' 'wrapper checks viewable before exit 0'
need "$WRAP" 'IsViewable' 'wrapper uses IsViewable'
need "$WRAP" 'ps4-tray-clock\.lock' 'wrapper clears lock on unmapped relaunch'
need "$PY" '_ensure_mapped' 'clock.py self-heals mapped state'
need "$PY" 'return True  # keep polling|return True.*keep polling' 'clock.py keeps ensure_mapped timer'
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
need "$SAFE_LOCK" 'IsViewable' 'SAFE order-lock uses IsViewable'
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

# Edge: live vs SAFE critical snippets must not drift
if ! python3 - "$LOCK" "$SAFE_LOCK" "$PY" "$SAFE_PY" <<'PY'
import sys
from pathlib import Path

def must_contain(path: Path, needles, label: str) -> int:
    t = path.read_text(encoding="utf-8", errors="replace")
    bad = 0
    for n in needles:
        if n not in t:
            print(f"FAIL {label}: missing {n!r} in {path.name}")
            bad = 1
    return bad

rc = 0
lock_needles = [
    "tray_clock_viewable",
    "IsViewable",
    "window unmapped — restart",
    "ps4-tray-clock.lock",
]
py_needles = ["_ensure_mapped", "show_all", "set_keep_above"]
rc |= must_contain(Path(sys.argv[1]), lock_needles, "live-lock")
rc |= must_contain(Path(sys.argv[2]), lock_needles, "SAFE-lock")
rc |= must_contain(Path(sys.argv[3]), py_needles, "live-py")
rc |= must_contain(Path(sys.argv[4]), py_needles, "SAFE-py")
if rc == 0:
    print("OK edge: live/SAFE clock viewable contracts aligned")
sys.exit(rc)
PY
then
  fail=1
fi

# Edge: geometry thresholds — tiny/unmapped windows must fail viewable predicate
if ! python3 - <<'PY'
# Mirror tray_clock_viewable acceptance (no X needed)
cases = [
    # map_state, w, h, expect_ok
    (2, 536, 48, True),   # IsViewable=2 typical
    (2, 199, 48, False),  # too narrow
    (2, 200, 23, False),  # too short
    (2, 200, 24, True),   # min ok
    (0, 536, 48, False),  # IsUnmapped
    (1, 536, 48, False),  # IsUnviewable
]
IsViewable = 2
fail = 0
for state, w, h, expect in cases:
    ok = state == IsViewable and w >= 200 and h >= 24
    if ok != expect:
        print(f"FAIL predicate state={state} {w}x{h} -> {ok} want {expect}")
        fail = 1
if fail == 0:
    print("OK edge: viewable predicate rejects unmapped/tiny windows")
raise SystemExit(fail)
PY
then
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "=== FAILED ==="
  exit 1
fi
echo "=== OK ==="
exit 0

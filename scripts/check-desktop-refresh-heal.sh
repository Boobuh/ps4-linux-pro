#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-18: Refresh UI dropped language StatusIcon, datetime overlay,
# desktop RMB, and icons — order-lock once ran as $U (runuser failed) and pcmanfm
# recycle did not wait for a mapped desktop.
#
# Usage: bash scripts/check-desktop-refresh-heal.sh
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
echo "=== check-desktop-refresh-heal ==="

REF="$REPO/scripts/linux-postinstall/ps4-desktop-refresh-ui.sh"
SAFE="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-desktop-refresh-ui.sh"
LOCK="$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh"
SAFE_LOCK="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-order-lock.sh"

need() {
  local f="$1" pat="$2" msg="$3"
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing $f"; fail=1; return
  fi
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"; fail=1
  else
    echo "OK: $msg"
  fi
}

forbid() {
  local f="$1" pat="$2" msg="$3"
  if grep -nE "$pat" "$f" | grep -vE '^\s*#|NEVER-AGAIN|never jwm' >/dev/null 2>&1; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$f" | grep -vE '^\s*#' | head -5 || true
    fail=1
  else
    echo "OK: $msg"
  fi
}

need "$REF" 'heal_tray_after_refresh' 'refresh heals tray after recycle'
need "$REF" 'wait_desktop_mapped|desktop_mapped' 'refresh waits for mapped desktop'
need "$REF" 'ps4-kb-tray-keepalive|ps4-kb-tray' 'refresh re-arms language tray'
need "$REF" 'ps4-tray-clock' 'refresh re-arms tray clock'
need "$REF" 'soft_recycle_desktop' 'refresh still soft-recycles pcmanfm'
forbid "$REF" 'jwm -reload|jwm -restart' 'refresh must not reload/restart jwm'
need "$SAFE" 'heal_tray_after_refresh' 'SAFE refresh has tray heal'
need "$LOCK" 'may not be used by non-root|Passthrough when already user' \
  'order-lock documents non-root runuser passthrough'
# Passthrough function must exist for non-root
need "$LOCK" 'if \[\[ "\$\(id -u\)" -ne 0 \]\]' 'order-lock installs runuser shim when non-root'

cmp -s "$REF" "$SAFE" || { echo "FAIL: SAFE refresh out of sync"; fail=1; }
cmp -s "$LOCK" "$SAFE_LOCK" || { echo "FAIL: SAFE order-lock out of sync"; fail=1; }

# --- Unit: non-root runuser shim strips -u USER -- and runs the command ---
python3 - <<'PY' || fail=1
import os, subprocess, tempfile, textwrap
from pathlib import Path

repo = Path(os.environ.get("REPO", ".")).resolve()
lock = (repo / "scripts/linux-postinstall/ps4-tray-order-lock.sh").read_text(encoding="utf-8")
# Extract only the non-root runuser shim block for a hermetic test.
start = lock.find('if [[ "$(id -u)" -ne 0 ]]; then')
end = lock.find("MODE=", start)
if start < 0 or end < 0:
    print("FAIL unit: could not locate runuser shim")
    raise SystemExit(1)
shim = lock[start:end]
script = textwrap.dedent(
    f"""
    set -euo pipefail
    # Pretend non-root even if this host is root in CI (force shim path)
    id() {{ echo 1000; }}
    {shim}
    # Probe: runuser -u someone -- must execute printf
    out=$(runuser -u nobody -- printf 'HIT')
    [[ "$out" == "HIT" ]] || {{ echo "FAIL got=$out"; exit 1; }}
    out2=$(runuser -u nobody -- env FOO=1 bash -c 'printf %s "$FOO"')
    [[ "$out2" == "1" ]] || {{ echo "FAIL env passthrough got=$out2"; exit 1; }}
    echo "OK unit: non-root runuser shim passthrough"
    """
)
r = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
print(r.stdout.strip() or r.stderr.strip())
raise SystemExit(0 if r.returncode == 0 else 1)
PY

# --- Unit: refresh script declares heal + mapped wait (static already); behavioral
#     contract on heal_tray_after_refresh body existence ---
python3 - <<'PY' || fail=1
from pathlib import Path
import os, re
repo = Path(os.environ.get("REPO", ".")).resolve()
ref = (repo / "scripts/linux-postinstall/ps4-desktop-refresh-ui.sh").read_text(encoding="utf-8")
# heal must call order-lock once AND keepalive/clock
body = re.search(r"heal_tray_after_refresh\(\)\s*\{(.*?)^\}", ref, re.S | re.M)
if not body:
    print("FAIL unit: heal_tray_after_refresh body missing")
    raise SystemExit(1)
b = body.group(1)
for need in ("ps4-tray-order-lock.sh", "ps4-kb-tray", "ps4-tray-clock"):
    if need not in b:
        print(f"FAIL unit: heal missing {need}")
        raise SystemExit(1)
# soft_recycle must wait_desktop_mapped
soft = re.search(r"soft_recycle_desktop\(\)\s*\{(.*?)^\}", ref, re.S | re.M)
if not soft or "wait_desktop_mapped" not in soft.group(1):
    print("FAIL unit: soft_recycle must wait_desktop_mapped")
    raise SystemExit(1)
if "retry once" not in soft.group(1):
    print("FAIL unit: soft_recycle must retry desktop start")
    raise SystemExit(1)
print("OK unit: heal + wait_desktop_mapped + retry contracts")
PY

# --- Unit: ensure_kb_tray still works with mocked runuser (existing policy) ---
_heal_tmp="$REPO/tmp"
mkdir -p "$_heal_tmp" 2>/dev/null || true
if ! bash "$REPO/scripts/check-kb-tray-restart-policy.sh" >"$_heal_tmp/check-kb-tray-restart-policy.out" 2>&1; then
  echo "FAIL: check-kb-tray-restart-policy"
  tail -n 20 "$_heal_tmp/check-kb-tray-restart-policy.out" || true
  fail=1
else
  echo "OK: check-kb-tray-restart-policy still green"
fi

# --- Unit: check-tray-clock-viewable still green if present ---
if [[ -x "$REPO/scripts/check-tray-clock-viewable.sh" ]]; then
  if ! bash "$REPO/scripts/check-tray-clock-viewable.sh" >"$_heal_tmp/check-tray-clock-viewable.out" 2>&1; then
    echo "FAIL: check-tray-clock-viewable"
    tail -n 20 "$_heal_tmp/check-tray-clock-viewable.out" || true
    fail=1
  else
    echo "OK: check-tray-clock-viewable still green"
  fi
fi

if [[ "$fail" -ne 0 ]]; then
  echo "=== FAILED ==="
  exit 1
fi
echo "=== OK ==="
exit 0

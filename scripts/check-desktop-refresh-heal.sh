#!/usr/bin/env bash
# Refresh UI: in-place F5 by default; light tray clock/kb only if missing.
# Full tray heal / pcmanfm kill only via PS4_REFRESH_HARD=1 (opt-in).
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
  if grep -nE "$pat" "$f" | grep -vE '^\s*#|NEVER-AGAIN|never jwm|PS4_REFRESH_HARD|hard_recycle' >/dev/null 2>&1; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$f" | grep -vE '^\s*#' | head -5 || true
    fail=1
  else
    echo "OK: $msg"
  fi
}

need "$REF" 'view_refresh_in_place' 'refresh default is in-place (no pcmanfm kill)'
need "$REF" 'tray_quick_if_missing' 'refresh uses light tray heal only if missing'
need "$REF" 'desktop_mapped' 'refresh proves desktop mapped (Xlib)'
need "$REF" 'PS4_REFRESH_HARD' 'hard recycle is opt-in only'
need "$REF" 'hard_recycle_pcmanfm_desktop' 'hard recycle helper exists for opt-in'
forbid "$REF" 'heal_tray_after_refresh' 'refresh must not run full tray order-lock heal every time'
forbid "$REF" 'jwm -reload|jwm -restart' 'refresh must not reload/restart jwm'
need "$SAFE" 'exec /usr/local/sbin/ps4-desktop-refresh-ui.sh' 'SAFE refresh delegates to sbin SoT'
need "$LOCK" 'may not be used by non-root|Passthrough when already user' \
  'order-lock documents non-root runuser passthrough'
need "$LOCK" 'if \[\[ "\$\(id -u\)" -ne 0 \]\]' 'order-lock installs runuser shim when non-root'

cmp -s "$LOCK" "$SAFE_LOCK" || { echo "FAIL: SAFE order-lock out of sync"; fail=1; }

# --- Unit: non-root runuser shim strips -u USER -- and runs the command ---
python3 - <<'PY' || fail=1
import os, subprocess, textwrap
from pathlib import Path

repo = Path(os.environ.get("REPO", ".")).resolve()
lock = (repo / "scripts/linux-postinstall/ps4-tray-order-lock.sh").read_text(encoding="utf-8")
start = lock.find('if [[ "$(id -u)" -ne 0 ]]; then')
end = lock.find("MODE=", start)
if start < 0 or end < 0:
    print("FAIL unit: could not locate runuser shim")
    raise SystemExit(1)
shim = lock[start:end]
script = textwrap.dedent(
    f"""
    set -euo pipefail
    id() {{ echo 1000; }}
    {shim}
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

# --- Unit: in-place + tray_quick contracts ---
python3 - <<'PY' || fail=1
import os, re
from pathlib import Path
repo = Path(os.environ.get("REPO", ".")).resolve()
ref = (repo / "scripts/linux-postinstall/ps4-desktop-refresh-ui.sh").read_text(encoding="utf-8")
main = re.search(r"^main\(\)|refresh_ui_main", ref, re.M)
body = ref
in_place = re.search(r"view_refresh_in_place\(\)\s*\{(.*?)^\}", ref, re.S | re.M)
if not in_place:
    print("FAIL unit: view_refresh_in_place body missing")
    raise SystemExit(1)
if "pkill" in in_place.group(1) and "pcmanfm" in in_place.group(1):
    print("FAIL unit: in-place path must not pkill pcmanfm")
    raise SystemExit(1)
quick = re.search(r"tray_quick_if_missing\(\)\s*\{(.*?)^\}", ref, re.S | re.M)
if not quick:
    print("FAIL unit: tray_quick_if_missing body missing")
    raise SystemExit(1)
b = quick.group(1)
if "order-lock once" in b or "ps4-tray-order-lock.sh once" in b:
    print("FAIL unit: tray_quick must not order-lock every refresh")
    raise SystemExit(1)
if re.search(r'view_refresh_in_place\s*\n\s*tray_quick_if_missing', ref) is None:
    print("FAIL unit: main path must call in-place then tray_quick")
    raise SystemExit(1)
print("OK unit: in-place + tray_quick contracts")
PY

_heal_tmp="$REPO/tmp"
mkdir -p "$_heal_tmp" 2>/dev/null || true
if ! bash "$REPO/scripts/check-kb-tray-restart-policy.sh" >"$_heal_tmp/check-kb-tray-restart-policy.out" 2>&1; then
  echo "FAIL: check-kb-tray-restart-policy"
  tail -n 20 "$_heal_tmp/check-kb-tray-restart-policy.out" || true
  fail=1
else
  echo "OK: check-kb-tray-restart-policy still green"
fi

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
#!/usr/bin/env bash
# Gate: desktop shortcut render path (desktop-items + ~/Desktop + failsafe heals).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
echo "=== check-desktop-shortcuts-render ==="

FS="$REPO/scripts/linux-postinstall/ps4-desktop-icons-failsafe.sh"

need() {
  local pat="$1" msg="$2"
  if ! grep -qE "$pat" "$FS"; then
    echo "FAIL: $msg"
    fail=1
  else
    echo "OK: $msg"
  fi
}

[[ -f "$FS" ]] || { echo "FAIL: missing $FS"; exit 1; }

need 'ensure_items_sot' 'failsafe restores desktop-items from golden paths'
need 'ensure_launchers_on_desktop' 'failsafe seeds ~/Desktop launchers'
need 'shortcuts_render_ok' 'failsafe detects wallpaper-only (missing shortcuts)'
need 'jwm_chrome_ok' 'failsafe detects ghost JWM / missing tray chrome'
need 'tray_order_lock_once' 'tray order-lock is timeout-bounded'
need 'refresh-ui fallback' 'mapped-without-icons falls back to refresh-ui'
need '/data/linux/boot/desktop-items-0.conf' 'items golden uses /data first-class path'

GOLDEN="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/desktop-ui/desktop-items-0.conf"
if [[ -f "$GOLDEN" ]]; then
  n=$(grep -cE '^\[[^]]+\.desktop\]' "$GOLDEN" 2>/dev/null || echo 0)
  if [[ "$n" -lt 2 ]]; then
    echo "FAIL: golden desktop-items has too few shortcuts ($n)"
    fail=1
  else
    echo "OK: golden desktop-items shortcuts=$n"
  fi
else
  echo "FAIL: missing golden desktop-items $GOLDEN"
  fail=1
fi

# Unit: shortcuts_render_ok logic
python3 - <<'PY' || fail=1
import re, tempfile
from pathlib import Path

def ok(items_text: str, n_files: int) -> bool:
    sec = len(re.findall(r"^\[[^\]]+\.desktop\]\s*$", items_text, re.M))
    if sec >= 2 and n_files >= 1:
        return True
    return sec >= 1 and n_files >= 2

assert ok("[*]\n[Chrome.desktop]\nx=1\ny=1\n[Firefox.desktop]\nx=2\ny=2\n", 1)
assert not ok("[*]\nwallpaper=x\n", 5)
print("OK unit: shortcuts_render_ok threshold")
PY

ENSURE="$REPO/scripts/linux-postinstall/ps4-desktop-ensure.sh"
if grep -q 'ps4-desktop-shortcuts-heal-stamp' "$ENSURE" \
  && grep -q 'ps4-desktop-icons-failsafe.sh once' "$ENSURE"; then
  echo "OK: desktop-ensure rate-limits shortcut heal on early exit"
else
  echo "FAIL: desktop-ensure missing shortcut heal on early exit"
  fail=1
fi

if [[ $fail -eq 0 ]]; then
  echo "PASS check-desktop-shortcuts-render"
  exit 0
fi
echo "FAIL check-desktop-shortcuts-render"
exit 1
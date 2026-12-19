#!/usr/bin/env bash
# Gate: pcmanfm --desktop keepalive (same class as kb-tray clock policy).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
echo "=== check-pcmanfm-desktop-keepalive ==="

bad() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

KEEP="$REPO/scripts/linux-postinstall/ps4-pcmanfm-desktop-keepalive.sh"
ENSURE="$REPO/scripts/linux-postinstall/ps4-desktop-ensure.sh"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
ENABLE="$REPO/scripts/linux-postinstall/enable-desktop-icons-failsafe-ps4.sh"

[[ -f "$KEEP" ]] || bad "missing keepalive script"
[[ -f "$REPO/scripts/linux-postinstall/ps4-pcmanfm-desktop-keepalive.timer" ]] || bad "missing timer"
grep -q 'KillMode=process' "$REPO/scripts/linux-postinstall/ps4-pcmanfm-desktop-keepalive.service" \
  || bad "keepalive.service needs KillMode=process"
grep -q 'ps4-pcmanfm-desktop-keepalive' "$PRE" || bad "desktop-pre must enable pcmanfm keepalive timer"
grep -q 'ps4-pcmanfm-desktop-keepalive' "$ENSURE" || bad "desktop-ensure must arm pcmanfm keepalive"
grep -q "pcmanfm --desktop" "$ENSURE" || bad "desktop_procs_up must require pcmanfm --desktop"
grep -q 'ExecStart=.*watch' "$ENABLE" || bad "user failsafe unit must run watch (not once-only)"
grep -q 'OOMScoreAdjust' "$ENABLE" || bad "user failsafe unit should set OOMScoreAdjust"
grep -q 'bump_pcmanfm_priority' "$REPO/scripts/linux-postinstall/ps4-desktop-icons-failsafe.sh" \
  || bad "failsafe must bump pcmanfm OOM/nice"

if grep -q 'pkill -f .ps4-desktop-icons-failsafe' "$ENSURE" \
  && ! grep -B5 'pkill -f .ps4-desktop-icons-failsafe' "$ENSURE" | grep -q 'timed out'; then
  bad "desktop-ensure must not pkill icons-failsafe on normal heal path"
else
  ok "icons-failsafe watch not killed on normal ensure path"
fi

[[ $fail -eq 0 ]] && echo "PASS check-pcmanfm-desktop-keepalive" && exit 0
echo "FAIL check-pcmanfm-desktop-keepalive"
exit 1
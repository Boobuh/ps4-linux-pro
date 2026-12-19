#!/usr/bin/env bash
# Language tray (ps4-kb-tray) must not be killed by a single xdotool miss.
# Static + behavioral edge-case gate for ps4-tray-order-lock.sh ensure_kb_tray
# (NEVER-AGAIN 2026-12-18).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

LOCK="$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh"
ASSET="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin/ps4-tray-order-lock.sh"

grep -q 'KB_TRAY_MISS_MAX=' "$LOCK" || bad "miss threshold missing"
grep -q 'kb_tray_dock_state()' "$LOCK" || bad "dock state helper missing"
# Unqueryable X must never restart the applet.
grep -q 'unknown)' "$LOCK" || bad "unknown state not handled"
# XAUTHORITY must not be stripped for the xdotool probe (it made every probe fail).
sed -n '/^kb_tray_dock_state()/,/^}/p' "$LOCK" | grep -q 'env -u XAUTHORITY' && bad "dock probe strips XAUTHORITY"
# The restart (pkill) must sit after the grace threshold check inside ensure_kb_tray.
awk '/^ensure_kb_tray\(\)/{f=1} f&&/pkill -u "\$uid" -f .ps4-kb-tray-applet/{p=NR} f&&/KB_TRAY_MISS_MAX/{m=NR} END{exit !(m && p && m < p)}' "$LOCK" \
  || bad "pkill of applet is not gated behind KB_TRAY_MISS_MAX"
cmp -s "$LOCK" "$ASSET" || bad "golden copy out of sync with ps4-tray-order-lock.sh"

# Golden preboot contract: language switcher MUST be in golden jwmrc, golden bin,
# desktop-launch preboot, and never stripped by enable-kb-tray / enable-tray-order.
GOLDEN_JWM="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml"
GOLDEN_BIN="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin"
LAUNCH="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"
EN_KB="$REPO/scripts/linux-postinstall/enable-kb-tray-ps4.sh"
EN_ORD="$REPO/scripts/linux-postinstall/enable-tray-order-ps4.sh"

grep -q '/usr/local/bin/ps4-kb-tray &amp;' "$GOLDEN_JWM" || bad "golden jwmrc-default.xml missing ps4-kb-tray in StartupCommand"
SOT="$REPO/scripts/linux-postinstall/ps4-tray-jwmrc-sot.py"
grep -q 'normalize_startup_tray_order' "$SOT" || bad "ps4-tray-jwmrc-sot.py must normalize kb-tray before order-lock"
export REPO
python3 - <<'PY' || bad "normalize_startup_tray_order unit"
import importlib.util
from pathlib import Path
import os
p = Path(os.environ["REPO"]) / "scripts/linux-postinstall/ps4-tray-jwmrc-sot.py"
spec = importlib.util.spec_from_file_location("sot", p)
sot = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sot)
sample = """<StartupCommand>
       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;
           /usr/local/bin/ps4-kb-tray &amp;
    </StartupCommand>"""
out = sot.normalize_startup_tray_order(sample)
assert out.index("ps4-kb-tray") < out.index("ps4-tray-order-lock"), out
print("OK unit: normalize_startup_tray_order")
PY
grep -q 'wait_kb_tray_embedded' "$LOCK" || bad "order-lock must wait_kb_tray_embedded before jwm reload"
export REPO
python3 - <<'PY' || bad "golden StartupCommand: ps4-kb-tray must precede ps4-tray-order-lock.sh once"
import re, os, sys
from pathlib import Path
p = Path(os.environ["REPO"]) / "scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml"
t = p.read_text(encoding="utf-8", errors="replace")
m = re.search(r"<StartupCommand>.*?</StartupCommand>", t, re.S)
if not m:
    sys.exit(1)
block = m.group(0)
kb = block.find("ps4-kb-tray")
lock = block.find("ps4-tray-order-lock.sh")
if kb < 0 or lock < 0 or kb > lock:
    sys.exit(1)
print("OK unit: startup kb-tray before order-lock")
PY
[[ -f "$GOLDEN_BIN/ps4-kb-tray" && -f "$GOLDEN_BIN/ps4-kb-tray-applet.py" ]] || bad "golden bin missing ps4-kb-tray wrapper or applet"
grep -q '/usr/local/bin/ps4-kb-tray' "$LAUNCH" || bad "ps4-desktop-launch.sh does not preboot ps4-kb-tray"
grep -q 'start_language_tray_now' "$LAUNCH" || bad "ps4-desktop-launch.sh missing start_language_tray_now (must arm EN/UA before SUCCESS)"
grep -q 'ps4-tray-order-lock\.sh watch' "$LAUNCH" || bad "ps4-desktop-launch.sh must spawn order-lock watch with language tray"
grep -q 'ps4-kb-tray-keepalive' "$REPO/scripts/linux-postinstall/ps4-desktop-ensure.sh" || bad "desktop-ensure must arm keepalive when lock busy"
[[ -f "$REPO/scripts/linux-postinstall/ps4-kb-tray-keepalive.sh" ]] || bad "missing ps4-kb-tray-keepalive.sh"
[[ -f "$REPO/scripts/linux-postinstall/ps4-kb-tray-keepalive.timer" ]] || bad "missing ps4-kb-tray-keepalive.timer"
grep -q 'ps4-kb-tray-keepalive.timer' "$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh" || bad "desktop-pre must enable kb-tray keepalive timer"
grep -q 'ps4-kb-tray-boot-prep' "$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh" || bad "desktop-pre must run kb-tray boot-prep (prerender + preboot)"
grep -q 'order-lock once is NOT here' "$LAUNCH" || bad "session_helpers must not race order-lock once before language embed"
grep -q 'exec 8>' "$REPO/scripts/linux-postinstall/ps4-kb-tray.sh" || bad "ps4-kb-tray.sh must flock on fd 8 (not ensure's fd 9)"
grep -q 'exec 9>' "$REPO/scripts/linux-postinstall/ps4-kb-tray.sh" && bad "ps4-kb-tray.sh still uses fd 9 (steals desktop-ensure.lock)"
grep -q 'exec 8>' "$GOLDEN_BIN/ps4-kb-tray" || bad "golden ps4-kb-tray must flock on fd 8"
KEEPALIVE="$REPO/scripts/linux-postinstall/ps4-kb-tray-keepalive.sh"
grep -q 'clear_stale_kb_tray' "$KEEPALIVE" || bad "keepalive must clear stale wrapper/lock"
grep -q 'ps4-tray-order-watch.lock' "$KEEPALIVE" || bad "keepalive must clear stale order-watch.lock"
grep -q 'setsid -f' "$KEEPALIVE" || bad "keepalive must setsid -f so oneshot cannot reap tray"
grep -q 'nohup /usr/local/bin/ps4-kb-tray' "$KEEPALIVE" && bad "keepalive must not use nohup& inside runuser"
grep -q 'KillMode=process' "$REPO/scripts/linux-postinstall/ps4-kb-tray-keepalive.service" || bad "keepalive.service must KillMode=process"
grep -q 'bash /usr/local/bin/ps4-kb-tray' "$LOCK" || bad "order-lock ensure_kb_tray must kill stuck bash wrappers"
grep -q 'setsid -f' "$LOCK" || bad "order-lock must setsid -f when spawning kb-tray"
grep -q 'nohup /usr/local/bin/ps4-kb-tray' "$LOCK" && bad "order-lock must not spawn kb-tray via nohup& inside runuser"
grep -q 'Stale holder' "$REPO/scripts/linux-postinstall/ps4-kb-tray.sh" || bad "ps4-kb-tray.sh must steal stale flock"
grep -q 'timeout 2 fuser' "$KEEPALIVE" || bad "keepalive must fuser -k stale lock holders"
grep -q 'timeout 2 fuser' "$REPO/scripts/linux-postinstall/ps4-kb-tray.sh" || bad "wrapper must timeout 2 fuser -k when stealing"
grep -q '/usr/local/bin/ps4-kb-tray &amp;' "$EN_KB" || bad "enable-kb-tray-ps4.sh strips ps4-kb-tray without re-adding it"
grep -q '/usr/local/bin/ps4-kb-tray &amp;' "$EN_ORD" || bad "enable-tray-order-ps4.sh strips ps4-kb-tray without re-adding it"

# Behavioral unit tests on the real ensure_kb_tray() body with mocked X/proc.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Extract KB_TRAY_MISS_MAX and ensure_kb_tray() verbatim, redirecting /run/user/$uid
# and /usr/local/bin to $TMP so the test is hermetic and never touches the host.
{
  grep '^KB_TRAY_MISS_MAX=' "$LOCK"
  sed -n '/^ensure_kb_tray()/,/^}/p' "$LOCK" \
    | sed "s|/run/user/\"\\\$uid\"|$TMP/run|g; s|/run/user/\\\$uid|$TMP/run|g; s|/usr/local/bin/ps4-kb-tray-applet.py|$TMP/bin/ps4-kb-tray-applet.py|g; s|/usr/local/bin/ps4-kb-tray|$TMP/bin/ps4-kb-tray|g"
} >"$TMP/fn.sh"

mkdir -p "$TMP/run" "$TMP/bin"
printf '#!/bin/sh\nexit 0\n' >"$TMP/bin/ps4-kb-tray"
chmod +x "$TMP/bin/ps4-kb-tray"
python3 -c 'print("#" * 600)' >"$TMP/bin/ps4-kb-tray-applet.py"

run_case() {
  local name="$1" pgrep_rc="$2" dock_state="$3" pre_miss="$4" expect_pkill="$5" expect_launch="$6" expect_miss="$7"
  rm -f "$TMP/run/ps4-kb-tray.miss" "$TMP/pkill.hit" "$TMP/launch.hit"
  [[ -n "$pre_miss" ]] && echo "$pre_miss" >"$TMP/run/ps4-kb-tray.miss"

  bash -c "
    set -eu
    U=psxita; uid=1000
    log() { :; }
    sleep() { :; }
    pgrep() { return $pgrep_rc; }
    kb_tray_dock_state() { echo '$dock_state'; }
    pkill() { touch '$TMP/pkill.hit'; }
    runuser() { touch '$TMP/launch.hit'; }
    source '$TMP/fn.sh'
    ensure_kb_tray
  "

  local got_pkill=0 got_launch=0 got_miss=""
  [[ -f "$TMP/pkill.hit" ]] && got_pkill=1
  [[ -f "$TMP/launch.hit" ]] && got_launch=1
  [[ -f "$TMP/run/ps4-kb-tray.miss" ]] && got_miss=$(cat "$TMP/run/ps4-kb-tray.miss")

  if [[ "$got_pkill" != "$expect_pkill" || "$got_launch" != "$expect_launch" || "$got_miss" != "$expect_miss" ]]; then
    bad "unit[$name]: got pkill=$got_pkill launch=$got_launch miss='$got_miss' (want $expect_pkill/$expect_launch/'$expect_miss')"
  else
    echo "OK unit: $name"
  fi
}

# Edge cases:
# 1. Embedded clears prior miss counter, never kills or relaunches.
run_case "embedded clears misses"       0 embedded 4  0 0 ""
# 2. Unknown (X busy/unqueryable) never kills, never relaunches, preserves counter.
run_case "unknown preserves state"      0 unknown  3  0 0 "3"
# 3. Single missing tick increments counter, does not kill.
run_case "missing 1/6 no kill"          0 missing  "" 0 0 "1"
# 4. Fifth missing tick (below threshold 6) still does not kill.
run_case "missing 5/6 no kill"          0 missing  4  0 0 "5"
# 5. Sixth missing tick hits KB_TRAY_MISS_MAX → kills, clears miss file, relaunches.
run_case "missing 6/6 restarts"         0 missing  5  1 1 ""
# 6. Applet not running at all → starts immediately without waiting for misses.
run_case "dead applet starts now"       1 missing  "" 1 1 ""

if [[ $fail -ne 0 ]]; then
  echo "FAIL — check-kb-tray-restart-policy" >&2
  exit 1
fi
echo "OK check-kb-tray-restart-policy"

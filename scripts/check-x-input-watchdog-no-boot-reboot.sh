#!/usr/bin/env bash
# NEVER-AGAIN (2026-12-18): desktop-ensure held /run/ps4-desktop-ensure.lock and
# called `ps4-x-input-watchdog.sh check`, which recursively called desktop-ensure
# (flock skip), saw xset fail (forced empty ~/.Xauthority + 2s timeout), and ran
# `systemctl reboot` right in the middle of boot (12:25:25).
#
# Static contract checks + behavioral unit tests for all edge cases.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/.." && pwd)
ENS="$REPO/scripts/linux-postinstall/ps4-desktop-ensure.sh"
WD="$REPO/scripts/linux-postinstall/ps4-x-input-watchdog.sh"
LAUNCH="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"

fail=0
pass() { echo "OK: $*"; }
err()  { echo "FAIL: $*" >&2; fail=1; }

# ---------------------------------------------------------------------------
# 1) Static contract checks
# ---------------------------------------------------------------------------
for f in "$ENS" "$WD" "$LAUNCH"; do
  [[ -f "$f" ]] || { err "missing $f"; exit 1; }
  bash -n "$f" || err "bash -n failed: $f"
done

# desktop-ensure must NEVER invoke ps4-x-input-watchdog.sh (flock deadlock)
if grep -v '^[[:space:]]*#' "$ENS" | grep -q 'ps4-x-input-watchdog\.sh'; then
  err "ps4-desktop-ensure.sh must NOT call ps4-x-input-watchdog.sh (flock deadlock → boot reboot)"
else
  pass "desktop-ensure does not recursively call ps4-x-input-watchdog.sh"
fi

# Both x_responsive() implementations must probe without XAUTHORITY first
for f in "$ENS" "$WD"; do
  if grep -q 'env -u XAUTHORITY DISPLAY=:0' "$f"; then
    pass "$(basename "$f") probes env -u XAUTHORITY first"
  else
    err "$(basename "$f") missing env -u XAUTHORITY probe in x_responsive()"
  fi
done

# Watchdog check mode must pass allow_reboot=0 and guard against ensure.lock
if grep -q 'recover_once 0' "$WD" && grep -q 'flock -n /run/ps4-desktop-ensure\.lock' "$WD"; then
  pass "watchdog check mode disables reboot and checks ensure.lock before invoking desktop-ensure"
else
  err "watchdog missing recover_once 0 or ensure.lock guard"
fi

# desktop-launch must bound systemctl unmask and loginctl with timeout
if grep -q 'timeout 2 systemctl unmask' "$LAUNCH" && grep -q 'timeout 2 loginctl list-sessions' "$LAUNCH"; then
  pass "desktop-launch bounds systemctl unmask and loginctl with timeout 2"
else
  err "desktop-launch has unbounded systemctl unmask or loginctl (78s D-Bus stall risk)"
fi

# Single-instance flock + CLOEXEC on BOTH desktop-ensure and x-input-watchdog
if grep -q 'flock -n 9' "$ENS" && grep -q '9>&-' "$ENS"; then
  pass "desktop-ensure enforces single-instance flock and closes fd 9 in children"
else
  err "desktop-ensure missing single-instance flock or 9>&- child fd closure"
fi

if grep -q 'ps4-x-input-watchdog\.lock' "$WD" && grep -q 'flock -n 8' "$WD" && grep -q '8>&-' "$WD"; then
  pass "x-input-watchdog enforces single-instance flock (daemon + check) and closes fd 8"
else
  err "x-input-watchdog missing single-instance flock or 8>&- child fd closure"
fi

# desktop-ensure must probe x_responsive once per run (never double-probe into kill-X)
# and guard the kill-X reset block with machine_overloaded + 3-strike X_MISS_MAX.
if grep -q '_X_PROBED_OK=1' "$ENS" && grep -q 'X_MISS_MAX=3' "$ENS" \
  && grep -q 'desktop_procs_up && machine_overloaded && ! gfx_hang_now' "$ENS"; then
  pass "desktop-ensure uses single probe, 3-strike miss threshold, and final overload fail-safe"
else
  err "desktop-ensure missing single-probe, 3-strike miss threshold, or final overload fail-safe"
fi

# desktop-launch must NEVER unbind the framebuffer console (echo 0 → vtcon*/bind).
# Unbinding fbcon causes the kernel to rebind dummy console → Xorg dies with
# "VT_ACTIVATE failed: Input/output error" (NEVER-AGAIN 2026-12-18).
if grep -qE "frame buffer.*echo 0 >.*bind" "$LAUNCH"; then
  err "ps4-desktop-launch.sh unbinds framebuffer console (causes Xorg VT_ACTIVATE EIO)"
else
  pass "desktop-launch keeps framebuffer console bound (no VT_ACTIVATE EIO)"
fi
OVERLAY_LAUNCH="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-launch.sh"
if [[ -f "$OVERLAY_LAUNCH" ]]; then
  if grep -qE "frame buffer.*echo 0 >.*bind" "$OVERLAY_LAUNCH"; then
    err "overlays/bin/ps4-desktop-launch.sh still unbinds framebuffer console"
  else
    pass "overlays/bin/ps4-desktop-launch.sh keeps framebuffer console bound"
  fi
fi

# Never kill a healthy Xorg when only WM (jwm) is missing; protect Xorg from OOM/SIGHUP
if grep -q 'Xorg healthy (_X_PROBED_OK=1) but WM missing' "$ENS"; then
  pass "desktop-ensure preserves healthy Xorg when only WM is missing"
else
  err "desktop-ensure still kills healthy Xorg when WM is missing"
fi

if grep -q 'xorg_reuse_responsive' "$LAUNCH" \
  && grep -q 'spawn_xorg_detached' "$LAUNCH" \
  && grep -q 'setsid nohup' "$LAUNCH" \
  && grep -q 'oom_score_adj' "$LAUNCH"; then
  pass "desktop-launch reuses live Xorg and detaches new Xorg via setsid+nohup+oom_score_adj=-500"
else
  err "desktop-launch missing live-Xorg reuse, setsid+nohup detachment, or oom_score_adj=-500"
fi

# Systemd units that launch Xorg must use KillMode=process, and ensure timer must auto-restore forever
for u in ps4-desktop-prep.service ps4-desktop-ensure.service; do
  if grep -q '^KillMode=process' "$REPO/scripts/linux-postinstall/$u"; then
    pass "$u has KillMode=process (systemd will not kill Xorg on unit exit)"
  else
    err "$u missing KillMode=process"
  fi
done
if grep -q '^OnUnitInactiveSec=' "$REPO/scripts/linux-postinstall/ps4-desktop-ensure.timer"; then
  pass "ps4-desktop-ensure.timer has OnUnitInactiveSec= (continuous auto-restore if Xorg dies)"
else
  err "ps4-desktop-ensure.timer missing OnUnitInactiveSec= continuous restore"
fi

# Watchdog must use the unified boot logger SoT (ps4_boot_log / ps4-boot-log.sh), never a separate log file
if grep -q 'ps4_boot_log watchdog' "$WD" && ! grep -q 'ps4-x-input-watchdog\.log' "$WD"; then
  pass "x-input-watchdog uses unified logger SoT (no separate watchdog log file)"
else
  err "x-input-watchdog not using unified logger SoT or still references ps4-x-input-watchdog.log"
fi

# ---------------------------------------------------------------------------
# 2) Behavioral unit tests (isolated tmpdir with mocked system commands)
# ---------------------------------------------------------------------------
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Extract watchdog helpers from the real watchdog script
python3 - "$WD" "$TMP/wd_funcs.sh" <<'PY'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
out = ['LOAD_OVERLOAD_THRESH="${PS4_LOAD_OVERLOAD_THRESH:-6}"']
for name in ("x_responsive", "gfx_hang_seen", "machine_overloaded", "soft_reboot_allowed", "recover_once"):
    m = re.search(rf"^{name}\(\) \{{.*?^\}}", src, flags=re.M | re.S)
    if not m:
        raise SystemExit(f"could not extract {name}() from {sys.argv[1]}")
    out.append(m.group(0))
pathlib.Path(sys.argv[2]).write_text("\n\n".join(out) + "\n", encoding="utf-8")
PY

run_wd_test() {
  local desc="$1" expect="$2" body="$3"
  local rc=0
  bash -c "
    set +e
    log() { :; }
    REBOOT_STAMP='$TMP/last_reboot'
    LAST_XSET_RC=0
    source '$TMP/wd_funcs.sh'
    $body
  " >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq "$expect" ]]; then
    pass "unit: $desc (rc=$rc)"
  else
    err "unit: $desc (expected rc=$expect, got rc=$rc)"
  fi
}

# Helper to override /proc/uptime via awk mock and /run stamps via test wrapper
# Test 1: early boot (uptime=190 < 300) MUST suppress reboot even on real hang
run_wd_test "early boot (uptime=190s) suppresses reboot" 1 "
  awk() { echo 190; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 2: ps4-desktop-prep or ps4-desktop-polish still active MUST suppress reboot
run_wd_test "active ps4-desktop-prep suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { [[ \"\$*\" == *ps4-desktop-prep.service* ]] && return 0; return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

run_wd_test "active ps4-desktop-polish suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { [[ \"\$*\" == *ps4-desktop-polish.service* ]] && return 0; return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 3: no /run/ps4-boot-success or /run/ps4-desktop-ensure-ok suppresses reboot
# (on macOS /run doesn't exist, so this directly exercises the missing-stamp branch)
run_wd_test "missing healthy-boot stamp suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 4: instant auth/display error (rc=1, no gfx hang) suppresses reboot
# Rewrite /run/ps4-boot-success check to $TMP/boot-ok for isolated stamp testing
sed "s|/run/ps4-boot-success|$TMP/boot-ok|g; s|/run/ps4-desktop-ensure-ok|$TMP/ensure-ok|g" \
  "$TMP/wd_funcs.sh" >"$TMP/wd_funcs_iso.sh"

run_iso_test() {
  local desc="$1" expect="$2" body="$3"
  local rc=0
  bash -c "
    set +e
    log() { :; }
    REBOOT_STAMP='$TMP/last_reboot'
    LAST_XSET_RC=0
    source '$TMP/wd_funcs_iso.sh'
    $body
  " >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq "$expect" ]]; then
    pass "unit: $desc (rc=$rc)"
  else
    err "unit: $desc (expected rc=$expect, got rc=$rc)"
  fi
}

touch "$TMP/boot-ok"

run_iso_test "auth/display error (rc=1, no gfx hang) suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=1
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 5: rate-limit (< 1200s since last reboot) suppresses reboot even on real hang
run_iso_test "rate-limit (600s < 1200s) suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  LAST_XSET_RC=124
  echo \$(( \$(date +%s) - 600 )) >'$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 6: real X hang (rc=124) after boot + healthy stamp + normal load + outside rate-limit ALLOWS reboot
run_iso_test "real X hang (rc=124) after boot allows reboot" 0 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  machine_overloaded() { return 1; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 7: real amdgpu_job_timedout after boot ALLOWS reboot even if xset rc=1 and overloaded
run_iso_test "real amdgpu_job_timedout after boot allows reboot" 0 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 0; }
  machine_overloaded() { return 0; }
  LAST_XSET_RC=1
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 8: x_responsive() succeeds via env -u XAUTHORITY even when ~/.Xauthority is empty/bad
run_iso_test "x_responsive succeeds via env -u XAUTHORITY" 0 "
  timeout() {
    # Succeed only when -u XAUTHORITY was passed
    [[ \"\$*\" == *'-u XAUTHORITY'* ]] && return 0
    return 1
  }
  x_responsive && [[ \"\$LAST_XSET_RC\" -eq 0 ]]
"

# Test 9: x_responsive() records LAST_XSET_RC=124 when xset hangs
run_iso_test "x_responsive records LAST_XSET_RC=124 on timeout hang" 0 "
  timeout() { return 124; }
  if x_responsive; then exit 1; fi
  [[ \"\$LAST_XSET_RC\" -eq 124 ]]
"

# Test 10: high load (30.5, no gfx hang) suppresses reboot even on xset timeout (rc=124)
run_iso_test "overload (load=30.5, no gfx hang) suppresses reboot" 1 "
  awk() { echo 400; }
  systemctl() { return 1; }
  gfx_hang_seen() { return 1; }
  machine_overloaded() { return 0; }
  LAST_XSET_RC=124
  rm -f '$TMP/last_reboot'
  soft_reboot_allowed
"

# Test 11: recover_once under overload (no gfx hang) leaves X and Wine untouched
run_iso_test "recover_once under overload does not kill Wine or reset X" 0 "
  machine_overloaded() { return 0; }
  gfx_hang_seen() { return 1; }
  kill_wine_heavy() { touch '$TMP/wine_killed'; }
  x_responsive() { return 1; }
  rm -f '$TMP/wine_killed'
  recover_once 1 && [[ ! -f '$TMP/wine_killed' ]]
"

# Test 12: machine_overloaded() real thresholds + unreadable /proc/loadavg fail-safe
sed "s|/proc/loadavg|$TMP/fake_loadavg|g" "$TMP/wd_funcs.sh" >"$TMP/wd_funcs_load.sh"
run_load_test() {
  local desc="$1" load_val="$2" expect="$3"
  if [[ "$load_val" == "MISSING" ]]; then
    rm -f "$TMP/fake_loadavg"
  else
    printf '%s 1.00 1.00 1/100 1234\n' "$load_val" >"$TMP/fake_loadavg"
  fi
  local rc=0
  bash -c "set +e; source '$TMP/wd_funcs_load.sh'; machine_overloaded" >/dev/null 2>&1 || rc=$?
  if [[ "$rc" -eq "$expect" ]]; then
    pass "unit: $desc (rc=$rc)"
  else
    err "unit: $desc (expected rc=$expect, got rc=$rc)"
  fi
}
run_load_test "machine_overloaded(30.5) = true"     "30.50"   0
run_load_test "machine_overloaded(6.00) = true"     "6.00"    0
run_load_test "machine_overloaded(2.50) = false"    "2.50"    1
run_load_test "machine_overloaded(unreadable) = fail-safe true" "MISSING" 0

# Test 13: desktop-ensure machine_overloaded() matches same fail-safe contract
python3 - "$ENS" "$TMP/ens_load.sh" <<'PY'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"^machine_overloaded\(\) \{.*?^\}", src, flags=re.M | re.S)
if not m:
    raise SystemExit("could not extract machine_overloaded() from desktop-ensure")
body = 'LOAD_OVERLOAD_THRESH="${PS4_LOAD_OVERLOAD_THRESH:-6}"\n' + m.group(0)
pathlib.Path(sys.argv[2]).write_text(body.replace("/proc/loadavg", sys.argv[2] + ".loadavg") + "\n", encoding="utf-8")
PY
printf '30.25 25.00 20.00 8/300 999\n' >"$TMP/ens_load.sh.loadavg"
if bash -c "source '$TMP/ens_load.sh'; machine_overloaded"; then
  pass "unit: desktop-ensure machine_overloaded(30.25) = true"
else
  err "unit: desktop-ensure machine_overloaded(30.25) failed"
fi
rm -f "$TMP/ens_load.sh.loadavg"
if bash -c "source '$TMP/ens_load.sh'; machine_overloaded"; then
  pass "unit: desktop-ensure machine_overloaded(unreadable) = fail-safe true"
else
  err "unit: desktop-ensure machine_overloaded(unreadable) did not fail safe"
fi

# Test 14: desktop-launch release_console_for_x() binds framebuffer=1 and dummy=0
python3 - "$LAUNCH" "$TMP/launch_vt.sh" <<'PY'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"^release_console_for_x\(\) \{.*?^\}", src, flags=re.M | re.S)
if not m:
    raise SystemExit("could not extract release_console_for_x() from desktop-launch")
pathlib.Path(sys.argv[2]).write_text(m.group(0) + "\n", encoding="utf-8")
PY
mkdir -p "$TMP/vt/vtcon0" "$TMP/vt/vtcon1" "$TMP/fb0"
echo "(S) dummy device" >"$TMP/vt/vtcon0/name"
echo "1" >"$TMP/vt/vtcon0/bind"
echo "(M) frame buffer device" >"$TMP/vt/vtcon1/name"
echo "0" >"$TMP/vt/vtcon1/bind"
echo "1" >"$TMP/fb0/blank"
sed "s|/sys/class/vtconsole|$TMP/vt|g; s|/sys/class/graphics/fb0|$TMP/fb0|g" \
  "$TMP/launch_vt.sh" >"$TMP/launch_vt_iso.sh"
bash -c "chvt() { :; }; source '$TMP/launch_vt_iso.sh'; release_console_for_x"
if [[ "$(cat "$TMP/vt/vtcon0/bind")" == "0" && "$(cat "$TMP/vt/vtcon1/bind")" == "1" && "$(cat "$TMP/fb0/blank")" == "0" ]]; then
  pass "unit: release_console_for_x sets dummy=0, framebuffer=1, fb0/blank=0"
else
  err "unit: release_console_for_x produced dummy=$(cat "$TMP/vt/vtcon0/bind") fb=$(cat "$TMP/vt/vtcon1/bind") blank=$(cat "$TMP/fb0/blank")"
fi

# Test 15: xorg_reuse_responsive() returns 0 on live X and 1 on wedged/dead X
python3 - "$LAUNCH" "$TMP/launch_reuse.sh" <<'PY'
import pathlib, re, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"^xorg_reuse_responsive\(\) \{.*?^\}", src, flags=re.M | re.S)
if not m:
    raise SystemExit("could not extract xorg_reuse_responsive() from desktop-launch")
pathlib.Path(sys.argv[2]).write_text(m.group(0) + "\n", encoding="utf-8")
PY
if bash -c "UHOME='$TMP'; timeout() { return 0; }; source '$TMP/launch_reuse.sh'; xorg_reuse_responsive :0"; then
  pass "unit: xorg_reuse_responsive returns 0 when X responds (reuse live Xorg)"
else
  err "unit: xorg_reuse_responsive failed on live X"
fi
if ! bash -c "UHOME='$TMP'; timeout() { return 124; }; source '$TMP/launch_reuse.sh'; xorg_reuse_responsive :0"; then
  pass "unit: xorg_reuse_responsive returns 1 when X is wedged/dead (rc=124)"
else
  err "unit: xorg_reuse_responsive falsely succeeded on wedged X"
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — check-x-input-watchdog-no-boot-reboot" >&2
  exit 1
fi
echo "OK — x-input-watchdog / desktop-ensure deadlock & boot-reboot guards verified"

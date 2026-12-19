#!/bin/bash
# Keep KB/mouse usable: detect wedged X (Xorg alive, xset dead) / amdgpu gfx hang
# and recover — never leave the session input-dead after a Wine/DXVK GPU hang.
#
# NEVER-AGAIN (2026-12-18): Wow.exe/dxvk-submit → amdgpu ring gfx timeout →
# Xorg+jwm still "up" but xset hangs → USB KB/mouse dead until power-hold.
# desktop-ensure used to treat that as healthy (pgrep-only).
#
# Recovery order (no USB authorized / no getty under desktop / no HPD spam):
#  1) SIGKILL Wine/Wow by exact comm
#  2) Ask desktop-ensure to reset X+jwm
#  3) If still unresponsive → soft reboot (only way to clear DN GPU hang)
#
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set +e
umask 022

HDD=/ps4hdd/system/boot
REBOOT_STAMP=/var/lib/ps4/ps4-x-input-last-reboot
mkdir -p /var/lib/ps4 2>/dev/null || true

# Unified boot logger SoT (LOGGER-ONLY: no separate watchdog log file)
if [[ -x /bin/ps4-boot-paths.sh ]] || [[ -f /usr/local/lib/ps4-boot-paths.sh ]]; then
  # shellcheck disable=SC1091
  . /bin/ps4-boot-paths.sh 2>/dev/null || . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
fi

log() {
  local msg="x-input-watchdog: $*"
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log watchdog "$msg" >/dev/null 2>&1 || true
    return 0
  fi
  local _b
  for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
    [[ -x "$_b" ]] || continue
    PS4_BLOG_STAGE=watchdog PS4_BLOG_FORCE=1 "$_b" info "$msg" >/dev/null 2>&1 || true
    return 0
  done
}

# Probe X responsiveness; sets LAST_XSET_RC (0=ok, 124=hung/timeout, other=auth/err).
LAST_XSET_RC=0
x_responsive() {
  # Bound hard — never block the watchdog itself on a wedged X.
  # Root Xorg runs without -auth (-nolisten tcp): try without XAUTHORITY first
  # so an empty/stale ~/.Xauthority never masquerades as a wedged GPU/X hang.
  local xa="" rc1 rc2
  [[ -s /home/psxita/.Xauthority ]] && xa=/home/psxita/.Xauthority
  [[ -z "$xa" && -s /root/.Xauthority ]] && xa=/root/.Xauthority
  timeout 4 env -u XAUTHORITY DISPLAY=:0 HOME=/home/psxita xset q >/dev/null 2>&1
  rc1=$?
  if [[ "$rc1" -eq 0 ]]; then
    LAST_XSET_RC=0
    return 0
  fi
  if [[ -n "$xa" ]]; then
    timeout 4 env DISPLAY=:0 XAUTHORITY="$xa" HOME=/home/psxita xset q >/dev/null 2>&1
    rc2=$?
    if [[ "$rc2" -eq 0 ]]; then
      LAST_XSET_RC=0
      return 0
    fi
    [[ "$rc1" -eq 124 || "$rc2" -eq 124 ]] && LAST_XSET_RC=124 || LAST_XSET_RC=$rc2
    return 1
  fi
  LAST_XSET_RC=$rc1
  return 1
}

xorg_present() {
  pgrep -x Xorg >/dev/null 2>&1 && [[ -S /tmp/.X11-unix/X0 ]]
}

kill_wine_heavy() {
  # Exact comm only — never pgrep -f (matches this script / ssh cmdline)
  local pid comm
  while read -r pid comm; do
    case "$comm" in
      Wow.exe|wineserver|winedevice.exe|Battle.net.exe|Agent.exe)
        log "kill -9 $pid ($comm)"
        kill -9 "$pid" 2>/dev/null || true
        ;;
    esac
  done < <(ps -eo pid=,comm= 2>/dev/null)
}

gfx_hang_seen() {
  # Recent amdgpu job timeout (kernel ring hang)
  dmesg -T 2>/dev/null | tail -80 | grep -q 'amdgpu_job_timedout' && return 0
  journalctl -k -b --since '3 min ago' --no-pager 2>/dev/null | grep -q 'amdgpu_job_timedout' && return 0
  return 1
}

# Fail-safe under high load (e.g. load ~30 during disk I/O): a 4s xset timeout
# means the probe never got scheduled, not that the GPU wedged. If /proc/loadavg
# is unreadable, fail safe (treat as overloaded) and never tear down X.
LOAD_OVERLOAD_THRESH="${PS4_LOAD_OVERLOAD_THRESH:-6}"
machine_overloaded() {
  local l1
  l1=$(awk '{print $1}' /proc/loadavg 2>/dev/null || true)
  [[ -n "$l1" ]] || return 0
  awk -v l="$l1" -v t="$LOAD_OVERLOAD_THRESH" 'BEGIN{exit !(l+0 >= t+0)}' 2>/dev/null
}

soft_reboot_allowed() {
  local now last
  now=$(date +%s 2>/dev/null || echo 0)
  last=0
  [[ -f "$REBOOT_STAMP" ]] && last=$(cat "$REBOOT_STAMP" 2>/dev/null || echo 0)
  # Rate-limit: at most one auto-reboot / 20 minutes
  [[ $((now - last)) -ge 1200 ]] 2>/dev/null || return 1
  # NEVER-AGAIN (2026-12-18): never auto-reboot during boot sequence!
  # Require uptime >= 300s, boot desktop-prep/polish finished, and at least one
  # confirmed healthy desktop (/run/ps4-desktop-ensure-ok or /run/ps4-boot-success).
  local up
  up=$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)
  [[ "$up" -ge 300 ]] || return 1
  if systemctl is-active --quiet ps4-desktop-prep.service 2>/dev/null \
    || systemctl is-active --quiet ps4-desktop-polish.service 2>/dev/null; then
    return 1
  fi
  [[ -f /run/ps4-boot-success || -f /run/ps4-desktop-ensure-ok ]] || return 1
  # Never reboot solely because xset timed out under high load (no GPU hang).
  if machine_overloaded && ! gfx_hang_seen; then
    log "soft reboot skipped (machine overloaded, no amdgpu_job_timedout)"
    return 1
  fi
  # Only reboot on a genuine hang (timeout rc=124) or kernel gfx timeout —
  # NEVER on an instant auth/display error (rc=1).
  if [[ "$LAST_XSET_RC" -ne 124 ]] && ! gfx_hang_seen; then
    log "soft reboot skipped (xset rc=$LAST_XSET_RC, not a hang and no amdgpu_job_timedout)"
    return 1
  fi
  return 0
}

request_soft_reboot() {
  soft_reboot_allowed || {
    log "soft reboot suppressed (rate-limit, early boot, overload, or non-hang rc=$LAST_XSET_RC)"
    return 1
  }
  date +%s >"$REBOOT_STAMP" 2>/dev/null || true
  log "INPUT DEAD — soft reboot to clear GPU/X hang (restore KB/mouse)"
  sync
  systemctl reboot || reboot || true
}

recover_once() {
  local allow_reboot="${1:-1}"
  # Fail-safe: never tear down X or kill Wine if load is high without a real GPU hang.
  if machine_overloaded && ! gfx_hang_seen; then
    log "recover_once skipped — machine overloaded and no amdgpu_job_timedout (leave X up)"
    return 0
  fi
  log "X unresponsive (rc=$LAST_XSET_RC; input blocked risk) — recovering"
  kill_wine_heavy
  sleep 2
  if x_responsive; then
    log "X responsive after wine kill"
    return 0
  fi
  # NEVER-AGAIN (2026-12-18): if desktop-ensure already holds its lock, do NOT
  # recursively invoke it (flock skip → false reboot). Wait for it to finish.
  if [[ -x /usr/local/sbin/ps4-desktop-ensure.sh ]]; then
    if ! flock -n /run/ps4-desktop-ensure.lock true 2>/dev/null; then
      log "desktop-ensure already in progress — waiting instead of recursive call"
      sleep 10
    else
      log "running desktop-ensure (force reset)"
      rm -f /run/ps4-desktop-ensure-ok 2>/dev/null || true
      timeout 100 /usr/local/sbin/ps4-desktop-ensure.sh >/dev/null 2>&1 8>&- || true
    fi
  fi
  sleep 5
  if x_responsive; then
    log "X responsive after desktop-ensure"
    return 0
  fi
  if [[ "$allow_reboot" == "1" ]]; then
    request_soft_reboot
  else
    log "check mode: reboot disabled (caller owns recovery)"
  fi
  return 1
}

# --- oneshot mode (manual or external check; single-instance, never auto-reboot) ---
if [[ "${1:-}" == "check" ]]; then
  [ -e /run ] || mkdir -p /run >/dev/null 2>&1 || true
  exec 8>/run/ps4-x-input-watchdog-check.lock
  flock -n 8 || exit 0
  python3 -c 'import fcntl; fcntl.fcntl(8, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null || true
  if xorg_present && ! x_responsive; then
    if command -v ps4_desktop_polish_active >/dev/null 2>&1 && ps4_desktop_polish_active; then
      log "check: polish active — skip xset recovery"
      exit 0
    fi
    if machine_overloaded && ! gfx_hang_seen; then
      log "check: xset slow under load — fail-safe: leave X up"
      exit 0
    fi
    recover_once 0
    exit $?
  fi
  exit 0
fi

# --- daemon mode (strictly single-instance: at most 1 watchdog process) ---
[ -e /run ] || mkdir -p /run >/dev/null 2>&1 || true
WATCHDOG_LOCK="${PS4_X_WATCHDOG_LOCK:-/run/ps4-x-input-watchdog.lock}"
exec 8>"$WATCHDOG_LOCK"
if ! flock -n 8; then
  log "another ps4-x-input-watchdog instance is already running — exit"
  exit 0
fi
python3 -c 'import fcntl; fcntl.fcntl(8, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null || true

log "watchdog start pid=$$"
FAIL=0
while true; do
  if ! xorg_present; then
    FAIL=0
    sleep 8
    continue
  fi
  if command -v ps4_desktop_polish_active >/dev/null 2>&1 && ps4_desktop_polish_active; then
    FAIL=0
    sleep 10
    continue
  fi
  if x_responsive; then
    FAIL=0
    sleep 5
    continue
  fi
  # Same false kill as desktop-ensure: a 4s xset timeout while load is huge
  # means the probe never ran, not that the GPU wedged. Do not reset X or reboot.
  if machine_overloaded && ! gfx_hang_seen; then
    log "xset slow under load $(awk '{print $1}' /proc/loadavg 2>/dev/null) — fail-safe: leave X up"
    FAIL=0
    sleep 8
    continue
  fi
  FAIL=$((FAIL + 1))
  log "xset fail count=$FAIL (Xorg present)"
  # 3 strikes ≈ ~15s of dead X while processes claim desktop is up
  if (( FAIL >= 3 )) || gfx_hang_seen; then
    recover_once
    FAIL=0
    sleep 15
  else
    sleep 5
  fi
done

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

LOG=/var/log/ps4-x-input-watchdog.log
HDD=/ps4hdd/system/boot
[[ -d "$HDD" ]] && LOG=$HDD/ps4-x-input-watchdog.log
REBOOT_STAMP=/var/lib/ps4/ps4-x-input-last-reboot
mkdir -p /var/lib/ps4 2>/dev/null || true

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] $*" | tee -a "$LOG" >/dev/null 2>&1 || true
}

x_responsive() {
  # Bound hard — never block the watchdog itself on a wedged X
  local xa=/home/psxita/.Xauthority
  [[ -f "$xa" ]] || xa=/root/.Xauthority
  timeout 2 env DISPLAY=:0 XAUTHORITY="$xa" HOME=/home/psxita xset q >/dev/null 2>&1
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

soft_reboot_allowed() {
  local now last
  now=$(date +%s 2>/dev/null || echo 0)
  last=0
  [[ -f "$REBOOT_STAMP" ]] && last=$(cat "$REBOOT_STAMP" 2>/dev/null || echo 0)
  # Rate-limit: at most one auto-reboot / 20 minutes
  [[ $((now - last)) -ge 1200 ]] 2>/dev/null || return 1
  # Don't reboot in first ~3 min of boot (let desktop come up)
  local up
  up=$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)
  [[ "$up" -ge 180 ]] || return 1
  return 0
}

request_soft_reboot() {
  soft_reboot_allowed || {
    log "soft reboot suppressed (rate-limit or early boot)"
    return 1
  }
  date +%s >"$REBOOT_STAMP" 2>/dev/null || true
  log "INPUT DEAD — soft reboot to clear GPU/X hang (restore KB/mouse)"
  sync
  systemctl reboot || reboot || true
}

recover_once() {
  log "X unresponsive (input blocked risk) — recovering"
  kill_wine_heavy
  sleep 2
  if x_responsive; then
    log "X responsive after wine kill"
    return 0
  fi
  # Force desktop-ensure path (kills wedged Xorg + relaunches)
  if [[ -x /usr/local/sbin/ps4-desktop-ensure.sh ]]; then
    log "running desktop-ensure (force reset)"
    # Clear OK stamp so ensure doesn't early-exit on pgrep-only "up"
    rm -f /run/ps4-desktop-ensure-ok 2>/dev/null || true
    # Mark X as partial by removing responsiveness — ensure already kills Xorg when down
    timeout 100 /usr/local/sbin/ps4-desktop-ensure.sh >>"$LOG" 2>&1 || true
  fi
  sleep 5
  if x_responsive; then
    log "X responsive after desktop-ensure"
    return 0
  fi
  request_soft_reboot
  return 1
}

# --- oneshot mode (from desktop-ensure / timer) ---
if [[ "${1:-}" == "check" ]]; then
  if xorg_present && ! x_responsive; then
    recover_once
    exit $?
  fi
  if gfx_hang_seen && xorg_present && ! x_responsive; then
    recover_once
    exit $?
  fi
  exit 0
fi

# --- daemon mode ---
log "watchdog start pid=$$"
FAIL=0
while true; do
  if ! xorg_present; then
    FAIL=0
    sleep 8
    continue
  fi
  if x_responsive; then
    FAIL=0
    sleep 5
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

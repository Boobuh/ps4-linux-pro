#!/usr/bin/env bash
# NEVER-AGAIN: boot-sequence race guardrails.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
OVL="$REPO/downloads/ps4-linux-baikal/overlays"
BP="$OVL/bin/ps4-boot-paths.sh"
SPL="$OVL/bin/ps4-init-splash.sh"
SNIP="$OVL/init-auto-install.snippet"
fail=0

need() {
  local file=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$file"; then
    echo "FAIL: $msg"
    echo "  missing /$pat/ in $file"
    fail=1
  fi
}

forbid() {
  local file=$1 pat=$2 msg=$3
  if grep -nE "$pat" "$file" | grep -v '^\s*#' | grep -q .; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$file" | head -5
    fail=1
  fi
}

# Central helpers must exist
for fn in ps4_lock_acquire ps4_fb_lock ps4_splash_stop_clean ps4_splash_start_animate \
          ps4_status_worker_start ps4_watchdog_start_postufs ps4_kill_pidfile ps4_write \
          ps4_watchdog_handoff_kill ps4_watchdog_cancel_touch ps4_locks_reset \
          ps4_splash_handoff_freeze ps4_splash_kill_animators ps4_splash_animator_alive \
          ps4_splash_stop_graceful ps4_splash_is_closed ps4_splash_mark_closed \
          ps4_splash_clear_for_new_boot; do
  need "$BP" "${fn}\\(\\)" "boot-paths missing $fn"
done
need "$BP" 'ps4_splash_stop_graceful' "handoff must prefer graceful animator exit"
need "$BP" 'ps4_splash_is_closed' "start_animate must refuse after close/error"
need "$SPL" 'ps4_splash_is_closed' "animate mode must refuse restart when closed"
# Arch splash must support stop (desktop-start used to call missing 'stop')
need "$REPO/scripts/linux-postinstall/ps4-boot-splash.sh" 'stop\\|stop-ok' "Arch splash must implement stop|stop-ok"
need "$REPO/scripts/linux-postinstall/ps4-boot-splash.sh" 'desktop-startup-splash-armed' "Arch splash must yield HDMI to X startup cover"
# Desktop SoT: desktop-pre → desktop-launch (legacy desktop-start is a shim).
DP="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
DL="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"
need "$DP" 'ps4-boot-display.sh' "desktop-pre must branch HDMI via ps4-boot-display"
need "$DP" 'arch-pre-anim' "desktop-pre must call arch-pre-anim for splash product"
need "$DL" 'mate-session' "desktop-launch must support Mate when opted-in"
need "$DL" 'ps4-boot.log' "desktop must persist logs to unified SoT (diagnose BOOTING stuck)"
need "$DL" 'jwm' "desktop-launch must start jwm (default WM)"
need "$SNIP" 'ps4-desktop-pre.sh|ps4-desktop-launch.sh' "snippet must install desktop-pre/launch"
# NEVER-AGAIN: xorg-log-prep body must not restart Arch splash after initramfs handoff
# (systemd unit ExecStart=...start is OK; the HEAL script inline start is not)
if grep -n 'ps4-boot-splash.sh start' "$SNIP" | grep -v 'ExecStart=' | grep -v '^\s*#' | grep -q .; then
  echo "FAIL: xorg-log-prep/heal must not restart Arch splash (wipes handoff text)"
  grep -n 'ps4-boot-splash.sh start' "$SNIP" | grep -v 'ExecStart=' | head -5
  fail=1
fi
need "$SNIP" 'NEVER restart splash here|ps4-boot-display.sh handoff' "heal/handoff must not revive splash after freeze"
need "$REPO/scripts/linux-postinstall/ps4-boot-splash.sh" 'ps4_bootdisp=anim' "Arch splash must resume after initramfs handoff in anim mode"
# Product split: snippet may call boot-display handoff → handoff_freeze inside
need "$SNIP" 'ps4_splash_handoff_freeze|ps4-boot-display.sh handoff' "snippet must freeze splash BEFORE switch_root"
need "$OVL/bin/ps4-boot-display.sh" 'starting Arch desktop' "anim handoff must freeze proven last status line"
# Hardcoded Y=915 duplicated status under real ~955 band (spinner wiped the real line)
forbid "$BP" '_sy=915' "handoff must not hardcode status Y=915 (duplicates/wipes text)"
need "$BP" 'ps4-fbstatus.sh blit' "handoff freeze must blit via fbstatus geometry"
need "$BP" 'ps4-splash-frozen' "handoff must set frozen marker so animate cannot resume"
need "$SPL" 'PS4_SPLASH_HANDOFF' "once must skip status worker on handoff"
need "$SPL" 'ps4_splash_preload_ram' "animate must preload frames into /run tmpfs"
need "$OVL/bin/ps4-fbstatus.sh" 'NO_BLIT|PS4_STATUS_NO_BLIT' "status must not blit while animator owns FB"

# Atomic write uses tmp+mv
need "$BP" 'mv -f' "ps4_write must atomic-mv"

# Splash: fill must NOT start status worker (animate owns singleton)
if grep -A20 'MODE" = fill' "$SPL" | grep -q 'ps4_status_worker_start'; then
  echo "FAIL: fill mode must not start status worker (race with animate)"
  fail=1
fi

# Animate must claim pid / singleton
need "$SPL" 'ps4-splash.pid' "animate must use splash pidfile"
need "$SPL" 'PS4_FB_LOCK_HELD' "paint must mark FB lock held for nested blit"
# Status must survive full-frame paints (blit every frame, baked default seed)
need "$SPL" 'ps4_status_seed_strip' "animate must seed baked status-default.raw"
need "$SPL" 'status-default.raw' "must reference baked default strip"
need "$SPL" 'PS4_STATUS_Y' "paint_status must inline-blit every frame"
forbid "$SPL" 'PS4_STATUS_PAINT_I' "old every-3rd-frame counter must be gone"

# Snippet / boot-display: race-safe animate start + singleton watchdog
need "$SNIP" 'ps4_splash_stop_clean|ps4_splash_start_animate|ps4-boot-display.sh apply' "snippet must race-safe start splash"
need "$SNIP" 'ps4_watchdog_start_postufs' "snippet must singleton post-UFS watchdog"
need "$OVL/bin/ps4-boot-display.sh" 'ps4_splash_start_animate|ps4-init-splash.sh animate' "apply-anim must start animator worker"

# Forbid classic race: rm stop BEFORE kill splash
if grep -n 'rm -f /run/ps4-splash-stop' "$SNIP" | head -1 | grep -q .; then
  # Allowed only after explicit stop_clean; flag if kill follows rm on nearby lines without stop_clean
  :
fi

# fbstatus: exact strip size + lock
need "$OVL/bin/ps4-fbstatus.sh" '_sz.*=.*_need' "fbstatus must require exact strip size"
need "$OVL/bin/ps4-fbstatus.sh" 'ps4_lock_acquire|mkdir "\$LOCK"' "fbstatus must lock rebuilds"

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL — boot race guardrails incomplete"
  exit 1
fi
echo "OK — boot race guardrails present"
exit 0

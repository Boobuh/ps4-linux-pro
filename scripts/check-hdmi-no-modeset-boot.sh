#!/usr/bin/env bash
# Gate: no redundant vtcon/fb0 rebind flashes, no boot-time HDMI modeset/resolution switches,
# unified HDMI progress visible until desktop, and 900s grow watchdog reset to 300s on DONE.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

need() {
  local f=$1 pat=$2 msg=$3
  if ! grep -qE "$pat" "$f"; then
    echo "FAIL: $msg ($f)"
    fail=1
  fi
}

LAUNCH="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
HUSH="$REPO/scripts/linux-postinstall/ps4-hush-console.sh"
STAY="$REPO/scripts/linux-postinstall/display-stay-on-ps4.sh"
E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"

need "$LAUNCH" '\[ "\$cur" = "1" \] \|\| echo 1' "ps4-desktop-launch.sh must guard vtcon bind writes (no blind fbcon rebind flash)"
need "$LAUNCH" '_hdmi_step' "ps4-desktop-launch.sh must emit unified HDMI milestone before Xorg"
DISP="$REPO/scripts/linux-postinstall/ps4-boot-display.sh"
need "$DISP" '_bdisp_sysw' "boot-display arch-pre must guard vtcon/fb0 writes"
need "$DISP" 'desktop-pre: preparing X11' "boot-display arch-pre-logs must emit unified HDMI milestone"
need "$PRE" 'ps4-boot-display.sh' "desktop-pre must delegate HDMI to boot-display"
need "$HUSH" '\*/bind\|\*/blank' "ps4-hush-console.sh sysw() must skip redundant bind/blank writes"
SPLASH="$REPO/scripts/linux-postinstall/ps4-init-splash.sh"
ARCHSPLASH="$REPO/scripts/linux-postinstall/ps4-boot-splash.sh"
GUARD="$REPO/scripts/linux-postinstall/ps4-anim-hdmi-guard.sh"
need "$SPLASH" '\*/bind\|\*/blank' "ps4-init-splash.sh sysw() must skip redundant bind/blank writes"
need "$SPLASH" 'ANIM_PAINT.*!=.*1' "ps4-init-splash.sh must not unblank on every animation frame"
need "$ARCHSPLASH" 'blank.*=.*0.*&& return 0' "ps4-boot-splash.sh unblank_fb must skip redundant blank writes"
need "$GUARD" 'Spinner already owns HDMI' "ps4-anim-hdmi-guard.sh must not repaint-once while the spinner is alive"
need "$STAY" 'Skip modeset if already at 1920x1080' "ps4-hdmi-unblank.sh must skip xrandr modeset when already at 1920x1080"
need "$STAY" '/run/ps4-boot-success' "ps4-hdmi-bravia-heal.sh must not bounce HDMI before /run/ps4-boot-success"
need "$E2" 'grow_restore_watchdog_default' "ps4-e2fsck-arch.sh must reset watchdog to 300s on grow DONE"
need "$E2" "printf '300\\\\n' >\"\\\$_d/ps4-boot-watchdog-sec.txt\"" "grow DONE must restore ps4-boot-watchdog-sec.txt to 300s (UFS + /data)"

if [[ "$fail" -ne 0 ]]; then
  echo "check-hdmi-no-modeset-boot: FAILED"
  exit 1
fi
echo "OK: check-hdmi-no-modeset-boot"
exit 0

#!/bin/bash
# Recover no-signal / wedged HDMI without asking for a cable unplug.
# Order: stop game clients → clear stuck HPD → 720p↔1080p mode bounce → soft unblank.
# If Xorg is a zombie / :0 abstract socket orphaned, callers should relaunch desktop first.
# NEVER debugfs HPD loops. NEVER tell the user to yank HDMI.
set -u
export DISPLAY="${DISPLAY:-:0}"
if [[ -n "${XAUTHORITY:-}" && ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
[[ -n "${XAUTHORITY:-}" && -s "${XAUTHORITY}" ]] || unset XAUTHORITY

log() { echo "$(date '+%H:%M:%S') $*" | tee -a /tmp/ps4-hdmi-recover.log | logger -t ps4-hdmi-recover; }

# Prefer a live display socket
if [[ ! -S /tmp/.X11-unix/X0 && -S /tmp/.X11-unix/X1 ]]; then
  export DISPLAY=:1
  log "using DISPLAY=:1 (no X0 socket)"
fi

pkill -9 -f 'Wow.exe|BlizzardError' 2>/dev/null || true
sudo rm -f /run/ps4-hdmi-hpd.lock /tmp/ps4-hdmi-mode-bounce.lock 2>/dev/null || true
sudo pkill -9 -f 'ps4-hdmi-hpd-cycle' 2>/dev/null || true

# Ensure force not left off
for f in /sys/kernel/debug/dri/*/HDMI-A-*/force; do
  [[ -e "$f" ]] || continue
  cur=$(cat "$f" 2>/dev/null || true)
  if [[ "$cur" == "off" ]]; then
    echo -n unspecified >"$f" 2>/dev/null || echo on >"$f" 2>/dev/null || true
    log "restored $f from off"
  fi
done

log "mode bounce"
PS4_BOUNCE_FORCE=1 /usr/local/sbin/ps4-hdmi-mode-bounce.sh
rc=$?
/usr/local/sbin/ps4-hdmi-unblank.sh >/dev/null 2>&1 || true
log "done rc=$rc"
exit "$rc"

#!/usr/bin/env bash
# NEVER-AGAIN: pcmanfm --desktop must stay mapped like tray clock + LAN SSH.
# Timer/ensure arms this — spawn watch, bounded heal, OOM protection. No NM/HDMI thrash.
set +e
U="${1:-psxita}"
uid=$(id -u "$U" 2>/dev/null || echo 1000)
RT="/run/user/$uid"
LOG=/tmp/ps4-pcmanfm-keepalive.log
HEAL_STAMP="$RT/ps4-pcmanfm-keepalive-last-heal"
WATCH_LOG=/tmp/ps4-desktop-icons-failsafe-watch.log

mkdir -p "$RT" 2>/dev/null || true
: >>"$LOG" 2>/dev/null || true

# No session yet — exit quietly (prep/launch will arm).
pgrep -x Xorg >/dev/null 2>&1 || exit 0
[ -S /tmp/.X11-unix/X0 ] || exit 0
pgrep -x jwm >/dev/null 2>&1 || exit 0

pcmanfm_desktop_pids() {
  pgrep -u "$uid" -f 'pcmanfm --desktop' 2>/dev/null || true
}

watch_alive() {
  pgrep -u "$uid" -f 'ps4-desktop-icons-failsafe\.sh watch' >/dev/null 2>&1
}

clear_stale_failsafe_lock() {
  local lock="$RT/ps4-desktop-icons-failsafe.lock"
  if watch_alive; then
    return 0
  fi
  if command -v fuser >/dev/null 2>&1; then
    timeout 2 fuser -k "$lock" >/dev/null 2>&1 || true
  fi
  rm -f "$lock" 2>/dev/null || true
}

spawn_watch() {
  [ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ] || return 0
  if watch_alive; then
    return 0
  fi
  clear_stale_failsafe_lock
  if [ "$(id -u)" -eq 0 ]; then
    runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" \
      XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/sbin/ps4-desktop-icons-failsafe.sh watch >>$WATCH_LOG 2>&1" || true
  else
    env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/sbin/ps4-desktop-icons-failsafe.sh watch >>$WATCH_LOG 2>&1" || true
  fi
}

bump_pcmanfm_priority() {
  local p
  for p in $(pcmanfm_desktop_pids); do
    echo -400 >"/proc/$p/oom_score_adj" 2>/dev/null || true
    renice -n -5 -p "$p" 2>/dev/null || true
  done
}

desktop_map_ok() {
  [ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ] || return 1
  timeout 10 /usr/local/sbin/ps4-desktop-icons-failsafe.sh status 2>/dev/null | grep -q 'map=IsViewable'
}

heal_once_bounded() {
  [ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ] || return 0
  local now last=0
  now=$(date +%s 2>/dev/null || echo 0)
  [ -f "$HEAL_STAMP" ] && last=$(cat "$HEAL_STAMP" 2>/dev/null || echo 0)
  if [ $((now - last)) -lt 25 ] 2>/dev/null; then
    return 0
  fi
  echo "$now" >"$HEAL_STAMP" 2>/dev/null || true
  if command -v timeout >/dev/null 2>&1; then
    timeout 45 /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >>"$LOG" 2>&1 || true
  else
    /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >>"$LOG" 2>&1 || true
  fi
}

spawn_watch

pids=$(pcmanfm_desktop_pids)
if [ -n "${pids// /}" ]; then
  bump_pcmanfm_priority
  if desktop_map_ok; then
    if timeout 10 /usr/local/sbin/ps4-desktop-icons-failsafe.sh status 2>/dev/null | grep -q 'shortcuts=ok'; then
      exit 0
    fi
    echo "pcmanfm-keepalive: mapped but shortcuts broken — heal" >>"$LOG" 2>/dev/null || true
    heal_once_bounded
    exit 0
  fi
  echo "pcmanfm-keepalive: pid up but unmapped — heal" >>"$LOG" 2>/dev/null || true
  heal_once_bounded
  exit 0
fi

echo "pcmanfm-keepalive: no pcmanfm --desktop — heal" >>"$LOG" 2>/dev/null || true
heal_once_bounded
exit 0
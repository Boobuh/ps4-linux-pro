#!/usr/bin/env bash
# NEVER-AGAIN 2026-12-18: language StatusIcon (EN/UA) vanished after boot because
# desktop-ensure.lock was stolen / watch never stayed up / stale kb-tray.lock left a
# bash wrapper holding flock with no python applet (new starts flock -n exit 0 forever).
# Safe forever via timer — only starts missing pieces, never reloads jwm / HDMI.
set +e
U="${1:-psxita}"
uid=$(id -u "$U" 2>/dev/null || echo 1000)
export DISPLAY="${DISPLAY:-:0}"
RT="/run/user/$uid"
LOCK="$RT/ps4-kb-tray.lock"
LOG=/tmp/ps4-kb-tray.log
WATCH_LOG=/tmp/ps4-tray-order-watch.log

# No desktop yet — exit quietly (prep/launch will arm it).
pgrep -x jwm >/dev/null 2>&1 || exit 0
[ -S /tmp/.X11-unix/X0 ] || exit 0

applet_alive() {
  pgrep -u "$uid" -f '/usr/bin/python3 .*/ps4-kb-tray-applet\.py|python3 .*/ps4-kb-tray-applet\.py' >/dev/null 2>&1
}

# Kill anything holding the flock without an applet (rm alone does NOT drop flock).
clear_stale_kb_tray() {
  if applet_alive; then
    return 0
  fi
  # Match shebang-running wrapper only — never broad "kb-tray" (would hit this script).
  pkill -u "$uid" -f '/usr/local/bin/ps4-kb-tray$' 2>/dev/null || true
  pkill -u "$uid" -f 'bash /usr/local/bin/ps4-kb-tray' 2>/dev/null || true
  pkill -u "$uid" -f 'python3 .*/ps4-kb-tray-applet\.py' 2>/dev/null || true
  # Any other holder (orphaned flock/sleep tests, stuck runuser, …).
  # NEVER-AGAIN: bare fuser -k can hang forever under load → blocks timer/ensure.
  if command -v fuser >/dev/null 2>&1; then
    timeout 2 fuser -k "$LOCK" >/dev/null 2>&1 || true
  fi
  rm -f "$LOCK" 2>/dev/null || true
  sleep 0.2
}

# setsid -f + KillMode=process on the unit: survive oneshot exit (cgroup reap).
spawn_kb_tray() {
  [ -x /usr/local/bin/ps4-kb-tray ] || return 0
  if [ "$(id -u)" -eq 0 ]; then
    runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" \
      XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/bin/ps4-kb-tray >>$LOG 2>&1" || true
  else
    env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/bin/ps4-kb-tray >>$LOG 2>&1" || true
  fi
}

spawn_order_watch() {
  local wlock="$RT/ps4-tray-order-watch.lock"
  [ -x /usr/local/sbin/ps4-tray-order-lock.sh ] || return 0
  if pgrep -u "$uid" -f 'ps4-tray-order-lock\.sh watch' >/dev/null 2>&1; then
    return 0
  fi
  # Stale watch.lock (dead holder) → flock -n exits 0 forever; language never re-healed.
  if command -v fuser >/dev/null 2>&1; then
    timeout 2 fuser -k "$wlock" >/dev/null 2>&1 || true
  fi
  rm -f "$wlock" 2>/dev/null || true
  # Prefer root→runuser (ensure_* inside watch needs runuser when started as root).
  # When already $U, start directly — runuser is root-only.
  if [ "$(id -u)" -eq 0 ]; then
    runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" \
      XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/sbin/ps4-tray-order-lock.sh watch >>$WATCH_LOG 2>&1" || true
  else
    env -u XAUTHORITY DISPLAY=:0 HOME="/home/$U" XDG_RUNTIME_DIR="$RT" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=$RT/bus" \
      bash -c "setsid -f /usr/local/sbin/ps4-tray-order-lock.sh watch >>$WATCH_LOG 2>&1" || true
  fi
}

mkdir -p "$RT" 2>/dev/null || true

if ! applet_alive; then
  clear_stale_kb_tray
  spawn_kb_tray
fi

spawn_order_watch
exit 0

#!/bin/bash
# Ensure graphical desktop after boot. Retries launch if X+jwm missing.
# ALWAYS-BOOT-DESKTOP: called from prep, oneshot unit, and boot timer.
# NEVER-AGAIN: do NOT systemctl mask getty@tty* — only stop while X owns vt1.
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set +e
umask 022
HDD=/ps4hdd/system/boot
LOG=$HDD/ps4-desktop-start.log
LOCK=/run/ps4-desktop-launch.lock
step() { echo "desktop-ensure: $*" >>"$LOG" 2>/dev/null || true; }

# Serialize against prep/timer/manual races
mkdir -p /run 2>/dev/null || true
exec 9>"$LOCK"
if ! flock -n 9; then
  step "another launch in progress — skip"
  exit 0
fi

# Undo persistent masks from bad recovery sessions
systemctl unmask getty@tty1.service getty@tty2.service getty@tty3.service 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service /etc/systemd/system/getty@tty2.service /etc/systemd/system/getty@tty3.service 2>/dev/null || true

# Always validate start menu; restore saved default if helpers wrecked it
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >>"$LOG" 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >>"$LOG" 2>&1 || true
fi

desktop_up() {
  pgrep -x Xorg >/dev/null 2>&1 || return 1
  pgrep -x jwm >/dev/null 2>&1 && return 0
  # rare opt-in mate
  [ -f "$HDD/ps4-want-mate" ] && pgrep -x mate-session >/dev/null 2>&1 && return 0
  return 1
}

if desktop_up; then
  step "OK desktop already up"
  if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
    /usr/local/sbin/ps4-jwmrc-failsafe.sh status psxita >>"$LOG" 2>&1 || true
  fi
  exit 0
fi

# X without WM → kill X so launch can take a clean vt1
if pgrep -x Xorg >/dev/null 2>&1; then
  step "Xorg without WM — resetting X"
  for p in $(pidof Xorg startx xinit mate-session mate-panel jwm 2>/dev/null); do
    kill -9 "$p" 2>/dev/null || true
  done
  sleep 1
fi

step "desktop missing — launching"
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  /usr/local/sbin/ps4-desktop-launch.sh >>"$LOG" 2>&1
  rc=$?
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  bash "$HDD/ps4-desktop-launch.sh" >>"$LOG" 2>&1
  rc=$?
else
  step "MISSING ps4-desktop-launch.sh"
  exit 1
fi

if desktop_up; then
  step "SUCCESS after launch rc=$rc"
  exit 0
fi
step "FAIL still no desktop rc=$rc"
exit 1

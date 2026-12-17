#!/bin/bash
# Ensure graphical desktop after boot — and KEEP restoring if X/jwm die later.
# ALWAYS-BOOT-DESKTOP: called from prep, oneshot unit, and continuous timer.
# NEVER-AGAIN:
#  - do NOT systemctl mask getty@tty* — only stop while X owns vt1
#  - finite OnBootSec-only timer → X can die at ~7min with no relaunch (2026-12-17)
#  - getty@tty1 Restart=always + TTYVTDisallocate fighting root X → VT_ACTIVATE death
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set +e
umask 022
HDD=/ps4hdd/system/boot
LOG=$HDD/ps4-boot.log
LOCK=/run/ps4-desktop-ensure.lock
OK_STAMP=/run/ps4-desktop-ensure-ok
step() { echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] desktop-ensure: $*" >>"$LOG" 2>/dev/null || true; }

# Serialize against prep/timer/manual races
mkdir -p /run 2>/dev/null || true
exec 9>"$LOCK"
if ! flock -n 9; then
  step "another launch in progress — skip"
  exit 0
fi

# Undo persistent masks from bad recovery sessions (files that *replace* the unit)
systemctl unmask getty@tty1.service getty@tty2.service getty@tty3.service 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service /etc/systemd/system/getty@tty2.service /etc/systemd/system/getty@tty3.service 2>/dev/null || true

# Soft-stop gettys that reclaim vt1/seat0 (never mask). Safe while X owns display.
hold_gettys() {
  local u
  for u in getty@tty1.service getty@tty2.service getty@tty3.service; do
    systemctl reset-failed "$u" 2>/dev/null || true
    if systemctl is-active --quiet "$u" 2>/dev/null; then
      step "hold: stop $u (desktop owns vt/seat)"
      if command -v timeout >/dev/null 2>&1; then
        timeout 10 systemctl stop "$u" 2>/dev/null || true
      else
        systemctl stop "$u" 2>/dev/null || true
      fi
    fi
  done
}

# Keep getty@tty1 from thrashing VT while X is supposed to own it.
# Restart=no: systemctl stop stays stopped; rescue still `systemctl start getty@tty1`.
ensure_getty_guardrail() {
  local d=/etc/systemd/system/getty@tty1.service.d
  local f=$d/override.conf
  local ag=/sbin/agetty
  [ -x /usr/bin/agetty ] && ag=/usr/bin/agetty
  mkdir -p "$d" 2>/dev/null || true
  if [ ! -f "$f" ] || ! grep -q 'TTYVTDisallocate=no' "$f" 2>/dev/null \
    || ! grep -q 'Restart=no' "$f" 2>/dev/null; then
    cat >"$f" <<EOF
[Service]
ExecStart=
ExecStart=-$ag --autologin psxita --noclear %I \$TERM
Type=idle
# NEVER-AGAIN: Restart=always fought root X on vt1 (VT_ACTIVATE / dead desktop)
Restart=no
RestartSec=2
TTYVTDisallocate=no
EOF
    systemctl daemon-reload 2>/dev/null || true
    step "getty@tty1 guardrail applied (Restart=no, TTYVTDisallocate=no)"
  fi
}

# Always validate start menu; restore saved default if helpers wrecked it
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >>"$LOG" 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >>"$LOG" 2>&1 || true
fi

ensure_getty_guardrail

desktop_up() {
  # Need live Xorg + socket + WM (orphan jwm without X is NOT up)
  pgrep -x Xorg >/dev/null 2>&1 || return 1
  [ -S /tmp/.X11-unix/X0 ] || return 1
  pgrep -x jwm >/dev/null 2>&1 && return 0
  # rare opt-in mate
  [ -f "$HDD/ps4-want-mate" ] && pgrep -x mate-session >/dev/null 2>&1 && return 0
  return 1
}

if desktop_up; then
  hold_gettys
  # Rate-limit success spam (timer fires forever)
  now=$(date +%s 2>/dev/null || echo 0)
  last=0
  [ -f "$OK_STAMP" ] && last=$(cat "$OK_STAMP" 2>/dev/null || echo 0)
  if [ $((now - last)) -ge 300 ] 2>/dev/null; then
    step "OK desktop still up (continuous guard)"
    echo "$now" >"$OK_STAMP" 2>/dev/null || true
    if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
      /usr/local/sbin/ps4-jwmrc-failsafe.sh status psxita >>"$LOG" 2>&1 || true
    fi
  fi
  exit 0
fi

rm -f "$OK_STAMP" 2>/dev/null || true
hold_gettys

# Partial desktop: X without WM, or orphan WM / stale socket → clean slate for launch
if pgrep -x Xorg >/dev/null 2>&1 \
  || pgrep -x jwm >/dev/null 2>&1 \
  || pgrep -x mate-session >/dev/null 2>&1 \
  || [ -S /tmp/.X11-unix/X0 ] || [ -e /tmp/.X0-lock ]; then
  step "partial/dead desktop — resetting X/WM for relaunch"
  for p in $(pidof Xorg startx xinit mate-session mate-panel jwm pcmanfm 2>/dev/null); do
    kill -9 "$p" 2>/dev/null || true
  done
  rm -f /tmp/.X0-lock /tmp/.X11-unix/X0 2>/dev/null || true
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
  hold_gettys
  date +%s >"$OK_STAMP" 2>/dev/null || true
  step "SUCCESS after launch rc=$rc"
  exit 0
fi
step "FAIL still no desktop rc=$rc — timer will retry"
exit 1

#!/bin/bash
# Ensure graphical desktop after boot — and KEEP restoring if X/jwm die later.
# ALWAYS-BOOT-DESKTOP: called from prep, oneshot unit, and continuous timer.
# NEVER-AGAIN:
#  - do NOT systemctl mask getty@tty* — only stop while X owns vt1
#  - finite OnBootSec-only timer → X can die at ~7min with no relaunch (2026-12-17)
#  - getty@tty1 Restart=always + TTYVTDisallocate fighting root X → VT_ACTIVATE death
#  - wait forever on desktop-launch (icons/bluetoothctl hang) → TV stuck on console logs (2026-12-18)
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
[ -e /run ] || mkdir -p /run >/dev/null 2>&1 || true
exec 9>"$LOCK"
if ! flock -n 9; then
  # NEVER-AGAIN 2026-12-18: even when ensure.lock is busy, still arm language tray.
  # Full desktop heal can wait; EN/UA StatusIcon must not stay missing for minutes.
  if [ -x /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh ]; then
    /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh psxita >/dev/null 2>&1 || true
  fi
  if ! pgrep -u psxita -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    if [ -x /usr/local/sbin/ps4-kb-tray-keepalive.sh ]; then
      /usr/local/sbin/ps4-kb-tray-keepalive.sh psxita >/dev/null 2>&1 || true
    elif [ -x /usr/local/bin/ps4-kb-tray ]; then
      (
        exec 9>&-
        sudo -u psxita env -u XAUTHORITY DISPLAY=:0 HOME=/home/psxita \
          XDG_RUNTIME_DIR=/run/user/"$(id -u psxita)" \
          /usr/local/bin/ps4-kb-tray
      ) >/tmp/ps4-kb-tray-ensure-busy.log 2>&1 &
      disown $! 2>/dev/null || true
    fi
  fi
  # Rate-limit spam (timer ~45s; lock often held by inherited sudo/kb-tray fd)
  now=$(date +%s 2>/dev/null || echo 0)
  last=0
  [ -f /run/ps4-desktop-ensure-skip-log ] && last=$(cat /run/ps4-desktop-ensure-skip-log 2>/dev/null || echo 0)
  if [ $((now - last)) -ge 120 ] 2>/dev/null; then
    step "another ensure in progress — skip (language keep-alive still armed)"
    echo "$now" >/run/ps4-desktop-ensure-skip-log 2>/dev/null || true
  fi
  exit 0
fi
# NEVER-AGAIN 2026-12-18: kb-tray/sudo inherited fd 9 → ensure.lock stuck → skip spam forever
python3 -c 'import fcntl; fcntl.fcntl(9, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null || true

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
        timeout 2 systemctl stop "$u" 2>/dev/null || true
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
  [ -e "$d" ] || mkdir -p "$d" 2>/dev/null || true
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
# jwmrc logs via ps4_boot_log — never >> SoT (bare OK/state= dumps)
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >/dev/null 2>&1 || true
fi

ensure_getty_guardrail

for _bp in /usr/local/lib/ps4-boot-paths.sh /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
  [ -f "$_bp" ] && # shellcheck source=/dev/null
    . "$_bp" 2>/dev/null && break
done
unset _bp

x_responsive() {
  # NEVER-AGAIN (2026-12-18): Xorg+jwm can exist while xset hangs (GPU hang) → KB/mouse dead.
  # Root Xorg is launched without -auth (-nolisten tcp): probe without XAUTHORITY first
  # (empty/stale ~/.Xauthority caused false-fails right after boot) and allow 4s + 1 retry
  # under heavy boot I/O so healthy X is never misclassified as wedged.
  local xa="" try
  [ -s /home/psxita/.Xauthority ] && xa=/home/psxita/.Xauthority
  [ -z "$xa" ] && [ -s /root/.Xauthority ] && xa=/root/.Xauthority
  for try in 1 2; do
    if command -v timeout >/dev/null 2>&1; then
      timeout 4 env -u XAUTHORITY DISPLAY=:0 HOME=/home/psxita xset q >/dev/null 2>&1 && return 0
      [ -n "$xa" ] && timeout 4 env DISPLAY=:0 XAUTHORITY="$xa" HOME=/home/psxita xset q >/dev/null 2>&1 && return 0
    else
      env -u XAUTHORITY DISPLAY=:0 HOME=/home/psxita xset q >/dev/null 2>&1 && return 0
      [ -n "$xa" ] && env DISPLAY=:0 XAUTHORITY="$xa" HOME=/home/psxita xset q >/dev/null 2>&1 && return 0
    fi
    [ "$try" = 1 ] && sleep 1
  done
  return 1
}

desktop_procs_up() {
  pgrep -x Xorg >/dev/null 2>&1 || return 1
  [ -S /tmp/.X11-unix/X0 ] || return 1
  # rare opt-in mate (no pcmanfm)
  if [ -f "$HDD/ps4-want-mate" ] && pgrep -x mate-session >/dev/null 2>&1; then
    return 0
  fi
  pgrep -x jwm >/dev/null 2>&1 || return 1
  pgrep -u psxita -f 'pcmanfm --desktop' >/dev/null 2>&1 || return 1
  return 0
}

desktop_up() {
  # Need live Xorg + socket + WM + *responsive* X (orphan / wedged X is NOT up)
  desktop_procs_up || return 1
  x_responsive || return 1
  return 0
}

# NEVER-AGAIN (2026-12-18): desktop_up early-exit skipped language StatusIcon after
# lock-stuck / relaunch — tray had shortcuts but no EN/UA. Always re-arm Dock applets.
ensure_language_tray() {
  local xa=""
  [ -s /home/psxita/.Xauthority ] && xa=/home/psxita/.Xauthority
  [ -z "$xa" ] && [ -s /root/.Xauthority ] && xa=/root/.Xauthority
  # Real python applet only (wrapper argv must not match)
  # Match both `python3 -u /usr/local/bin/ps4-kb-tray-applet.py` and wrapped paths
  if pgrep -u psxita -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    return 0
  fi
  [ -x /usr/local/bin/ps4-kb-tray ] || return 0
  step "language tray missing — starting ps4-kb-tray"
  # Subshell + 9>&- + disown: never leave child holding ensure.lock even if python3 CLOEXEC failed.
  (
    exec 9>&-
    sudo -u psxita env -u XAUTHORITY DISPLAY=:0 ${xa:+XAUTHORITY="$xa"} HOME=/home/psxita \
      XDG_RUNTIME_DIR=/run/user/$(id -u psxita) \
      /usr/local/bin/ps4-kb-tray
  ) >/tmp/ps4-kb-tray-ensure.log 2>&1 &
  disown $! 2>/dev/null || true
  # Overlay clock: wrapper now kills IsUnmapped zombies (NEVER-AGAIN 2026-12-18).
  # Always invoke — do not gate on pgrep alone (datetime vanished while PID alive).
  if [ -x /usr/local/bin/ps4-tray-clock ]; then
    (
      exec 9>&-
      sudo -u psxita env -u XAUTHORITY DISPLAY=:0 ${xa:+XAUTHORITY="$xa"} HOME=/home/psxita \
        XDG_RUNTIME_DIR=/run/user/$(id -u psxita) \
        /usr/local/bin/ps4-tray-clock
    ) >/tmp/ps4-tray-clock-ensure.log 2>&1 &
    disown $! 2>/dev/null || true
  elif [ -x /usr/local/sbin/ps4-tray-order-lock.sh ]; then
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once-ensure.log 2>&1 9>&- || true
  fi
}

# Load is high and the disk is slow: xset's 4s budget expires before it runs.
# That is not a wedged GPU. Killing X here flips HDMI back to the boot log and
# the timer relaunches X, which fails the probe again (the loop the user sees).
# Fail-safe: if /proc/loadavg cannot be read, treat as overloaded (leave X up).
LOAD_OVERLOAD_THRESH="${PS4_LOAD_OVERLOAD_THRESH:-6}"
X_MISS_STAMP=/run/ps4-desktop-ensure-xmiss
X_MISS_MAX=3
machine_overloaded() {
  local l1
  l1=$(awk '{print $1}' /proc/loadavg 2>/dev/null || true)
  [ -n "$l1" ] || return 0
  awk -v l="$l1" -v t="$LOAD_OVERLOAD_THRESH" 'BEGIN{exit !(l+0 >= t+0)}' 2>/dev/null
}
gfx_hang_now() {
  dmesg 2>/dev/null | tail -n 40 | grep -q 'amdgpu_job_timedout'
}

# Single x_responsive() probe per run (NEVER-AGAIN 2026-12-18: probing twice
# let a second-call timeout under load bypass the overload guard and kill X).
# NEVER-AGAIN (2026-12-18): DO NOT call `ps4-x-input-watchdog.sh check` here while we
# hold /run/ps4-desktop-ensure.lock — watchdog recursively invoked ps4-desktop-ensure.sh,
# hit flock deadlock ("another ensure in progress — skip"), and triggered `systemctl reboot`
# right in the middle of boot! Kill Wine inline and let THIS script reset X/WM below.
if command -v ps4_desktop_polish_active >/dev/null 2>&1 && ps4_desktop_polish_active; then
  hold_gettys
  ensure_language_tray
  step "async polish running — defer X probe/heal (avoid boot freeze)"
  exit 0
fi

_X_PROBED_OK=0
if pgrep -x Xorg >/dev/null 2>&1 && [ -S /tmp/.X11-unix/X0 ]; then
  if x_responsive; then
    _X_PROBED_OK=1
    rm -f "$X_MISS_STAMP" 2>/dev/null || true
  else
    if machine_overloaded && ! gfx_hang_now; then
      rm -f "$X_MISS_STAMP" 2>/dev/null || true
      step "X probe slow under load $(awk '{print $1}' /proc/loadavg 2>/dev/null) — fail-safe: leave X up"
      exit 0
    fi
    if ! gfx_hang_now; then
      _xm=$(( $(cat "$X_MISS_STAMP" 2>/dev/null || echo 0) + 1 ))
      if [ "$_xm" -lt "$X_MISS_MAX" ] 2>/dev/null; then
        echo "$_xm" >"$X_MISS_STAMP" 2>/dev/null || true
        step "X probe miss ${_xm}/${X_MISS_MAX} (no gfx hang) — fail-safe: leave X up"
        exit 0
      fi
    fi
    rm -f "$X_MISS_STAMP" 2>/dev/null || true
    step "Xorg present but unresponsive — killing heavy Wine (inline) and resetting X"
    ps -eo pid=,comm= 2>/dev/null | while read -r pid comm; do
      case "$comm" in
        Wow.exe|wineserver|winedevice.exe|Battle.net.exe|Agent.exe)
          kill -9 "$pid" 2>/dev/null || true
          ;;
      esac
    done
    sleep 1
  fi
fi

if [ "$_X_PROBED_OK" = 1 ] && desktop_procs_up; then
  hold_gettys
  ensure_language_tray
  if [ -x /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh ]; then
    /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh psxita >/dev/null 2>&1 || true
  fi
  # Rate-limit success spam (timer fires forever)
  now=$(date +%s 2>/dev/null || echo 0)
  last=0
  [ -f "$OK_STAMP" ] && last=$(cat "$OK_STAMP" 2>/dev/null || echo 0)
  if [ $((now - last)) -ge 300 ] 2>/dev/null; then
    step "OK desktop still up (continuous guard)"
    echo "$now" >"$OK_STAMP" 2>/dev/null || true
    if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
      /usr/local/sbin/ps4-jwmrc-failsafe.sh status psxita >/dev/null 2>&1 || true
    fi
  fi
  # Wallpaper-only / ghost-JWM: pcmanfm mapped but shortcuts or tray not rendered.
  SHORTCUTS_STAMP=/run/user/1000/ps4-desktop-shortcuts-heal-stamp
  _sh_last=0
  [ -f "$SHORTCUTS_STAMP" ] && _sh_last=$(cat "$SHORTCUTS_STAMP" 2>/dev/null || echo 0)
  if [ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ] \
    && [ $((now - _sh_last)) -ge 90 ] 2>/dev/null; then
    if command -v timeout >/dev/null 2>&1; then
      timeout 40 /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/dev/null 2>&1 || true
    else
      /usr/local/sbin/ps4-desktop-icons-failsafe.sh once >/dev/null 2>&1 || true
    fi
    echo "$now" >"$SHORTCUTS_STAMP" 2>/dev/null || true
  fi
  exit 0
fi

rm -f "$OK_STAMP" 2>/dev/null || true
hold_gettys

# Do not kill icons-failsafe watch here — keepalive/timer restore pcmanfm (NEVER-AGAIN wallpaper-only).
pkill -f 'bluetoothctl' 2>/dev/null || true

# Partial desktop: X without WM, or orphan WM / stale socket → clean slate for launch
# Rate-limit hard resets (HDMI clock-recovery storms when X is killed too often).
RESET_STAMP=/run/ps4-desktop-ensure-last-reset
now=$(date +%s 2>/dev/null || echo 0)
last_reset=0
[ -f "$RESET_STAMP" ] && last_reset=$(cat "$RESET_STAMP" 2>/dev/null || echo 0)
if pgrep -x Xorg >/dev/null 2>&1 \
  || pgrep -x jwm >/dev/null 2>&1 \
  || pgrep -x mate-session >/dev/null 2>&1 \
  || [ -S /tmp/.X11-unix/X0 ] || [ -e /tmp/.X0-lock ]; then
  if [ "$_X_PROBED_OK" = 1 ]; then
    # NEVER-AGAIN (2026-12-18): Xorg is alive and responsive — ONLY WM died.
    # Never kill a healthy Xorg (tears down HDMI + open windows); let launch reuse Xorg and start jwm.
    step "Xorg healthy (_X_PROBED_OK=1) but WM missing — preserving Xorg, launching WM only"
  elif desktop_procs_up && machine_overloaded && ! gfx_hang_now; then
    step "fail-safe: refuse to kill live X/WM under load $(awk '{print $1}' /proc/loadavg 2>/dev/null)"
    exit 0
  elif [ $((now - last_reset)) -lt 45 ] 2>/dev/null; then
    step "partial desktop but reset cooldown (${now}-${last_reset}s) — skip kill, try launch only"
  else
    step "partial/dead desktop — resetting X/WM for relaunch"
    echo "$now" >"$RESET_STAMP" 2>/dev/null || true
    for p in $(pidof Xorg startx xinit mate-session mate-panel jwm pcmanfm 2>/dev/null); do
      kill -9 "$p" 2>/dev/null || true
    done
    rm -f /tmp/.X0-lock /tmp/.X11-unix/X0 2>/dev/null || true
    sleep 1
  fi
fi

LAUNCH_FAIL=/run/ps4-desktop-launch-fail-stamp
LAUNCH_FAIL_N=/run/ps4-desktop-launch-fail-count
_lfc=0
[ -f "$LAUNCH_FAIL_N" ] && _lfc=$(cat "$LAUNCH_FAIL_N" 2>/dev/null || echo 0)
_lf_last=0
[ -f "$LAUNCH_FAIL" ] && _lf_last=$(cat "$LAUNCH_FAIL" 2>/dev/null || echo 0)
# Back off HDMI/log spam when X never stays up (getty already one-shot via startx-once hold).
_lf_wait=$((30 + _lfc * 15))
[ "$_lf_wait" -gt 180 ] && _lf_wait=180
if [ "$_lfc" -ge 2 ] && [ $((now - _lf_last)) -lt "$_lf_wait" ] 2>/dev/null; then
  step "launch backoff ${_lf_wait}s (fail count=${_lfc}) — skip"
  exit 0
fi

step "desktop missing — launching (bounded 90s)"
rc=1
LAUNCH_BIN=
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  LAUNCH_BIN=/usr/local/sbin/ps4-desktop-launch.sh
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  LAUNCH_BIN=$HDD/ps4-desktop-launch.sh
else
  step "MISSING ps4-desktop-launch.sh"
  exit 1
fi
# Launch self-logs via step()/SoT — do not >> boot.log (captures bare child noise)
if command -v timeout >/dev/null 2>&1; then
  timeout 90 bash "$LAUNCH_BIN" >/dev/null 2>&1 9>&-
  rc=$?
else
  bash "$LAUNCH_BIN" >/dev/null 2>&1 9>&-
  rc=$?
fi
if [ "$rc" = 124 ]; then
  step "WARN launch timed out at 90s — killing stuck helpers"
  pkill -f 'ps4-desktop-icons-failsafe' 2>/dev/null || true
  pkill -f 'bluetoothctl' 2>/dev/null || true
  pkill -f 'ps4-desktop-launch.sh' 2>/dev/null || true
fi

if desktop_up; then
  hold_gettys
  ensure_language_tray
  chvt 1 2>/dev/null || true
  date +%s >"$OK_STAMP" 2>/dev/null || true
  rm -f "$LAUNCH_FAIL" "$LAUNCH_FAIL_N" 2>/dev/null || true
  step "SUCCESS after launch rc=$rc"
  exit 0
fi
echo $((_lfc + 1)) >"$LAUNCH_FAIL_N" 2>/dev/null || true
date +%s >"$LAUNCH_FAIL" 2>/dev/null || true
step "FAIL still no desktop rc=$rc — timer will retry"
exit 1

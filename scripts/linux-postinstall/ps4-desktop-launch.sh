#!/bin/bash
# Proven 2026-12-16 live path: root /usr/lib/Xorg on vt1 + jwm as psxita.
# NEVER-AGAIN:
#  - bare `exec startx` from getty profile → start-limit-hit + black HDMI
#  - runuser/startx as psxita alone → DRM "Unable to retrieve master"
#  - ps4-startx.service Conflicts=getty → no-signal hard freeze
#  - binding dummy vtcon → black HDMI while Arch is fine
#  - recovery getty@tty2/tty3 left active → steals seat0 → KB/mouse dead in X
#  - runuser without XDG_RUNTIME_DIR=/run/user/1000 → black desktop (no pcmanfm),
#    broken blueman/nm-applet (inherit root /run/user/0)
#  - session helpers (icons-failsafe / bluetoothctl) blocking SUCCESS → launch hangs
#    for minutes, ensure stuck, HDMI left on console "Boot logs" (2026-12-18)
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
HDD=/ps4hdd/system/boot
ps4_mark_health_success() {
  local _p
  for _p in /usr/local/lib/ps4-boot-paths.sh /usr/local/sbin/ps4-boot-paths.sh /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
    [ -f "$_p" ] && . "$_p" && break
  done
  if command -v ps4_health_set >/dev/null 2>&1; then
    ps4_health_set SUCCESS
    return 0
  fi
  [ -d "$HDD" ] && printf 'SUCCESS\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
  [ -d /ps4hdd/data/linux/boot ] && printf 'SUCCESS\n' >/ps4hdd/data/linux/boot/ps4-boot-health 2>/dev/null || true
  [ -d /data/linux/boot ] && printf 'SUCCESS\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
}
# Unified boot SoT (ps4-desktop-start.log → symlink)
LOG=$HDD/ps4-boot.log
U=psxita
UID_U=$(id -u "$U" 2>/dev/null || echo 1000)
UHOME=$(getent passwd "$U" | cut -d: -f6)
[ -n "$UHOME" ] || UHOME=/home/psxita
RT=/run/user/$UID_U
[ -e "$HDD" ] || [ -d "$HDD" ] || mkdir -p "$HDD" >/dev/null 2>&1 || true
: >>"$LOG" 2>/dev/null || true
# Section marker each launch (do not truncate unified SoT — that would erase initramfs/grow)
step() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] desktop-launch: $*" >>"$LOG" 2>/dev/null || true
}
step "=== begin pid=$$ ==="

# Serialize prep / ensure / manual (avoid dual Xorg)
[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
exec 9>/run/ps4-desktop-launch.lock
if ! flock -n 9; then
  # If desktop already up, treat as success for callers
  if pgrep -x Xorg >/dev/null 2>&1 && pgrep -x jwm >/dev/null 2>&1 \
    && [ -S /tmp/.X11-unix/X0 ]; then
    step "lock busy but desktop up — SUCCESS"
    exit 0
  fi
  # NEVER-AGAIN 2026-12-18: prior launch hung in icons/bluetoothctl holding the lock
  step "lock busy + desktop down — clearing stuck helpers and retrying lock"
  pkill -f 'ps4-desktop-icons-failsafe' 2>/dev/null || true
  pkill -f 'bluetoothctl' 2>/dev/null || true
  # Best-effort: older launch scripts only (not this shell)
  for p in $(pgrep -f '/usr/local/sbin/ps4-desktop-launch.sh' 2>/dev/null); do
    [ "$p" = "$$" ] && continue
    [ "$p" = "$PPID" ] && continue
    kill -TERM "$p" 2>/dev/null || true
  done
  sleep 2
  if ! flock -n 9; then
    step "lock still busy after clear — ensure timer will retry"
    exit 1
  fi
fi
# NEVER-AGAIN 2026-12-18: without CLOEXEC, Xorg/jwm/runuser inherit fd 9 → lock stuck
# for hours; bash then wait4()'s background jwm and never exits (polish/ensure stall).
lock_cloexec() {
  python3 -c 'import fcntl; fcntl.fcntl(9, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null \
    || true
}
lock_release() {
  flock -u 9 2>/dev/null || true
  exec 9>&- 2>/dev/null || true
}
lock_cloexec
# Detach WM/helpers so script exit does not wait4() them
detach_bg() {
  "$@" </dev/null >/dev/null 2>&1 &
  disown $! 2>/dev/null || true
}

# Bounded helper run (never block desktop SUCCESS on gio/BT)
run_bounded() {
  local sec=$1
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$sec" "$@" >/dev/null 2>&1 || true
  else
    "$@" >/dev/null 2>&1 || true
  fi
}

stop_getty() {
  # NEVER-AGAIN 2026-12-18: timeout 15 × 3 gettys ≈ 34–45s pre-X wall, and
  # unbounded `systemctl unmask` / `loginctl` stalled 78s on D-Bus startup.
  # Inactive → return; bound every systemctl call hard (seat0 reclaim must be fast).
  local u=$1
  if command -v timeout >/dev/null 2>&1; then
    timeout 2 systemctl unmask "$u" 2>/dev/null || true
    if timeout 2 systemctl is-active --quiet "$u" 2>/dev/null; then
      timeout 2 systemctl stop "$u" 2>/dev/null || true
      timeout 1 systemctl kill -s SIGKILL "$u" 2>/dev/null || true
    else
      # NEVER-AGAIN 2026-12-20: inactive ≠ harmless. getty@tty1 had a QUEUED start job
      # (ordered after ps4-desktop-prep); it fired when prep exited, agetty took vt1 under
      # the running X → "Switching VT failed", X died, polish relaunched (desktop restart
      # ~90 s after first paint). --no-block stop replaces the queued start job (ms, no wait).
      timeout 2 systemctl stop --no-block "$u" 2>/dev/null || true
    fi
  else
    systemctl unmask "$u" 2>/dev/null || true
    if systemctl is-active --quiet "$u" 2>/dev/null; then
      systemctl stop "$u" 2>/dev/null || true
    fi
  fi
  # Drop wants symlink noise without waiting on dbus
  rm -f "/etc/systemd/system/getty.target.wants/${u}" 2>/dev/null || true
}

# User session env so GTK/dconf/blueman/pcmanfm work under runuser from root.
ensure_user_runtime() {
  [ -e "$RT" ] || [ -d "$RT" ] || mkdir -p "$RT" >/dev/null 2>&1 || true
  chown "$UID_U:$UID_U" "$RT" 2>/dev/null || true
  chmod 700 "$RT" 2>/dev/null || true
  if [ ! -S "$RT/bus" ]; then
    # Private session bus (no logind user session when root starts X)
    runuser -u "$U" -- env HOME="$UHOME" XDG_RUNTIME_DIR="$RT" \
      dbus-daemon --session --address="unix:path=$RT/bus" --nofork --nopidfile \
      >/tmp/ps4-dbus-session.log 2>&1 &
    # Wait for socket
    local _i
    for _i in 1 2 3 4 5 6 7 8 9 10; do
      [ -S "$RT/bus" ] && break
      sleep 0.2
    done
  fi
  chown "$UID_U:$UID_U" "$RT/bus" 2>/dev/null || true
}

user_env() {
  # Prefer system locale (uk_UA.UTF-8 after install-ukrainian-locale-ps4.sh)
  local lang=en_US.UTF-8
  if [ -f /etc/locale.conf ]; then
    # shellcheck disable=SC1091
    lang=$(awk -F= '/^LANG=/{gsub(/"/,"",$2); print $2; exit}' /etc/locale.conf 2>/dev/null || echo en_US.UTF-8)
  fi
  [ -n "$lang" ] || lang=en_US.UTF-8
  # Prints env assignments for runuser
  printf '%s\n' \
    "DISPLAY=:0" \
    "HOME=$UHOME" \
    "USER=$U" \
    "LOGNAME=$U" \
    "LANG=$lang" \
    "LC_ALL=$lang" \
    "LC_TIME=$lang" \
    "XDG_RUNTIME_DIR=$RT" \
    "XDG_CONFIG_HOME=$UHOME/.config" \
    "XDG_CACHE_HOME=$UHOME/.cache" \
    "DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus" \
    "XDG_CURRENT_DESKTOP=LXDE"
}

run_as_user() {
  # shellcheck disable=SC2046
  runuser -u "$U" -- env $(user_env | tr '\n' ' ') "$@"
}

ensure_wallpaper() {
  # NEVER overwrite the user's wallpaper path (PSXITA wallpsxita.png — 2026-12-16).
  # Only: (1) seed stock PSXITA wall if conf missing entirely, (2) un-black desktop_bg.
  local cfgdir="$UHOME/.config/pcmanfm/default"
  local cfg="$cfgdir/pcmanfm.conf"
  local items="$cfgdir/desktop-items-0.conf"
  local stock="$UHOME/.icons/jwm/wallpsxita.png"
  [ -e "$cfgdir" ] || [ -d "$cfgdir" ] || mkdir -p "$cfgdir" >/dev/null 2>&1 || true

  # Prefer existing wallpaper= from conf; else stock PSXITA (never ubuntu.png)
  local wall=""
  if [ -f "$items" ]; then
    wall=$(awk -F= '/^wallpaper=/{print $2; exit}' "$items" 2>/dev/null || true)
  fi
  if [ -z "$wall" ] && [ -f "$cfg" ]; then
    wall=$(awk -F= '/^wallpaper=/{print $2; exit}' "$cfg" 2>/dev/null || true)
  fi
  # Strip forced ubuntu paths forever
  case "$wall" in
    *ubuntu.png*|*ubuntu-wallpaper*) wall="" ;;
  esac
  if [ -z "$wall" ] || [ ! -s "$wall" ]; then
    if [ -s "$stock" ]; then
      wall=$stock
    elif [ -s "$UHOME/.icons/jwm/wallpsxita2.png" ]; then
      wall=$UHOME/.icons/jwm/wallpsxita2.png
    fi
  fi
  [ -z "$wall" ] && return 0

  if [ ! -f "$cfg" ]; then
    cat >"$cfg" <<EOF
[config]
bm_open_method=0

[desktop]
wallpaper_mode=stretch
wallpaper=$wall
desktop_bg=#0070D1
desktop_fg=#ffffff
desktop_shadow=#000000
show_wm_menu=0
show_documents=0
show_trash=1
show_mounts=1
EOF
  else
    grep -q '^\[desktop\]' "$cfg" 2>/dev/null || printf '\n[desktop]\n' >>"$cfg"
    # Never leave black desktop_bg — blanks the wall; do NOT rewrite wallpaper= if set
    sed -i 's/^desktop_bg=#000000/desktop_bg=#0070D1/' "$cfg" 2>/dev/null || true
    if ! grep -q '^wallpaper=' "$cfg" 2>/dev/null; then
      sed -i "/^\[desktop\]/a wallpaper=$wall" "$cfg"
    elif grep -qE 'wallpaper=.*ubuntu' "$cfg" 2>/dev/null; then
      sed -i "s|^wallpaper=.*|wallpaper=$wall|" "$cfg"
    fi
    grep -q '^wallpaper_mode=' "$cfg" 2>/dev/null \
      || sed -i '/^\[desktop\]/a wallpaper_mode=stretch' "$cfg"
  fi

  # Preserve icon positions + non-wallpaper keys when rewriting [*]
  if [ -f "$items" ]; then
    # Only fix wallpaper path if missing/ubuntu/black bg — keep rest of file
    sed -i 's/^desktop_bg=#000000/desktop_bg=#0070D1/' "$items" 2>/dev/null || true
    if grep -qE '^wallpaper=.*ubuntu' "$items" 2>/dev/null || ! grep -q '^wallpaper=' "$items" 2>/dev/null; then
      grep -q '^wallpaper=' "$items" 2>/dev/null \
        && sed -i "s|^wallpaper=.*|wallpaper=$wall|" "$items" \
        || sed -i "/^\[\*\]/a wallpaper=$wall" "$items"
      grep -q '^wallpaper0=' "$items" 2>/dev/null \
        && sed -i "s|^wallpaper0=.*|wallpaper0=$wall|" "$items" \
        || true
    fi
  else
    cat >"$items" <<EOF
[*]
wallpaper_mode=stretch
wallpaper_common=1
wallpapers_configured=1
wallpaper0=$wall
wallpaper=$wall
desktop_bg=#0070D1
desktop_fg=#ffffff
desktop_shadow=#000000
desktop_font=Sans 12
show_wm_menu=0
show_documents=0
show_trash=1
show_mounts=1
EOF
  fi
  chown -R "$U:$U" "$UHOME/.config/pcmanfm" 2>/dev/null || true

  # Full shortcut names on desktop (libfm; no ellipsis)
  local lf="$UHOME/.config/libfm/libfm.conf"
  [ -e "$UHOME/.config/libfm" ] || mkdir -p "$UHOME/.config/libfm" >/dev/null 2>&1 || true
  if [ ! -f "$lf" ]; then
    printf '[config]\nshow_full_names=1\n' >"$lf"
  elif grep -q '^show_full_names=' "$lf" 2>/dev/null; then
    sed -i 's/^show_full_names=.*/show_full_names=1/' "$lf"
  elif grep -q '^\[config\]' "$lf" 2>/dev/null; then
    sed -i '/^\[config\]/a show_full_names=1' "$lf"
  else
    printf '\n[config]\nshow_full_names=1\n' >>"$lf"
  fi
  chown -R "$U:$U" "$UHOME/.config/libfm" 2>/dev/null || true
}

# Mark ~/Desktop/*.desktop trusted so pcmanfm shows them after X relaunch.
ensure_desktop_icons() {
  local desk="$UHOME/Desktop"
  local f
  [ -d "$desk" ] || return 0
  for f in "$desk"/*.desktop; do
    [ -f "$f" ] || continue
    chmod a+x "$f" 2>/dev/null || true
    chown "$U:$U" "$f" 2>/dev/null || true
    # gio metadata must run as the desktop user — hard-cap (gvfs can hang forever)
    run_bounded 3 run_as_user gio set -t string "$f" metadata::trusted true
  done
  step "desktop icons trusted under $desk"
}

# Background only — MUST NOT block X+WM SUCCESS (2026-12-18 hang → console logs on TV).
start_session_helpers_bg() {
  (
    ensure_user_runtime
    ensure_wallpaper
    ensure_desktop_icons

    if [ -x /usr/local/sbin/ps4-desktop-icons-failsafe.sh ]; then
      run_bounded 20 run_as_user /usr/local/sbin/ps4-desktop-icons-failsafe.sh once
    elif ! pgrep -u "$UID_U" -f 'pcmanfm --desktop' >/dev/null 2>&1; then
      run_as_user pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
    fi
    # Fast file+applet heal after jwm (≤10s) — size cache restores corrupt helpers
    if [ -x /usr/local/sbin/ps4-ui-boot-heal.sh ]; then
      run_bounded 10 /usr/local/sbin/ps4-ui-boot-heal.sh boot
    fi
    # Preboot golden language switcher immediately on desktop boot (never wait for timer)
    if pgrep -u "$UID_U" -x jwm >/dev/null 2>&1 \
      && ! pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 \
      && [ -x /usr/local/bin/ps4-kb-tray ]; then
      ( exec 9>&-; run_as_user /usr/local/bin/ps4-kb-tray ) </dev/null >/tmp/ps4-kb-tray.log 2>&1 &
      disown $! 2>/dev/null || true
    fi
    # order-lock once is NOT here — it can jwm -reload before language embeds.
    # start_language_tray_now + jwm StartupCommand + order-lock watch own the tray.
    if ! pgrep -u "$UID_U" -f '/usr/bin/blueman-applet' >/dev/null 2>&1; then
      if [ -x /usr/local/sbin/ps4-blueman-backend.sh ]; then
        run_as_user /usr/local/sbin/ps4-blueman-backend.sh >/tmp/ps4-blueman-backend.log 2>&1 &
      fi
    fi
    systemctl start --no-block ps4-display-stay-on.service 2>/dev/null || true
    # bluetoothctl blocks forever without a controller / agent — never foreground
    run_bounded 5 bluetoothctl power on
    run_bounded 5 bluetoothctl pairable on
    step "session helpers finished (bg, bounded)"
  ) >/tmp/ps4-session-helpers.log 2>&1 &
  disown $! 2>/dev/null || true
  step "session helpers started in background (pid $!)"
}

# Compat name for any external callers
start_session_helpers() { start_session_helpers_bg; }

# Language StatusIcon must be up with the first painted desktop (NEVER wait for timer).
# Call after jwm is alive, before SUCCESS — Dock must exist for Gtk StatusIcon.
play_desktop_boot_sound_once() {
  [ -x /usr/local/sbin/ps4-desktop-boot-sound.sh ] || return 0
  ( exec 9>&-; run_as_user /usr/local/sbin/ps4-desktop-boot-sound.sh once ) \
    </dev/null >>/tmp/ps4-desktop-boot-sound.log 2>&1 &
  disown $! 2>/dev/null || true
}

start_language_tray_now() {
  local i
  [ -x /usr/local/bin/ps4-kb-tray ] || return 0
  if pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    step "language tray already running"
    return 0
  fi
  step "starting language tray (EN/UA) before SUCCESS"
  # Close ensure.lock fd if inherited; kb-tray uses fd 8 for its own flock.
  ( exec 9>&-; run_as_user /usr/local/bin/ps4-kb-tray ) </dev/null >/tmp/ps4-kb-tray.log 2>&1 &
  disown $! 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
      break
    fi
    sleep 0.3
  done
  # Do not mark desktop SUCCESS / drop splash until EN/UA is embedded (not orphan).
  if [ -x /usr/local/sbin/ps4-tray-order-lock.sh ]; then
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      if run_as_user /usr/local/sbin/ps4-tray-order-lock.sh language-wait 5 2>/dev/null | grep -q 'embedded'; then
        step "language tray embedded in Dock"
        break
      fi
      sleep 0.2
    done
  elif pgrep -u "$UID_U" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    step "language tray process up (embed check skipped)"
  else
    step "WARN language tray not yet visible — ensure/order-lock will retry"
  fi
  # Arm continuous Dock healer so EN/UA cannot vanish after Dock races
  if ! pgrep -u "$UID_U" -f 'ps4-tray-order-lock\.sh watch' >/dev/null 2>&1 \
    && [ -x /usr/local/sbin/ps4-tray-order-lock.sh ]; then
    ( exec 9>&-; run_as_user /usr/local/sbin/ps4-tray-order-lock.sh watch ) \
      </dev/null >/tmp/ps4-tray-order-watch.log 2>&1 &
    disown $! 2>/dev/null || true
  fi
}

XBIN=/usr/lib/Xorg
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg; do
  [ -x "$c" ] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF') XBIN=$c; break ;;
  esac
done

# Already have a live desktop? Reclaim seat + (re)start wallpaper/icons/BT helpers.
# Require non-zombie Xorg + socket — defunct Xorg after GPU hang is NOT live.
xorg_is_zombie() {
  local p=$1 st
  st=$(awk '{print $3}' /proc/"$p"/stat 2>/dev/null || true)
  [[ "$st" == Z* ]]
}
xorg_live_pids() {
  local p
  for p in $(pidof Xorg 2>/dev/null); do
    xorg_is_zombie "$p" && continue
    echo "$p"
  done
}
_have_x=
for _sock in /tmp/.X11-unix/X0 /tmp/.X11-unix/X1; do
  [ -S "$_sock" ] || continue
  [ -n "$(xorg_live_pids)" ] || continue
  _have_x=1
  break
done
if [ -n "$_have_x" ] \
  && { pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1; }; then
  stop_getty getty@tty1.service
  stop_getty getty@tty2.service
  stop_getty getty@tty3.service
  chvt 1 2>/dev/null || true
  start_language_tray_now
  start_session_helpers
  play_desktop_boot_sound_once
  step "already have X+WM — SUCCESS (seat + session helpers)"
  ps4_mark_health_success
  # Sticky last-good/prev — failsafe must not RESTORE next Boot when /run prev is lost
  for _d in "$HDD" /data/linux/boot /var/lib/ps4-linux-boot /run; do
    mkdir -p "$_d" 2>/dev/null || true
    printf 'SUCCESS\n' >"$_d/ps4-last-good-health" 2>/dev/null || true
    printf 'SUCCESS\n' >"$_d/ps4-prev-boot-health" 2>/dev/null || true
  done
  touch /run/ps4-boot-success 2>/dev/null || true
  lock_release
  exit 0
fi


xorg_reuse_responsive() {
  local disp="${1:-:0}"
  if command -v timeout >/dev/null 2>&1; then
    timeout 3 env -u XAUTHORITY DISPLAY="$disp" HOME="$UHOME" xset q >/dev/null 2>&1 && return 0
    [ -s "$UHOME/.Xauthority" ] && timeout 3 env DISPLAY="$disp" XAUTHORITY="$UHOME/.Xauthority" HOME="$UHOME" xset q >/dev/null 2>&1 && return 0
  else
    env -u XAUTHORITY DISPLAY="$disp" HOME="$UHOME" xset q >/dev/null 2>&1 && return 0
  fi
  return 1
}

_REUSE_LIVE_X=0
if [ -n "$_have_x" ] && xorg_reuse_responsive ":0"; then
  _REUSE_LIVE_X=1
  XDISP=:0
  XSOCK=X0
  XPID=$(xorg_live_pids | head -n 1)
  [ -n "$XPID" ] && echo -500 >"/proc/$XPID/oom_score_adj" 2>/dev/null || true
  step "reusing live responsive Xorg pid=$XPID (WM missing — never kill healthy Xorg)"
  stop_getty getty@tty1.service
  stop_getty getty@tty2.service
  stop_getty getty@tty3.service
  chvt 1 2>/dev/null || true
fi

if [ "$_REUSE_LIVE_X" != 1 ]; then
step "begin xbin=$XBIN"

# Stop gettys that fight X for VT/seat0 (tty1=display; tty2/3=recovery steal input)
stop_getty getty@tty1.service
stop_getty getty@tty2.service
stop_getty getty@tty3.service
if command -v loginctl >/dev/null 2>&1; then
  for s in $(timeout 2 loginctl list-sessions --no-legend 2>/dev/null | awk '$2=="0" && ($4=="tty2" || $4=="tty3") {print $1}'); do
    timeout 2 loginctl terminate-session "$s" 2>/dev/null || true
  done
fi
chvt 1 2>/dev/null || true
step "gettys stopped; fg vt1"

# Kill prior live X/startx by PID only (never pkill -f — matches this script)
# (xorg_live_pids / xorg_is_zombie defined above)
for p in $(xorg_live_pids); do kill -9 "$p" 2>/dev/null || true; done
for p in $(pidof startx 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
for p in $(pidof xinit 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
# Also clear stale session helpers before new X
for p in $(pidof pcmanfm nm-applet blueman-applet blueman-tray pasystray jwm mate-session mate-panel 2>/dev/null); do
  kill -9 "$p" 2>/dev/null || true
done
# Boot-speed: brief reap only (was sleep 1 → ~1s every launch)
sleep 0.2

# Emit key boot milestones to HDMI via unified logger when in logs mode (before X owns VT1).
_hdmi_step() {
  step "$1"
  for _p in /usr/local/lib/ps4-boot-paths.sh /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
    [ -f "$_p" ] && . "$_p" 2>/dev/null && break
  done
  if command -v ps4_boot_is_anim >/dev/null 2>&1 && ps4_boot_is_anim; then
    return 0
  fi
  if grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null || \
    grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null; then
    local _b
    for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh /ps4hdd/system/boot/ps4-boot-log.sh; do
      [ -x "$_b" ] || continue
      PS4_BLOG_STAGE=desktop "$_b" info "$1" >/dev/null 2>&1 || true
      break
    done
  fi
}

# NEVER-AGAIN 2026-12-18: unbinding the framebuffer console makes the kernel
# rebind the dummy console. X then dies with
# "VT_ACTIVATE failed: Input/output error" and the desktop never stays up.
# Keep the real framebuffer bound. Only write bind/blank when value actually
# differs so we never trigger an unnecessary fbcon rebind black flash.
release_console_for_x() {
  local v name cur
  for v in /sys/class/vtconsole/vtcon*; do
    [ -e "$v/name" ] || continue
    name=$(cat "$v/name" 2>/dev/null || true)
    cur=$(cat "$v/bind" 2>/dev/null || true)
    case "$name" in
      *dummy*) [ "$cur" = "0" ] || echo 0 >"$v/bind" 2>/dev/null || true ;;
      *'frame buffer'*) [ "$cur" = "1" ] || echo 1 >"$v/bind" 2>/dev/null || true ;;
    esac
  done
  [ "$(cat /sys/class/graphics/fb0/blank 2>/dev/null || true)" = "0" ] || echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
  chvt 1 2>/dev/null || true
}
# If X fails to open the VT, put the real framebuffer back and keep dummy off
# so the next launch is not stuck on a dead console.
restore_text_console() {
  local v name cur
  for v in /sys/class/vtconsole/vtcon*; do
    [ -e "$v/name" ] || continue
    name=$(cat "$v/name" 2>/dev/null || true)
    cur=$(cat "$v/bind" 2>/dev/null || true)
    case "$name" in
      *dummy*) [ "$cur" = "0" ] || echo 0 >"$v/bind" 2>/dev/null || true ;;
      *'frame buffer'*) [ "$cur" = "1" ] || echo 1 >"$v/bind" 2>/dev/null || true ;;
    esac
  done
  chvt 1 2>/dev/null || true
}
for _p in /usr/local/lib/ps4-boot-paths.sh /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
  [ -f "$_p" ] && . "$_p" 2>/dev/null && break
done
if command -v ps4_boot_is_anim >/dev/null 2>&1 && ps4_boot_is_anim; then
  [ -x /usr/local/sbin/ps4-anim-hdmi-guard.sh ] && \
    /usr/local/sbin/ps4-anim-hdmi-guard.sh >/dev/null 2>&1 || true
fi
_hdmi_step "starting Xorg (1920x1080@60, keeping fbcon bound)"
release_console_for_x
if command -v ps4_boot_is_anim >/dev/null 2>&1 && ps4_boot_is_anim; then
  [ -x /usr/local/sbin/ps4-boot-splash.sh ] && \
    /usr/local/sbin/ps4-boot-splash.sh repaint-once >/dev/null 2>&1 || true
fi

# NEVER clear ps4-startx-attempted here — getty would re-enter startx-once and thrash
# launch/HDMI (break-xorg-bootloop / manual retry clears the marker explicitly).
rm -f /tmp/.X0-lock /tmp/.X1-lock /tmp/.X11-unix/X0 /tmp/.X11-unix/X1 2>/dev/null || true

# Prefer :0; if orphan abstract @/tmp/.X11-unix/X0 blocks bind, use :1 (NEVER ask cable unplug)
XDISP=:0
XSOCK=X0
if ss -lx 2>/dev/null | grep -q '@/tmp/.X11-unix/X0' \
  && ! [ -S /tmp/.X11-unix/X0 ]; then
  step "orphan abstract X0 socket — starting on :1 (zombie X leftover)"
  XDISP=:1
  XSOCK=X1
fi

step "starting root Xorg ${XDISP} vt1"
# CLOEXEC before fork so Xorg cannot pin the launch lock
lock_cloexec
# Dummy can rebind in the gap after the earlier release. Drop it again
# immediately before X opens vt1.
release_console_for_x
# NEVER-AGAIN (2026-12-18): auto-preloading libllvm_oldctor.so into Xorg wedged Xorg
# (xset q hang → desktop-ensure 60s kill/relaunch loop on 3 consecutive boots).
# Keep strictly opt-in via /ps4hdd/system/boot/ps4-want-llvm-oldctor-xorg.
XORG_LD_PRELOAD="${LD_PRELOAD:-}"
if [ -f "$HDD/ps4-want-llvm-oldctor-xorg" ] && [ -f /usr/local/lib/libllvm_oldctor.so ]; then
  XORG_LD_PRELOAD="/usr/local/lib/libllvm_oldctor.so${XORG_LD_PRELOAD:+:$XORG_LD_PRELOAD}"
  step "Xorg LD_PRELOAD libllvm_oldctor.so (opt-in)"
fi
# Detach Xorg from any calling SSH session / pty / process group so closing SSH
# or exiting a oneshot service can NEVER SIGHUP/kill Xorg (NEVER-AGAIN 2026-12-18).
spawn_xorg_detached() {
  if command -v setsid >/dev/null 2>&1; then
    setsid nohup env LD_PRELOAD="$XORG_LD_PRELOAD" "$XBIN" "$XDISP" vt1 -nolisten tcp -logfile /tmp/Xorg.ps4.log >/tmp/Xorg.ps4.out 2>&1 </dev/null &
  else
    nohup env LD_PRELOAD="$XORG_LD_PRELOAD" "$XBIN" "$XDISP" vt1 -nolisten tcp -logfile /tmp/Xorg.ps4.log >/tmp/Xorg.ps4.out 2>&1 </dev/null &
  fi
  XPID=$!
  disown "$XPID" 2>/dev/null || true
  echo -500 >"/proc/$XPID/oom_score_adj" 2>/dev/null || true
}
spawn_xorg_detached
ok=0
for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if [ -S /tmp/.X11-unix/"$XSOCK" ] && kill -0 "$XPID" 2>/dev/null; then
    ok=1
    break
  fi
  if ! kill -0 "$XPID" 2>/dev/null; then
    step "Xorg exited early — see /tmp/Xorg.ps4.log"
    grep -E 'Fatal|retrieve master|EE|already running' /tmp/Xorg.ps4.log 2>/dev/null | tail -5 >>"$LOG" 2>/dev/null || true
    # Last resort: try the other display once
    if [ "$XDISP" = ":0" ]; then
      step "retry Xorg on :1"
      XDISP=:1
      XSOCK=X1
      rm -f /tmp/.X1-lock /tmp/.X11-unix/X1 2>/dev/null || true
      release_console_for_x
      spawn_xorg_detached
      continue
    fi
    restore_text_console
    exit 1
  fi
  sleep 1
done
if [ "$ok" != 1 ]; then
  step "Xorg socket timeout"
  restore_text_console
  exit 1
fi
chmod a+rw /tmp/.X11-unix/"$XSOCK" 2>/dev/null || true
echo "$XDISP" >/run/ps4-x11-display 2>/dev/null || true
step "Xorg up pid=$XPID display=$XDISP"
fi  # end if [ "$_REUSE_LIVE_X" != 1 ]

# NEVER-AGAIN: ensure_wallpaper before splash → black HDMI while helpers run.
# Splash FIRST (X just stole vt1 from fbcon logger) — ~2s cover while desktop maps.
ensure_user_runtime
if [ -x /usr/local/sbin/ps4-desktop-startup-splash.sh ]; then
  run_as_user /usr/local/sbin/ps4-desktop-startup-splash.sh bg || true
  step "desktop startup splash bg (~2s cover)"
elif [ -x "$HDD/ps4-desktop-startup-splash.sh" ]; then
  run_as_user bash "$HDD/ps4-desktop-startup-splash.sh" bg || true
  step "desktop startup splash bg (HDD)"
fi
ensure_wallpaper

# WM as psxita with correct runtime (not root's /run/user/0)
# NEVER-AGAIN 2026-12-16: auto-preferring mate-session when installed →
# "Xorg up but no WM" (mate dies on Baikal I/O/session); proven path is jwm.
# Opt-in only: touch /ps4hdd/system/boot/ps4-want-mate
WM=jwm
if [ -f "$HDD/ps4-want-mate" ] && [ -x /usr/bin/mate-session ]; then
  WM=mate-session
fi
step "starting $WM as psxita (XDG_RUNTIME_DIR=$RT)"
# Detach WM: plain `run_as_user jwm &` still leaves bash wait4()-ing the job on exit,
# holding the launch lock while Xorg/jwm inherited fd 9 (Boot G hang ~hours).
if [ "$WM" = mate-session ]; then
  ( run_as_user mate-session ) </dev/null >/tmp/mate-session.log 2>&1 &
else
  ( run_as_user jwm ) </dev/null >/tmp/jwm-session.log 2>&1 &
fi
disown $! 2>/dev/null || true
lock_cloexec
lock_release

# Wait for WM then attach desktop icons / BT / nm
for _i in 1 2 3 4 5 6 7 8 9 10; do
  if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1; then
    start_language_tray_now
    start_session_helpers
    play_desktop_boot_sound_once
    ps4_mark_health_success
    for _d in "$HDD" /data/linux/boot /var/lib/ps4-linux-boot /run; do
      mkdir -p "$_d" 2>/dev/null || true
      printf 'SUCCESS\n' >"$_d/ps4-last-good-health" 2>/dev/null || true
      printf 'SUCCESS\n' >"$_d/ps4-prev-boot-health" 2>/dev/null || true
    done
    touch /run/ps4-boot-success 2>/dev/null || true
    printf '0\n' >"$HDD/ps4-boot-loop-count" 2>/dev/null || true
    step "SUCCESS WM + session helpers up"
    # NEVER hang exit on full-disk sync (Baikal HDD can block minutes)
    timeout 2 sync 2>/dev/null || true
    exit 0
  fi
  sleep 1
done

# Mate opted-in but failed → fall back to proven jwm once
if [ "$WM" = mate-session ] && [ -x /usr/bin/jwm ]; then
  step "mate-session failed — falling back to jwm"
  for p in $(pidof mate-session mate-panel mate-session-manager 2>/dev/null); do
    kill -9 "$p" 2>/dev/null || true
  done
  ( run_as_user jwm ) </dev/null >/tmp/jwm-session.log 2>&1 &
  disown $! 2>/dev/null || true
  for _i in 1 2 3 4 5 6 7 8 9 10; do
    if pgrep -x jwm >/dev/null 2>&1; then
      start_language_tray_now
      start_session_helpers
      play_desktop_boot_sound_once
      ps4_mark_health_success
      for _d in "$HDD" /data/linux/boot /var/lib/ps4-linux-boot /run; do
        mkdir -p "$_d" 2>/dev/null || true
        printf 'SUCCESS\n' >"$_d/ps4-last-good-health" 2>/dev/null || true
        printf 'SUCCESS\n' >"$_d/ps4-prev-boot-health" 2>/dev/null || true
      done
      touch /run/ps4-boot-success 2>/dev/null || true
      step "SUCCESS jwm fallback + session helpers"
      timeout 2 sync 2>/dev/null || true
      exit 0
    fi
    sleep 1
  done
fi

step "FAIL: Xorg up but no WM"
exit 1

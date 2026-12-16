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
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
HDD=/ps4hdd/system/boot
LOG=$HDD/ps4-desktop-start.log
U=psxita
UID_U=$(id -u "$U" 2>/dev/null || echo 1000)
UHOME=$(getent passwd "$U" | cut -d: -f6)
[ -n "$UHOME" ] || UHOME=/home/psxita
RT=/run/user/$UID_U
step() { echo "desktop-launch: $*" >>"$LOG" 2>/dev/null || true; }

# Serialize prep / ensure / manual (avoid dual Xorg)
mkdir -p /run 2>/dev/null || true
exec 9>/run/ps4-desktop-launch.lock
if ! flock -n 9; then
  # If desktop already up, treat as success for callers
  if pgrep -x Xorg >/dev/null 2>&1 && pgrep -x jwm >/dev/null 2>&1; then
    step "lock busy but desktop up — SUCCESS"
    exit 0
  fi
  step "lock busy — another launch running"
  exit 0
fi

stop_getty() {
  local u=$1
  systemctl unmask "$u" 2>/dev/null || true
  if command -v timeout >/dev/null 2>&1; then
    timeout 15 systemctl stop "$u" 2>/dev/null || true
  else
    systemctl stop "$u" 2>/dev/null || true
  fi
}

# User session env so GTK/dconf/blueman/pcmanfm work under runuser from root.
ensure_user_runtime() {
  mkdir -p "$RT" 2>/dev/null || true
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
  mkdir -p "$cfgdir"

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
    # gio metadata must run as the desktop user
    run_as_user gio set -t string "$f" metadata::trusted true >/dev/null 2>&1 || true
  done
  step "desktop icons trusted under $desk"
}

# Start missing helpers only — do not thrash a healthy pcmanfm desktop (black-screen bug).
start_session_helpers() {
  ensure_user_runtime
  ensure_wallpaper
  ensure_desktop_icons

  if ! pgrep -u "$UID_U" -f 'pcmanfm --desktop' >/dev/null 2>&1; then
    run_as_user pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  fi
  # Wi‑Fi tray: never more than one nm-applet (JWM restarts stack duplicates).
  _nm_pids=$(pgrep -u "$UID_U" -x nm-applet 2>/dev/null || true)
  if [ -n "$_nm_pids" ]; then
    _nm_keep=$(printf '%s\n' $_nm_pids | awk 'NR==1{print; exit}')
    for _nm_p in $_nm_pids; do
      [ "$_nm_p" = "$_nm_keep" ] && continue
      kill -9 "$_nm_p" 2>/dev/null || true
    done
  elif [ -x /usr/local/bin/ps4-nm-applet ]; then
    run_as_user /usr/local/bin/ps4-nm-applet >/tmp/ps4-nm-applet.log 2>&1 &
  elif [ -x /usr/bin/nm-applet ]; then
    run_as_user nm-applet >/tmp/ps4-nm-applet.log 2>&1 &
  fi
  unset _nm_pids _nm_keep _nm_p
  # Volume tray: never more than one pasystray (JWM restarts stack duplicates).
  _ps_pids=$(pgrep -u "$UID_U" -x pasystray 2>/dev/null || true)
  if [ -n "$_ps_pids" ]; then
    _ps_keep=$(printf '%s\n' $_ps_pids | awk 'NR==1{print; exit}')
    for _ps_p in $_ps_pids; do
      [ "$_ps_p" = "$_ps_keep" ] && continue
      kill -9 "$_ps_p" 2>/dev/null || true
    done
  elif [ -x /usr/local/bin/ps4-pasystray ]; then
    run_as_user /usr/local/bin/ps4-pasystray >/tmp/ps4-pasystray.log 2>&1 &
  elif [ -x /usr/bin/pasystray ]; then
    run_as_user pasystray >/tmp/ps4-pasystray.log 2>&1 &
  fi
  unset _ps_pids _ps_keep _ps_p
  if ! pgrep -u "$UID_U" -f '/usr/bin/blueman-applet' >/dev/null 2>&1; then
    if [ -x /usr/local/sbin/ps4-blueman-backend.sh ]; then
      run_as_user /usr/local/sbin/ps4-blueman-backend.sh >/tmp/ps4-blueman-backend.log 2>&1 &
    elif [ -x /usr/bin/blueman-applet ]; then
      run_as_user blueman-applet >/tmp/ps4-blueman-applet.log 2>&1 &
    fi
  else
    # Reap Dock tray only — leave applet alone
    pkill -u "$UID_U" -f blueman-tray 2>/dev/null || true
  fi
  # HDMI: DPMS stay-on only — never start HPD guard/hotplug (bricks link)
  systemctl start ps4-display-stay-on.service 2>/dev/null || true
  bluetoothctl power on >/dev/null 2>&1 || true
  bluetoothctl pairable on >/dev/null 2>&1 || true
  step "session helpers ensured (no wallpaper thrash)"
}

XBIN=/usr/lib/Xorg
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg; do
  [ -x "$c" ] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF') XBIN=$c; break ;;
  esac
done

# Already have a desktop? Reclaim seat + (re)start wallpaper/icons/BT helpers.
if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1; then
  stop_getty getty@tty2.service
  stop_getty getty@tty3.service
  chvt 1 2>/dev/null || true
  start_session_helpers
  step "already have WM — SUCCESS (seat + session helpers)"
  printf 'SUCCESS\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
  printf 'SUCCESS\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
  touch /run/ps4-boot-success 2>/dev/null || true
  exit 0
fi

step "begin xbin=$XBIN"

# Stop gettys that fight X for VT/seat0 (tty1=display; tty2/3=recovery steal input)
stop_getty getty@tty1.service
stop_getty getty@tty2.service
stop_getty getty@tty3.service
if command -v loginctl >/dev/null 2>&1; then
  for s in $(loginctl list-sessions --no-legend 2>/dev/null | awk '$2=="0" && ($4=="tty2" || $4=="tty3") {print $1}'); do
    loginctl terminate-session "$s" 2>/dev/null || true
  done
fi
chvt 1 2>/dev/null || true
step "gettys stopped; fg vt1"

# Kill prior X/startx by PID only (never pkill -f — matches this script)
for p in $(pidof Xorg 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
for p in $(pidof startx 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
for p in $(pidof xinit 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
# Also clear stale session helpers before new X
for p in $(pidof pcmanfm nm-applet blueman-applet blueman-tray pasystray jwm mate-session mate-panel 2>/dev/null); do
  kill -9 "$p" 2>/dev/null || true
done
sleep 1

# Dummy off; release fbcon so root X can take DRM master
for v in /sys/class/vtconsole/vtcon*; do
  [ -e "$v/name" ] || continue
  case "$(cat "$v/name" 2>/dev/null)" in
    *dummy*) echo 0 >"$v/bind" 2>/dev/null || true ;;
    *'frame buffer'*) echo 0 >"$v/bind" 2>/dev/null || true ;;
  esac
done
echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
chvt 1 2>/dev/null || true

rm -f /run/user/1000/ps4-startx-attempted /tmp/ps4-startx-attempted-1000 2>/dev/null || true
rm -f /tmp/.X0-lock /tmp/.X11-unix/X0 2>/dev/null || true

step "starting root Xorg vt1"
"$XBIN" :0 vt1 -nolisten tcp -logfile /tmp/Xorg.ps4.log >/tmp/Xorg.ps4.out 2>&1 &
XPID=$!
ok=0
for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if [ -S /tmp/.X11-unix/X0 ] && kill -0 "$XPID" 2>/dev/null; then
    ok=1
    break
  fi
  if ! kill -0 "$XPID" 2>/dev/null; then
    step "Xorg exited early — see /tmp/Xorg.ps4.log"
    grep -E 'Fatal|retrieve master|EE' /tmp/Xorg.ps4.log 2>/dev/null | tail -5 >>"$LOG" 2>/dev/null || true
    exit 1
  fi
  sleep 1
done
[ "$ok" = 1 ] || { step "Xorg socket timeout"; exit 1; }
chmod a+rw /tmp/.X11-unix/X0 2>/dev/null || true
step "Xorg up pid=$XPID"

ensure_user_runtime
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
if [ "$WM" = mate-session ]; then
  run_as_user mate-session >/tmp/mate-session.log 2>&1 &
else
  run_as_user jwm >/tmp/jwm-session.log 2>&1 &
fi

# Wait for WM then attach desktop icons / BT / nm
for _i in 1 2 3 4 5 6 7 8 9 10; do
  if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1; then
    start_session_helpers
    printf 'SUCCESS\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
    printf 'SUCCESS\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
    touch /run/ps4-boot-success 2>/dev/null || true
    printf '0\n' >"$HDD/ps4-boot-loop-count" 2>/dev/null || true
    step "SUCCESS WM + session helpers up"
    sync 2>/dev/null || true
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
  run_as_user jwm >/tmp/jwm-session.log 2>&1 &
  for _i in 1 2 3 4 5 6 7 8 9 10; do
    if pgrep -x jwm >/dev/null 2>&1; then
      start_session_helpers
      printf 'SUCCESS\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
      printf 'SUCCESS\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
      touch /run/ps4-boot-success 2>/dev/null || true
      step "SUCCESS jwm fallback + session helpers"
      sync 2>/dev/null || true
      exit 0
    fi
    sleep 1
  done
fi

step "FAIL: Xorg up but no WM"
exit 1

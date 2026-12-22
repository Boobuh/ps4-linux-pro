#!/bin/bash
# PS4 psxitarch: keep HDMI alive through TV input switches (Bravia / PS5 / CEC).
#
# Reality on Baikal + MN864729: Bravia Sync leaves DRM status=connected (EDID
# sysfs often empty, no /dev/cec). ALSA ELD monitor_present DOES flip. Recovery
# is debugfs HDMI-A-1/force off→on (software cable cycle) — NOT blind xrandr
# spam (that causes amdgpu clock recovery failed → stuck until physical unplug).
# NEVER xrandr --off. NEVER fb blank=1.
#
# Installs:
#   - DPMS off + logind ignore idle
#   - stay-on loop (safe)
#   - soft Bravia heal (Monitor Off → soft retrain; optional rare HPD)
# NEVER enable the old 10Hz ELD/udev HPD guard (clock-recovery brick).
# Run as root.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo root only >&2; exit 1; }

USER_NAME="${1:-psxita}"
HOME_DIR="$(getent passwd "$USER_NAME" | cut -d: -f6)"
[[ -n "$HOME_DIR" ]] || HOME_DIR=/home/psxita
HDD=/ps4hdd/system/boot

mkdir -p /etc/systemd/logind.conf.d /etc/systemd/sleep.conf.d /etc/sysctl.d \
  /usr/local/sbin /etc/systemd/system /etc/udev/rules.d /var/lib/ps4-linux-pro "$HDD"

cat >/etc/systemd/logind.conf.d/ps4-display-stay-on.conf <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
HandlePowerKey=poweroff
HandleSuspendKey=ignore
HandleHibernateKey=ignore
IdleAction=ignore
IdleActionSec=0
EOF

cat >/etc/systemd/sleep.conf.d/ps4-no-sleep.conf <<'EOF'
[Sleep]
AllowSuspend=no
AllowHibernation=no
AllowSuspendThenHibernate=no
AllowHybridSleep=no
EOF

systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target 2>/dev/null || true
echo 'kernel.consoleblank = 0' >/etc/sysctl.d/99-ps4-consoleblank.conf
sysctl -w kernel.consoleblank=0 2>/dev/null || true

# --- soft stay-on (loop-safe; never re-enable DPMS) ---
cat >/usr/local/sbin/ps4-display-stay-on.sh <<'EOF'
#!/bin/bash
# Keep HDMI painted. Prefer XAUTHORITY from the desktop user.
export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /home/psxita/.Xauthority /root/.Xauthority; do
    [[ -f "$a" ]] && export XAUTHORITY="$a" && break
  done
  if [[ -z "${XAUTHORITY:-}" ]]; then
    auth="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
    [[ -n "$auth" ]] && export XAUTHORITY="$auth"
  fi
fi
LOOP=0
[[ "${1:-}" == "--loop" ]] && LOOP=1

stay_once() {
  command -v xset >/dev/null 2>&1 || return 0
  xset s off 2>/dev/null || true
  xset s noblank 2>/dev/null || true
  # Disable DPMS entirely — do NOT run "xset dpms 0 0 0" (that re-enables it)
  xset -dpms 2>/dev/null || true
  xset dpms force on 2>/dev/null || true
  for b in /sys/class/graphics/fb*/blank; do
    [[ -e "$b" ]] || continue
    [[ "$(cat "$b" 2>/dev/null)" == "0" ]] || echo 0 >"$b" 2>/dev/null || true
  done
}

if [[ "$LOOP" -eq 1 ]]; then
  # Single instance only (jwm/desktop-pre used to spawn many copies)
  exec 9>/run/ps4-display-stay-on.lock
  if ! flock -n 9; then
    echo "ps4-display-stay-on: another --loop holds the lock; exiting" >&2
    exit 0
  fi
  echo $$ >/run/ps4-display-stay-on.pid
  while true; do
    stay_once
    sleep 8
  done
else
  stay_once
fi
EOF
chmod 755 /usr/local/sbin/ps4-display-stay-on.sh

# --- soft modeset (NEVER xrandr --off; NEVER fb blank=1) ---
cat >/usr/local/sbin/ps4-hdmi-unblank.sh <<'EOF'
#!/bin/bash
# Soft TMDS retrain. For Bravia Sync use ps4-hdmi-hpd-cycle.sh (debugfs force).
# NEVER xrandr --off (bricks link / 320x200). NEVER fb blank=1.
set -u
export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done
if [[ -z "${XAUTHORITY:-}" ]]; then
  auth="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
  [[ -n "$auth" ]] && export XAUTHORITY="$auth"
fi

command -v chvt >/dev/null && chvt 1 2>/dev/null || true
for b in /sys/class/graphics/fb*/blank; do
  [[ -e "$b" ]] || continue
  echo 0 >"$b" 2>/dev/null || true
done
/usr/local/sbin/ps4-display-stay-on.sh || true

if command -v xrandr >/dev/null 2>&1; then
  mapfile -t outs < <(xrandr 2>/dev/null | awk '/ connected/{print $1}')
  for out in "${outs[@]:-}"; do
    [[ -n "$out" ]] || continue
    # Skip modeset if already at 1920x1080 active (prevents HDMI flicker/resolution switch)
    if ! xrandr 2>/dev/null | awk -v o="$out" '$1==o{f=1;next} f && /^[^ ]/{exit} f && /1920x1080/ && /\*/{ok=1;exit} END{exit !ok}'; then
      xrandr --output "$out" --auto --mode 1920x1080 --rate 60 --primary 2>/dev/null \
        || xrandr --output "$out" --auto --primary 2>/dev/null \
        || true
    fi
    xrandr --output "$out" --set audio on 2>/dev/null || true
  done
  if ! xrandr 2>/dev/null | grep -qE '\*.*1080|\*'; then
    xrandr --auto 2>/dev/null || true
  fi
  xset -dpms 2>/dev/null || true
  xset s off 2>/dev/null || true
  xset dpms force on 2>/dev/null || true
fi
logger -t ps4-hdmi-unblank "soft retrain"
echo "OK — HDMI soft retrain"
EOF
chmod 755 /usr/local/sbin/ps4-hdmi-unblank.sh

# --- software HDMI unplug/replug via amdgpu debugfs (real HPD edge) ---
cat >/usr/local/sbin/ps4-hdmi-hpd-cycle.sh <<'EOF'
#!/bin/bash
# Simulate cable unplug/replug for Bravia Sync.
# Baikal neocine has NO CEC module — TV input switch often leaves DRM
# status=connected + ELD monitor_present=1 while the panel shows no signal.
# A ~2.5s force-off matches a physical yank better than a 1s blip.
# NEVER leave force=off. unspecified needs echo -n (newline → EINVAL).
# Env: PS4_HPD_OFF_SEC (default 2.5), PS4_HPD_MIN_GAP (default 12).
set -u
FORCE=
for c in /sys/kernel/debug/dri/0/HDMI-A-1/force /sys/kernel/debug/dri/*/HDMI-A-1/force; do
  [[ -e "$c" ]] || continue
  FORCE=$c
  break
done
if [[ -z "$FORCE" ]]; then
  logger -t ps4-hdmi-hpd "no debugfs force — soft only"
  /usr/local/sbin/ps4-hdmi-unblank.sh || true
  exit 0
fi

OFF_SEC="${PS4_HPD_OFF_SEC:-2.5}"
MIN_GAP="${PS4_HPD_MIN_GAP:-12}"

exec 9>/run/ps4-hdmi-hpd.lock
flock -n 9 || { echo "hpd busy"; exit 0; }
mkdir -p /var/lib/ps4-linux-pro
now=$(date +%s)
last=$(cat /var/lib/ps4-linux-pro/hdmi-last-hpd 2>/dev/null || echo 0)
if [[ $((now - last)) -lt "$MIN_GAP" ]]; then
  echo "hpd rate-limited"
  exit 0
fi
echo "$now" >/var/lib/ps4-linux-pro/hdmi-last-hpd

logger -t ps4-hdmi-hpd "force off ${OFF_SEC}s → unspecified (Bravia Sync)"
echo off >"$FORCE" 2>/dev/null || true
# bash sleep accepts decimals
sleep "$OFF_SEC" 2>/dev/null || sleep 3
echo -n unspecified >"$FORCE" 2>/dev/null || echo on >"$FORCE" 2>/dev/null || true
sleep 1.0
st=$(cat /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null || true)
if [[ "$st" != "connected" ]]; then
  echo on >"$FORCE" 2>/dev/null || true
  sleep 0.5
fi

export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done
/usr/local/sbin/ps4-hdmi-unblank.sh || true
# Second soft modeset after TV PLL settles
sleep 0.8
/usr/local/sbin/ps4-hdmi-unblank.sh || true
echo "OK — HDMI HPD cycle (${OFF_SEC}s)"
EOF
chmod 755 /usr/local/sbin/ps4-hdmi-hpd-cycle.sh

# --- continuous Bravia Sync guard ---
cat >/usr/local/sbin/ps4-hdmi-guard.sh <<'EOF'
#!/bin/bash
# Bravia Sync = HDMI-CEC on the TV. Baikal Linux has no /dev/cec and ELD
# monitor_present often STAYS 1 across input switches — so ELD-only watch misses
# the return. We:
#   1) poll DRM status/enabled/dpms + ELD + xrandr link-status at 10 Hz
#   2) on ANY edge → settle → strong HPD cycle (software cable yank)
#   3) udev DRM change → strong HPD
#   4) never xrandr --off; never modeset storm during clock-recovery cooldown
set -u
mkdir -p /var/lib/ps4-linux-pro /run
echo $$ >/run/ps4-hdmi-guard.pid

export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done

snap() {
  local eld=0 st=u en=u dp=u ls=u
  if grep -q '^monitor_present[[:space:]]*1' /proc/asound/card0/eld#0.0 2>/dev/null; then
    eld=1
  fi
  st=$(cat /sys/class/drm/card0-HDMI-A-1/status 2>/dev/null || echo u)
  en=$(cat /sys/class/drm/card0-HDMI-A-1/enabled 2>/dev/null || echo u)
  dp=$(cat /sys/class/drm/card0-HDMI-A-1/dpms 2>/dev/null || echo u)
  if command -v xrandr >/dev/null 2>&1 && pgrep -x Xorg >/dev/null 2>&1; then
    ls=$(xrandr --verbose 2>/dev/null | awk '/link-status:/{print $2; exit}')
    [[ -n "$ls" ]] || ls=u
  fi
  echo "${eld}:${st}:${en}:${dp}:${ls}"
}

clock_recovery_recent() {
  local t now
  t=$(cat /var/lib/ps4-linux-pro/hdmi-clock-fail-ts 2>/dev/null || echo 0)
  now=$(date +%s)
  [[ $((now - t)) -lt 40 ]]
}

mark_clock_fail_if_any() {
  local c pc
  c=$(dmesg 2>/dev/null | grep -c 'clock recovery failed' || echo 0)
  pc=$(cat /var/lib/ps4-linux-pro/hdmi-clock-fail-count 2>/dev/null || echo 0)
  if [[ "$c" =~ ^[0-9]+$ && "$pc" =~ ^[0-9]+$ && "$c" -gt "$pc" ]]; then
    date +%s >/var/lib/ps4-linux-pro/hdmi-clock-fail-ts
    echo "$c" >/var/lib/ps4-linux-pro/hdmi-clock-fail-count
    logger -t ps4-hdmi-guard "clock recovery failed — cooldown"
  fi
}

recover() {
  local why=$1
  logger -t ps4-hdmi-guard "recover ($why)"
  if clock_recovery_recent; then
    /usr/local/sbin/ps4-hdmi-unblank.sh >/dev/null 2>&1 || true
    return 0
  fi
  /usr/local/sbin/ps4-hdmi-hpd-cycle.sh >/dev/null 2>&1 || true
}

PREV=$(snap)
logger -t ps4-hdmi-guard "start snap=$PREV (Bravia: CEC-less Baikal, edge+udev HPD)"

# udev → strong HPD (Bravia often fires a short DRM change on input return)
(
  udevadm monitor --udev --subsystem-match=drm 2>/dev/null | while read -r line; do
    case "$line" in
      *change*|*DRM*|*drm*) ;;
      *) continue ;;
    esac
    # debounce bursts
    sleep 0.8
    recover "udev-drm"
  done
) &
UDEV_PID=$!
trap 'kill $UDEV_PID 2>/dev/null || true' EXIT

# Also arm a "Bravia return" fallback: if something touches this flag, HPD once
# (Ctrl+Alt+H and hotplug service already call hpd-cycle directly)
while true; do
  mark_clock_fail_if_any
  CUR=$(snap)
  x_up=0
  pgrep -x Xorg >/dev/null 2>&1 && x_up=1

  if [[ "$x_up" -eq 1 ]]; then
    /usr/local/sbin/ps4-display-stay-on.sh >/dev/null 2>&1 || true
  fi

  if [[ "$CUR" != "$PREV" ]]; then
    logger -t ps4-hdmi-guard "edge $PREV → $CUR"
    # Ignore chatter during our own HPD (force off makes status=disconnected)
    if [[ -f /run/ps4-hdmi-hpd.lock ]] && ! flock -n /run/ps4-hdmi-hpd.lock true 2>/dev/null; then
      :
    else
      # status went disconnected → connected: classic return
      # OR enabled/dpms/link-status flipped while ELD stayed 1 (Bravia Sync)
      sleep 0.4
      recover "snap-edge"
    fi
  fi

  if [[ "$x_up" -eq 1 ]]; then
    if xset q 2>/dev/null | grep -q 'Monitor is Off'; then
      /usr/local/sbin/ps4-hdmi-unblank.sh >/dev/null 2>&1 || true
    fi
  fi

  # Post clock-recovery: one delayed strong heal
  ts=$(cat /var/lib/ps4-linux-pro/hdmi-clock-fail-ts 2>/dev/null || echo 0)
  now=$(date +%s)
  healed=$(cat /var/lib/ps4-linux-pro/hdmi-clock-healed-for 2>/dev/null || echo 0)
  if [[ "$ts" -gt 0 && $((now - ts)) -ge 25 && $((now - ts)) -lt 120 && "$healed" != "$ts" ]]; then
    logger -t ps4-hdmi-guard "post clock-recovery heal"
    PS4_HPD_MIN_GAP=5 /usr/local/sbin/ps4-hdmi-hpd-cycle.sh >/dev/null 2>&1 || true
    echo "$ts" >/var/lib/ps4-linux-pro/hdmi-clock-healed-for
  fi

  PREV=$CUR
  sleep 0.1
done
EOF
chmod 755 /usr/local/sbin/ps4-hdmi-guard.sh

# Keep oneshot watchdog as thin fallback (no proactive spam)
cat >/usr/local/sbin/ps4-display-watchdog.sh <<'EOF'
#!/bin/bash
# Fallback tick: DPMS stay-on + babysit soft Bravia heal.
# NEVER start ps4-hdmi-guard (masked — HPD feedback bricks amdgpu).
set -u
export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done
pgrep -x Xorg >/dev/null 2>&1 || exit 0
/usr/local/sbin/ps4-display-stay-on.sh >/dev/null 2>&1 || true
# Ensure old guard stays dead
systemctl stop ps4-hdmi-guard.service 2>/dev/null || true
if ! systemctl is-active --quiet ps4-hdmi-bravia-heal.service 2>/dev/null; then
  systemctl start ps4-hdmi-bravia-heal.service 2>/dev/null || true
fi
EOF
chmod 755 /usr/local/sbin/ps4-display-watchdog.sh

# --- SAFE Bravia heal (replaces looping HPD guard) ---
cat >/usr/local/sbin/ps4-hdmi-bravia-heal.sh <<'EOF'
#!/bin/bash
# Soft-first heal for Bravia Sync / TV input return / game GPU wedge.
# Baikal has no CEC; ELD often stays 1. We only react to "picture really dead":
#   xset Monitor Off  OR  xrandr link-status Bad
# Soft unblank first; if still bad → proven 720p↔1080p mode bounce (NOT HPD).
# NEVER ask for a physical HDMI unplug. Env: PS4_BRAVIA_BOUNCE_GAP=45 (default)
set -u
mkdir -p /var/lib/ps4-linux-pro /run
echo $$ >/run/ps4-hdmi-bravia-heal.pid
BOUNCE_GAP="${PS4_BRAVIA_BOUNCE_GAP:-45}"
BAD_NEED=3
bad=0

export DISPLAY="${DISPLAY:-:0}"
if [[ -n "${XAUTHORITY:-}" && ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -s "$a" ]] && export XAUTHORITY="$a" && break
done
[[ -n "${XAUTHORITY:-}" && -s "${XAUTHORITY}" ]] || unset XAUTHORITY

picture_bad() {
  # Never trigger unblank or 720p↔1080p mode bounce before desktop is up
  [[ -f /run/ps4-boot-success ]] || return 1
  pgrep -x Xorg >/dev/null 2>&1 || return 1
  pgrep -x jwm >/dev/null 2>&1 || return 1
  if timeout 3 xset q 2>/dev/null | grep -q 'Monitor is Off'; then
    return 0
  fi
  local ls
  ls=$(timeout 5 xrandr --verbose 2>/dev/null | awk '/link-status:/{print $2; exit}')
  [[ "$ls" == "Bad" ]] && return 0
  return 1
}

last_bounce=0
logger -t ps4-hdmi-bravia "start soft-first heal (mode-bounce gap=${BOUNCE_GAP}s; HPD disabled)"

while true; do
  /usr/local/sbin/ps4-display-stay-on.sh >/dev/null 2>&1 || true

  if picture_bad; then
    bad=$((bad + 1))
  else
    bad=0
  fi

  if [[ "$bad" -ge "$BAD_NEED" ]]; then
    logger -t ps4-hdmi-bravia "picture bad ×${bad} — soft unblank"
    /usr/local/sbin/ps4-hdmi-unblank.sh >/dev/null 2>&1 || true
    sleep 3
    if picture_bad; then
      now=$(date +%s)
      if [[ $((now - last_bounce)) -ge "$BOUNCE_GAP" ]]; then
        logger -t ps4-hdmi-bravia "soft failed — 720p↔1080p mode bounce"
        PS4_BOUNCE_FORCE=1 /usr/local/sbin/ps4-hdmi-mode-bounce.sh >/dev/null 2>&1 || true
        last_bounce=$now
        echo "$now" >/var/lib/ps4-linux-pro/hdmi-last-bravia-bounce
      fi
    fi
    bad=0
    sleep 5
  fi
  sleep 2
done
EOF
chmod 755 /usr/local/sbin/ps4-hdmi-bravia-heal.sh

# Single stay-on loop via systemd (replaces multi jwm copies)
# NEVER-AGAIN 2026-12-18: After=graphical.target + WantedBy=multi-user.target
# creates an ordering cycle (graphical is after multi-user) → jobs deleted.
cat >/etc/systemd/system/ps4-display-stay-on.service <<'EOF'
[Unit]
Description=PS4 Linux HDMI stay-on loop (DPMS off)
After=ps4-desktop-prep.service multi-user.target
ConditionPathExists=/usr/local/sbin/ps4-display-stay-on.sh

[Service]
Type=simple
ExecStart=/usr/local/sbin/ps4-display-stay-on.sh --loop
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
chmod 644 /etc/systemd/system/ps4-display-stay-on.service

cat >/etc/systemd/system/ps4-hdmi-guard.service <<'EOF'
[Unit]
Description=PS4 HDMI Bravia Sync guard (ELD + HPD cycle) — DO NOT ENABLE
After=ps4-desktop-prep.service sound.target
ConditionPathExists=/usr/local/sbin/ps4-hdmi-guard.sh

[Service]
Type=simple
# flock so Restart/watchdog cannot stack multiple guards
ExecStart=/usr/bin/flock -n /run/ps4-hdmi-guard.lock /usr/local/sbin/ps4-hdmi-guard.sh
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
chmod 644 /etc/systemd/system/ps4-hdmi-guard.service

cat >/etc/systemd/system/ps4-hdmi-bravia-heal.service <<'EOF'
[Unit]
Description=PS4 HDMI Bravia soft-first heal (rare HPD)
# NEVER-AGAIN 2026-12-22: display-stay-on is After=multi-user.target, so without the explicit
# multi-user.target here systemd saw an ordering cycle at boot and dropped this job (error on TV).
After=ps4-desktop-prep.service multi-user.target ps4-display-stay-on.service
ConditionPathExists=/usr/local/sbin/ps4-hdmi-bravia-heal.sh

[Service]
Type=simple
ExecStart=/usr/bin/flock -n /run/ps4-hdmi-bravia-heal.lock /usr/local/sbin/ps4-hdmi-bravia-heal.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
chmod 644 /etc/systemd/system/ps4-hdmi-bravia-heal.service

cat >/etc/systemd/system/ps4-display-watchdog.service <<'EOF'
[Unit]
Description=PS4 Linux HDMI stay-on tick + guard babysit
After=ps4-desktop-prep.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-display-watchdog.sh
EOF
chmod 644 /etc/systemd/system/ps4-display-watchdog.service

cat >/etc/systemd/system/ps4-display-watchdog.timer <<'EOF'
[Unit]
Description=Every 15s PS4 HDMI guard babysit

[Timer]
OnBootSec=15
OnUnitActiveSec=15
AccuracySec=3

[Install]
WantedBy=timers.target
EOF

cat >/etc/udev/rules.d/99-ps4-hdmi-hotplug.rules <<'EOF'
# DRM change — deferred soft retrain (guard also listens live)
ACTION=="change", SUBSYSTEM=="drm", RUN+="/bin/systemctl start ps4-hdmi-hotplug.service"
EOF

cat >/etc/systemd/system/ps4-hdmi-hotplug.service <<'EOF'
[Unit]
Description=PS4 HDMI hotplug soft retrain
DefaultDependencies=no

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 1
# Prefer HPD cycle when sink present; script rate-limits
ExecStart=/usr/local/sbin/ps4-hdmi-unblank.sh
EOF

cat >/usr/local/sbin/ps4-cec-ignore.sh <<'EOF'
#!/bin/bash
command -v cec-ctl >/dev/null 2>&1 || exit 0
for dev in /dev/cec0 /dev/cec1; do
  [[ -e "$dev" ]] || continue
  cec-ctl -d "$dev" --playback 2>/dev/null || true
  cec-ctl -d "$dev" --phys-addr=0.0.0.0 2>/dev/null || true
done
exit 0
EOF
chmod 755 /usr/local/sbin/ps4-cec-ignore.sh

# Kill duplicate ad-hoc loops, then run one via systemd
pkill -f 'ps4-display-stay-on.sh --loop' 2>/dev/null || true
pkill -f 'ps4-hdmi-guard.sh' 2>/dev/null || true
sleep 1

# Leave connector on real detect (echo -n required)
for f in /sys/kernel/debug/dri/*/HDMI-A-1/force; do
  [[ -e "$f" ]] || continue
  echo -n unspecified >"$f" 2>/dev/null || true
done

systemctl daemon-reload
systemctl enable --now ps4-display-stay-on.service 2>/dev/null || true
# NEVER auto-enable old ps4-hdmi-guard: 10Hz ELD/udev HPD feedback-loops and
# bricks amdgpu (clock recovery failed) until physical HDMI unplug.
systemctl stop ps4-hdmi-guard.service 2>/dev/null || true
systemctl disable ps4-hdmi-guard.service 2>/dev/null || true
systemctl mask ps4-hdmi-guard.service 2>/dev/null || true
systemctl mask ps4-hdmi-hotplug.service 2>/dev/null || true
# Soft-first Bravia heal (rare HPD only when picture stays dead)
systemctl enable --now ps4-hdmi-bravia-heal.service 2>/dev/null || true
systemctl enable --now ps4-display-watchdog.timer 2>/dev/null || true
udevadm control --reload 2>/dev/null || true
/usr/local/sbin/ps4-cec-ignore.sh || true

# JWM: cec-ignore + Ctrl+Alt+H = HPD cycle (emergency)
for jwm in "$HOME_DIR"/.jwmrc "$HOME_DIR"/.jwmrc-*; do
  [[ -f "$jwm" ]] || continue
  sed -i '/ps4-display-stay-on\.sh/d' "$jwm" 2>/dev/null || true
  if grep -q '<StartupCommand>' "$jwm" 2>/dev/null && ! grep -q ps4-cec-ignore "$jwm" 2>/dev/null; then
    sed -i '/<StartupCommand>/a\       /usr/local/sbin/ps4-cec-ignore.sh \&amp;' "$jwm" 2>/dev/null || true
  fi
  if ! grep -q 'ps4-hdmi-hpd-cycle' "$jwm" 2>/dev/null; then
    if grep -q '</JWM>' "$jwm" 2>/dev/null; then
      sed -i 's|</JWM>|    <Key mask="CA" key="h">exec:/usr/local/sbin/ps4-hdmi-hpd-cycle.sh</Key>\n</JWM>|' "$jwm" 2>/dev/null || true
    fi
  fi
done
chown "$USER_NAME:$USER_NAME" "$HOME_DIR"/.jwmrc* 2>/dev/null || true

# HDMI wake bounce: the TV input switch (PS5 → PS4) is invisible to Linux (no HPD, link stays Good), but
# the TV shows "signal not supported" until a 720p→1080p retrain. ps4-hdmi-wake-bounce.py retrains on the
# first input after PS4_WAKE_IDLE s idle, on PS button held 1 s, and on Space+Enter. Reads evdev, no grab.
# Replaces the older xinput Space+Enter listener.
SRC="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$SRC/ps4-hdmi-mode-bounce.sh" && -f "$SRC/ps4-hdmi-wake-bounce.py" ]]; then
  install -m755 "$SRC/ps4-hdmi-mode-bounce.sh" /usr/local/sbin/ps4-hdmi-mode-bounce.sh
  install -m755 "$SRC/ps4-hdmi-wake-bounce.py" /usr/local/sbin/ps4-hdmi-wake-bounce.py
  install -m644 "$SRC/ps4-hdmi-wake-bounce.service" /etc/systemd/system/ps4-hdmi-wake-bounce.service
  sed -i "s/^Environment=PS4_WAKE_USER=.*/Environment=PS4_WAKE_USER=$USER_NAME/" /etc/systemd/system/ps4-hdmi-wake-bounce.service
  systemctl disable --now ps4-hdmi-space-enter.service 2>/dev/null || true
  rm -f /etc/systemd/system/ps4-hdmi-space-enter.service
  systemctl daemon-reload
  systemctl enable --now ps4-hdmi-wake-bounce.service 2>/dev/null || true
fi

# Persist installer + helpers on HDD for next Boot
cp -f "$0" "$HDD/display-stay-on-ps4.sh" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-display-stay-on.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-hdmi-unblank.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-hdmi-hpd-cycle.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-hdmi-guard.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-hdmi-bravia-heal.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-display-watchdog.sh "$HDD/" 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/display-stay-on-ps4.sh 2>/dev/null || true

# Soft recover if X is already up
if pgrep -x Xorg >/dev/null 2>&1 || pgrep -x X >/dev/null 2>&1; then
  /usr/local/sbin/ps4-hdmi-unblank.sh || true
fi

cat <<'EOF'
OK — HDMI stay-on + soft-first Bravia heal.
  - DPMS stay-on loop always on
  - Old 10Hz HPD guard stays MASKED (bricks link)
  - New heal: Monitor Off/Bad → soft unblank → one HPD every ≥90s if still dead
  - Right now if no signal: unplug HDMI ~5s (or Ctrl+Alt+H once picture returns)
  - Space+Enter (both keys, either order): one 720p then 1080p bounce
  Manual: sudo ps4-hdmi-hpd-cycle.sh
EOF

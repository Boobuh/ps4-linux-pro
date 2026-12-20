#!/usr/bin/env bash
# Tray mode (2026-12-17):
#   Most icons = JWM <TrayButton> shortcuts (instant).
#   Language = ps4-kb-tray StatusIcon in <Dock/> (live EN/UA, no jwm -reload on toggle).
#   This script: kill leftover non-language Dock applets, clear foreign plugs,
#   ensure shortcut block + kb-tray running. Never starts pasystray/blueman/etc.
#
# Modes: once | watch | status
set -eu

U=psxita
uid=$(id -u "$U" 2>/dev/null || echo 1000)
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$uid/bus}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /home/psxita/.Xauthority /tmp/serverauth.*; do
    [[ -e $a ]] && export XAUTHORITY=$a && break
  done
fi

# NEVER-AGAIN 2026-12-18: Refresh UI runs as $U and called order-lock once.
# Bare runuser fails ("may not be used by non-root") → ensure_kb_tray / ensure_tray_clock
# no-ops → language + datetime gone after every Refresh. Passthrough when already user.
if [[ "$(id -u)" -ne 0 ]]; then
  runuser() {
    while [[ $# -gt 0 ]]; do
      case "$1" in
        -u) shift 2 ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    "$@"
  }
fi

MODE="${1:-once}"
ONCE_LOCK=/run/user/$uid/ps4-tray-order-once.lock
WATCH_LOCK=/run/user/$uid/ps4-tray-order-watch.lock
mkdir -p "/run/user/$uid"
log() { echo "tray: $*" >&2; }

# Kill Dock StatusIcon processes — EXCEPT language (ps4-kb-tray).
# NEVER kill blueman-applet — needed for org.blueman.Applet DBus (manager).
# blueman-tray is diverted to noop; still pkill strays if pacman restored it.
kill_legacy_applets() {
  local match
  for match in pasystray nm-applet blueman-tray; do
    pkill -u "$uid" -x "$match" 2>/dev/null || true
  done
  pkill -u "$uid" -f 'ps4-lan-tray-applet.py' 2>/dev/null || true
  pkill -u "$uid" -f 'ps4-wifi-tray-applet.py' 2>/dev/null || true
  pkill -u "$uid" -f 'ps4-lightshot-tray-applet.py' 2>/dev/null || true
  pkill -u "$uid" -f '/usr/bin/blueman-tray' 2>/dev/null || true
  pkill -u "$uid" -f '/usr/local/bin/blueman-tray' 2>/dev/null || true
  # Do NOT kill blueman-applet / ps4-kb-tray-applet.py
  rm -f /run/user/"$uid"/ps4-lan-tray*.lock \
        /run/user/"$uid"/ps4-wifi-tray*.lock \
        /run/user/"$uid"/ps4-lightshot-tray*.lock 2>/dev/null || true
}

# Destroy leftover XEmbed plugs — keep "Keyboard layout" (language StatusIcon)
clear_dock_plugs() {
  python3 - <<'PY' 2>/dev/null || true
import re, subprocess, sys
try:
    from Xlib import display
except ImportError:
    sys.exit(0)
try:
    out = subprocess.check_output(
        ["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL, timeout=3
    )
except Exception:
    sys.exit(0)
wids = []
for line in out.splitlines():
    m = re.search(
        r'^\s+(0x[0-9a-f]+)\s+"([^"]*)".*?(\d+)x(\d+)\+(\d+)\+(\d+)\s+\+(\d+)\+(\d+)',
        line,
    )
    if not m:
        continue
    wid = int(m.group(1), 16)
    w, h, absy = int(m.group(3)), int(m.group(4)), int(m.group(8))
    if not (20 <= w <= 64 and 20 <= h <= 64 and absy <= 60):
        continue
    low = line.lower()
    title = m.group(2).lower()
    if "jwm" in low and "tray" not in low:
        continue
    if title in ("desktop", "pcmanfm"):
        continue
    # Start-menu Easter egg overlay (48x48 at 0,0) is not a dock plug
    if "ps4-start-easter" in title:
        continue
    # Keep live language StatusIcon (title may be set_title or WM_CLASS)
    if (
        "keyboard" in title
        or "kb-tray" in title
        or "ps4-kb" in title
        or title in ("en", "ua")
    ):
        continue
    if "kb-tray" in low or "ps4-kb-tray" in low:
        continue
    wids.append(wid)
if not wids:
    # quiet when nothing to do (was spamming watch log every 8s)
    sys.exit(0)
d = display.Display()
n = 0
for wid in wids:
    try:
        d.create_resource_object("window", wid).destroy()
        n += 1
    except Exception:
        pass
if n:
    d.sync()
print(f"cleared {n} dock plug(s)", flush=True)
PY
}

ensure_shortcuts_jwmrc() {
  local py=/usr/local/sbin/ps4-tray-jwmrc-sot.py
  [[ -x $py ]] || return 0
  python3 "$py" /home/psxita/.jwmrc \
    /home/psxita/.jwmrc-en_US /home/psxita/.jwmrc-uk_UA \
    /home/psxita/.jwmrc-de_DE /home/psxita/.jwmrc-es_ES \
    /home/psxita/.jwmrc-fr_FR /home/psxita/.jwmrc-it_IT \
    >/dev/null 2>&1 || true
}

# StatusIcon must be embedded in JWM <Dock/>. A leftover applet after
# jwm -restart stays alive but drops out of the tray (EN/UA missing).
kb_tray_embedded() {
  command -v xdotool >/dev/null 2>&1 || return 1
  local id g
  for id in $(xdotool search --name 'Keyboard layout' 2>/dev/null); do
    g=$(xdotool getwindowgeometry "$id" 2>/dev/null) || continue
    # Embedded Dock plug is ~48×48 near y=0, not a 10×10 orphan.
    echo "$g" | grep -qE 'Geometry: 4[0-9]x4[0-9]|Geometry: 4[6-9]x4[6-9]|Geometry: 48x48' || continue
    echo "$g" | grep -qE 'Position: [0-9]+,0 |Position: [0-9]+,1 ' && return 0
    # Absolute geometry from xwininfo-style: +Y small
    echo "$g" | grep -qE '\+[0-9]+\+0$|\+[0-9]+\+1$' && return 0
  done
  return 1
}

# NEVER-AGAIN 2026-12-18: watch mode calls ensure_kb_tray every 8s. One xdotool
# miss (X slow under load, applet still embedding after JWM start, or
# XAUTHORITY stripped) used to pkill the live applet and relaunch it, so EN/UA
# never settled in <Dock/>. Restart only after KB_TRAY_MISS_MAX consecutive
# ANSWERED misses; an unqueryable X is "unknown" and never restarts.
KB_TRAY_MISS_MAX=6   # 6 watch ticks (~48s) of "alive but not in Dock"

# Wait for EN/UA StatusIcon in <Dock/> before exposing tray (boot / reload / splash).
wait_kb_tray_embedded() {
  local tries="${1:-20}" i state
  for ((i = 0; i < tries; i++)); do
    if kb_tray_embedded; then
      return 0
    fi
    state=$(kb_tray_dock_state)
    case "$state" in
      embedded) return 0 ;;
      missing)
        if ! pgrep -u "$uid" -f 'python.*ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
          ensure_kb_tray
        fi
        ;;
      unknown) ;;
    esac
    sleep 0.2
  done
  log "wait_kb_tray_embedded: timeout after $tries tries"
  return 1
}

# Prints: embedded | missing | unknown (X not queryable — never restart on this).
kb_tray_dock_state() {
  local xa="" out
  [[ -f /home/$U/.Xauthority ]] && xa="/home/$U/.Xauthority"
  out=$(timeout 8 runuser -u "$U" -- env DISPLAY=:0 ${xa:+XAUTHORITY=$xa} \
    HOME=/home/$U XDG_RUNTIME_DIR=/run/user/$uid \
    bash -c 'command -v xdotool >/dev/null || exit 75
xdotool get_desktop >/dev/null 2>&1 || exit 75
for id in $(xdotool search --name "Keyboard layout" 2>/dev/null); do
  xdotool getwindowgeometry "$id" 2>/dev/null
done' 2>/dev/null) || { echo unknown; return 0; }
  # Embedded Dock plug is 4x-by-4x px; a 10x10 orphan or no window → missing.
  if echo "$out" | grep -qE 'Geometry: 4[0-9]x4[0-9]'; then
    echo embedded
  else
    echo missing
  fi
  return 0
}

ensure_kb_tray() {
  local wrap=/usr/local/bin/ps4-kb-tray
  local py=/usr/local/bin/ps4-kb-tray-applet.py
  # Prefer wrapper; fall back to python -u applet if wrap missing.
  if [[ ! -x "$wrap" && ! -f "$py" ]]; then
    return 0
  fi
  if [[ -f "$py" ]] && [[ "$(wc -c <"$py" 2>/dev/null || echo 0)" -lt 500 ]]; then
    log "ensure_kb_tray: $py too small/corrupt — skip"
    return 0
  fi
  local miss_f="/run/user/$uid/ps4-kb-tray.miss" state n
  if pgrep -u "$uid" -f 'python.*ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    state=$(kb_tray_dock_state)
    case "$state" in
      embedded)
        rm -f "$miss_f" 2>/dev/null || true
        return 0
        ;;
      unknown)
        return 0
        ;;
    esac
    n=$(( $(cat "$miss_f" 2>/dev/null || echo 0) + 1 ))
    if (( n < KB_TRAY_MISS_MAX )); then
      echo "$n" >"$miss_f" 2>/dev/null || true
      return 0
    fi
    log "ensure_kb_tray: applet alive but not in Dock for $n checks — restart"
  else
    log "ensure_kb_tray: applet not running — starting"
  fi
  # Restart path: dead applet, or alive but invisible past the grace threshold.
  # NEVER-AGAIN: also kill stuck bash wrappers holding flock without python
  # (flock -n then exits 0 forever → language permanently missing).
  rm -f "$miss_f" 2>/dev/null || true
  pkill -u "$uid" -f 'ps4-kb-tray-applet.py' 2>/dev/null || true
  pkill -u "$uid" -f '/usr/local/bin/ps4-kb-tray$' 2>/dev/null || true
  pkill -u "$uid" -f 'bash /usr/local/bin/ps4-kb-tray' 2>/dev/null || true
  if command -v fuser >/dev/null 2>&1; then
    timeout 2 fuser -k /run/user/"$uid"/ps4-kb-tray.lock >/dev/null 2>&1 || true
  fi
  rm -f /run/user/"$uid"/ps4-kb-tray.lock 2>/dev/null || true
  sleep 0.3
  # setsid -f detaches from oneshot/watch cgroup; runuser stays sync (tests + PAM ok).
  # NEVER use nohup& inside runuser alone — parent exits and systemd KillMode=cgroup reaps tray.
  if [[ -x "$wrap" ]]; then
    runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 \
      HOME=/home/psxita XDG_RUNTIME_DIR=/run/user/$uid \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      bash -c 'setsid -f /usr/local/bin/ps4-kb-tray >>/tmp/ps4-kb-tray.log 2>&1' 9>&- || true
  else
    runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 \
      HOME=/home/psxita XDG_RUNTIME_DIR=/run/user/$uid \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      bash -c 'setsid -f /usr/bin/python3 -u /usr/local/bin/ps4-kb-tray-applet.py >>/tmp/ps4-kb-tray.log 2>&1' 9>&- || true
  fi
  sleep 0.5
}

# Isolated mid-tray clock (own window — must NOT be JWM <Clock>)
# NEVER-AGAIN: wrapper must stay a bash script; .py must be real Python (≥1KB).
# NEVER-AGAIN 2026-12-18: pgrep-only "OK" left a zombie with window IsUnmapped
# after reboot → datetime missing while golden heal thought clock was fine.
tray_clock_viewable() {
  # Returns 0 if a mapped ps4-tray-clock window ≥200px wide exists on :0
  runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 \
    python3 - <<'PY' 2>/dev/null
from Xlib import display, X
try:
    d = display.Display()
    for ch in d.screen().root.query_tree().children:
        try:
            name = ch.get_wm_name() or ""
        except Exception:
            continue
        if name != "ps4-tray-clock":
            continue
        a = ch.get_attributes()
        g = ch.get_geometry()
        if a.map_state == X.IsViewable and g.width >= 200 and g.height >= 24:
            raise SystemExit(0)
    raise SystemExit(1)
except SystemExit as e:
    raise
except Exception:
    raise SystemExit(1)
PY
}

ensure_tray_clock() {
  local py=/usr/local/bin/ps4-tray-clock.py
  local wrap=/usr/local/bin/ps4-tray-clock
  # Refuse to "start" a shell one-liner mistakenly installed as .py
  if [[ -f "$py" ]] && [[ "$(wc -c <"$py" 2>/dev/null || echo 0)" -lt 500 ]]; then
    log "ensure_tray_clock: $py too small/corrupt — skip"
    return 0
  fi
  [[ -f "$py" ]] || return 0
  [[ -x "$wrap" || -x "$py" ]] || return 0
  if pgrep -u "$uid" -f 'python.*ps4-tray-clock\.py' >/dev/null 2>&1; then
    if tray_clock_viewable; then
      return 0
    fi
    # JWM tray refresh can unmap the overlay for <1s — never kill on a single miss.
    sleep 0.5
    if tray_clock_viewable; then
      return 0
    fi
    log "ensure_tray_clock: process up but window unmapped — restart"
    pkill -u "$uid" -f 'python.*ps4-tray-clock\.py' 2>/dev/null || true
    rm -f "/run/user/$uid/ps4-tray-clock.lock" 2>/dev/null || true
    sleep 0.3
  fi
  # Redirect as $U — root>>user log trips set -e and skips start.
  # 9>&- : never inherit once/watch flock (python held lock forever → once busy)
  # Locale: datetime weekday/month from system language (not keyboard EN/UA).
  # setsid -f: survive caller exit (Refresh UI oneshot / PAM).
  runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 \
    HOME=/home/psxita XDG_RUNTIME_DIR=/run/user/$uid \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    bash -c 'setsid -f /usr/local/bin/ps4-tray-clock >>/tmp/ps4-tray-clock.log 2>&1' 9>&- || true
  sleep 0.5
  if ! tray_clock_viewable; then
    log "ensure_tray_clock: WARN still not viewable after start"
  fi
}

# Start mushroom → PS logo while root menu open (overlay; survives empty Xauthority)
ensure_start_easter_icon() {
  local dst="/home/psxita/.icons/jwm/psxita-tray-start-active.png"
  [[ -s "$dst" ]] && return 0
  local src
  for src in     /usr/local/share/ps4/psxita-tray-start-active.png     /usr/local/share/icons/psxita-tray-start-active.png     /usr/local/share/ps4/tray-icons/psxita-tray-start-active.png     /ps4hdd/system/boot/psxita-tray-start-active.png; do
    if [[ -s "$src" ]]; then
      mkdir -p /home/psxita/.icons/jwm
      install -m644 -o "$U" -g "$U" "$src" "$dst" 2>/dev/null         || cp -f "$src" "$dst"
      chown "$U:$U" "$dst" 2>/dev/null || true
      return 0
    fi
  done
  return 0
}

ensure_start_easter() {
  [[ -f /usr/local/bin/ps4-start-easter-egg.py ]] || return 0
  ensure_start_easter_icon
  # C build (comm is truncated to 15 chars) or the Python fallback
  if pgrep -u "$uid" -x ps4-start-easte >/dev/null 2>&1 ||
    pgrep -u "$uid" -f 'python.*ps4-start-easter-egg\.py' >/dev/null 2>&1; then
    return 0
  fi
  # Redirect must run as $U — root>>psxita-owned log trips set -e and skips start.
  # 9>&- : never inherit once/watch flock (python held lock forever → once busy)
  runuser -u "$U" -- env -u XAUTHORITY DISPLAY=:0 \
    HOME=/home/psxita XDG_RUNTIME_DIR=/run/user/$uid \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    bash -c 'nohup /usr/local/bin/ps4-start-easter-egg >>/tmp/ps4-start-easter.log 2>&1 &' 9>&-
  sleep 0.5
}

jwm_reload() {
  # NEVER-AGAIN: reload flashes whole tray → user sees only overlay clock, then
  # distorted Dock icons. Prefer skip; restart only if jwm dies.
  pgrep -u "$uid" -x jwm >/dev/null 2>&1 || return 0
  if jwm -reload >/dev/null 2>&1; then
    return 0
  fi
  jwm -restart >/dev/null 2>&1 || true
  sleep 0.5
  pgrep -u "$uid" -x jwm >/dev/null 2>&1 || true
}

jwmrc_hash() {
  md5sum /home/psxita/.jwmrc 2>/dev/null | awk '{print $1}'
}

shortcuts_ok() {
  grep -q 'PS4-TRAY-SHORTCUTS-BEGIN' /home/psxita/.jwmrc 2>/dev/null \
    && grep -q 'ps4-tray-shortcut.sh' /home/psxita/.jwmrc 2>/dev/null
}

if [[ "$MODE" == "language-wait" ]]; then
  tries="${2:-25}"
  ensure_kb_tray
  if wait_kb_tray_embedded "$tries"; then
    echo "language=kb-tray-embedded"
    exit 0
  fi
  kb_tray_embedded && exit 0
  if pgrep -u "$uid" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1; then
    echo "language=kb-tray-ORPHAN"
    exit 1
  fi
  echo "language=kb-tray-MISSING"
  exit 1
fi

if [[ "$MODE" == "status" ]]; then
  echo "mode=shortcuts+lang-applet"
  if shortcuts_ok; then
    echo "jwmrc=shortcuts_ok"
    grep -E 'TrayButton icon=.*ps4-tray-shortcut' /home/psxita/.jwmrc 2>/dev/null \
      | sed 's/.*popup="\([^"]*\)".*/\1/' | tr '\n' ' '
    echo
  else
    echo "jwmrc=MISSING_SHORTCUTS"
  fi
  if kb_tray_embedded; then
    echo "language=kb-tray-embedded"
  elif pgrep -u "$uid" -f 'ps4-kb-tray-applet.py' >/dev/null 2>&1; then
    echo "language=kb-tray-ORPHAN"
  else
    echo "language=kb-tray-MISSING"
  fi
  exit 0
fi

if [[ "$MODE" == "watch" ]]; then
  # Off switch (2026-12-20): the 8 s watch loop forks python3+Xlib and xwininfo each pass.
  # `touch /etc/ps4-no-order-lock-watch` disables it; `once` at JWM start still runs.
  [[ -e /etc/ps4-no-order-lock-watch ]] && exit 0
  exec 9>"$WATCH_LOCK"
  flock -n 9 || exit 0
  while pgrep -u "$uid" -x jwm >/dev/null 2>&1; do
    pgrep -u "$uid" -x pasystray >/dev/null 2>&1 && kill_legacy_applets
    pgrep -u "$uid" -x nm-applet >/dev/null 2>&1 && kill_legacy_applets
    clear_dock_plugs || true
    ensure_kb_tray
    ensure_tray_clock
    ensure_start_easter
    if ! shortcuts_ok; then
      log "watch: restore shortcuts in jwmrc"
      ensure_shortcuts_jwmrc
      jwm_reload
      ensure_kb_tray
      ensure_tray_clock
      ensure_start_easter
    fi
    sleep 8
  done
  exit 0
fi

# once
exec 9>"$ONCE_LOCK"
flock -n 9 || { log "once: lock busy"; exit 0; }
# CLOEXEC in *this* shell (python -c only fixed the child — egg/clock inherited fd 9).
python3 -c 'import fcntl,os; fcntl.fcntl(9, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null || true
# Belt-and-suspenders: children also started with 9>&- in ensure_* below.

for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -u "$uid" -x jwm >/dev/null 2>&1 && break
  sleep 0.3
done

# Root-only durable divert/noop (safe no-op if not root)
if [[ "$(id -u)" -eq 0 ]] && [[ -x /usr/local/sbin/ps4-tray-dock-forbid.sh ]]; then
  /usr/local/sbin/ps4-tray-dock-forbid.sh >/dev/null 2>&1 || true
fi

# Language must be in <Dock/> before any jwm -reload reprerenders shortcuts-only tray.
ensure_kb_tray
wait_kb_tray_embedded 15 || true

_before=$(jwmrc_hash)
ensure_shortcuts_jwmrc
_after=$(jwmrc_hash)
kill_legacy_applets
clear_dock_plugs || true
# Only reload when .jwmrc actually changed — otherwise leave tray alone
# (reload = brief empty bar + clock-only frame + Dock icon scramble).
if [[ -n "$_before" && "$_before" != "$_after" ]]; then
  log "once: jwmrc changed — reload tray once"
  ensure_kb_tray
  jwm_reload
  kill_legacy_applets
  clear_dock_plugs || true
  ensure_kb_tray
  wait_kb_tray_embedded 25 || log "once: WARN language not embedded after reload"
else
  log "once: jwmrc unchanged — skip reload (keep tray stable)"
fi
ensure_kb_tray
wait_kb_tray_embedded 10 || true
ensure_tray_clock
ensure_start_easter

if ! pgrep -u "$uid" -f 'ps4-tray-order-lock.sh watch' >/dev/null 2>&1; then
  # Log as $U — root>>psxita log → Permission denied under set -e paths.
  runuser -u "$U" -- bash -c 'nohup /usr/local/sbin/ps4-tray-order-lock.sh watch >>/tmp/ps4-tray-order-watch.log 2>&1 &' 9>&- \
    || nohup /usr/local/sbin/ps4-tray-order-lock.sh watch >>/tmp/ps4-tray-order-watch.log 2>&1 9>&- &
fi

if shortcuts_ok; then
  log "once: OK shortcuts + language StatusIcon + overlay clock + start easter"
  date +%s >"/run/user/$uid/ps4-tray-order-ok.ts" 2>/dev/null || true
  exec 9>&-
  exit 0
fi
log "once: shortcuts missing after patch"
exec 9>&-
exit 1

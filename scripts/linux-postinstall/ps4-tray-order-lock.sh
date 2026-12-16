#!/usr/bin/env bash
# Tray single source of truth — start + stable order for locked icons.
#
# Policy (see ps4-tray.conf):
#   RIGHT → LEFT: sound, bluetooth, lan, wifi, lightshot, language
#   L→R visual:   language | lightshot | wifi | lan | bluetooth | sound
#   enabled=0 rows stay in conf but are not started (ps4-tray-sot toggle)
#
# Why order used to drift:
#   - JWM StartupCommand, desktop-launch, enable-* helpers, and this script
#     all started the same applets; first-to-dock won.
#   - JWM prepends new XEmbed icons on the LEFT, so start order = reverse
#     of desired left-to-right.
#   - After we stopped killing healthy icons (to avoid duplicates), wrong
#     order became permanent.
#
# Fix: THIS script is the only starter for locked tray icons. Modes:
#   once   — wait for X/JWM tray, force correct order (fail → exit 1 for systemd)
#   watch  — purge foreign + RECOVER empty/wrong Dock (boot-race failsafe)
#   status — print current L→R kinds
# NEVER leave the Dock empty after a race — watch heals; once waits for X first.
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

MODE="${1:-once}"
ONCE_LOCK=/run/user/$uid/ps4-tray-order-once.lock
WATCH_LOCK=/run/user/$uid/ps4-tray-order-watch.lock
mkdir -p "/run/user/$uid"
# Log boot races for journal + /tmp
log() { echo "tray: $*" >&2; }

CONF=
for c in \
  /usr/local/share/ps4/ps4-tray.conf \
  /ps4hdd/system/boot/ps4-tray.conf \
  "$(dirname "$0")/ps4-tray.conf"; do
  [[ -f $c ]] && CONF=$c && break
done

# Fallback if conf missing (must match ps4-tray.conf) — enabled=1 implied
DEFAULT_ORDER=$'sound|pasystray|/usr/local/bin/ps4-pasystray|1\nbluetooth|blueman-tray|/usr/bin/blueman-tray|1\nlan|ps4-lan-tray-applet.py|/usr/local/bin/ps4-lan-tray|1\nwifi|ps4-wifi-tray-applet.py|/usr/local/bin/ps4-wifi-tray|1\nlightshot|ps4-lightshot-tray-applet.py|/usr/local/bin/ps4-lightshot-tray|1\nlanguage|ps4-kb-tray-applet.py|/usr/local/bin/ps4-kb-tray|1'

# Strip optional 4th |enabled field → id|match|cmd for starters
order_triple() {
  local line=$1
  local a b c
  a=${line%%|*}
  rest=${line#*|}
  b=${rest%%|*}
  rest=${rest#*|}
  c=${rest%%|*}
  printf '%s|%s|%s' "$a" "$b" "$c"
}

line_enabled() {
  local line=$1 en pipes
  pipes=${line//[^|]/}
  # id|match|cmd → enabled; id|match|cmd|0 → disabled
  if [[ ${#pipes} -ge 3 ]]; then
    en=${line##*|}
    case "$en" in
      0|false|off|no|disabled) return 1 ;;
    esac
  fi
  return 0
}

load_order() {
  local raw line triple
  if [[ -n "$CONF" ]]; then
    raw=$(grep -vE '^\s*(#|$)' "$CONF" || true)
  else
    raw=$DEFAULT_ORDER
  fi
  ORDER_ALL=()
  ORDER_LINES=()
  while IFS= read -r line; do
    line=${line#"${line%%[![:space:]]*}"}
    [[ -z "$line" ]] && continue
    [[ "$line" == *"|"*"|"* ]] || continue
    # skip geometry-looking lines without 2+ pipes already handled
    ORDER_ALL+=("$line")
    if line_enabled "$line"; then
      triple=$(order_triple "$line")
      ORDER_LINES+=("$triple")
    fi
  done <<<"$raw"
  if [[ ${#ORDER_LINES[@]} -eq 0 && ${#ORDER_ALL[@]} -eq 0 ]]; then
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      ORDER_ALL+=("$line")
      if line_enabled "$line"; then
        ORDER_LINES+=("$(order_triple "$line")")
      fi
    done <<<"$DEFAULT_ORDER"
  fi
}

python_applet_alive() {
  local needle=$1 p cmd
  for p in /proc/[0-9]*; do
    [[ -r "$p/cmdline" ]] || continue
    [[ "$(stat -c %u "$p" 2>/dev/null || echo x)" == "$uid" ]] || continue
    cmd=$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true) || continue
    case "$cmd" in
      *python*"$needle"*) return 0 ;;
    esac
  done
  return 1
}

is_alive() {
  local match=$1
  case "$match" in
    *.py) python_applet_alive "$match" ;;
    blueman-tray)
      pgrep -u "$uid" -f 'blueman-tray' >/dev/null 2>&1
      ;;
    *)
      pgrep -u "$uid" -x "$match" >/dev/null 2>&1
      ;;
  esac
}

kill_match() {
  local match=$1
  case "$match" in
    *.py)
      local p pid cmd
      for p in /proc/[0-9]*; do
        [[ -r "$p/cmdline" ]] || continue
        [[ "$(stat -c %u "$p" 2>/dev/null || echo x)" == "$uid" ]] || continue
        cmd=$(tr '\0' ' ' <"$p/cmdline" 2>/dev/null || true)
        case "$cmd" in
          *python*"$match"*)
            pid=${p#/proc/}
            kill "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
            ;;
        esac
      done
      ;;
    blueman-tray)
      pkill -u "$uid" -f 'blueman-tray' 2>/dev/null || true
      ;;
    *)
      pkill -u "$uid" -x "$match" 2>/dev/null || true
      ;;
  esac
}

start_one() {
  # NEVER inherit order-once flock fd — blueman/nm kept once.lock open and
  # every later `once` exited silently (LAN never embedded). Close fd 9.
  nohup "$@" >/dev/null 2>&1 9>&- &
  sleep 0.35
}

# Wait until X answers and JWM has a tray bar (wide ~48px strip). Boot race
# used to call xwininfo before the Dock existed → empty have_lr forever.
wait_for_x_and_tray() {
  local i max=${1:-90}
  for ((i = 1; i <= max; i++)); do
    if ! pgrep -u "$uid" -x jwm >/dev/null 2>&1; then
      sleep 1
      continue
    fi
    if ! xwininfo -root >/dev/null 2>&1; then
      sleep 1
      continue
    fi
    # Tray bar: full-width short window near top (or any 40–56px tall dock host)
    if xwininfo -root -tree 2>/dev/null | grep -qE '[0-9]{3,}x(4[0-9]|5[0-6])\+[0-9]+\+0'; then
      log "X+JWM tray ready (waited ${i}s)"
      return 0
    fi
    # Fallback: jwm running + xwininfo works for ≥3s
    if [[ $i -ge 8 ]]; then
      log "X ready without sized tray bar yet (waited ${i}s) — continuing"
      return 0
    fi
    sleep 1
  done
  log "warn — X/JWM tray not ready after ${max}s"
  return 1
}

# Wait until kind appears in the dock (L→R scan), or timeout (~12s).
wait_for_kind() {
  local kind=$1
  local i cur
  for i in $(seq 1 40); do
    cur=$(current_order_lr || true)
    case " $cur " in
      *" $kind "*) return 0 ;;
    esac
    sleep 0.3
  done
  return 1
}

# Current locked icons L→R kinds (space-separated), via xwininfo.
current_order_lr() {
  python3 - <<'PY'
import re, subprocess, sys
try:
    out = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL)
except Exception:
    print("")
    sys.exit(0)
rows = []
for line in out.splitlines():
    m = re.search(
        r'^\s+(0x[0-9a-f]+)\s+"([^"]*)".*?(\d+)x(\d+)\+(\d+)\+(\d+)\s+\+(\d+)\+(\d+)',
        line,
    )
    if not m:
        continue
    w, h, absx, absy = int(m.group(3)), int(m.group(4)), int(m.group(7)), int(m.group(8))
    if not (20 <= w <= 64 and 20 <= h <= 64 and absy <= 60):
        continue
    low = line.lower()
    title = m.group(2)
    if "pasystray" in low or "pulseaudio" in low:
        kind = "sound"
    elif "blueman" in low or "bluetooth" in title.lower():
        kind = "bluetooth"
    # LAN before wifi — title "LAN" / class ps4-lan-tray*
    elif title.strip().lower() == "lan" or "ps4-lan-tray" in low:
      kind = "lan"
    elif title.strip().lower() in ("wi-fi", "wifi", "wi‑fi") or "ps4-wifi-tray" in low:
      kind = "wifi"
    elif "nm-applet" in low or "networkmanager" in low:
      kind = "wifi"
    elif "lightshot" in low:
        kind = "lightshot"
    elif "keyboard layout" in title.lower() or "ps4-kb-tray" in low:
        kind = "language"
    else:
        continue
    rows.append((absx, kind))
rows.sort(key=lambda r: r[0])
# de-dupe kind keeping leftmost
seen = set()
out_kinds = []
for _, k in rows:
    if k in seen:
        continue
    seen.add(k)
    out_kinds.append(k)
print(" ".join(out_kinds))
PY
}

desired_order_lr() {
  # ORDER_LINES is right→left; reverse for L→R
  local ids=() i
  for i in "${ORDER_LINES[@]}"; do
    ids+=("${i%%|*}")
  done
  local out=() idx
  for ((idx=${#ids[@]}-1; idx>=0; idx--)); do
    out+=("${ids[idx]}")
  done
  printf '%s' "${out[*]}"
}

order_ok() {
  local cur want
  cur=$(current_order_lr || true)
  want=$(desired_order_lr)
  # Allow missing trailing items during early boot, but if all present must match
  [[ -z "$cur" ]] && return 1
  [[ "$cur" == "$want" ]] && return 0
  # Also OK if cur is a prefix of want during partial start — treat as not OK so we finish
  return 1
}

# Destroy every docked tray plug in the icon strip (top bar cells ~20–64px).
# Used before reorder so leftover plugs cannot pin a wrong L→R order.
clear_tray_icon_area() {
  python3 - <<'PY'
import re, subprocess, sys
try:
    from Xlib import display
except ImportError:
    sys.exit(0)

try:
    out = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL)
except Exception:
    print("tray icon area already clear", flush=True)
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
    w, h, absx, absy = int(m.group(3)), int(m.group(4)), int(m.group(7)), int(m.group(8))
    # Dock icon cells only — not the full JWM tray bar / start button
    if not (20 <= w <= 64 and 20 <= h <= 64 and absy <= 60):
        continue
    # Skip obvious non-tray UI if any slip into size band
    low = line.lower()
    title = m.group(2).lower()
    if "jwm" in low and "tray" not in low:
        continue
    if title in ("desktop", "pcmanfm"):
        continue
    wids.append(wid)

if not wids:
    print("tray icon area already clear", flush=True)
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
print(f"cleared {n} tray icon plug(s)", flush=True)
PY
}

purge_foreign_right_of_sound() {
  python3 - <<'PY'
import subprocess, re, sys
try:
    from Xlib import display
except ImportError:
    sys.exit(0)

try:
    out = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL)
except Exception:
    sys.exit(0)
rows = []
for line in out.splitlines():
    m = re.search(
        r'^\s+(0x[0-9a-f]+)\s+"([^"]*)".*?(\d+)x(\d+)\+(\d+)\+(\d+)\s+\+(\d+)\+(\d+)',
        line,
    )
    if not m:
        continue
    wid = int(m.group(1), 16)
    w, h, absx, absy = int(m.group(3)), int(m.group(4)), int(m.group(7)), int(m.group(8))
    if not (20 <= w <= 64 and 20 <= h <= 64 and absy <= 60):
        continue
    low = line.lower()
    title = m.group(2)
    if "pasystray" in low or "pulseaudio" in low:
        kind = "sound"
    elif "blueman" in low or "bluetooth" in title.lower():
        kind = "bluetooth"
    elif title.strip().lower() == "lan" or "ps4-lan-tray" in low:
        kind = "lan"
    elif title.strip().lower() in ("wi-fi", "wifi", "wi‑fi") or "ps4-wifi-tray" in low:
        kind = "wifi"
    elif "nm-applet" in low or "networkmanager" in low:
        kind = "wifi"
    elif "lightshot" in low:
        kind = "lightshot"
    elif "keyboard layout" in title.lower() or "ps4-kb-tray" in low:
        kind = "language"
    else:
        kind = "other"
    rows.append((absx, kind, wid, title))
rows.sort(key=lambda r: r[0])
sound_xs = [x for x, k, _, _ in rows if k == "sound"]
if not sound_xs:
    sys.exit(0)
sound_x = max(sound_xs)
d = display.Display()
n = 0
for x, k, wid, title in rows:
    if k == "other" and x >= sound_x:
        try:
            d.create_resource_object("window", wid).destroy()
            n += 1
        except Exception:
            pass
if n:
    d.sync()
    print(f"purged {n} foreign tray plug(s)", flush=True)
PY
}

ensure_helpers() {
  if ! pgrep -u "$uid" -f /usr/bin/blueman-applet >/dev/null 2>&1; then
    if [[ -x /usr/local/sbin/ps4-blueman-backend.sh ]]; then
      nohup /usr/local/sbin/ps4-blueman-backend.sh >/dev/null 2>&1 &
    elif [[ -x /usr/bin/blueman-applet ]]; then
      nohup /usr/bin/blueman-applet >/dev/null 2>&1 &
    fi
    sleep 1
  fi
}

stop_locked_icons() {
  local line match
  # Stop ALL configured icons (including enabled=0) so hide toggles take effect
  local -a lines=("${ORDER_ALL[@]}")
  [[ ${#lines[@]} -eq 0 ]] && lines=("${ORDER_LINES[@]}")
  for line in "${lines[@]}"; do
    match=${line#*|}
    match=${match%%|*}
    kill_match "$match"
  done
  # Drop wrapper flock leftovers so a fresh start is not blocked
  rm -f /run/user/"$uid"/ps4-pasystray.lock \
        /run/user/"$uid"/ps4-nm-applet.lock \
        /run/user/"$uid"/ps4-wifi-tray.lock \
        /run/user/"$uid"/ps4-lan-tray.lock \
        /run/user/"$uid"/ps4-lightshot-tray.lock \
        /run/user/"$uid"/ps4-kb-tray.lock \
        /run/user/"$uid"/ps4-lightshot-tray-applet.lock \
        /run/user/"$uid"/ps4-kb-tray-applet.lock \
        /run/user/"$uid"/ps4-lan-tray-applet.lock \
        /run/user/"$uid"/ps4-wifi-tray-applet.lock 2>/dev/null || true
  # Legacy nm-applet leaves a blank Dock plug on JWM — never keep it beside our wifi icon
  pkill -u "$uid" -x nm-applet 2>/dev/null || true
  sleep 0.35
}

# Kill owners + destroy every dock plug; wait until icon strip is empty.
clear_icons_before_reorder() {
  local i left line match
  echo "tray: clearing icon area before reorder" >&2
  # blueman-applet respawns tray plugs — pause it for a clean strip
  pkill -u "$uid" -f '/usr/bin/blueman-applet' 2>/dev/null || true
  stop_locked_icons
  clear_tray_icon_area || true
  sleep 0.25
  clear_tray_icon_area || true
  local -a lines=("${ORDER_ALL[@]}")
  [[ ${#lines[@]} -eq 0 ]] && lines=("${ORDER_LINES[@]}")
  for i in 1 2 3 4 5 6 7 8 9 10; do
    left=$(current_order_lr || true)
    [[ -z "$left" ]] && break
    # Reap anything that respawned
    for line in "${lines[@]}"; do
      match=${line#*|}
      match=${match%%|*}
      kill_match "$match"
    done
    clear_tray_icon_area || true
    sleep 0.2
  done
  left=$(current_order_lr || true)
  if [[ -n "$left" ]]; then
    echo "tray: warn — still visible after clear: $left" >&2
  else
    echo "tray: icon area clear" >&2
  fi
  sleep 0.4
}

start_locked_in_order() {
  # Start RIGHT→LEFT list as-is (first = rightmost after prepends).
  # Wait for each kind to dock before starting the next — otherwise slow
  # applets (nm-applet) finish late and steal the leftmost slot.
  local line match cmd kind
  ensure_helpers
  # Backend may have spawned a tray plug early — strip it before ordered embed
  kill_match blueman-tray
  clear_tray_icon_area || true
  sleep 0.3
  for line in "${ORDER_LINES[@]}"; do
    kind=${line%%|*}
    match=${line#*|}
    match=${match%%|*}
    cmd=${line##*|}
    # After a full clear nothing should be alive; kill stragglers anyway
    if is_alive "$match"; then
      kill_match "$match"
      sleep 0.2
    fi
    # shellcheck disable=SC2086
    start_one $cmd
    if ! wait_for_kind "$kind"; then
      echo "tray: warn — $kind did not dock in time" >&2
    fi
  done
}

tray_healthy() {
  local cur want line match
  cur=$(current_order_lr || true)
  want=$(desired_order_lr)
  [[ -n "$want" ]] || return 0
  [[ "$cur" == "$want" ]] || return 1
  for line in "${ORDER_LINES[@]}"; do
    match=${line#*|}
    match=${match%%|*}
    is_alive "$match" || return 1
  done
  return 0
}

force_order() {
  local want cur try
  want=$(desired_order_lr)
  cur=$(current_order_lr || true)
  if tray_healthy; then
    return 0
  fi
  for try in 1 2 3 4 5; do
    log "reorder (try $try): '$cur' → '$want'"
    clear_icons_before_reorder
    start_locked_in_order
    sleep 0.6
    cur=$(current_order_lr || true)
    log "order now: $cur"
    if tray_healthy; then
      return 0
    fi
    sleep 1
  done
  return 1
}

ensure_watch_running() {
  if ! pgrep -u "$uid" -f 'ps4-tray-order-lock.sh watch' >/dev/null 2>&1; then
    nohup /usr/local/sbin/ps4-tray-order-lock.sh watch >/tmp/ps4-tray-order-watch.log 2>&1 9>&- &
    log "started watch failsafe pid=$!"
  fi
}

load_order

if [[ "$MODE" == "status" ]]; then
  echo "conf=${CONF:-builtin}"
  echo "want_lr=$(desired_order_lr)"
  echo "have_lr=$(current_order_lr || true)"
  exit 0
fi

if [[ "$MODE" == "watch" ]]; then
  exec 9>"$WATCH_LOCK"
  flock -n 9 || exit 0
  echo $$ >"/run/user/$uid/ps4-tray-order-lock.pid"
  # Failsafe: if Dock is empty or order wrong, recover. Do NOT thrash when healthy
  # (full reorder kills applets). Cooldown after each recovery.
  local_cooldown=0
  while pgrep -u "$uid" -x jwm >/dev/null 2>&1; do
    purge_foreign_right_of_sound || true
    if [[ $local_cooldown -gt 0 ]]; then
      local_cooldown=$((local_cooldown - 1))
    elif ! tray_healthy; then
      cur=$(current_order_lr || true)
      log "watch RECOVER empty/wrong have_lr='$cur' want='$(desired_order_lr)'"
      # Avoid fighting a concurrent once
      exec 8>"$ONCE_LOCK"
      if flock -n 8; then
        force_order || log "watch recover failed — will retry"
        flock -u 8 || true
      else
        log "watch: once in progress — skip this tick"
      fi
      exec 8>&- || true
      local_cooldown=3 # ~15s at 5s sleep
    fi
    sleep 5
  done
  exit 0
fi

# once (default) — separate lock so watch can start before we exit
exec 9>"$ONCE_LOCK"
if ! flock -n 9; then
  log "once: another instance holds lock — ensuring watch only"
  ensure_watch_running
  exit 0
fi
# CLOEXEC so helpers/applets cannot pin this lock after we exit
python3 -c 'import fcntl; fcntl.fcntl(9, fcntl.F_SETFD, fcntl.FD_CLOEXEC)' 2>/dev/null || true

wait_for_x_and_tray 90 || true
ensure_helpers
sleep 0.5
rc=0
if ! force_order; then
  log "once: order still wrong after retries — watch will keep healing"
  rc=1
fi
purge_foreign_right_of_sound || true
ensure_watch_running
# Drop lock before exit (children already 9>&- / CLOEXEC)
exec 9>&-
exit "$rc"

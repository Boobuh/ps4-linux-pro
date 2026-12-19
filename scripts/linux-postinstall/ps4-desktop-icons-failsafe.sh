#!/usr/bin/env bash
# Failsafe: PCManFM desktop icons always visible + RMB works.
#
# NEVER kill or restart JWM from this script — that deletes the Start/tray bar
# (2026-12-16: icons “fixed” while JWM was dead → no start bar on screenshot).
#
# Root cause we hit on console (2026-12-16): pcmanfm --desktop process alive but
# the 1920x1080 _NET_WM_WINDOW_TYPE_DESKTOP window left IsUnMapped → wallpaper
# may still show (root/feh) while icons vanish and clicks hit the X root.
#
# Modes:
#   once   — trust icons, ensure conf, restart desktop if unmapped
#   watch  — keep healing while JWM runs
#   status — print process + map state
set -eu

MODE="${1:-once}"
U="${SUDO_USER:-psxita}"
if [[ "$(id -u)" -eq 0 ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
  UID_U=$(id -u "$U")
else
  U=$(id -un)
  H=${HOME:-/home/psxita}
  UID_U=$(id -u)
fi
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$UID_U}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$UID_U/bus}"
ensure_xauthority() {
  if [[ -n "${XAUTHORITY:-}" && -e "${XAUTHORITY}" ]]; then
    return 0
  fi
  local a
  for a in "$H/.Xauthority" /root/.Xauthority; do
    [[ -s "$a" ]] || continue
    export XAUTHORITY=$a
    return 0
  done
  # shellcheck disable=SC2086
  for a in /tmp/serverauth.*; do
    [[ -e "$a" ]] || continue
    export XAUTHORITY=$a
    return 0
  done
  return 1
}

LOCK=/run/user/$UID_U/ps4-desktop-icons-failsafe.lock
PIDF=/run/user/$UID_U/ps4-desktop-icons-failsafe.pid
LOG=/tmp/ps4-desktop-icons-failsafe.log
CFGDIR=$H/.config/pcmanfm/default
ITEMS=$CFGDIR/desktop-items-0.conf
PCM=$CFGDIR/pcmanfm.conf
DESK=$H/Desktop
mkdir -p "$CFGDIR" "/run/user/$UID_U" "$DESK" 2>/dev/null || true
# Log must be user-writable (enable script may create as root first).
: >>"$LOG" 2>/dev/null || LOG=/tmp/ps4-desktop-icons-failsafe-$UID_U.log
chmod 666 "$LOG" 2>/dev/null || true

log() { echo "desktop-icons: $*" >>"$LOG" 2>/dev/null || true; echo "desktop-icons: $*" >&2; }

ensure_env() {
  export HOME=$H
  export XDG_DESKTOP_DIR=$DESK
  mkdir -p "$H/Templates" 2>/dev/null || true
  ensure_xauthority || true
}

pick_golden_file() {
  local g
  for g in "$@"; do
    [[ -n "$g" && -f "$g" && -s "$g" ]] || continue
    echo "$g"
    return 0
  done
  return 1
}

# desktop-items-0.conf must list [Foo.desktop] x/y — wallpaper alone is not enough.
ensure_items_sot() {
  local gold min_sections=2
  gold=$(pick_golden_file \
    /usr/local/share/ps4-linux-pro/desktop-ui/desktop-items-0.conf \
    "$H/.ps4-linux-pro-ui-safe/desktop-ui/desktop-items-0.conf" \
    /data/linux/boot/desktop-items-0.conf \
    /ps4hdd/system/boot/desktop-items-0.conf) || return 0

  python3 - "$ITEMS" "$gold" "$min_sections" <<'PY' || return 0
import re, shutil, sys
from pathlib import Path

live_p, gold_p, min_sec = Path(sys.argv[1]), Path(sys.argv[2]), int(sys.argv[3])

def sections(text: str) -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}
    cur = None
    for line in text.splitlines(True):
        if line.startswith("[") and line.rstrip().endswith("]"):
            cur = line.strip()[1:-1]
            out[cur] = []
        elif cur is not None:
            out[cur].append(line)
    return out

def shortcut_keys(sec: dict[str, list[str]]) -> list[str]:
    return [k for k in sec if k != "*" and (k.endswith(".desktop") or k.startswith("trash"))]

gold_t = gold_p.read_text(encoding="utf-8", errors="replace")
gold_sec = sections(gold_t)
if not shortcut_keys(gold_sec):
    raise SystemExit(0)

live_t = live_p.read_text(encoding="utf-8", errors="replace") if live_p.is_file() else ""
live_sec = sections(live_t) if live_t else {}
need = len(shortcut_keys(live_sec)) < min_sec

if not live_p.is_file() or live_p.stat().st_size < 40:
    need = True

if not need:
    raise SystemExit(0)

merged = dict(live_sec)
if "*" not in merged and "*" in gold_sec:
    merged["*"] = gold_sec["*"]
elif "*" in merged and "*" in gold_sec:
    # Keep live wallpaper/bg; fill missing [*] keys from golden
    star = merged["*"]
    gstar = {ln.split("=", 1)[0]: ln for ln in gold_sec["*"] if "=" in ln}
    keys = {ln.split("=", 1)[0]: ln for ln in star if "=" in ln}
    for k, ln in gstar.items():
        keys.setdefault(k, ln)
    merged["*"] = [keys[k] + ("" if keys[k].endswith("\n") else "\n") for k in sorted(keys)]

for k, body in gold_sec.items():
    if k == "*":
        continue
    if k not in merged:
        merged[k] = body

def render(sec: dict[str, list[str]]) -> str:
    parts = []
    if "*" in sec:
        parts.append("[*]\n")
        parts.extend(sec["*"])
        if parts and not parts[-1].endswith("\n"):
            parts.append("\n")
    for k in sorted(sec):
        if k == "*":
            continue
        parts.append(f"[{k}]\n")
        parts.extend(sec[k])
        if parts and not parts[-1].endswith("\n"):
            parts.append("\n")
    return "".join(parts)

out = render(merged)
tmp = live_p.with_suffix(".conf.tmp")
tmp.write_text(out, encoding="utf-8")
try:
    tmp.replace(live_p)
except OSError:
    shutil.copy2(tmp, live_p)
tmp.unlink(missing_ok=True)
print(f"merged_items shortcuts={len(shortcut_keys(merged))}", flush=True)
PY
  chown "$U:$U" "$ITEMS" 2>/dev/null || true
}

# Seed missing ~/Desktop/*.desktop from XDG app dirs (pcmanfm hides unknown names).
ensure_launchers_on_desktop() {
  local name src
  mkdir -p "$DESK" 2>/dev/null || true
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    [[ -f "$DESK/$name" ]] && continue
    for src in \
      "$H/.local/share/applications/$name" \
      /usr/local/share/applications/"$name" \
      /usr/share/applications/"$name"; do
      if [[ -f "$src" ]]; then
        cp -f "$src" "$DESK/$name" 2>/dev/null && chmod a+x "$DESK/$name" 2>/dev/null && break
      fi
    done
  done < <(python3 - "$ITEMS" 2>/dev/null <<'PY' || true
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
if not p.is_file():
    raise SystemExit(0)
text = p.read_text(encoding="utf-8", errors="replace")
for m in re.finditer(r"^\[([^\]]+\.desktop)\]\s*$", text, re.M):
    print(m.group(1))
PY
)
  ensure_full_desktop_names
  local f
  for f in "$DESK"/*.desktop; do
    [[ -f $f ]] || continue
    chmod a+x "$f" 2>/dev/null || true
    gio set -t string "$f" metadata::trusted true >/dev/null 2>&1 \
      || true
  done
  chown -R "$U:$U" "$DESK" 2>/dev/null || true
}

shortcuts_render_ok() {
  python3 - "$ITEMS" "$DESK" <<'PY'
import re, sys
from pathlib import Path

items, desk = Path(sys.argv[1]), Path(sys.argv[2])
sec = 0
if items.is_file():
    text = items.read_text(encoding="utf-8", errors="replace")
    sec = len(re.findall(r"^\[[^\]]+\.desktop\]\s*$", text, re.M))
files = len(list(desk.glob("*.desktop"))) if desk.is_dir() else 0
# Need both inventory on disk and positions in desktop-items (pcmanfm shortcut render path).
if sec >= 2 and files >= 1:
    sys.exit(0)
if sec >= 1 and files >= 2:
    sys.exit(0)
sys.exit(1)
PY
}

jwm_chrome_ok() {
  tray_bar_present && return 0
  xwininfo -root -tree 2>/dev/null | grep -qiE 'jwm|root:8' && return 0
  return 1
}

tray_order_lock_once() {
  [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]] || return 0
  if command -v timeout >/dev/null 2>&1; then
    timeout 25 /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
  else
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
  fi
}

# Always show desktop icons; pcmanfm owns RMB (not JWM onroot 1/2/3).
ensure_conf() {
  mkdir -p "$CFGDIR"
  if [[ ! -f "$PCM" ]]; then
    cat >"$PCM" <<'EOF'
[config]
bm_open_method=0

[desktop]
wallpaper_mode=stretch
desktop_bg=#0070d1
desktop_fg=#ffffff
desktop_shadow=#000000
show_wm_menu=0
show_documents=0
show_trash=1
show_mounts=1
EOF
  fi
  if ! grep -q '^\[desktop\]' "$PCM" 2>/dev/null; then
    printf '\n[desktop]\nshow_wm_menu=0\nshow_trash=1\nshow_mounts=1\n' >>"$PCM"
  fi
  grep -q '^show_wm_menu=' "$PCM" && sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$PCM" \
    || sed -i '/^\[desktop\]/a show_wm_menu=0' "$PCM"
  # Prefer stretch wallpaper so desktop paints fully
  grep -q '^wallpaper_mode=' "$PCM" || sed -i '/^\[desktop\]/a wallpaper_mode=stretch' "$PCM"

  if [[ ! -f "$ITEMS" ]]; then
    cat >"$ITEMS" <<'EOF'
[*]
wallpaper_mode=stretch
wallpaper_common=1
desktop_bg=#0070d1
desktop_fg=#ffffff
desktop_shadow=#000000
desktop_font=Sans 12
show_wm_menu=0
show_documents=0
show_trash=1
show_mounts=1
EOF
  fi
  grep -q '^show_wm_menu=' "$ITEMS" && sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$ITEMS" \
    || sed -i '/^\[\*\]/a show_wm_menu=0' "$ITEMS"
  # Never hide the desktop folder contents
  sed -i '/^show_desktop=/d' "$ITEMS" 2>/dev/null || true
  # NEVER sort=mtime — that reshuffles icons after reboot/refresh (keep manual x/y)
  python3 - "$ITEMS" <<'PY' 2>/dev/null || true
from pathlib import Path
import sys
p = Path(sys.argv[1])
if not p.is_file():
    raise SystemExit(0)
t = p.read_text(encoding="utf-8", errors="replace")
out = []
seen = False
for line in t.splitlines(True):
    if line.startswith("sort="):
        out.append("sort=none;\n")
        seen = True
    else:
        out.append(line)
if not seen and "[*]" in t:
    o2 = []
    for line in out:
        o2.append(line)
        if line.startswith("[*]"):
            o2.append("sort=none;\n")
            seen = True
    out = o2
p.write_text("".join(out), encoding="utf-8")
PY

  ensure_items_sot
  ensure_full_desktop_names
  ensure_launchers_on_desktop
  chown -R "$U:$U" "$CFGDIR" "$DESK" 2>/dev/null || true
}

# libfm: show_full_names=1 → desktop labels wrap instead of truncating
ensure_full_desktop_names() {
  local lf="$H/.config/libfm/libfm.conf"
  mkdir -p "$H/.config/libfm" 2>/dev/null || true
  if [[ ! -f "$lf" ]]; then
    cat >"$lf" <<'EOF'
[config]
show_full_names=1

[ui]
big_icon_size=48
EOF
  else
    if grep -q '^show_full_names=' "$lf" 2>/dev/null; then
      sed -i 's/^show_full_names=.*/show_full_names=1/' "$lf"
    elif grep -q '^\[config\]' "$lf" 2>/dev/null; then
      sed -i '/^\[config\]/a show_full_names=1' "$lf"
    else
      printf '\n[config]\nshow_full_names=1\n' >>"$lf"
    fi
  fi
  # Also mirror into pcmanfm.conf [config] if present (some builds read it here)
  if [[ -f "$PCM" ]]; then
    if grep -q '^show_full_names=' "$PCM" 2>/dev/null; then
      sed -i 's/^show_full_names=.*/show_full_names=1/' "$PCM"
    elif grep -q '^\[config\]' "$PCM" 2>/dev/null; then
      grep -q '^show_full_names=' "$PCM" || sed -i '/^\[config\]/a show_full_names=1' "$PCM"
    fi
  fi
  chown -R "$U:$U" "$H/.config/libfm" 2>/dev/null || true
}

# True if a mapped (IsViewable) DESKTOP-sized pcmanfm window exists.
desktop_mapped() {
  python3 - <<'PY'
import re, subprocess, sys
try:
    out = subprocess.check_output(
        ["xwininfo", "-root", "-tree"], text=True, stderr=subprocess.DEVNULL, timeout=4
    )
except Exception:
    sys.exit(1)
# Find pcmanfm windows that are large (desktop)
ids = []
for line in out.splitlines():
    if "pcmanfm" not in line.lower() and "Pcmanfm" not in line:
        continue
    m = re.search(r"^\s+(0x[0-9a-f]+)\s+", line)
    if not m:
        continue
    geo = re.search(r"(\d+)x(\d+)\+", line)
    if not geo:
        continue
    w, h = int(geo.group(1)), int(geo.group(2))
    if w >= 800 and h >= 600:
        ids.append(m.group(1))
for wid in ids:
    try:
        info = subprocess.check_output(
            ["xwininfo", "-id", wid], text=True, stderr=subprocess.DEVNULL, timeout=3
        )
    except Exception:
        continue
    if "Map State: IsViewable" in info:
        sys.exit(0)
sys.exit(1)
PY
}

pcmanfm_desktop_pids() {
  pgrep -u "$UID_U" -f 'pcmanfm --desktop' 2>/dev/null || true
}

kill_desktop() {
  local p
  for p in $(pcmanfm_desktop_pids); do
    kill "$p" 2>/dev/null || kill -9 "$p" 2>/dev/null || true
  done
  sleep 0.4
}

bump_pcmanfm_priority() {
  local p
  for p in $(pcmanfm_desktop_pids); do
    echo -400 >"/proc/$p/oom_score_adj" 2>/dev/null || true
    renice -n -5 -p "$p" 2>/dev/null || true
  done
}

start_desktop() {
  ensure_env
  # Do not use pkill -f (matches wrappers). Start fresh after kill_desktop.
  if [[ "$(id -u)" -eq 0 ]]; then
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
      XDG_RUNTIME_DIR="/run/user/$UID_U" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
      XDG_DESKTOP_DIR="$DESK" \
      ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  else
    pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  fi
  sleep 0.3
  bump_pcmanfm_priority
}

wait_mapped() {
  local i
  for i in $(seq 1 40); do
    if desktop_mapped; then
      return 0
    fi
    sleep 0.25
  done
  return 1
}

ensure_once() {
  ensure_env
  ensure_conf
  # Wait briefly for X
  local i
  for i in $(seq 1 60); do
    xwininfo -root >/dev/null 2>&1 && break
    sleep 1
  done

  if desktop_mapped && [[ -n "$(pcmanfm_desktop_pids)" ]]; then
    if shortcuts_render_ok; then
      log "OK mapped + shortcuts"
      return 0
    fi
    log "HEAL: mapped but shortcuts missing — items/launchers + soft recycle"
    kill_desktop
    start_desktop
    wait_mapped || true
    if shortcuts_render_ok && desktop_mapped; then
      log "HEALED shortcuts after recycle"
      return 0
    fi
    if [[ -x /usr/local/sbin/ps4-desktop-refresh-ui.sh ]]; then
      log "HEAL: refresh-ui fallback"
      if command -v timeout >/dev/null 2>&1; then
        timeout 50 /usr/local/sbin/ps4-desktop-refresh-ui.sh >/tmp/ps4-icons-refresh-fallback.log 2>&1 || true
      else
        /usr/local/sbin/ps4-desktop-refresh-ui.sh >/tmp/ps4-icons-refresh-fallback.log 2>&1 || true
      fi
      shortcuts_render_ok && desktop_mapped && { log "HEALED via refresh-ui"; return 0; }
    fi
  fi

  log "RECOVER: desktop missing or UnMapped — restarting pcmanfm --desktop"
  kill_desktop
  start_desktop
  if wait_mapped; then
    log "RECOVERED: desktop IsViewable"
    return 0
  fi
  log "FAIL: still UnMapped after restart — retry"
  kill_desktop
  sleep 0.5
  start_desktop
  wait_mapped || { log "FAIL: desktop still broken"; return 1; }
  log "RECOVERED on retry"
  return 0
}

jwm_alive() {
  pgrep -u "$UID_U" -x jwm >/dev/null 2>&1
}

tray_bar_present() {
  xwininfo -root -tree 2>/dev/null | grep -qE '[0-9]{3,}x(4[0-9]|5[0-6])\+[0-9]+\+0'
}

# Restart JWM only if it is gone (Start/tray bar missing). Never jwm -restart
# while healthy — that races StartupCommand and can drop the bar.
ensure_jwm() {
  if jwm_alive && jwm_chrome_ok; then
    return 0
  fi
  if ! xwininfo -root >/dev/null 2>&1; then
    return 1
  fi
  if jwm_alive && ! jwm_chrome_ok; then
    log "JWM ghost or tray missing — kill stale wm (keep Xorg)"
    pkill -9 -x jwm 2>/dev/null || true
    pkill -9 -f ps4-jwm-xdgmenu 2>/dev/null || true
    sleep 0.5
  fi
  if jwm_alive && ! jwm_chrome_ok; then
    log "JWM up but no chrome — jwm -restart once"
    if [[ "$(id -u)" -eq 0 ]]; then
      runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
        XDG_RUNTIME_DIR="/run/user/$UID_U" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
        ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
        jwm -restart >/tmp/ps4-jwm-failsafe-restart.log 2>&1 || true
    else
      jwm -restart >/tmp/ps4-jwm-failsafe-restart.log 2>&1 || true
    fi
    sleep 2
  fi
  if ! jwm_alive; then
    log "JWM missing — starting (Start/tray bar)"
    if [[ "$(id -u)" -eq 0 ]]; then
      runuser -u "$U" -- env DISPLAY=:0 HOME="$H" \
        XDG_RUNTIME_DIR="/run/user/$UID_U" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
        ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
        nohup jwm >/tmp/ps4-jwm.log 2>&1 &
    else
      nohup jwm >/tmp/ps4-jwm.log 2>&1 &
    fi
    sleep 2
  fi
  # Re-embed tray after JWM birth only (order-lock skips reload if jwmrc unchanged)
  tray_order_lock_once
  jwm_alive && jwm_chrome_ok
}

do_status() {
  echo "desk=$DESK"
  echo "pids=$(pcmanfm_desktop_pids | tr '\n' ' ')"
  if desktop_mapped; then
    echo "map=IsViewable"
  else
    echo "map=MISSING_OR_UNMAPPED"
  fi
  if jwm_alive; then echo "jwm=yes"; else echo "jwm=NO"; fi
  if tray_bar_present; then echo "tray_bar=yes"; else echo "tray_bar=NO"; fi
  if shortcuts_render_ok; then echo "shortcuts=ok"; else echo "shortcuts=BROKEN"; fi
  local n
  n=$(find "$DESK" -maxdepth 1 -name '*.desktop' 2>/dev/null | wc -l | tr -d ' ')
  echo "launchers=$n"
}

ensure_watch_running() {
  if ! pgrep -u "$UID_U" -f 'ps4-desktop-icons-failsafe.sh watch' >/dev/null 2>&1; then
    nohup /usr/local/sbin/ps4-desktop-icons-failsafe.sh watch >>"$LOG" 2>&1 9>&- &
    log "started watch pid=$!"
  fi
}

do_watch() {
  exec 9>"$LOCK"
  flock -n 9 || exit 0
  echo $$ >"$PIDF"
  ensure_jwm || true
  ensure_once || true
  local cooldown=0 tick=0
  # Keep healing while X session exists (do not exit if jwm briefly restarts)
  while true; do
    tick=$((tick + 1))
    if ! xwininfo -root >/dev/null 2>&1; then
      log "watch: no X — exit"
      exit 0
    fi
    mapped=0
    desktop_mapped && mapped=1 || mapped=0
    pids=$(pcmanfm_desktop_pids | tr '\n' ' ')
    need_jwm=0
    jwm_alive && jwm_chrome_ok || need_jwm=1
    if [[ $cooldown -gt 0 ]]; then
      cooldown=$((cooldown - 1))
    elif [[ $need_jwm -eq 1 ]]; then
      log "watch tick=$tick RECOVER start/tray bar (jwm/tray missing)"
      ensure_jwm || log "watch ensure_jwm failed"
      cooldown=3
    elif [[ -f /run/user/$UID_U/ps4-desktop-icon-drag.busy ]]; then
      # Icon snap holds this while user is dragging — do NOT kill desktop mid-move
      if [[ $((tick % 12)) -eq 0 ]]; then
        log "watch tick=$tick defer recover — icon drag busy"
      fi
    elif [[ $mapped -eq 0 || -z "${pids// /}" ]]; then
      log "watch tick=$tick RECOVER mapped=$mapped pids='$pids'"
      ensure_once || log "watch ensure_once failed"
      cooldown=2
    elif ! shortcuts_render_ok; then
      log "watch tick=$tick RECOVER shortcuts missing"
      ensure_once || log "watch shortcuts heal failed"
      cooldown=3
    elif [[ $((tick % 12)) -eq 0 ]]; then
      log "watch tick=$tick healthy jwm+desktop pids='$pids'"
    fi
    sleep 5
  done
}

case "$MODE" in
  once)
    rc=0
    ensure_jwm || rc=1
    ensure_once || rc=1
    ensure_watch_running
    exit "$rc"
    ;;
  watch) do_watch ;;
  status) do_status ;;
  *)
    echo "usage: $0 once|watch|status" >&2
    exit 2
    ;;
esac
exit 0

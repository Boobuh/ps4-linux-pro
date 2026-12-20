#!/usr/bin/env bash
# Free RAM on the PS4 for gaming (Battle.net / WoW): stop optional desktop apps,
# drop clean page cache, compact memory. One click from the tray (id: freemem).
#
# Installed: /usr/local/bin/ps4-free-memory     Config: /etc/ps4-free-memory.conf
#
# Policy (see docs/PS4-AGENT-NEVER-BREAK.md):
#   * Kill by EXACT process name only (pkill -x) — never pkill -f (it matches the
#     SSH recovery shells and killed agents mid-heal before).
#   * Denylist of optional apps, not "everything unknown": the Arch session
#     (Xorg, jwm, pcmanfm, tray applets, NetworkManager, sshd, bluez, audio) and the
#     whole Wine/Battle.net/WoW stack are protected and can never be killed here.
#   * Never swapoff, never touch HDMI/vtcon, never reboot.
#
# Usage: ps4-free-memory [--dry-run] [--quiet]
set -uo pipefail

DRY=0; QUIET=0
for a in "$@"; do
  case "$a" in
    --dry-run|-n) DRY=1 ;;
    --quiet|-q) QUIET=1 ;;
    -h|--help) sed -n 2,17p "$0"; exit 0 ;;
  esac
done

CONF=/etc/ps4-free-memory.conf
ME="$(id -un)"

# Optional apps (comm names, <=15 chars). Extend in $CONF (one name per line).
DENY=(
  chromium chrome google-chrome firefox
  spotify discord Discord
  cursor Cursor code code-oss
  steam steamwebhelper steam-runtime-l
  gnome-software packagekitd
  retroarch vlc
  CurseForge curseforge
  hl2_linux
  xfce4-taskmanag
)

# Hard-protected: never killed even if listed in $CONF.
PROTECT_RE='^(Xorg|X|jwm|pcmanfm|sshd|sshd-session|systemd|dbus-daemon|dbus-broker|NetworkManager|wpa_supplicant|bluetoothd|pipewire|pipewire-pulse|wireplumber|pulseaudio|earlyoom|agetty|login|bash|zsh|sh|ssh|sudo|python3|xdotool|ps4-.*|blueman.*|nm-applet|pasystray|gvfsd.*|Wow.*|Battle\.net.*|Agent\.exe|wine.*|services\.exe|explorer\.exe|winedevice\.exe|plugplay\.exe|svchost\.exe|rpcss\.exe|conhost\.exe|tabtip\.exe|start\.exe)$'

if [[ -r "$CONF" ]]; then
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line//[[:space:]]/}"
    [[ -n "$line" ]] && DENY+=("$line")
  done <"$CONF"
fi

say() { [[ $QUIET -eq 1 ]] || echo "$@"; }
avail_mb() { awk '/MemAvailable:/{printf "%d", $2/1024}' /proc/meminfo; }
free_mb()  { awk '/MemFree:/{printf "%d", $2/1024}' /proc/meminfo; }

# single instance (double-click safe)
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/ps4-free-memory.lock"
flock -n 9 || { say "already running"; exit 0; }

before_avail=$(avail_mb); before_free=$(free_mb)
killed=()

is_protected() { [[ "$1" =~ $PROTECT_RE ]]; }

# Only this user's processes — root services and the display stack are out of scope.
running_names=$(ps -u "$ME" -o comm= 2>/dev/null | sort -u)
targets=()
for n in "${DENY[@]}"; do
  is_protected "$n" && continue
  grep -qxF -- "$n" <<<"$running_names" && targets+=("$n")
done

if [[ $DRY -eq 1 ]]; then
  say "dry-run: would stop: ${targets[*]:-nothing}"
else
  # Flatpak apps first so they exit cleanly
  command -v flatpak >/dev/null 2>&1 && flatpak ps --columns=application 2>/dev/null | \
    grep -v '^Application' | while read -r app; do
      [[ -n "$app" ]] && flatpak kill "$app" >/dev/null 2>&1 && echo "flatpak:$app"
    done >/dev/null

  for n in "${targets[@]:-}"; do
    [[ -n "$n" ]] || continue
    pkill -u "$ME" -x -TERM -- "$n" 2>/dev/null && killed+=("$n")
  done
  if [[ ${#killed[@]} -gt 0 ]]; then
    sleep 3
    for n in "${killed[@]}"; do
      pgrep -u "$ME" -x -- "$n" >/dev/null 2>&1 && pkill -u "$ME" -x -KILL -- "$n" 2>/dev/null
    done
    sleep 1
  fi

  # Clean page cache + compaction (root helper; psxita has passwordless sudo here).
  # sync first: dropping caches never loses data, it only discards clean pages.
  sync
  if sudo -n true 2>/dev/null; then
    sudo -n sh -c 'echo 1 > /proc/sys/vm/drop_caches; echo 1 > /proc/sys/vm/compact_memory' 2>/dev/null
  fi
  sleep 1
fi

after_avail=$(avail_mb); after_free=$(free_mb)
swap_used=$(awk '/SwapTotal:/{t=$2} /SwapFree:/{f=$2} END{printf "%d",(t-f)/1024}' /proc/meminfo)

if [[ $DRY -eq 1 ]]; then
  exit 0
fi

if [[ ${#killed[@]} -gt 0 ]]; then
  stopped="${killed[*]}"
else
  stopped="nothing to stop"
fi
msg="Free RAM: ${before_free} → ${after_free} MB   Available: ${before_avail} → ${after_avail} MB
Swap in use: ${swap_used} MB
Stopped: ${stopped}"
say "$msg"

mkdir -p /var/log/ps4-linux 2>/dev/null
echo "$(date -Is) $msg" | tr '\n' ' ' >>/tmp/ps4-free-memory.log 2>/dev/null; echo >>/tmp/ps4-free-memory.log

# On-screen result (3s, non-blocking, never steals the game)
if [[ $QUIET -eq 0 && -n "${DISPLAY:-}" ]]; then
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -t 4000 "Memory freed" "$msg" >/dev/null 2>&1 || true
  else
    ( python3 - "$msg" <<'PY' >/dev/null 2>&1 &
import sys, gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib
w = Gtk.Window(title="Memory freed", type_hint=__import__("gi").repository.Gdk.WindowTypeHint.NOTIFICATION)
w.set_keep_above(True); w.set_decorated(True); w.set_default_size(420, 90)
w.set_position(Gtk.WindowPosition.CENTER)
l = Gtk.Label(label=sys.argv[1]); l.set_margin_top(14); l.set_margin_bottom(14)
l.set_margin_start(18); l.set_margin_end(18)
w.add(l); w.connect("destroy", Gtk.main_quit)
GLib.timeout_add(4000, Gtk.main_quit)
w.show_all(); Gtk.main()
PY
    )
  fi
fi
exit 0

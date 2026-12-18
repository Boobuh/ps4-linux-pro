#!/usr/bin/env bash
# Start-menu easter egg: cover mushroom with white PS glyph while RootMenu is
# open; drop overlay when the menu closes. No jwm -reload.
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
[[ -n "${XAUTHORITY:-}" ]] || export XAUTHORITY="${HOME:-/home/psxita}/.Xauthority"
export HOME="${HOME:-/home/psxita}"

PSICON="${PS4_START_PS:-$HOME/.icons/jwm/psxita-tray-ps.png}"
for c in "$PSICON" /usr/local/share/icons/psxita-tray-ps.png; do
  [[ -f "$c" ]] && PSICON=$c && break
done

lock=/run/user/"$(id -u)"/ps4-start-easter.lock
mkdir -p "$(dirname "$lock")"
exec 9>"$lock"
if ! flock -n 9; then
  xdotool key alt+F1 2>/dev/null || true
  exit 0
fi

win_ids() {
  xwininfo -root -tree 2>/dev/null | awk '/^[[:space:]]+0x/{print $1}' | sort -u
}

before=$(win_ids)

# Overlay at Start button (top-left 48×48)
if [[ -f "$PSICON" ]]; then
  python3 - "$PSICON" <<'PY' &
import sys
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gtk, Gdk

path = sys.argv[1]
win = Gtk.Window(type=Gtk.WindowType.POPUP)
win.set_decorated(False)
win.set_accept_focus(False)
win.set_keep_above(True)
win.set_skip_taskbar_hint(True)
win.set_skip_pager_hint(True)
win.set_type_hint(Gdk.WindowTypeHint.DOCK)
css = Gtk.CssProvider()
css.load_from_data(b"window { background-color: #29353B; }")
Gtk.StyleContext.add_provider_for_screen(
    Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
)
win.add(Gtk.Image.new_from_file(path))
win.resize(48, 48)
win.move(0, 0)
win.show_all()
Gtk.main()
PY
  ovid=$!
else
  ovid=
fi

# Open same RootMenu as mushroom TrayButton (root:8)
xdotool key alt+F1 2>/dev/null || true

seen=0
for _ in $(seq 1 400); do
  after=$(win_ids)
  # shellcheck disable=SC2086
  extra=$(comm -13 <(printf '%s\n' $before) <(printf '%s\n' $after) | wc -l | tr -d ' ')
  if [[ "$extra" -gt 0 ]]; then
    seen=1
  elif [[ "$seen" -eq 1 ]]; then
    break
  elif [[ "$seen" -eq 0 && $_ -gt 30 ]]; then
    # never detected menu — brief PS flash then restore
    break
  fi
  sleep 0.05
done

[[ -n "$ovid" ]] && kill "$ovid" 2>/dev/null || true
[[ -n "$ovid" ]] && wait "$ovid" 2>/dev/null || true
exit 0

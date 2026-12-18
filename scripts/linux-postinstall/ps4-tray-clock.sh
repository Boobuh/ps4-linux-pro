#!/usr/bin/env bash
# Launcher for isolated mid-tray clock (see ps4-tray-clock.py).
# Keep thin: never install this file as ps4-tray-clock.py (Python will SyntaxError).
set -euo pipefail
uid="$(id -u)"
bin="${PS4_TRAY_CLOCK_BIN:-/usr/local/bin/ps4-tray-clock.py}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
mkdir -p "$XDG_RUNTIME_DIR"
[[ -f "$bin" ]] || exit 0

export DISPLAY="${DISPLAY:-:0}"
# Follow system language (lang-config → /etc/locale.conf). Do not force uk_UA.
if [[ -z "${LC_TIME:-}" && -z "${LC_ALL:-}" && -r /etc/locale.conf ]]; then
  # shellcheck disable=SC1091
  set -a
  # shellcheck source=/dev/null
  . /etc/locale.conf
  set +a
  export LC_TIME="${LC_TIME:-${LANG:-}}"
fi
# NEVER-AGAIN: empty ~/.Xauthority after reboot breaks Gtk — unset for local :0.
if [[ -n "${XAUTHORITY:-}" ]] && [[ ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
default_xa="${HOME:-/home/psxita}/.Xauthority"
if [[ -z "${XAUTHORITY:-}" ]] && [[ -f "$default_xa" ]] && [[ ! -s "$default_xa" ]]; then
  unset XAUTHORITY
fi

# Already running + mapped? (NEVER-AGAIN 2026-12-18: pgrep alone left IsUnmapped zombies)
_clock_viewable() {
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
except SystemExit:
    raise
except Exception:
    raise SystemExit(1)
PY
}
if pgrep -u "$uid" -f '/usr/bin/python3 .*/ps4-tray-clock\.py|python3 .*/ps4-tray-clock\.py' >/dev/null 2>&1; then
  if _clock_viewable; then
    exit 0
  fi
  # Process up, window gone — drop flock and relaunch
  pkill -u "$uid" -f 'python.*ps4-tray-clock\.py' 2>/dev/null || true
  rm -f "${XDG_RUNTIME_DIR}/ps4-tray-clock.lock" 2>/dev/null || true
  sleep 0.2
fi

for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.4
done

trap '' HUP
exec /usr/bin/python3 -u "$bin" "$@"

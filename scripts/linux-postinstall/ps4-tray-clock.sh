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

# Already running? (real python only)
if pgrep -u "$uid" -f '/usr/bin/python3 .*/ps4-tray-clock\.py|python3 .*/ps4-tray-clock\.py' >/dev/null 2>&1; then
  exit 0
fi

for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.4
done

trap '' HUP
exec /usr/bin/python3 -u "$bin" "$@"

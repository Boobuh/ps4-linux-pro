#!/usr/bin/env bash
# Root: replace /usr/bin/blueman-tray with noop so applet never docks a second icon.
# Re-run after pacman -S blueman (restores upstream binary).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

REAL=/usr/bin/blueman-tray
BAK_DIR=/usr/lib/ps4
BAK="$BAK_DIR/blueman-tray.real"
NOOP_SRC="${1:-}"
MARKER="PS4-NO-DOCK-TRAY"

install -d -m755 "$BAK_DIR" /usr/local/share/ps4

# Prefer shipped noop script
if [[ -z "$NOOP_SRC" || ! -f "$NOOP_SRC" ]]; then
  for c in \
    /usr/local/share/ps4/ps4-blueman-tray-noop.sh \
    /ps4hdd/system/boot/ps4-blueman-tray-noop.sh \
    "$(dirname "$0")/ps4-blueman-tray-noop.sh"
  do
    [[ -f "$c" ]] && NOOP_SRC=$c && break
  done
fi
[[ -f "$NOOP_SRC" ]] || { echo "missing ps4-blueman-tray-noop.sh" >&2; exit 1; }

SHARE=/usr/local/share/ps4/ps4-blueman-tray-noop.sh
if [[ "$(readlink -f "$NOOP_SRC" 2>/dev/null || echo "$NOOP_SRC")" != \
      "$(readlink -f "$SHARE" 2>/dev/null || echo "$SHARE")" ]]; then
  install -m755 "$NOOP_SRC" "$SHARE"
fi
cp -f "$SHARE" /ps4hdd/system/boot/ps4-blueman-tray-noop.sh 2>/dev/null || true

if [[ -e "$REAL" ]] && ! grep -q "$MARKER" "$REAL" 2>/dev/null; then
  # Preserve upstream once (for emergency restore / package cmp)
  if [[ ! -f "$BAK" ]] || ! cmp -s "$REAL" "$BAK" 2>/dev/null; then
    cp -a "$REAL" "$BAK"
  fi
fi

install -m755 "$SHARE" "$REAL"
# Also shadow any accidental PATH hits
install -m755 "$SHARE" /usr/local/bin/blueman-tray

# Kill any already-docked tray process (applet DBus stays)
pkill -x blueman-tray 2>/dev/null || true
pkill -f '/usr/bin/blueman-tray' 2>/dev/null || true

echo "OK: blueman-tray diverted to noop (Dock icon disabled; applet DBus kept)"

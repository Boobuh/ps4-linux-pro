#!/usr/bin/env bash
# 2026-12-22 (user): stock Bluetooth tray icon is BACK. Name kept because
# ps4-blueman-backend.sh / dock-forbid call it; it now RESTORES the real
# /usr/bin/blueman-tray (was diverted to a noop to avoid a duplicate icon next to our
# old Bluetooth TrayButton, which is gone). Root. Idempotent.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
REAL=/usr/bin/blueman-tray
BAK=/usr/lib/ps4/blueman-tray.real
MARKER="PS4-NO-DOCK-TRAY"
if grep -q "$MARKER" "$REAL" 2>/dev/null; then
  if [[ -f "$BAK" ]] && ! grep -q "$MARKER" "$BAK"; then
    install -m755 "$BAK" "$REAL"
  else
    echo "WARN: no upstream backup — run: pacman -S blueman" >&2
  fi
fi
if grep -q "$MARKER" /usr/local/bin/blueman-tray 2>/dev/null; then
  rm -f /usr/local/bin/blueman-tray
fi
echo "OK: real blueman-tray in place"

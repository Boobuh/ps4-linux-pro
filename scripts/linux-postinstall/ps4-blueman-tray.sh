#!/usr/bin/env bash
# Legacy name — MUST NOT dock a StatusIcon.
# Real blueman-tray is diverted to noop (ps4-blueman-divert-tray.sh).
# Kept so any old StartupCommand / docs calling this path stay safe.
exec /usr/local/share/ps4/ps4-blueman-tray-noop.sh 2>/dev/null || exit 0

#!/usr/bin/env bash
# shellcheck disable=SC2016  # patterns are literal grep regexes
# Stock tray applets (user 2026-12-22): nm-applet, pasystray, blueman-tray dock again.
# Was: NEVER-AGAIN foreign Dock icons (shortcuts-only tray) — policy reversed by the user.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
P="$REPO/scripts/linux-postinstall"
fail=0
need() { if grep -qE "$2" "$1"; then echo "OK: $3"; else echo "FAIL: $3"; fail=1; fi; }
deny() { if grep -qE "$2" "$1"; then echo "FAIL: $3"; fail=1; else echo "OK: $3"; fi; }
need "$P/ps4-tray-jwmrc-sot.py" 'STOCK_APPLET_LINES = .*nm-applet.*pasystray' 'generator starts nm-applet + pasystray'
need "$P/ps4-tray-dock-forbid.sh" 'rm -f .*PS4-TRAY-SHORTCUTS-ONLY' 'dock-forbid now removes the shortcuts-only flag'
deny "$P/ps4-tray-dock-forbid.sh" 'sed -i' 'dock-forbid no longer strips applet lines from jwmrc'
need "$P/ps4-blueman-divert-tray.sh" 'install -m755 "\$BAK" "\$REAL"' 'divert script restores the real blueman-tray'
deny "$P/ps4-blueman-backend.sh" 'pkill .*blueman-tray' 'backend never kills blueman-tray'
deny "$P/ps4-tray-order-lock.sh" 'pkill -u "\$uid" -x "\$match"' 'order-lock never kills stock applets'
need "$P/ps4-tray-order-lock.sh" 'clear_dock_plugs\(\) \{' 'order-lock has clear_dock_plugs'
deny "$P/ps4-tray-order-lock.sh" 'create_resource_object\("window", wid\)\.destroy' 'clear_dock_plugs does not destroy Dock icons'
exit $fail

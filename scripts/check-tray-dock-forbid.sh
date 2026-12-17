#!/usr/bin/env bash
# NEVER-AGAIN: foreign Dock StatusIcons must stay dead (shortcuts-only tray).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

need_file() {
  local f=$1
  [[ -f "$REPO/$f" ]] || { echo "FAIL missing $f"; fail=1; return; }
  echo "OK $f"
}

need_file scripts/linux-postinstall/ps4-tray-dock-forbid.sh
need_file scripts/linux-postinstall/ps4-blueman-divert-tray.sh
need_file scripts/linux-postinstall/ps4-blueman-tray-noop.sh

# Wrappers must be hard noops (not exec real applets)
for f in \
  scripts/linux-postinstall/ps4-nm-applet.sh \
  scripts/linux-postinstall/ps4-pasystray.sh
do
  if grep -qE 'exec /(usr/bin/)?(nm-applet|pasystray)' "$REPO/$f"; then
    echo "FAIL $f still execs Dock applet"
    fail=1
  elif grep -q 'PS4-NO-DOCK-TRAY\|exit 0' "$REPO/$f"; then
    echo "OK $f noop"
  else
    echo "FAIL $f missing noop marker"
    fail=1
  fi
done

# Legacy applets must self-exit under shortcuts-only
for f in \
  scripts/linux-postinstall/ps4-lan-tray-applet.py \
  scripts/linux-postinstall/ps4-wifi-tray-applet.py \
  scripts/linux-postinstall/ps4-lightshot-tray-applet.py
do
  if grep -q 'PS4-TRAY-SHORTCUTS-ONLY' "$REPO/$f" && grep -q 'sys.exit(0)' "$REPO/$f"; then
    echo "OK $f self-forbid"
  else
    echo "FAIL $f missing shortcuts-only guard"
    fail=1
  fi
done

# desktop-pre must call dock-forbid
if grep -q 'ps4-tray-dock-forbid' "$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"; then
  echo "OK desktop-pre calls dock-forbid"
else
  echo "FAIL desktop-pre missing dock-forbid"
  fail=1
fi

# Must not reintroduce "keep oldest nm-applet/pasystray" prune-as-start pattern
if grep -q 'keep oldest nm-applet\|exec /usr/bin/nm-applet\|exec /usr/bin/pasystray' \
  "$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"; then
  echo "FAIL desktop-pre still starts nm-applet/pasystray"
  fail=1
else
  echo "OK desktop-pre does not start nm/pasystray"
fi

# order-lock must not kill blueman-applet (DBus) but must kill tray polluters
if grep -q 'blueman-applet' "$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh" \
  && grep -E 'pkill.*blueman-applet' "$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh" >/dev/null; then
  echo "FAIL order-lock still pkills blueman-applet"
  fail=1
else
  echo "OK order-lock keeps blueman-applet"
fi
if grep -q 'blueman-tray\|nm-applet\|pasystray' "$REPO/scripts/linux-postinstall/ps4-tray-order-lock.sh"; then
  echo "OK order-lock reaps foreign tray procs"
else
  echo "FAIL order-lock missing foreign tray reap"
  fail=1
fi

exit "$fail"

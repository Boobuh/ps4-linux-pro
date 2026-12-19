#!/usr/bin/env bash
# Gate: golden BT snapshot + restore entrypoint + tray menu adapter parse fix.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN="$ROOT/scripts/linux-postinstall/assets/psxitarch-safe-default/bluetooth-golden"
MENU="$ROOT/scripts/linux-postinstall/ps4-bluetooth-tray-menu.py"
RESTORE="$ROOT/scripts/linux-postinstall/restore-bluetooth-golden-ps4.sh"

[[ -f "$GOLDEN/BLUETOOTH-GOLDEN-MANIFEST.txt" ]] || {
  echo "missing $GOLDEN/BLUETOOTH-GOLDEN-MANIFEST.txt" >&2
  exit 1
}
[[ -x "$RESTORE" ]] || chmod +x "$RESTORE"
grep -q '_bt_field' "$MENU" || {
  echo "ps4-bluetooth-tray-menu.py missing _bt_field (tab-indented bluetoothctl)" >&2
  exit 1
}
grep -q '_adapter_powered_dbus' "$MENU" || {
  echo "ps4-bluetooth-tray-menu.py missing D-Bus adapter Powered check" >&2
  exit 1
}
for f in ps4-bluetooth-tray-menu.py ps4-playstation-bt-icons.sh fix-bluetooth-ps4.sh; do
  [[ -f "$GOLDEN/bin/$f" ]] || {
    echo "golden bin missing $f" >&2
    exit 1
  }
done
cmp -s "$MENU" "$GOLDEN/bin/ps4-bluetooth-tray-menu.py" || {
  echo "golden bin ps4-bluetooth-tray-menu.py out of sync with repo — refresh golden" >&2
  exit 1
}
echo "OK check-bluetooth-golden"
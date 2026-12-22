#!/usr/bin/env bash
# Restore Bluetooth to the golden snapshot (tray flyout, PlayStation names/icons, blueman backend).
#
# Usage:
#   sudo bash restore-bluetooth-golden-ps4.sh [user]
#
# Sources (first valid manifest wins):
#   1) repo …/assets/psxitarch-safe-default/bluetooth-golden/
#   2) /ps4hdd/system/boot/bluetooth-golden/
#   3) /usr/local/share/ps4-linux-pro/bluetooth-golden/
#
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
HDD=/ps4hdd/system/boot
DATA=/data/linux/boot
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
STAMP=$(date +%Y%m%d%H%M%S)

echo "=== restore-bluetooth-golden-ps4 $(date -Is 2>/dev/null || date) user=$U ==="

pick_golden() {
  local d
  for d in \
    "$SCRIPT_DIR/assets/psxitarch-safe-default/bluetooth-golden" \
    "$HDD/bluetooth-golden" \
    "$DATA/bluetooth-golden" \
    /usr/local/share/ps4-linux-pro/bluetooth-golden
  do
    [[ -f "$d/BLUETOOTH-GOLDEN-MANIFEST.txt" && -d "$d/bin" ]] || continue
    echo "$d"
    return 0
  done
  return 1
}

GOLDEN=$(pick_golden) || {
  echo "ERROR: no bluetooth-golden tree (need BLUETOOTH-GOLDEN-MANIFEST.txt + bin/)" >&2
  exit 1
}
echo "golden: $GOLDEN"

install -d /usr/local/bin /usr/local/sbin /usr/local/share/ps4-linux-pro
cp -a "$GOLDEN" /usr/local/share/ps4-linux-pro/bluetooth-golden
for d in "$HDD" "$DATA"; do
  [[ -d "$d" ]] || continue
  rm -rf "$d/bluetooth-golden"
  cp -a "$GOLDEN" "$d/bluetooth-golden"
done

install_one() {
  local src=$1 dest=$2
  [[ -f "$src" ]] || { echo "WARN missing $src" >&2; return 0; }
  install -m755 "$src" "$dest"
}

B="$GOLDEN/bin"
install_one "$B/ps4-bluetooth-tray-menu.py" /usr/local/bin/ps4-bluetooth-tray-menu.py
install_one "$B/ps4-bluetooth-gui.sh" /usr/local/bin/ps4-bluetooth-gui
install_one "$B/ps4-bluetooth-tray-jwm-menu" /usr/local/bin/ps4-bluetooth-tray-jwm-menu
install_one "$B/ps4-bt-adapter.sh" /usr/local/bin/ps4-bt-adapter.sh
install_one "$B/ps4-bt-device.sh" /usr/local/bin/ps4-bt-device.sh
install_one "$B/ps4-tray-shortcut.sh" /usr/local/bin/ps4-tray-shortcut.sh
install_one "$B/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh
install_one "$B/ps4-playstation-bt-icons.sh" /usr/local/sbin/ps4-playstation-bt-icons.sh
install_one "$B/ps4-bt-autoreconnect.sh" /usr/local/sbin/ps4-bt-autoreconnect.sh
install_one "$B/fix-bluetooth-ps4.sh" /usr/local/sbin/fix-bluetooth-ps4.sh
install_one "$B/ps4-bt-input-conf.sh" /usr/local/sbin/ps4-bt-input-conf.sh  # ClassicBondedOnly=false guard (2026-12-22)
install -m755 "$0" /usr/local/sbin/restore-bluetooth-golden-ps4.sh
cp -f "$0" "$HDD/restore-bluetooth-golden-ps4.sh" 2>/dev/null || true

# PlayStation icons + Blueman patch + Alias pass (icons live next to script in golden tree)
export PS4_BT_GOLDEN_ICONS="$GOLDEN/icons"
PS4_BT_ICON_DIR="$GOLDEN/icons" bash "$GOLDEN/bin/ps4-playstation-bt-icons.sh" "$U" \
  || PS4_BT_ICON_DIR="$GOLDEN/icons" bash /usr/local/sbin/ps4-playstation-bt-icons.sh "$U" \
  || true

# Daemon, polkit, autostart, JWM hooks (idempotent)
if [[ -x /usr/local/sbin/fix-bluetooth-ps4.sh ]]; then
  bash /usr/local/sbin/fix-bluetooth-ps4.sh "$U"
fi

if [[ -x /usr/local/sbin/ps4-bt-autoreconnect.sh ]]; then
  install -d /etc/systemd/system
  cat >/etc/systemd/system/ps4-bt-autoreconnect.service <<'UNIT'
[Unit]
# Trigger-only (2026-12-22): started by 99-ps4-bt-heal.rules (device link up) and ps4-bt-heal.sh
# (controller back after boot/card reset). No RemainAfterExit (later starts would be ignored) and no
# WantedBy (bluetoothctl must never block the boot/desktop path — PS4-AGENT-NEVER-BREAK).
Description=PS4 Bluetooth: trust + reconnect every paired device
After=bluetooth.service
Wants=bluetooth.service
StartLimitIntervalSec=300
StartLimitBurst=10

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 3
ExecStart=/usr/local/sbin/ps4-bt-autoreconnect.sh
TimeoutStartSec=3min
UNIT
rm -f /etc/systemd/system/multi-user.target.wants/ps4-bt-autoreconnect.service  # old boot-path install
  systemctl daemon-reload 2>/dev/null || true
  fi

echo "OK-$STAMP" >/usr/local/share/ps4-linux-pro/PS4-BLUETOOTH-GOLDEN.ok
cp -f /usr/local/share/ps4-linux-pro/PS4-BLUETOOTH-GOLDEN.ok "$HDD/PS4-BLUETOOTH-GOLDEN.ok" 2>/dev/null || true
cp -f /usr/local/share/ps4-linux-pro/PS4-BLUETOOTH-GOLDEN.ok "$DATA/PS4-BLUETOOTH-GOLDEN.ok" 2>/dev/null || true

echo "OK — Bluetooth golden restored (see docs/PS4-BLUETOOTH-TRAY.md)"
echo "Verify: bluetoothctl show | grep Powered; tray LMB → adapter On; Alias DualShock 4"
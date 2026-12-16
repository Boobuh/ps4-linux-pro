#!/usr/bin/env bash
# Freeze current start-menu + tray SoT as the permanent safe restore point.
# Thin wrapper around ps4-jwmrc-failsafe.sh snapshot (single authority).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
HDD=/ps4hdd/system/boot

echo "=== snapshot-jwm-tray-safe $(date -Is 2>/dev/null || date) ==="

# Ensure latest failsafe + tray SoT bits are installed (skip same-file / missing)
install -d /usr/local/sbin /usr/local/share/ps4 "$HDD"
_inst() {
  local src=$1 dest=$2 mode=${3:-755}
  [[ -f "$src" ]] || return 0
  [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" == \
     "$(readlink -f "$dest" 2>/dev/null || echo "$dest")" ]] && return 0
  install -m"$mode" "$src" "$dest"
}
_inst "$SCRIPT_DIR/ps4-jwmrc-failsafe.sh" /usr/local/sbin/ps4-jwmrc-failsafe.sh
_inst "$SCRIPT_DIR/ps4-tray.conf" /usr/local/share/ps4/ps4-tray.conf 644
_inst "$HDD/ps4-tray.conf" /usr/local/share/ps4/ps4-tray.conf 644
_inst "$SCRIPT_DIR/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
_inst "$SCRIPT_DIR/ps4-tray-apply.sh" /usr/local/sbin/ps4-tray-apply.sh
_inst "$SCRIPT_DIR/ps4-tray-jwmrc-sot.py" /usr/local/sbin/ps4-tray-jwmrc-sot.py

# Normalize live jwmrc to SoT wiring before snapshot
if [[ -x /usr/local/sbin/ps4-tray-jwmrc-sot.py ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
  [[ -n "$H" ]] || H=/home/psxita
  python3 /usr/local/sbin/ps4-tray-jwmrc-sot.py \
    "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT} 2>/dev/null || true
  chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true
fi

/usr/local/sbin/ps4-jwmrc-failsafe.sh install "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh status "$U" || true

cp -f /usr/local/sbin/ps4-jwmrc-failsafe.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/share/ps4/ps4-tray.conf "$HDD/" 2>/dev/null || true
_inst "$0" /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
cp -f /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh "$HDD/" 2>/dev/null || true

echo "OK — safe default frozen (start menu + tray). Restore: sudo ps4-jwmrc-failsafe.sh"
exit 0

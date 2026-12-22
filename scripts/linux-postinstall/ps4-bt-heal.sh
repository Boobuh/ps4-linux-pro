#!/usr/bin/env bash
# Self-heal the PS4 Marvell 88W8897 Bluetooth (SDIO fn2, btmrvl_sdio). Root.
# Why (2026-12-22, 3 boots in a row): hours after boot the shared Wi-Fi firmware hangs in
# power-save (mwifiex "Timeout cmd id = 0xa4", "FW is in bad state") → driver resets the whole SDIO
# card → Bluetooth re-probes and fails ("module_cfg_cmd(f1) failed") → hci0 half-registered, btmgmt
# lists 0 controllers, bluetoothctl "No default controller available", tray "won't turn on".
# Fix: rebind ONLY fn2 (Wi-Fi fn1 untouched). Event-driven: 99-ps4-bt-heal.rules starts
# ps4-bt-heal.service on every btmrvl bind / hci add (boot coldplug + every card reset); idempotent.
set -uo pipefail
log() { echo "ps4-bt-heal: $*"; }
DRV=/sys/bus/sdio/drivers/btmrvl_sdio

# btmgmt prints NOTHING when stdin is closed (systemd: /dev/null) — keep a pipe open (proven
# 2026-12-22: first version "FAILED" 3× while the controller was already back). Kernel mgmt, so it
# works before bluetoothd is up.
controller_ok() {
  local out
  out=$(sleep 3 | timeout 10 btmgmt info 2>/dev/null || true)
  grep -q '^hci[0-9]*:' <<<"$out"
}
bt_func() { # SDIO function bound to btmrvl (bound) or the card's fn2 (unbound)
  local f
  f=$(find "$DRV" -maxdepth 1 -name 'mmc*' -printf '%f\n' 2>/dev/null | head -1)
  [[ -n "$f" ]] || f=$(find /sys/bus/sdio/devices -maxdepth 1 -name 'mmc*:2' -printf '%f\n' 2>/dev/null | head -1)
  echo "$f"
}

# Paired Sony pads need ClassicBondedOnly=false (else "security block" → blink + off). Idempotent;
# bluetooth.service also runs it as ExecStartPre (2026-12-22).
[[ -x /usr/local/sbin/ps4-bt-input-conf.sh ]] && /usr/local/sbin/ps4-bt-input-conf.sh || true

exec 9>/run/ps4-sdio-heal.lock          # shared with ps4-wifi-heal (same SDIO card)
flock -w 240 9 || { log "another SDIO heal still running — skip"; exit 0; }
sleep "${PS4_BT_HEAL_SETTLE:-8}"   # let btmrvl finish init and bluetoothd attach
for try in 1 2 3; do
  if controller_ok; then
    ((try > 1)) && log "controller back after $((try - 1)) rebind(s)"
    timeout 10 bluetoothctl power on >/dev/null 2>&1 || true
    log "OK: $(timeout 10 bluetoothctl show 2>/dev/null | grep -E 'Powered' | xargs)"
    # Controller is (back) up → trust + reconnect every paired device.
    systemctl --no-block start ps4-bt-autoreconnect.service 2>/dev/null || true
    exit 0
  fi
  fn=$(bt_func)
  if [[ -z "$fn" ]]; then
    log "no Bluetooth SDIO function present (card gone?) — nothing to rebind"
    exit 0
  fi
  log "no usable controller (try $try) → rebinding btmrvl_sdio on $fn"
  [[ -e "$DRV/$fn" ]] && echo "$fn" >"$DRV/unbind" 2>/dev/null
  sleep 2
  echo "$fn" >"$DRV/bind" 2>/dev/null || log "bind $fn failed"
  sleep 10
done
controller_ok && { log "OK after 3rd rebind"; exit 0; }
log "FAILED: controller still missing after 3 rebinds (needs a reboot)"
exit 1

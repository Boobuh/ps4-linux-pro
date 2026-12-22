#!/usr/bin/env bash
# Self-heal PS4 Marvell 88W8897 Wi-Fi (SDIO fn1, mwifiex_sdio) after a firmware hang. Root.
# Why (2026-12-22, 3 boots in a row): FW hangs (cmd 0xa4 timeout, power-save) → driver resets the
# SDIO card → mlan0 never comes back (and Bluetooth fn2 fails too → ps4-bt-heal).
# FAIL-SAFE (ps4-net-failsafe.mdc): acts ONLY when the card has NO Wi-Fi netdev at all, so it can
# never drop a working Wi-Fi/SSH path. Never touches eth0, never restarts/kills NetworkManager /
# wpa_supplicant / dhcpcd, never modifies an active profile, never `nmcli connect` while any global
# IPv4 exists (NM autoconnect brings the profile up). Event-driven: 99-ps4-wifi-heal.rules.
set -uo pipefail
log() { echo "ps4-wifi-heal: $*"; }
DRV=/sys/bus/sdio/drivers/mwifiex_sdio
[[ -e /etc/ps4-wifi-heal.disable ]] && { log "disabled by /etc/ps4-wifi-heal.disable"; exit 0; }
# One heal at a time across Wi-Fi AND Bluetooth (same card; 2026-12-22 a udev-started run overlapped
# a manual one → two rebinds at once).
exec 9>/run/ps4-sdio-heal.lock
flock -w 240 9 || { log "another SDIO heal still running — skip"; exit 0; }

wifi_fn() {
  local f
  f=$(find "$DRV" -maxdepth 1 -name 'mmc*' -printf '%f\n' 2>/dev/null | head -1)
  [[ -n "$f" ]] || f=$(find /sys/bus/sdio/devices -maxdepth 1 -name 'mmc*:1' -printf '%f\n' 2>/dev/null | head -1)
  echo "$f"
}
wifi_netdev() { # Wi-Fi netdev(s) on the card's fn1, e.g. mlan0
  local fn=$1 d
  [[ -n "$fn" ]] || return 0
  for d in "/sys/bus/sdio/devices/$fn/net"/mlan* "/sys/bus/sdio/devices/$fn/net"/wlan*; do
    [[ -e "$d" ]] && { echo "${d##*/}"; return 0; }
  done
}

sleep "${PS4_WIFI_HEAL_SETTLE:-20}"   # driver may still be re-probing after its own card reset
fn=$(wifi_fn)
[[ -n "$fn" ]] || { log "no Wi-Fi SDIO function present (card gone?) — nothing to do"; exit 0; }
dev=$(wifi_netdev "$fn")
if [[ -n "$dev" ]]; then
  log "OK: $dev present on $fn — not touching it"
  exit 0
fi
wait_netdev() { local _; for _ in $(seq 1 15); do sleep 2; dev=$(wifi_netdev "$fn"); [[ -n "$dev" ]] && return 0; done; return 1; }
healed() {
  log "OK: $dev back ($1) — NetworkManager autoconnect takes it from here"
  systemctl --no-block start ps4-bt-heal.service 2>/dev/null || true  # card reset may hit BT (fn2)
  exit 0
}

# Step 1 (cheap): rebind the driver. Helps when the driver failed but the FW is fine. Useless when
# the FW itself is hung: probe says "WLAN FW already running! Skip FW dnld" then cmd 0xa9 times out
# (proven 2026-12-22) — so only ONE try.
log "no Wi-Fi netdev on $fn → rebinding mwifiex_sdio"
[[ -e "$DRV/$fn" ]] && echo "$fn" >"$DRV/unbind" 2>/dev/null
sleep 3
echo "$fn" >"$DRV/bind" 2>/dev/null || log "bind $fn failed"
wait_netdev && healed "driver rebind"

# Step 2: power-cycle the card by re-initialising its SD host (PCI 0000:00:14.3, sdhci-pci; carries
# ONLY mmc0 = this Wi-Fi/BT card — Ethernet 14.1 / USB 14.7 are separate functions). Forces a fresh
# FW download. Opt-in until proven on this kernel: touch /etc/ps4-wifi-heal.allow-host-reset
HOST=0000:00:14.3 SDHCI=/sys/bus/pci/drivers/sdhci-pci
if [[ -e /etc/ps4-wifi-heal.allow-host-reset && -e "$SDHCI/$HOST" ]]; then
  log "FW hung → power-cycling SD host $HOST (Wi-Fi + Bluetooth card)"
  echo "$HOST" >"$SDHCI/unbind" 2>/dev/null
  sleep 3
  echo "$HOST" >"$SDHCI/bind" 2>/dev/null || log "sdhci bind $HOST failed"
  sleep 5
  fn=$(wifi_fn)
  [[ -n "$fn" ]] && wait_netdev && healed "SD host power-cycle"
else
  log "FW hung; host power-cycle not enabled (/etc/ps4-wifi-heal.allow-host-reset) — leaving it"
fi
log "FAILED: Wi-Fi netdev still missing after 3 rebinds (needs a reboot; Ethernet unaffected)"
systemctl --no-block start ps4-bt-heal.service 2>/dev/null || true
exit 1

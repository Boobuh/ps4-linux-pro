#!/usr/bin/env bash
# Report Baikal built-in Ethernet readiness (PCI 104d:90d8 / MTS GBE).
set -euo pipefail
echo "=== PS4 Baikal LAN status $(date -Is 2>/dev/null || date) ==="
echo "kernel: $(uname -r)"
echo
echo "-- PCI --"
lspci -nn -s 00:14.1 2>/dev/null || lspci -nn | grep -i '90d8\|Ethernet' || true
DEV=/sys/bus/pci/devices/0000:00:14.1
if [[ -d "$DEV" ]]; then
  echo "modalias: $(cat "$DEV/modalias" 2>/dev/null || true)"
  if [[ -e "$DEV/driver" ]]; then
    echo "driver: $(basename "$(readlink -f "$DEV/driver")")"
  else
    echo "driver: NONE (unbound)"
  fi
else
  echo "PCI 00:14.1 missing"
fi
echo
echo "-- netdevs (ethernet) --"
ip -br link | grep -E 'eth|enp|eno' || echo "(no eth*/en* interfaces)"
nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null | grep ethernet || echo "(nmcli: no ethernet device)"
echo
echo "-- diagnosis --"
if ip -br link | grep -qE '^(eth|enp|eno)'; then
  echo "OK: ethernet netdev present — dual-net/NM can take over for LAN SSH."
  ip -4 -br addr show scope global | grep -E 'eth|enp|eno' || echo "(no IPv4 on ethernet yet — plug cable / nmcli connect)"
  exit 0
fi
if [[ -e "$DEV/driver" ]]; then
  echo "Driver bound but no netdev — check dmesg for MTS/ps4_gbe errors."
  dmesg | grep -iE 'mts|ps4_gbe|sky2|90d8' | tail -20 || true
  exit 1
fi
cat <<'MSG'
BLOCKED: Baikal GBE (104d:90d8) needs the MTS/ps4_gbe kernel driver.
  - neocine sky2 is for Marvell Yukon (Aeolia/Belize), NOT Baikal MTS silicon
  - stock 5.4.247-neocine has no MTS driver → no eth0 → no LAN SSH
  - userspace is ready: NM profile ps4-ethernet + ps4-dual-net.service
  - fix: rebuild bzImage with vendor/ps4-mts-linux-driver (see docs/PS4-BAIKAL-LAN.md)
MSG
exit 2

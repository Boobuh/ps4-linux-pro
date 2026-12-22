#!/bin/sh
# Runs as ExecStartPre of bluetooth.service (drop-in ps4-input-conf.conf), i.e. before bluetoothd reads
# /etc/bluetooth/input.conf, on every boot.
# Why (2026-12-22): after an image rebuild input.conf was missing, so BlueZ 5.61 used ClassicBondedOnly=true.
# A DualSense/DS4 opens its HID control channel (PSM 17) ~30 ms before encryption is up → BlueZ answers
# "Connection refused - security block" → the pad blinks and turns off; paired pads never reconnect.
# Idempotent; rewrites only when a required key is wrong or missing. Never blocks boot (exit 0).
f=/etc/bluetooth/input.conf
want='[General]
UserspaceHID=false
ClassicBondedOnly=false
IdleTimeout=0'
if [ -f "$f" ] && grep -qx 'ClassicBondedOnly=false' "$f" && grep -qx 'UserspaceHID=false' "$f" \
   && grep -qx 'IdleTimeout=0' "$f" && grep -qx '\[General\]' "$f"; then
  exit 0
fi
mkdir -p /etc/bluetooth
[ -f "$f" ] && cp -f "$f" "$f.ps4-bak" 2>/dev/null
printf '%s\n' "$want" >"$f.tmp" && mv -f "$f.tmp" "$f"
echo "ps4-bt-input-conf: wrote $f (ClassicBondedOnly=false)" | logger -t ps4-bt-input-conf 2>/dev/null || true
exit 0

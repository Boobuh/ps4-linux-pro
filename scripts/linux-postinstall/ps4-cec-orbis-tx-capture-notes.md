# Orbis-side CEC TX capture notes

Companion to `docs/PS4-HDMI-CEC.md` → **Offline TX map hunt**.

## Why

Linux SMBus fill works; kick wedges ICC. Public RE (f0f) never published MN864729 TX regs.
Orbis EMC already knows the sequence — capture it there.

**Hardware: Baikal Pro** — no public Baikal EMC decrypt keys. Do **not** expect `tmp/ps4-ic-fw` EMC blobs to open. Prefer UART / I2C sniff on-console over FW RE.

## Minimum kit

- Baikal Pro with Device Link working under Orbis
- EMC UART (southbridge TX/RX/GND) @ 115200 — see psdevwiki Internal / Southbridge
- Ability to `uareq1`/`uareq2` (A_AUTH) for `hdmiw` / privileged `cec` if locked
- Optional: LA on MN864729 I2C (slave `0x7A`) during Sync TX

## Capture checklist

- [ ] Orbis: Settings → System → **HDMI Device Link** ON
- [ ] UART: `version`, `hdmistate`, `cec` (probe help output)
- [ ] Enable any CEC / chipcomm logging (`cclog`, `cec`, …)
- [ ] Baseline: dump encoder window via `hdmir` if usable (addrs TBD from help)
- [ ] Switch TV away from PS4; trigger Orbis→TV input (power/home/game launch)
- [ ] Save full UART log + timestamps
- [ ] If LA: save SMBus transactions to `0x7A` during the same window
- [ ] Drop logs under `tmp/cec-orbis-uart-*.txt` and update the Experiment log

## What to extract from the log

Look for ordered writes resembling:

1. N data bytes into a contiguous window (Linux heuristic `0x50+`)
2. A length byte
3. A **control/kick** write that is *not* an IRQ clear on page `0x10`

Do **not** port candidates into Linux `tx_mode=2` until the Orbis sequence is reproduced RO-safe (fill-only first).

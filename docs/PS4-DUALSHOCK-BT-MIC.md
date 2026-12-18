# DualShock Bluetooth mic / chat audio — goal (Orbis → Arch)

**Status:** Goal only (2026-12-18). Not implemented on Arch yet.  
**Hardware:** Baikal Pro; DualShock 4 / DualSense over Bluetooth (see `docs/PS4-BLUETOOTH-TRAY.md` for HID pairing).

## Goal

Match **Orbis** behavior: DualShock (and DualSense) **Bluetooth headset path** — game/chat audio out + **mic in** — under Arch, so voice chat / party-style use works without a separate USB headset when the pad is the BT audio device.

## Why investigate Orbis first

Same discipline as HDMI CEC: do **not** guess BlueZ/`pipewire`/`pulse` profiles in the dark. Orbis already owns:

- Pad as HID **and** optional HSP/HFP (or vendor SCO) audio
- Mic clocking / button mute / routing vs HDMI TV speakers
- Southbridge / Torus BT stack vs APU userspace

Document that path, then map to Linux (BlueZ + PipeWire/Pulse + UCM if needed).

## Investigation checklist (Orbis / RE)

- [ ] What profile Orbis uses for pad mic (HSP 1.2, HFP, proprietary over HID, SCO via Torus)
- [ ] Whether mic is on the same ACL as HID or a second BT connection
- [ ] Syscon / Torus / EMC involvement vs pure APU BlueZ-like stack
- [ ] How Orbis switches: TV speakers ↔ pad speaker/mic (game vs chat mix)
- [ ] DualShock 4 vs DualSense differences (`09CC` / `0CE6` etc.)
- [ ] Any GoldHEN / homebrew that dumps BT audio endpoints while a call/mic is active

## Arch implementation target (later)

- [ ] Pad paired + HID (already: `ps4-dualshock-fix.sh`)
- [ ] BlueZ audio profile connected when user wants mic/chat
- [ ] PipeWire/Pulse source = pad mic; sink = pad speaker or stay on HDMI with mic-only
- [ ] Tray / Start affordance (shortcuts-only — no random applets)
- [ ] Never break existing BT tray / blueman-manager DBus rules (`ps4-tray-shortcuts-only`)

## Related

- `docs/PS4-BLUETOOTH-TRAY.md` — pairing / icons
- `.cursor/rules/ps4-dualshock-bt-mic-goal.mdc` — agent reminder
- CEC parallel: `docs/PS4-HDMI-CEC.md` (Orbis-first, then Linux)

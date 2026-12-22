# PS4 HDMI — TV input switch (PS5 → PS4) recovery

**Goal:** when the TV switches back to the PS4 from another device (e.g. a PS5), the Linux picture comes back without
the user doing anything.

## What happens (measured 2026-12-22, Baikal Pro, kernel `5.4.247-neocine-1.1-mts-cec`)

- On some switches the TV shows **"signal not supported"** (black) when it comes back to the PS4; on others the picture
  returns by itself. The 720p→1080p `ps4-hdmi-mode-bounce.sh` always fixes it.
- **Linux sees nothing** during the switch: no DRM hotplug uevent, connector stays `connected`, `link-status` stays
  `Good`, ELD unchanged, EDID stays 0 bytes, no amdgpu message (passive 5 min recorder, read-only).
- The old `ps4-hdmi-bravia-heal` loop (in `display-stay-on-ps4.sh`) waits for `Monitor is Off` / `link-status: Bad`,
  which never happens on an input switch, so it cannot heal this.
- SMBus window `@0x3d` `0x50–0x8f` (CEC heuristic map): **no change** between "TV on PS4" and "TV on PS5" (12 min log).
- Bridge **TMONREG `0x7008`** (the register `ps4_bridge_detect()` reads; bit 3 = HPD) over the ICC command queue:
  steady **`0x1c`** while the TV shows the PS4; **flaps `0x1c ↔ 0x18` (bit 2)** while the TV is on the PS5.
  Bit 2 looks like the TV's input/RxSense signal — candidate for true auto-detect (one observation, not yet repeated).
- CEC area CQ `0x806a` toggled `0x00 ↔ 0x09` while on the PS5.

## A — wake bounce (shipped, works)

`ps4-hdmi-wake-bounce.py` + `ps4-hdmi-wake-bounce.service` (installed by `display-stay-on-ps4.sh`):

- First key/button press, mouse move or pad touch after `PS4_WAKE_IDLE` (120 s) without input → one mode bounce
  (~3 s). A pad reconnecting after idle also counts.
- **PS button held 1 s** → bounce now. **Space+Enter** → bounce now (replaces the xinput `ps4-hdmi-space-enter.sh`).
- Runs as root because the DualSense evdev node is `0600 root` (hidden from games); the bounce runs as the desktop
  user. Reads evdev only, never grabs.
- Cost: one 3 s blink after an idle break even when the picture was fine.
- Verified 2026-12-22: wake fired on a touchpad touch after 830 s idle.

`ps4-hdmi-mode-bounce.sh` fix the same day: a lock/ts file owned by the other user (root vs psxita) made every bounce
exit silently. It now falls back to a per-uid state dir.

## B — bridge status bit (in progress)

Plan: read **only TMONREG `0x7008`**, slowly, and bounce when bit 2 goes 0→1 (TV came back to our input).
Best done in the kernel (`ps4_bridge_detect` under the bridge mutex + DRM connector polling), not from userspace.

## NEVER-AGAIN (2026-12-22)

Polling ~120 CQ registers every 2 s from userspace via `/dev/icc` — including the IRQ page `0x10f0–0x10ff` and CEC
buffers `0x8060–0x806f` — **hung the PS4 within ~15 s** (journal stopped being written, SSH died ~90 s later,
no kernel error; user had to reboot). Userspace CQ reads bypass the kernel `ps4_bridge` mutex, and IRQ/RX registers
may clear on read under the EMC. One-shot RO reads were fine before; **looped wide reads are not**.

## To-do queue (user, 2026-12-22: "do all", in this order)

1. **B1 — narrow TMONREG test.** Read only CQ `0x7008`, one read every 5 s, while the user switches PS4 → PS5
   (~30 s) → PS4. Confirm bit 2 (`0x04`) drops/flaps off-input and is steady on-input. Nothing else polled.
2. **B2 — userspace watcher** (if B1 confirms): bounce once when bit 2 returns to steady-on after being off.
   Keep the wake bounce (A) as backup.
3. **B3 — kernel version:** `ps4_bridge` polls TMONREG under its own mutex (e.g. every 2 s), sends a DRM
   hotplug uevent when bit 2 rises; udev → bounce. Needs kernel build + user-approved reboot.
4. **C — CEC via the kernel driver**, not userspace loops: RX from CQ page `0x80` (the old driver read the SMBus
   window, which stays 0), so the TV's Routing Change / Active Source can trigger the bounce and later TX
   (Image View On / Active Source). Only after B3 shares the same bridge-mutex code.

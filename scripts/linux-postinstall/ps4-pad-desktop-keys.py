#!/usr/bin/env python3
"""DualShock 4 → desktop: D-pad = arrow keys, L3 = left click, R3 = right click, left stick = cursor,
right stick = moves the focused window (PS4 Arch, 2026-12-22).

hid-sony gives the DS4 a normal evdev gamepad ("Wireless Controller"); we read it WITHOUT grabbing
(games keep the pad) and feed a virtual keyboard+mouse (ps4_pad_input.DesktopPad), which injects
nothing new while a game window has focus. The DualSense is handled inside ps4-dualsense-touchpad.py
(raw hidraw, kernel 5.4 has no hid-playstation).

Started per input node by udev (72-ps4-dualsense.rules → ps4-pad-desktop-keys@eventN.service);
exits at once for the pad's Touchpad / Motion Sensors nodes, and when the pad disconnects.
Usage: ps4-pad-desktop-keys.py eventN
"""
import sys

from evdev import InputDevice, ecodes as e

from ps4_pad_input import DS4_FACE, DesktopPad


def log(msg):
    print(f"ps4-pad-desktop-keys: {msg}", flush=True)


def main():
    node = sys.argv[1] if len(sys.argv) > 1 else ""
    dev = InputDevice(node if node.startswith("/dev/") else f"/dev/input/{node}")
    caps = dev.capabilities()
    abs_codes = {c for c, _ in caps.get(e.EV_ABS, [])}
    keys = set(caps.get(e.EV_KEY, []))
    if e.ABS_HAT0X not in abs_codes or e.BTN_THUMBL not in keys:
        log(f"{dev.path} ({dev.name}) is not the gamepad node — nothing to do")
        return
    pad = DesktopPad("DualShock 4 Desktop Buttons")
    log(f"{dev.path} ({dev.name}): D-pad → arrows, L3/R3 → clicks, ✕ Enter ○ Esc □ Tab △ Space, sticks → cursor / window")
    hx = hy = 0
    l3 = r3 = False
    face = DS4_FACE                   # hid-sony keymap → cross/circle/square/triangle
    held = {n: False for n in face.values()}
    # stick axes → -1..1 from the device's own range (hid-sony: 0..255)
    axes = {c: info for c, info in caps.get(e.EV_ABS, []) if c in (e.ABS_X, e.ABS_Y, e.ABS_RX, e.ABS_RY)}
    norm = {c: ((i.min + i.max) / 2, max(1, (i.max - i.min) / 2)) for c, i in axes.items()}
    stick = {c: 0.0 for c in axes}
    try:
        for ev in dev.read_loop():
            if ev.type == e.EV_ABS and ev.code == e.ABS_HAT0X:
                hx = ev.value
            elif ev.type == e.EV_ABS and ev.code == e.ABS_HAT0Y:
                hy = ev.value
            elif ev.type == e.EV_KEY and ev.code == e.BTN_THUMBL:
                l3 = bool(ev.value)
            elif ev.type == e.EV_KEY and ev.code == e.BTN_THUMBR:
                r3 = bool(ev.value)
            elif ev.type == e.EV_KEY and ev.code in face:
                held[face[ev.code]] = bool(ev.value)
            elif ev.type == e.EV_ABS and ev.code in stick:
                mid, half = norm[ev.code]
                stick[ev.code] = (ev.value - mid) / half
                continue
            elif ev.type != e.EV_SYN:
                continue
            if ev.type == e.EV_SYN:
                pad.update(up=hy < 0, down=hy > 0, left=hx < 0, right=hx > 0, l3=l3, r3=r3, **held)
                pad.set_sticks(stick.get(e.ABS_X, 0.0), stick.get(e.ABS_Y, 0.0),
                               stick.get(e.ABS_RX, 0.0), stick.get(e.ABS_RY, 0.0))
    except OSError:
        pass                                  # pad disconnected
    finally:
        pad.close()
    log(f"{dev.path} gone — exiting")


if __name__ == "__main__":
    main()

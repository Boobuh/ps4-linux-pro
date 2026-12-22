#!/usr/bin/env python3
"""DualSense touchpad → virtual touchpad, so it works like the DualShock 4's on PS4 Arch.

Why (2026-12-22): kernel 5.4 has no hid-playstation, the DualSense binds to hid-generic and its
touchpad never becomes an input device (the DS4 gets "Wireless Controller Touchpad" from hid-sony).
This reads the raw HID reports from /dev/hidrawN and feeds a uinput touchpad with the DS4 geometry
(1920 wide, 44 units/mm) so X/libinput moves the pointer and scrolls exactly like the DS4 pad.

Clicks (user rule): pad pressed with the finger on the LEFT half → left click, RIGHT half → right
click. The device therefore exposes BTN_LEFT + BTN_RIGHT and is NOT a "buttonpad", so libinput
passes our decision through instead of applying its own click areas.

Desktop buttons (user rules 2026-12-22, shared code in ps4_pad_input.py): D-pad → arrow keys,
L3 → left click, R3 → right click, ✕ Enter, ○ Esc, □ Tab, △ Space (2026-12-23), left stick → cursor, right stick → moves the focused window
(none of it while a game window has focus); mic button → mute toggle like
the PS5, mic LED lit while muted (hardware mic mute bit set too; ps4-dualsense-audio.py keeps the LED
and mutes "DualSense Mic" in PulseAudio from /run/ps4-pad-mic/<pad>).

Started per pad by udev (ENV{SYSTEMD_WANTS} → ps4-dualsense-touchpad@hidrawN.service), stopped by
systemd when the pad disconnects (read error → exit). Usage: ps4-dualsense-touchpad.py hidrawN
Report layout: Linux drivers/hid/hid-playstation.c (struct dualsense_input_report).
"""
import fcntl
import os
import sys
import zlib

from evdev import AbsInfo, UInput, ecodes as e

import time

from ps4_pad_input import DesktopPad, dualsense_face, hat_dirs, read_mic_muted, write_mic_muted
from ps4_uhid_proxy import VirtualPad

W, H, RES = 1920, 1080, 44
BT_FULL, USB_FULL = 0x31, 0x01


def hidiocgfeature(length):
    return (3 << 30) | (length << 16) | (ord("H") << 8) | 0x07


def log(msg):
    print(f"ps4-dualsense-touchpad: {msg}", flush=True)


BAT_DIR = "/run/ps4-pad-battery"     # read by ps4-bt-battery-tray.py (tray icon with %)
BAT_STATUS = {0: "discharging", 1: "charging", 2: "full"}


def pad_mac(node):
    """Bluetooth MAC from the HID parent (HID_UNIQ); empty over USB."""
    try:
        with open(f"/sys/class/hidraw/{os.path.basename(node)}/device/uevent") as f:
            for line in f:
                if line.startswith("HID_UNIQ="):
                    return line.split("=", 1)[1].strip().lower()
    except OSError:
        pass
    return ""


def publish_battery(mac, status_byte, last):
    """Input report status byte: low nibble level (0..10 → 5..100 %), high nibble charging state.
    Written only when it changes (a few times per hour)."""
    if not mac or status_byte == last:
        return last
    level = min((status_byte & 0x0F) * 10 + 5, 100)
    state = BAT_STATUS.get(status_byte >> 4, "unknown")
    if state == "full":
        level = 100
    try:
        os.makedirs(BAT_DIR, mode=0o755, exist_ok=True)
        tmp = f"{BAT_DIR}/.{mac}"
        with open(tmp, "w") as f:
            f.write(f"{level} {state}\n")
        os.chmod(tmp, 0o644)
        os.replace(tmp, f"{BAT_DIR}/{mac}")
    except OSError as err:
        log(f"battery file: {err}")
    return status_byte


def hid_info(node):
    """(HID_NAME, product id) of the real pad from sysfs."""
    name, product = "DualSense Wireless Controller", 0x0CE6
    try:
        with open(f"/sys/class/hidraw/{os.path.basename(node)}/device/uevent") as f:
            for line in f:
                k, _, v = line.strip().partition("=")
                if k == "HID_NAME" and v:
                    name = v
                elif k == "HID_ID":
                    product = int(v.split(":")[2], 16)
    except (OSError, ValueError, IndexError):
        pass
    return name, product


def mic_led_report(bluetooth, muted, seq):
    """Output report that only touches the mic LED + mic power-save (hid-playstation layout):
    common[1] valid_flag1 = MIC_MUTE_LED_CONTROL_ENABLE | POWER_SAVE_CONTROL_ENABLE,
    common[8] mute_button_led, common[9] power_save_control bit4 = mic muted."""
    common = bytearray(47)
    common[1] = 0x01 | 0x02
    common[8] = 1 if muted else 0
    common[9] = 0x10 if muted else 0x00
    if bluetooth:
        r = bytearray(78)
        r[0], r[1], r[2] = 0x31, (seq & 0x0F) << 4, 0x10
        r[3:3 + len(common)] = common
        r[74:78] = zlib.crc32(b"\xa2" + bytes(r[:74])).to_bytes(4, "little")
    else:
        r = bytearray(63)
        r[0] = 0x02
        r[1:1 + len(common)] = common
    return bytes(r)


def set_mic_led(fd, bluetooth, muted, seq):
    try:
        os.write(fd, mic_led_report(bluetooth, muted, seq))
    except OSError as err:
        log(f"mic LED write failed: {err}")


def main():
    node = sys.argv[1] if len(sys.argv) > 1 else ""
    path = node if node.startswith("/dev/") else f"/dev/{node}"
    fd = os.open(path, os.O_RDWR)
    # Over Bluetooth the pad sends a 10-byte "simple" report (no touchpad) until the host reads
    # feature report 0x05 (calibration) — the same switch hid-playstation does at probe.
    buf = bytearray(41)
    buf[0] = 0x05
    try:
        fcntl.ioctl(fd, hidiocgfeature(len(buf)), buf)
    except OSError as err:
        log(f"feature 0x05 read failed ({err}); relying on another reader (Wine) to switch modes")

    axis = lambda hi: AbsInfo(value=0, min=0, max=hi, fuzz=0, flat=0, resolution=RES)
    caps = {
        e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_TOUCH, e.BTN_TOOL_FINGER, e.BTN_TOOL_DOUBLETAP],
        e.EV_ABS: [
            (e.ABS_X, axis(W - 1)),
            (e.ABS_Y, axis(H - 1)),
            (e.ABS_MT_SLOT, AbsInfo(0, 0, 1, 0, 0, 0)),
            (e.ABS_MT_TRACKING_ID, AbsInfo(0, 0, 65535, 0, 0, 0)),
            (e.ABS_MT_POSITION_X, axis(W - 1)),
            (e.ABS_MT_POSITION_Y, axis(H - 1)),
        ],
    }
    ui = UInput(caps, name="DualSense Wireless Controller Touchpad", vendor=0x054C,
                product=0x0CE6, version=1, bustype=e.BUS_BLUETOOTH,
                input_props=[e.INPUT_PROP_POINTER])
    log(f"virtual touchpad up for {path}")

    mac = pad_mac(path)
    bluetooth = bool(mac)
    pad_id = mac or os.path.basename(path)
    keys = DesktopPad("DualSense Desktop Buttons")
    muted = read_mic_muted(pad_id)            # survives a reconnect (cleared at boot: /run)
    write_mic_muted(pad_id, muted)            # file exists while known → tray can toggle it
    led_seq = 0
    set_mic_led(fd, bluetooth, muted, led_seq)
    next_state_poll = 0.0
    mic_was_down = False
    # Games (Wine/WoW) get a filtered uhid twin: mic audio reports (0x31 type 2) never reach them.
    vpad = None
    try:
        hname, hprod = hid_info(path)
        vpad = VirtualPad(fd, path, hname, mac, 0x05 if bluetooth else 0x03, 0x054C, hprod)
    except OSError as err:
        log(f"virtual pad for games not created ({err}) — games read the raw node")
    bat_last = None
    slots = [None, None]          # tracking id per slot (None = no finger)
    next_tid = 0
    pressed = None                # BTN_LEFT / BTN_RIGHT currently held
    last_x = 0
    while True:
        try:
            data = os.read(fd, 128)
        except OSError:
            break                 # pad disconnected
        if not data:
            break
        if vpad:
            vpad.input(data)
        if data[0] == BT_FULL and len(data) >= 78:
            if data[1] & 0x0F != 1:
                continue          # BT mic audio frame (type 2, ps4-dualsense-audio.py), not pad state
            r = data[2:]
        elif data[0] == USB_FULL and len(data) >= 64:
            r = data[1:]
        else:
            continue              # simple report: no touchpad data
        bat_last = publish_battery(mac, r[52], bat_last)
        fingers = []
        for i in range(2):
            o = 32 + 4 * i
            contact = r[o]
            active = not (contact & 0x80)
            x = r[o + 1] | ((r[o + 2] & 0x0F) << 8)
            y = (r[o + 2] >> 4) | (r[o + 3] << 4)
            if active:
                if slots[i] is None:
                    slots[i] = next_tid
                    next_tid = (next_tid + 1) & 0xFFFF
                ui.write(e.EV_ABS, e.ABS_MT_SLOT, i)
                ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, slots[i])
                ui.write(e.EV_ABS, e.ABS_MT_POSITION_X, min(x, W - 1))
                ui.write(e.EV_ABS, e.ABS_MT_POSITION_Y, min(y, H - 1))
                fingers.append((x, y))
            elif slots[i] is not None:
                ui.write(e.EV_ABS, e.ABS_MT_SLOT, i)
                ui.write(e.EV_ABS, e.ABS_MT_TRACKING_ID, -1)
                slots[i] = None
        n = len(fingers)
        if n:
            last_x = fingers[0][0]
            ui.write(e.EV_ABS, e.ABS_X, min(fingers[0][0], W - 1))
            ui.write(e.EV_ABS, e.ABS_Y, min(fingers[0][1], H - 1))
        ui.write(e.EV_KEY, e.BTN_TOUCH, 1 if n else 0)
        ui.write(e.EV_KEY, e.BTN_TOOL_FINGER, 1 if n == 1 else 0)
        ui.write(e.EV_KEY, e.BTN_TOOL_DOUBLETAP, 1 if n == 2 else 0)
        # buttons[0] low nibble = hat; buttons[1] bit6 L3, bit7 R3; buttons[2] bit2 = mic button
        up, down, left, right = hat_dirs(r[7] & 0x0F)
        keys.update(up, down, left, right, l3=bool(r[8] & 0x40), r3=bool(r[8] & 0x80),
                    **dualsense_face(r[7]))
        # sticks: x, y, rx, ry = bytes 0..3 (0..255, centre 128) → cursor / focused window
        keys.set_sticks((r[0] - 128) / 127, (r[1] - 128) / 127, (r[2] - 128) / 127, (r[3] - 128) / 127)
        mic_down = bool(r[9] & 0x04)
        if mic_down and not mic_was_down:
            muted = not muted
            write_mic_muted(pad_id, muted)
            led_seq += 1
            set_mic_led(fd, bluetooth, muted, led_seq)
            log(f"mic {'MUTED (LED on)' if muted else 'unmuted (LED off)'}")
        mic_was_down = mic_down
        now = time.monotonic()
        if now >= next_state_poll:             # tray menu (ps4-mic-tray.py) may have toggled it
            next_state_poll = now + 0.25
            m = read_mic_muted(pad_id)
            if m != muted:
                muted = m
                led_seq += 1
                set_mic_led(fd, bluetooth, muted, led_seq)
                log(f"mic {'MUTED' if muted else 'unmuted'} (tray)")
        click = bool(r[9] & 0x02)  # buttons[2] bit1 = touchpad click
        if click and pressed is None:
            pressed = e.BTN_LEFT if last_x < W // 2 else e.BTN_RIGHT
            ui.write(e.EV_KEY, pressed, 1)
        elif not click and pressed is not None:
            ui.write(e.EV_KEY, pressed, 0)
            pressed = None
        ui.syn()
    ui.close()
    keys.close()
    if vpad:
        vpad.close()
    if mac:
        try:
            os.remove(f"{BAT_DIR}/{mac}")
        except OSError:
            pass
    log(f"{path} gone — exiting")


if __name__ == "__main__":
    main()

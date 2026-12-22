"""Filtered virtual DualSense for games (uhid), PS4 Arch kernel 5.4. 2026-12-22.

Why: with the pad mic on, the DualSense sends mic audio as input report 0x31 with byte 1 low nibble 2 on
the SAME hidraw node as the gamepad state (low nibble 1). Wine/WoW reads that node raw and parsed the audio
as buttons and sticks: jumping, R3 pings, the character walking by himself (user report 2026-12-22).

How: ps4-dualsense-touchpad.py (root, already the reader of every report) creates this uhid twin with the
real report descriptor, VID/PID and MAC, and forwards only non-audio input reports. Everything a game sends
goes back to the real pad: output reports (rumble, lightbar) and feature get/set (calibration, firmware).
udev (71/72 rules) makes the REAL hidraw readable only by root and group ps4pad (our audio daemon), and
the virtual one by the desktop user — so Wine can open only the clean pad. Our own services ignore the
virtual node (DEVPATH /devices/virtual/misc/uhid/…; NOT /devices/virtual/* — BT pads live under /devices/virtual/bluetooth).

struct uhid_event layout: linux/uhid.h (packed; 4-byte type + largest member uhid_create2_req = 4372 B).
"""
import fcntl
import os
import struct
import threading

UHID_DESTROY, UHID_START, UHID_STOP, UHID_OPEN, UHID_CLOSE, UHID_OUTPUT = 1, 2, 3, 4, 5, 6
UHID_GET_REPORT, UHID_GET_REPORT_REPLY, UHID_CREATE2, UHID_INPUT2 = 9, 10, 11, 12
UHID_SET_REPORT, UHID_SET_REPORT_REPLY = 13, 14
UHID_FEATURE_REPORT = 0
EVENT_SIZE = 4 + 4372
DATA_MAX = 4096
BUS_BLUETOOTH, BUS_USB = 0x05, 0x03


def _hidioc(nr, length, write=False):
    # _IOC(dir, 'H', nr, len): HIDIOCGFEATURE = _IOC(R|W, 'H', 0x07, len), HIDIOCSFEATURE = 0x06
    return (3 << 30) | (length << 16) | (ord("H") << 8) | nr


def log(msg):
    print(f"ps4-uhid-proxy: {msg}", flush=True)


def is_mic_audio(data):
    """BT input report 0x31 whose type nibble is not 1 (gamepad state) = DualSense mic audio frame."""
    return len(data) > 1 and data[0] == 0x31 and (data[1] & 0x0F) != 1


class VirtualPad:
    def __init__(self, real_fd, hidraw_node, name, uniq, bus, vendor, product):
        self.real_fd = real_fd
        with open(f"/sys/class/hidraw/{os.path.basename(hidraw_node)}/device/report_descriptor", "rb") as f:
            rd = f.read()
        self.fd = os.open("/dev/uhid", os.O_RDWR | os.O_CLOEXEC)
        req = struct.pack("<128s64s64sHHIIII", name.encode()[:127], b"ps4-uhid-proxy",
                          uniq.encode()[:63], len(rd), bus, vendor, product, 0x0100, 0)
        ev = struct.pack("<I", UHID_CREATE2) + req + rd
        os.write(self.fd, ev.ljust(EVENT_SIZE, b"\0"))
        self.lock = threading.Lock()
        self.alive = True
        threading.Thread(target=self._events, daemon=True).start()
        log(f"virtual {name} up (filtered: no mic audio reports) for {hidraw_node}")

    def _write(self, ev):
        with self.lock:
            os.write(self.fd, ev.ljust(EVENT_SIZE, b"\0"))

    def input(self, data):
        """Forward one real input report unless it is mic audio."""
        if not self.alive or is_mic_audio(data):
            return
        try:
            self._write(struct.pack("<IH", UHID_INPUT2, len(data)) + bytes(data))
        except OSError as err:
            log(f"input forward failed: {err}")
            self.alive = False

    def _events(self):
        while self.alive:
            try:
                ev = os.read(self.fd, EVENT_SIZE)
            except OSError:
                break
            if len(ev) < 4:
                continue
            (etype,) = struct.unpack_from("<I", ev)
            try:
                if etype == UHID_OUTPUT:                       # rumble / lightbar from the game
                    size, _rtype = struct.unpack_from("<HB", ev, 4 + DATA_MAX)
                    os.write(self.real_fd, ev[4:4 + size])
                elif etype == UHID_GET_REPORT:
                    rid, rnum, rtype = struct.unpack_from("<IBB", ev, 4)
                    data, err = b"", 5                         # EIO unless the pad answers
                    if rtype == UHID_FEATURE_REPORT:
                        buf = bytearray(256)
                        buf[0] = rnum
                        try:
                            n = fcntl.ioctl(self.real_fd, _hidioc(0x07, len(buf)), buf)
                            data, err = bytes(buf[:n]), 0
                        except OSError as e:
                            err = e.errno or 5
                    self._write(struct.pack("<IIHH", UHID_GET_REPORT_REPLY, rid, err, len(data)) + data)
                elif etype == UHID_SET_REPORT:
                    rid, rnum, rtype, size = struct.unpack_from("<IBBH", ev, 4)
                    payload = bytearray(ev[12:12 + size])
                    err = 0
                    if rtype == UHID_FEATURE_REPORT:
                        try:
                            fcntl.ioctl(self.real_fd, _hidioc(0x06, len(payload)), payload)
                        except OSError as e:
                            err = e.errno or 5
                    else:
                        try:
                            os.write(self.real_fd, bytes(payload))
                        except OSError as e:
                            err = e.errno or 5
                    self._write(struct.pack("<IIH", UHID_SET_REPORT_REPLY, rid, err))
            except OSError as err:
                log(f"event {etype}: {err}")

    def close(self):
        self.alive = False
        try:
            self._write(struct.pack("<I", UHID_DESTROY))
        except OSError:
            pass
        try:
            os.close(self.fd)
        except OSError:
            pass

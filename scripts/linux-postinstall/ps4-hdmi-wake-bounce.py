#!/usr/bin/python3
"""HDMI wake bounce for PS4 Linux (Baikal/Pro, MN864729 DP→HDMI bridge).

Why: when the TV switches to another input (e.g. a PS5) and back, the TV shows "signal not supported" until
Linux retrains the link (ps4-hdmi-mode-bounce.sh: 720p → 1080p). Linux cannot see the switch: no hotplug
uevent, link-status stays Good, ELD unchanged, no amdgpu message (recorded 2026-12-22). So the next best
signal is the user coming back to the PS4.

What it does (reads /dev/input/event*, never grabs, so games and typing are unaffected):
  * Wake: the first key/button press or mouse move after IDLE seconds without input → one mode bounce.
    A pad (re)connecting after IDLE also counts. Costs one ~3 s blink if the picture was actually fine.
  * PS button held HOLD seconds → bounce now (manual, any time).
  * Space+Enter together → bounce now (replaces the xinput-based ps4-hdmi-space-enter.sh).

Runs as root (the DualSense evdev node is 0600 root so games do not see the pad twice); the bounce itself
runs as PS4_WAKE_USER (default psxita).

Env: PS4_WAKE_IDLE (seconds, default 120; 0 disables wake, keeps the shortcuts), PS4_WAKE_HOLD (default 1.0).
"""
import glob
import os
import select
import struct
import subprocess
import sys
import time

BOUNCE = "/usr/local/sbin/ps4-hdmi-mode-bounce.sh"
IDLE = float(os.environ.get("PS4_WAKE_IDLE", "120"))
HOLD = float(os.environ.get("PS4_WAKE_HOLD", "1.0"))
GAP = 15.0                     # never bounce twice within this many seconds
EVENT = struct.Struct("llHHi")  # struct input_event on 64-bit
EV_KEY, EV_REL = 1, 2
BTN_MODE, KEY_SPACE, KEY_ENTER, KEY_KPENTER = 316, 57, 28, 96
SKIP = ("Power Button", "HD-Audio", "Motion Sensors")  # power key, HDMI jack, gyro noise


def log(msg):
    print(msg, flush=True)


class Watcher:
    def __init__(self):
        self.devs = {}          # fd → (path, name)
        self.last_input = time.monotonic()
        self.last_bounce = 0.0
        self.mode_down_at = None
        self.down = set()
        self.started = time.monotonic()

    def scan(self):
        known = {p for p, _ in self.devs.values()}
        added = False
        for path in sorted(glob.glob("/dev/input/event*")):
            if path in known:
                continue
            try:
                with open(f"/sys/class/input/{os.path.basename(path)}/device/name") as f:
                    name = f.read().strip()
            except OSError:
                continue
            if any(s in name for s in SKIP):
                continue
            try:
                fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                continue
            self.devs[fd] = (path, name)
            log(f"watch {path} {name}")
            added = True
        # a device appearing after the first scan = pad/keyboard (re)connect = user is back
        if added and time.monotonic() - self.started > 5:
            self.activity("device connected")

    def drop(self, fd):
        path, name = self.devs.pop(fd)
        os.close(fd)
        log(f"gone {path} {name}")

    def bounce(self, why):
        now = time.monotonic()
        if now - self.last_bounce < GAP:
            return
        self.last_bounce = now
        log(f"bounce: {why}")
        env = dict(os.environ, PS4_BOUNCE_FORCE="1", DISPLAY=os.environ.get("DISPLAY", ":0"))
        cmd = [BOUNCE]
        if os.geteuid() == 0:   # root to read the DualSense evdev (0600 root, hidden from games); X work as the user
            cmd = ["runuser", "-u", os.environ.get("PS4_WAKE_USER", "psxita"), "--", "env",
                   "PS4_BOUNCE_FORCE=1", f"DISPLAY={env['DISPLAY']}", BOUNCE]
        subprocess.Popen(cmd, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)

    def activity(self, why):
        now = time.monotonic()
        idle = now - self.last_input
        self.last_input = now
        if IDLE > 0 and idle >= IDLE:
            self.bounce(f"wake after {idle:.0f}s idle ({why})")

    def handle(self, fd, data):
        name = self.devs[fd][1]
        for off in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _s, _us, typ, code, value = EVENT.unpack_from(data, off)
            if typ == EV_KEY:
                if value == 1:
                    self.down.add(code)
                    if code == BTN_MODE:
                        self.mode_down_at = time.monotonic()
                    if KEY_SPACE in self.down and (KEY_ENTER in self.down or KEY_KPENTER in self.down):
                        self.bounce("Space+Enter")
                    self.activity(f"{name} key {code}")
                elif value == 0:
                    self.down.discard(code)
                    if code == BTN_MODE:
                        self.mode_down_at = None
            elif typ == EV_REL:
                self.activity(f"{name} move")

    def run(self):
        log(f"start idle={IDLE:.0f}s hold={HOLD}s")
        self.scan()
        next_scan = time.monotonic() + 3
        while True:
            timeout = 0.25 if self.mode_down_at else max(0.1, next_scan - time.monotonic())
            try:
                ready, _, _ = select.select(list(self.devs), [], [], timeout)
            except (OSError, ValueError):
                ready = []
            for fd in ready:
                try:
                    data = os.read(fd, EVENT.size * 64)
                except BlockingIOError:
                    continue
                except OSError:
                    self.drop(fd)
                    continue
                if not data:
                    self.drop(fd)
                    continue
                self.handle(fd, data)
            if self.mode_down_at and time.monotonic() - self.mode_down_at >= HOLD:
                self.mode_down_at = None
                self.bounce("PS button held")
            if time.monotonic() >= next_scan:
                self.scan()
                next_scan = time.monotonic() + 3


if __name__ == "__main__":
    if not os.path.exists(BOUNCE):
        sys.exit(f"missing {BOUNCE}")
    Watcher().run()

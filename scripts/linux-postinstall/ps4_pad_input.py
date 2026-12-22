"""Shared PS pad → desktop input helpers (PS4 Arch, kernel 5.4). 2026-12-22.

Used by ps4-dualsense-touchpad.py (DualSense, raw hidraw) and ps4-pad-desktop-keys.py (DualShock 4,
hid-sony evdev). Installed next to them in /usr/local/sbin (imported from the script's own dir).

User rules (2026-12-22):
  D-pad → keyboard arrow keys; L3 → left mouse click; R3 → right mouse click.
  DualSense mic button → mute toggle like the PS5: LED lit while muted.

Games read the pad themselves (Wine/WoW hidraw, Steam/SDL, RetroArch), so while a game window has focus
we inject NOTHING new (keys already held are still released) — otherwise the D-pad would also send
arrows to WoW (turn/walk) and L3/R3 would click.
"""
import os
import re
import subprocess
import time

from evdev import UInput, ecodes as e

# Focused-window WM_CLASS that means "a game is reading the pad itself".
GAME_CLASS = re.compile(r"\.exe$|^steam_app_|^steam$|hl2|retroarch|^wine|^wow|battle", re.I)
FOCUS_TTL = 0.5

MIC_DIR = "/run/ps4-pad-mic"          # <pad id> = "1" muted / "0"; read by ps4-dualsense-audio.py


def log(msg):
    print(f"ps4-pad-input: {msg}", flush=True)


class DesktopPad:
    """One virtual keyboard+mouse per physical pad: arrows + left/right click."""

    KEYS = (e.KEY_UP, e.KEY_DOWN, e.KEY_LEFT, e.KEY_RIGHT, e.BTN_LEFT, e.BTN_RIGHT)

    def __init__(self, name):
        caps = {e.EV_KEY: list(self.KEYS), e.EV_REL: [e.REL_X, e.REL_Y]}
        self.ui = UInput(caps, name=name, vendor=0x054C, product=0x0001, version=1)
        self.held = set()
        self._focus_t = 0.0
        self._game = False

    def game_focused(self):
        now = time.monotonic()
        if now - self._focus_t < FOCUS_TTL:
            return self._game
        self._focus_t = now
        cls = ""
        try:
            r = subprocess.run(["xdotool", "getactivewindow", "getwindowclassname"],
                               capture_output=True, text=True, timeout=0.4,
                               env={"DISPLAY": ":0", "PATH": "/usr/bin:/bin"})
            cls = r.stdout.strip()
        except (OSError, subprocess.SubprocessError):
            pass
        self._game = bool(cls and GAME_CLASS.search(cls))
        return self._game

    def update(self, up=False, down=False, left=False, right=False, l3=False, r3=False):
        want = {k for k, on in zip(self.KEYS, (up, down, left, right, l3, r3)) if on}
        if want == self.held:
            return
        new = want - self.held
        if new and self.game_focused():
            want -= new                       # a game owns the pad: no new presses
        for k in self.held - want:
            self.ui.write(e.EV_KEY, k, 0)
        for k in want - self.held:
            self.ui.write(e.EV_KEY, k, 1)
        self.ui.syn()
        self.held = want

    def close(self):
        try:
            self.update()                     # release everything
        except OSError:
            pass
        self.ui.close()


def hat_dirs(hat):
    """DualSense / DS4 HID hat (0=N … 7=NW, 8+=none) → (up, down, left, right)."""
    return (hat in (0, 1, 7), hat in (3, 4, 5), hat in (5, 6, 7), hat in (1, 2, 3))


def mic_state_path(pad_id):
    return f"{MIC_DIR}/{pad_id}"


def read_mic_muted(pad_id):
    try:
        with open(mic_state_path(pad_id)) as f:
            return f.read().strip() == "1"
    except OSError:
        return False


def write_mic_muted(pad_id, muted):
    try:
        os.makedirs(MIC_DIR, mode=0o755, exist_ok=True)
        tmp = f"{MIC_DIR}/.{pad_id}"
        with open(tmp, "w") as f:
            f.write("1\n" if muted else "0\n")
        os.chmod(tmp, 0o644)
        os.replace(tmp, mic_state_path(pad_id))
    except OSError as err:
        log(f"mic state file: {err}")

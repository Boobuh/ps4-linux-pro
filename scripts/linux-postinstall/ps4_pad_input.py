"""Shared PS pad → desktop input helpers (PS4 Arch, kernel 5.4). 2026-12-22.

Used by ps4-dualsense-touchpad.py (DualSense, raw hidraw) and ps4-pad-desktop-keys.py (DualShock 4,
hid-sony evdev). Installed next to them in /usr/local/sbin (imported from the script's own dir).

User rules (2026-12-22):
  D-pad → keyboard arrow keys; L3 → left mouse click; R3 → right mouse click.
  Face buttons (2026-12-23): cross → Enter, circle → Esc, square → Tab, triangle → Space.
  DualSense mic button → mute toggle like the PS5: LED lit while muted.
  Left stick → mouse cursor; right stick → moves the focused window (not fullscreen / maximized /
  desktop / dock — a maximized window has nowhere to go, and moving it un-maximizes it in JWM).

Games read the pad themselves (Wine/WoW hidraw, Steam/SDL, RetroArch), so while a game window has focus
we inject NOTHING new (keys already held are still released) — otherwise the D-pad would also send
arrows to WoW (turn/walk) and L3/R3 would click.
"""
import os
import re
import subprocess
import threading
import time

from evdev import UInput, ecodes as e

# Focused-window WM_CLASS that means "a game is reading the pad itself".
GAME_CLASS = re.compile(r"\.exe$|^steam_app_|^steam$|hl2|retroarch|^wine|^wow|battle", re.I)
FOCUS_TTL = 0.5

# Sticks: normalized -1..1, dead zone, quadratic curve (fine aim near centre, fast at full tilt).
DEAD = 0.14
CURSOR_PX_S = 1500                    # full tilt, pixels per second
WINDOW_PX_S = 1100
TICK = 1 / 100

MIC_DIR = "/run/ps4-pad-mic"          # <pad id> = "1" muted / "0"; read by ps4-dualsense-audio.py


def log(msg):
    print(f"ps4-pad-input: {msg}", flush=True)


class DesktopPad:
    """One virtual keyboard+mouse per physical pad: D-pad = arrows, L3/R3 = left/right click,
    cross = Enter, circle = Esc, square = Tab, triangle = Space (user 2026-12-23)."""

    KEYS = (e.KEY_UP, e.KEY_DOWN, e.KEY_LEFT, e.KEY_RIGHT, e.BTN_LEFT, e.BTN_RIGHT,
            e.KEY_ENTER, e.KEY_ESC, e.KEY_TAB, e.KEY_SPACE)

    def __init__(self, name):
        caps = {e.EV_KEY: list(self.KEYS), e.EV_REL: [e.REL_X, e.REL_Y]}
        self.ui = UInput(caps, name=name, vendor=0x054C, product=0x0001, version=1)
        self.held = set()
        self._focus_t = 0.0
        self._game = False
        self.lock = threading.Lock()
        self.sticks = [0.0, 0.0, 0.0, 0.0]   # lx, ly, rx, ry
        self._wake = threading.Event()
        self._alive = True
        threading.Thread(target=self._stick_loop, daemon=True).start()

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

    def update(self, up=False, down=False, left=False, right=False, l3=False, r3=False,
               cross=False, circle=False, square=False, triangle=False):
        on = (up, down, left, right, l3, r3, cross, circle, square, triangle)
        want = {k for k, v in zip(self.KEYS, on) if v}
        if want == self.held:
            return
        new = want - self.held
        if new and self.game_focused():
            want -= new                       # a game owns the pad: no new presses
        with self.lock:
            for k in self.held - want:
                self.ui.write(e.EV_KEY, k, 0)
            for k in want - self.held:
                self.ui.write(e.EV_KEY, k, 1)
            self.ui.syn()
        self.held = want

    # ------------------------------------------------------------ sticks
    def set_sticks(self, lx, ly, rx, ry):
        """Normalized -1..1 (up/left negative). Cheap: the 100 Hz loop does the work."""
        self.sticks = [lx, ly, rx, ry]
        if any(abs(v) > DEAD for v in self.sticks):
            self._wake.set()

    @staticmethod
    def _curve(v):
        a = abs(v)
        if a <= DEAD:
            return 0.0
        a = min((a - DEAD) / (1 - DEAD), 1.0)
        return a * a * (1 if v > 0 else -1)

    def _stick_loop(self):
        win = WindowMover()
        acc = [0.0, 0.0, 0.0, 0.0]
        while self._alive:
            if not any(abs(v) > DEAD for v in self.sticks):
                acc = [0.0, 0.0, 0.0, 0.0]
                win.release()
                self._wake.clear()
                self._wake.wait(1.0)
                continue
            time.sleep(TICK)
            if self.game_focused():
                continue
            lx, ly, rx, ry = (self._curve(v) for v in self.sticks)
            acc[0] += lx * CURSOR_PX_S * TICK
            acc[1] += ly * CURSOR_PX_S * TICK
            acc[2] += rx * WINDOW_PX_S * TICK
            acc[3] += ry * WINDOW_PX_S * TICK
            dx, dy = int(acc[0]), int(acc[1])
            if dx or dy:
                acc[0] -= dx
                acc[1] -= dy
                with self.lock:
                    if dx:
                        self.ui.write(e.EV_REL, e.REL_X, dx)
                    if dy:
                        self.ui.write(e.EV_REL, e.REL_Y, dy)
                    self.ui.syn()
            wx, wy = int(acc[2]), int(acc[3])
            if wx or wy:
                acc[2] -= wx
                acc[3] -= wy
                win.move(wx, wy)
            elif not (rx or ry):
                win.release()

    def close(self):
        self._alive = False
        self._wake.set()
        try:
            self.update()                     # release everything
        except OSError:
            pass
        self.ui.close()


class WindowMover:
    """Moves the focused top-level window with ConfigureRequest (JWM moves the frame; verified
    2026-12-22: +10 request = exactly +10 px). Skips fullscreen, maximized, desktop, dock windows."""

    SKIP_TYPES = ("_NET_WM_WINDOW_TYPE_DESKTOP", "_NET_WM_WINDOW_TYPE_DOCK")
    SKIP_STATES = ("_NET_WM_STATE_FULLSCREEN", "_NET_WM_STATE_MAXIMIZED_HORZ",
                   "_NET_WM_STATE_MAXIMIZED_VERT")

    def __init__(self):
        self.d = None
        self.target = None                    # (window, x, y) while the stick is held

    def _connect(self):
        if self.d is None:
            from Xlib import display          # python-xlib; imported lazily (not needed for keys)
            self.d = display.Display(":0")
            self.root = self.d.screen().root
            self.scr = (self.d.screen().width_in_pixels, self.d.screen().height_in_pixels)
            a = self.d.intern_atom
            self.A_ACTIVE, self.A_STATE, self.A_TYPE = (a("_NET_ACTIVE_WINDOW"), a("_NET_WM_STATE"),
                                                        a("_NET_WM_WINDOW_TYPE"))
            self.skip = {a(n) for n in self.SKIP_TYPES + self.SKIP_STATES}

    def _movable(self, w):
        from Xlib import X
        for atom in (self.A_STATE, self.A_TYPE):
            p = w.get_full_property(atom, X.AnyPropertyType)
            if p and self.skip.intersection(p.value):
                return False
        g = w.get_geometry()
        return not (g.width >= self.scr[0] and g.height >= self.scr[1])

    def release(self):
        self.target = None

    def _pos(self, w):
        t = w.translate_coords(self.root, 0, 0)
        return -t.x, -t.y

    def move(self, dx, dy):
        try:
            from Xlib import X
            self._connect()
            p = self.root.get_full_property(self.A_ACTIVE, X.AnyPropertyType)
            wid = p.value[0] if p and len(p.value) else 0
            if not wid:
                return
            w = self.d.create_resource_object("window", wid)
            if self.target is None or self.target[0] != wid:
                if not self._movable(w):
                    self.target = (wid, None, None, None)
                    return
                ax, ay = self._pos(w)
                # JWM places the FRAME (title bar + border) at the requested x/y: offset = client
                # position inside its frame (the reparenting parent). Read once, no test move.
                off = (0, 0)
                parent = w.query_tree().parent
                if parent and parent.id != self.root.id:
                    fx, fy = self._pos(parent)
                    off = (ax - fx, ay - fy)
                self.target = (wid, ax, ay, off)
            wid, x, y, off = self.target
            if x is None:
                return
            width = w.get_geometry().width
            x = max(64 - width, min(self.scr[0] - 64, x + dx))    # keep 64 px on screen
            y = max(0, min(self.scr[1] - 64, y + dy))
            w.configure(x=x - off[0], y=y - off[1])
            self.target = (wid, x, y, off)
            self.d.flush()
        except Exception as err:              # X restarted / window gone: reconnect next time
            log(f"window move: {err}")
            self.d = None
            self.target = None


def hat_dirs(hat):
    """DualSense / DS4 HID hat (0=N … 7=NW, 8+=none) → (up, down, left, right)."""
    return (hat in (0, 1, 7), hat in (3, 4, 5), hat in (5, 6, 7), hat in (1, 2, 3))


# Face buttons → keys (user 2026-12-23): cross = Enter, circle = Esc, square = Tab, triangle = Space.
# DualSense raw report byte r[7] high nibble: square 0x10, cross 0x20, circle 0x40, triangle 0x80.
def dualsense_face(b):
    return {"cross": bool(b & 0x20), "circle": bool(b & 0x40),
            "square": bool(b & 0x10), "triangle": bool(b & 0x80)}


# DualShock 4 on hid-sony (kernel 5.4 ds4_keymap): square WEST, cross SOUTH, circle EAST, triangle NORTH.
DS4_FACE = {e.BTN_SOUTH: "cross", e.BTN_EAST: "circle", e.BTN_WEST: "square", e.BTN_NORTH: "triangle"}


def mic_state_path(pad_id):
    return f"{MIC_DIR}/{pad_id}"


def read_mic_muted(pad_id):
    try:
        with open(mic_state_path(pad_id)) as f:
            return f.read().strip() == "1"
    except OSError:
        return False


def write_mic_muted(pad_id, muted):
    """Root (pad button) and the desktop user (ps4-mic-tray.py menu) both write: sticky world-writable dir."""
    try:
        path = f"{MIC_DIR}/{pad_id}"
        data = b"1\n" if muted else b"0\n"
        try:                                   # exists: overwrite the 2 bytes in place — the dir is
            fd = os.open(path, os.O_WRONLY)    # sticky (1777), so renaming over root's file is EPERM
            try:
                os.write(fd, data)
            finally:
                os.close(fd)
            return
        except FileNotFoundError:
            pass
        os.makedirs(MIC_DIR, exist_ok=True)
        os.chmod(MIC_DIR, 0o1777)
        tmp = f"{MIC_DIR}/.{pad_id}.{os.getpid()}"
        with open(tmp, "w") as f:
            f.write("1\n" if muted else "0\n")
        os.chmod(tmp, 0o666)
        os.replace(tmp, mic_state_path(pad_id))
    except OSError as err:
        log(f"mic state file: {err}")

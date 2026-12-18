#!/usr/bin/env python3
"""Start-menu Easter egg: mushroom → PS logo while the JWM root menu is open.

Keeps the native `<TrayButton …>root:8</TrayButton>` Start button. A tiny
click-through overlay covers the mushroom with the PS glyph for as long as the
popup menu is mapped, then hides so the mushroom shows again.

No jwm -reload / -restart.
"""
from __future__ import annotations

import os
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

UID = os.getuid() or 1000
HOME = os.path.expanduser("~")
ICON_ACTIVE = [
    f"{HOME}/.icons/jwm/psxita-tray-start-active.png",
    "/usr/local/share/icons/psxita-tray-start-active.png",
    "/usr/local/share/ps4/psxita-tray-start-active.png",
    "/usr/local/share/ps4/tray-icons/psxita-tray-start-active.png",
    "/usr/local/share/ps4-linux-pro/tray-icons/psxita-tray-start-active.png",
]
TRAY_H = 48
ICON = 46
POLL_MS = 100
# JWM root menu under Start (observed ~+2+15, ~170×446). Not the desktop.
MENU_Y_MIN = 8
MENU_Y_MAX = 60
MENU_X_MAX = 40
MENU_MIN_H = 120
MENU_MAX_H = 900
MENU_MIN_W = 100
MENU_MAX_W = 480


def resolve_icon() -> str | None:
    for p in ICON_ACTIVE:
        if os.path.isfile(p):
            return p
    return None


def root_menu_open() -> bool:
    """True when a JWM popup menu is visible under the Start corner."""
    try:
        import subprocess

        out = subprocess.check_output(
            ["xwininfo", "-root", "-tree"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=1.5,
        )
    except (OSError, subprocess.SubprocessError):
        return False

    for line in out.splitlines():
        # e.g. 0x601e3a (has no name): ()  170x446+2+15  +2+15
        if "pcmanfm" in line.lower() or "ps4-" in line.lower():
            continue
        if "(has no name)" not in line:
            continue
        if "x" not in line or "+" not in line:
            continue
        try:
            parts = line.strip().split()
            geom = None
            for p in parts:
                if "x" in p and p.count("+") >= 2 and p[0].isdigit():
                    geom = p
                    break
            if not geom:
                continue
            wh, _, rest = geom.partition("+")
            w_s, _, h_s = wh.partition("x")
            bits = rest.replace(" ", "").split("+")
            if len(bits) < 2:
                continue
            x, y = int(bits[0]), int(bits[1])
            w, h = int(w_s), int(h_s)
        except (ValueError, IndexError):
            continue
        if y < MENU_Y_MIN or y > MENU_Y_MAX:
            continue
        if x > MENU_X_MAX:
            continue
        if not (MENU_MIN_H <= h <= MENU_MAX_H):
            continue
        if not (MENU_MIN_W <= w <= MENU_MAX_W):
            continue
        return True
    return False


class StartEaster(Gtk.Window):
    def __init__(self, icon_path: str) -> None:
        super().__init__(type=Gtk.WindowType.POPUP)
        self.set_title("ps4-start-easter")
        self.set_decorated(False)
        self.set_accept_focus(False)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_app_paintable(True)
        self.set_type_hint(Gdk.WindowTypeHint.NOTIFICATION)
        self.stick()

        # Tray Start mushroom sits at top-left of the 48px bar.
        self.set_default_size(ICON, ICON)
        self.move(1, 1)

        # Match JWM TrayStyle background so the PS glyph replaces the mushroom cleanly.
        css = Gtk.CssProvider()
        css.load_from_data(
            b"""
            window {
              background-color: #29353B;
            }
            """
        )
        self.get_style_context().add_provider(
            css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        img = Gtk.Image.new_from_file(icon_path)
        img.set_pixel_size(ICON)
        self.add(img)

        self.connect("realize", self._on_realize)
        self._visible_egg = False
        GLib.timeout_add(POLL_MS, self._poll)

    def _on_realize(self, *_a):
        # Click-through so Start TrayButton / menu still receive events.
        try:
            gdk_win = self.get_window()
            if gdk_win is not None:
                region = cairo_empty_region()
                if region is not None:
                    gdk_win.input_shape_combine_region(region, 0, 0)
        except Exception:
            pass
        return False

    def _poll(self) -> bool:
        open_ = root_menu_open()
        if open_ and not self._visible_egg:
            self.show_all()
            self.move(1, 1)
            self._visible_egg = True
        elif not open_ and self._visible_egg:
            self.hide()
            self._visible_egg = False
        return True


def cairo_empty_region():
    try:
        import cairo
        from gi.repository import Gdk

        # Empty cairo region → no input
        return cairo.Region()
    except Exception:
        return None


def already_running() -> bool:
    me = os.getpid()
    needle = b"ps4-start-easter-egg.py"
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        pid = int(name)
        if pid == me:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != UID:
                continue
            exe = os.readlink(f"/proc/{pid}/exe")
            raw = open(f"/proc/{pid}/cmdline", "rb").read()
        except OSError:
            continue
        # Ignore shells/ssh that merely mention the script name in argv.
        if "python" not in exe:
            continue
        if needle in raw:
            return True
    return False


def _fix_xauth() -> None:
    """Empty ~/.Xauthority after reboot breaks Gtk; local :0 needs it unset."""
    os.environ.setdefault("DISPLAY", ":0")
    xa = os.environ.get("XAUTHORITY", "")
    if xa and (not os.path.isfile(xa) or os.path.getsize(xa) == 0):
        os.environ.pop("XAUTHORITY", None)
        return
    default = os.path.join(HOME, ".Xauthority")
    if not xa and os.path.isfile(default) and os.path.getsize(default) == 0:
        # Gdk may still pick up empty default — point at /dev/null is worse;
        # just ensure env has no XAUTHORITY and DISPLAY is set.
        os.environ.pop("XAUTHORITY", None)


def main() -> int:
    _fix_xauth()
    if already_running():
        return 0
    icon = resolve_icon()
    if not icon:
        print("ps4-start-easter: no PS logo PNG", file=sys.stderr)
        return 1
    # Single-instance lock
    lock = f"/run/user/{UID}/ps4-start-easter.lock"
    try:
        os.makedirs(f"/run/user/{UID}", exist_ok=True)
        fd = os.open(lock, os.O_CREAT | os.O_RDWR, 0o644)
        import fcntl

        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0

    try:
        StartEaster(icon)
    except Exception as e:
        print(f"ps4-start-easter: start failed: {e}", file=sys.stderr)
        return 1
    # Starts hidden — _poll shows overlay only while the root menu is mapped.
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

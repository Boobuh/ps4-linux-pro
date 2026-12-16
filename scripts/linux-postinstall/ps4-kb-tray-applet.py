#!/usr/bin/env python3
"""Dock language indicator — single EN/UA glyph, live update, no jwm restart."""
import fcntl
import os
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib

LAYOUT_SH = "/usr/local/bin/ps4-kb-layout.sh"
UID = os.getuid() or 1000
STATE = f"/run/user/{UID}/ps4-kb-layout"
ICON_PATH = f"/run/user/{UID}/ps4-kb-tray-live.png"


def current_label() -> str:
    try:
        if os.path.isfile(STATE):
            v = open(STATE, encoding="utf-8").read().strip().lower()
            if v.startswith("ua"):
                return "UA"
            if v.startswith("us") or v.startswith("en"):
                return "EN"
    except OSError:
        pass
    try:
        out = subprocess.check_output(
            ["setxkbmap", "-query"], text=True, stderr=subprocess.DEVNULL
        )
        for line in out.splitlines():
            if line.startswith("layout:"):
                lay = line.split(":", 1)[1].strip().split(",")[0]
                return "UA" if lay.startswith("ua") else "EN"
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass
    return "EN"


def icon_pixel_size() -> int:
    """Read scale from tray SoT (runtime hint, then ps4-tray.conf)."""
    try:
        with open(f"/run/user/{UID}/ps4-tray-icon-size", encoding="utf-8") as f:
            return max(16, min(128, int(f.read().strip())))
    except (OSError, ValueError):
        pass
    height = None
    try:
        with open("/usr/local/share/ps4/ps4-tray.conf", encoding="utf-8") as f:
            for line in f:
                line = line.split("#", 1)[0].strip()
                if line.startswith("icon_size="):
                    return max(16, min(128, int(line.split("=", 1)[1].strip())))
                if line.startswith("height="):
                    height = int(line.split("=", 1)[1].strip())
    except (OSError, ValueError):
        pass
    if height is not None:
        return max(16, min(128, height))
    return 48


def render_label(lab: str) -> str:
    import cairo

    size = icon_pixel_size()
    img = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    ctx = cairo.Context(img)
    ctx.set_operator(cairo.OPERATOR_CLEAR)
    ctx.paint()
    ctx.set_operator(cairo.OPERATOR_OVER)
    ctx.set_source_rgba(1, 1, 1, 1)
    ctx.select_font_face("DejaVu Sans", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    ctx.set_font_size(20)
    xb, yb, w, h, _xa, _ya = ctx.text_extents(lab)
    ctx.move_to((size - w) / 2 - xb, (size - h) / 2 - yb)
    ctx.show_text(lab)
    img.write_to_png(ICON_PATH)
    return ICON_PATH


class KbTray(Gtk.StatusIcon):
    def __init__(self) -> None:
        super().__init__()
        self.set_title("Keyboard layout")
        self.connect("activate", self.on_left)
        self.connect("popup-menu", self.on_right)
        self._label = ""
        self.refresh()
        GLib.timeout_add(350, self.poll)

    def refresh(self) -> bool:
        lab = current_label()
        if lab != self._label:
            self._label = lab
            try:
                self.set_from_file(render_label(lab))
            except Exception:
                self.set_from_icon_name("preferences-desktop-keyboard")
            self.set_tooltip_text(f"Keyboard: {lab} — click or Ctrl+Space to toggle")
        return True

    def poll(self):
        self.refresh()
        return True

    def on_left(self, *_a):
        subprocess.Popen([LAYOUT_SH, "toggle-quiet"], start_new_session=True)
        GLib.timeout_add(150, self.refresh)
        return True

    def on_right(self, _icon, button, time):
        menu = Gtk.Menu()
        for text, arg in (("English (US)", "us-quiet"), ("Ukrainian", "ua-quiet")):
            item = Gtk.MenuItem(label=text)
            item.connect(
                "activate",
                lambda _i, a=arg: subprocess.Popen([LAYOUT_SH, a], start_new_session=True),
            )
            menu.append(item)
        menu.show_all()
        menu.popup(None, None, Gtk.StatusIcon.position_menu, self, button, time)


def already_running() -> bool:
    """Same idea as ps4-pasystray: one live EN/UA icon only.
    Only count python interpreters running this script — never shell/ssh/strace parents.
    Flock lives in ps4-kb-tray.sh (do NOT flock here after exec — would EWOULDBLOCK)."""
    me = os.getpid()
    needle = b"ps4-kb-tray-applet.py"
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
        if "python" not in exe:
            continue
        if needle in raw:
            return True
    return False


def main() -> int:
    if already_running():
        return 0
    KbTray()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

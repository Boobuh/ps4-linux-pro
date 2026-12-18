#!/usr/bin/env python3
"""Language (EN/UA) tray glyph — StatusIcon only, live update, never touches JWM.

JWM TrayButtons cannot refresh one icon without reloading the whole tray/Start
bar. This applet owns the language slot in <Dock/> and swaps the PNG in place.
"""
from __future__ import annotations

import os
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib

LAYOUT_SH = "/usr/local/bin/ps4-kb-layout.sh"
UID = os.getuid() or 1000
HOME = os.path.expanduser("~")
STATE = f"/run/user/{UID}/ps4-kb-layout"
STAMP = f"/run/user/{UID}/ps4-kb-layout.stamp"
ICON_EN = [
    f"{HOME}/.icons/jwm/ps4-kb-tray-en.png",
    "/usr/local/share/icons/ps4-kb-tray-en.png",
]
ICON_UA = [
    f"{HOME}/.icons/jwm/ps4-kb-tray-ua.png",
    "/usr/local/share/icons/ps4-kb-tray-ua.png",
]
# After layout.sh copies current glyph here
ICON_LIVE = [
    f"{HOME}/.icons/jwm/ps4-lang-tray.png",
    f"{HOME}/.icons/jwm/ps4-kb-tray.png",
]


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


def resolve_icon(lab: str) -> str | None:
    # Prefer dedicated EN/UA asset (stable path); live copy as fallback
    cands = (ICON_UA if lab == "UA" else ICON_EN) + ICON_LIVE
    for p in cands:
        if os.path.isfile(p):
            return p
    return None


class KbTray(Gtk.StatusIcon):
    def __init__(self) -> None:
        super().__init__()
        self.set_title("Keyboard layout")
        self.set_visible(True)
        self.connect("activate", self.on_left)
        self.connect("popup-menu", self.on_right)
        self.connect("size-changed", self._on_size_changed)
        self._label = ""
        self._stamp = 0.0
        self._path: str | None = None
        self._icon_px = 48
        self.refresh(force=True)
        GLib.timeout_add(250, self.poll)

    def _stamp_mtime(self) -> float:
        try:
            return os.path.getmtime(STAMP)
        except OSError:
            try:
                return os.path.getmtime(STATE)
            except OSError:
                return 0.0

    def _on_size_changed(self, _icon, size: int) -> bool:
        # NEVER-AGAIN 2026-12-18: Dock reports tiny/odd sizes → stretch EN/UA
        # into a vertical glitch bar. GTK scales for us if we return False —
        # always re-apply a square pixbuf and return True (we handled size).
        _ = size
        self._icon_px = 48
        self._apply_icon(self._path)
        return True

    def _apply_icon(self, path: str | None) -> None:
        try:
            if path:
                from gi.repository import GdkPixbuf

                # Load native, then scale uniformly into a square 48 canvas
                # (preserves aspect; pads transparent — matches tray FILL=0.82).
                src = GdkPixbuf.Pixbuf.new_from_file(path)
                w, h = src.get_width(), src.get_height()
                side = 48
                if w <= 0 or h <= 0:
                    raise ValueError("empty icon")
                scale = min(side / float(w), side / float(h))
                nw = max(1, int(round(w * scale)))
                nh = max(1, int(round(h * scale)))
                scaled = src.scale_simple(nw, nh, GdkPixbuf.InterpType.BILINEAR)
                pb = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, side, side)
                pb.fill(0x00000000)
                ox = (side - nw) // 2
                oy = (side - nh) // 2
                scaled.copy_area(0, 0, nw, nh, pb, ox, oy)
                self._icon_px = 48
                self.set_from_pixbuf(pb)
            else:
                self.set_from_icon_name("preferences-desktop-keyboard")
        except Exception:
            try:
                if path:
                    from gi.repository import GdkPixbuf

                    pb = GdkPixbuf.Pixbuf.new_from_file_at_size(path, 48, 48)
                    self.set_from_pixbuf(pb)
                else:
                    self.set_from_icon_name("preferences-desktop-keyboard")
            except Exception:
                self.set_from_icon_name("preferences-desktop-keyboard")

    def refresh(self, force: bool = False) -> bool:
        lab = current_label()
        stamp = self._stamp_mtime()
        if not force and lab == self._label and stamp == self._stamp:
            return True
        self._label = lab
        self._stamp = stamp
        path = resolve_icon(lab)
        self._path = path
        self._apply_icon(path)
        self.set_tooltip_text(f"Keyboard: {lab} — click or Ctrl+Space to toggle")
        return True

    def poll(self):
        self.refresh()
        return True

    def on_left(self, *_a):
        subprocess.Popen([LAYOUT_SH, "toggle-quiet"], start_new_session=True)
        GLib.timeout_add(80, lambda: self.refresh(force=True) or False)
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

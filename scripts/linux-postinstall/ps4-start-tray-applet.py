#!/usr/bin/env python3
"""Left-edge Start button with PS easter egg.

JWM TrayButtons cannot swap icons without jwm -reload (flashes whole tray).
This undecorated window sits on the Start slot (0,0 48×48): mushroom idle,
white PS glyph while RootMenu is open, mushroom again when menu closes.
"""
from __future__ import annotations

import os
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk

HOME = os.path.expanduser("~")
UID = os.getuid()
MUSH = [
    f"{HOME}/.icons/jwm/psxita-tray.png",
    "/usr/local/share/icons/psxita-tray.png",
]
PS = [
    f"{HOME}/.icons/jwm/psxita-tray-ps.png",
    "/usr/local/share/icons/psxita-tray-ps.png",
]
BG = "#29353B"
SIZE = 48


def first_file(cands: list[str]) -> str | None:
    for p in cands:
        if os.path.isfile(p):
            return p
    return None


def win_ids() -> set[str]:
    try:
        out = subprocess.check_output(
            ["xwininfo", "-root", "-tree"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=2,
        )
    except (subprocess.CalledProcessError, FileNotFoundError, subprocess.TimeoutExpired):
        return set()
    ids: set[str] = set()
    for line in out.splitlines():
        s = line.strip()
        if s.startswith("0x"):
            ids.add(s.split()[0])
    return ids


class StartTray(Gtk.Window):
    def __init__(self) -> None:
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.set_title("ps4-start-tray")
        self.set_decorated(False)
        self.set_accept_focus(False)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.stick()

        css = Gtk.CssProvider()
        css.load_from_data(
            f"window {{ background-color: {BG}; }}".encode()
        )
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            css,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._mush = first_file(MUSH)
        self._ps = first_file(PS)
        self._img = Gtk.Image()
        self.add(self._img)
        self._set_icon(self._mush)

        self.set_size_request(SIZE, SIZE)
        self.resize(SIZE, SIZE)
        self.move(0, 0)

        self.connect("button-press-event", self._on_press)
        self.connect("destroy", Gtk.main_quit)

        self._before: set[str] = set()
        self._menu_open = False
        self._poll_id = 0

    def _set_icon(self, path: str | None) -> None:
        if path:
            try:
                self._img.set_from_file(path)
                return
            except Exception:
                pass
        self._img.set_from_icon_name("start-here", Gtk.IconSize.BUTTON)

    def _on_press(self, _w, event) -> bool:
        if event.button != 1:
            return False
        self._before = win_ids()
        if self._ps:
            self._set_icon(self._ps)
        self._menu_open = False
        self.present()
        # Brief PS flash before RootMenu covers 0,0 (JWM menus hug the tray).
        if self._poll_id:
            GLib.source_remove(self._poll_id)
        GLib.timeout_add(180, self._open_menu)
        self._poll_id = GLib.timeout_add(50, self._poll_menu)
        return True

    def _open_menu(self) -> bool:
        subprocess.Popen(
            ["xdotool", "key", "alt+F1"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return False

    def _poll_menu(self) -> bool:
        ids = win_ids()
        extras = ids - self._before - {hex(self.get_window().get_xid()) if self.get_window() else ""}
        # Also ignore our own title via xdotool name search
        try:
            mine = subprocess.check_output(
                ["xdotool", "search", "--name", "ps4-start-tray"],
                text=True,
                stderr=subprocess.DEVNULL,
            ).split()
            extras -= set(f"0x{int(x):x}" for x in mine) | set(mine)
        except Exception:
            pass

        if len(ids) > len(self._before):
            self._menu_open = True
        if self._menu_open and len(ids) <= len(self._before):
            self._set_icon(self._mush)
            self._poll_id = 0
            return False
        return True


def already_running() -> bool:
    me = os.getpid()
    needle = b"ps4-start-tray-applet.py"
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        pid = int(name)
        if pid == me:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != UID:
                continue
            raw = open(f"/proc/{pid}/cmdline", "rb").read()
        except OSError:
            continue
        if needle in raw:
            return True
    return False


def main() -> int:
    if already_running():
        return 0
    os.environ.setdefault("DISPLAY", ":0")
    win = StartTray()
    win.show_all()
    # Stay above tray
    GLib.timeout_add(500, lambda: (win.present(), True)[1])
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

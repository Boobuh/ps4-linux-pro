#!/usr/bin/env python3
"""Mid-tray clock as its OWN window — only this widget re-paints each second.

NEVER-AGAIN 2026-12-17: JWM <Clock … %S> redraws the entire tray every tick,
so TaskList (Pcmanfm) blinks. This overlay sits on top of a mid-tray Spacer
and updates text in-place; JWM tray stays static.
"""
from __future__ import annotations

import locale
import os
import subprocess
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango

# Match TrayStyle (safe-default jwmrc)
BG = "#29353B"
FG = "#FFFFFF"
FONT = "Yeseva One 21"
FMT = "%A  %d %B %Y   %H:%M:%S"
TRAY_H = 48
PAD_X = 16


def set_uk_time_locale() -> None:
    for loc in ("uk_UA.UTF-8", "uk_UA.utf8", "uk_UA"):
        try:
            locale.setlocale(locale.LC_TIME, loc)
            return
        except locale.Error:
            continue


class TrayClock(Gtk.Window):
    def __init__(self) -> None:
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.set_title("ps4-tray-clock")
        self.set_decorated(False)
        self.set_accept_focus(False)
        self.set_resizable(False)
        self.set_keep_above(True)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_app_paintable(True)

        css = Gtk.CssProvider()
        css.load_from_data(
            f"""
            window, label {{
              background-color: {BG};
              color: {FG};
            }}
            label {{
              padding: 0 {PAD_X}px;
            }}
            """.encode()
        )
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            css,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self._label = Gtk.Label(label="")
        self._label.set_single_line_mode(True)
        self._label.override_font(Pango.FontDescription(FONT))
        self.add(self._label)

        self.connect("button-press-event", self._on_click)
        self.connect("destroy", Gtk.main_quit)

        self._screen_w = Gdk.Screen.get_default().get_width()
        self.set_default_size(420, TRAY_H)
        self.set_size_request(200, TRAY_H)
        self.move(max(0, (self._screen_w // 2) - 210), 0)

        self._tick()
        # Align to next wall-clock second, then every 1000ms
        delay = max(50, 1000 - (int(time.time() * 1000) % 1000))
        GLib.timeout_add(delay, self._arm_second)

    def _arm_second(self) -> bool:
        self._tick()
        GLib.timeout_add(1000, self._tick)
        return False

    def _tick(self) -> bool:
        try:
            text = time.strftime(FMT)
        except Exception:
            text = time.strftime("%Y-%m-%d %H:%M:%S")
        if self._label.get_text() != text:
            self._label.set_text(text)
            # Resize width to text; keep centered on screen
            self._label.get_preferred_size()
            req = self._label.get_preferred_width()
            w = max(200, (req[1] if req else 400) + PAD_X * 2)
            self.resize(w, TRAY_H)
            self.move(max(0, (self._screen_w // 2) - (w // 2)), 0)
        return True

    def _on_click(self, _w, event) -> bool:
        if event.button in (1, 2, 3):
            try:
                subprocess.Popen(
                    ["xclock"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except OSError:
                pass
            return True
        return False


def main() -> int:
    # Single instance
    uid = os.getuid()
    lock = f"/run/user/{uid}/ps4-tray-clock.lock"
    try:
        os.makedirs(f"/run/user/{uid}", exist_ok=True)
        fd = os.open(lock, os.O_CREAT | os.O_RDWR, 0o644)
        import fcntl

        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("ps4-tray-clock: already running", file=sys.stderr)
        return 0

    os.environ.setdefault("DISPLAY", ":0")
    set_uk_time_locale()
    TrayClock().show_all()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

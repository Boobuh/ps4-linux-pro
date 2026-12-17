#!/usr/bin/env python3
"""LEGACY Dock Lightshot StatusIcon — DISABLED.

Tray Lightshot is a JWM TrayButton (ps4-tray.conf). Set PS4_ALLOW_DOCK_APPLET=1 to run.
"""
import os
import sys

if os.environ.get("PS4_ALLOW_DOCK_APPLET") != "1" or os.path.isfile(
    "/usr/local/share/ps4/PS4-TRAY-SHORTCUTS-ONLY"
):
    sys.exit(0)  # PS4-NO-DOCK-TRAY

import fcntl
import subprocess

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk

UID = os.getuid() or 1000
LIGHTSHOT = "/usr/local/bin/ps4-tray-lightshot.sh"
ICON_CANDIDATES = [
    os.path.expanduser("~/.icons/jwm/ps4-lightshot.png"),
    "/usr/local/share/icons/ps4-lightshot.png",
    "/usr/share/icons/hicolor/48x48/apps/applets-screenshooter.png",
]


class LightshotTray(Gtk.StatusIcon):
    def __init__(self) -> None:
        super().__init__()
        self.set_title("Lightshot")
        self.set_tooltip_text("Lightshot — click to capture")
        icon = next((p for p in ICON_CANDIDATES if os.path.isfile(p)), None)
        if icon:
            self.set_from_file(icon)
        else:
            self.set_from_icon_name("applets-screenshooter")
        self.connect("activate", self.on_click)

    def on_click(self, *_a):
        env = os.environ.copy()
        env.setdefault("DISPLAY", ":0")
        subprocess.Popen([LIGHTSHOT], env=env, start_new_session=True)
        return True


def already_running() -> bool:
    """Same idea as ps4-pasystray: one live icon only.
    Only count python interpreters running this script — never shell/ssh/strace parents.
    Flock lives in ps4-lightshot-tray.sh (do NOT flock here after exec — would EWOULDBLOCK)."""
    me = os.getpid()
    needle = b"ps4-lightshot-tray-applet.py"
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
    LightshotTray()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

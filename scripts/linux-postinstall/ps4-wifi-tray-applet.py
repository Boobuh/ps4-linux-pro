#!/usr/bin/env python3
"""LEGACY Dock Wi-Fi StatusIcon — DISABLED.

Tray Wi-Fi is a JWM TrayButton (ps4-tray.conf). Set PS4_ALLOW_DOCK_APPLET=1 to run.
"""
import os
import sys

if os.environ.get("PS4_ALLOW_DOCK_APPLET") != "1" or os.path.isfile(
    "/usr/local/share/ps4/PS4-TRAY-SHORTCUTS-ONLY"
):
    sys.exit(0)  # PS4-NO-DOCK-TRAY

import subprocess
import threading

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib

UID = os.getuid() or 1000

# Strength levels from user art (all white). Off = full glyph + diagonal slash.
ICON_DIRS = (
    os.path.expanduser("~/.icons/jwm"),
    "/usr/local/share/icons",
)
# connected strength → filename stem
LEVEL_FILES = {
    100: "ps4-wifi-tray-100.png",  # strong: dot + 3 arcs
    75: "ps4-wifi-tray-75.png",  # ok: dot + 2 arcs
    50: "ps4-wifi-tray-50.png",  # weak: dot + 1 arc
    25: "ps4-wifi-tray-25.png",  # horrible: dot only
}
ICON_OFF_NAME = "ps4-wifi-tray-off.png"


def _run(cmd, timeout=5):
    try:
        return subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            env={**os.environ, "LANG": "C"},
        )
    except (subprocess.TimeoutExpired, FileNotFoundError, OSError):
        return None


def notify(summary: str, body: str = ""):
    _run(["notify-send", "-a", "Wi-Fi", "-i", "network-wireless", summary, body], timeout=3)


def icon_path(name: str):
    for d in ICON_DIRS:
        p = os.path.join(d, name)
        if os.path.isfile(p):
            return p
    return None


def wifi_radio_on() -> bool:
    r = _run(["nmcli", "-t", "radio", "wifi"], timeout=3)
    if not r or r.returncode != 0:
        return True
    return r.stdout.strip().lower() in ("enabled", "on")


def signal_level(pct: int) -> int:
    """Map 0–100% RSSI → 25/50/75/100 icon bucket."""
    if pct >= 70:
        return 100
    if pct >= 45:
        return 75
    if pct >= 20:
        return 50
    return 25


def wifi_signal_percent(dev: str) -> int:
    """Best-effort signal % for the active AP on device."""
    # nmcli -f IN-USE,SIGNAL device wifi list ifname DEV
    r = _run(
        [
            "nmcli",
            "-t",
            "-f",
            "IN-USE,SIGNAL",
            "device",
            "wifi",
            "list",
            "ifname",
            dev,
        ],
        timeout=6,
    )
    if r and r.returncode == 0:
        for line in r.stdout.splitlines():
            # *:72  or  :72  — IN-USE is * when active
            parts = line.split(":")
            if len(parts) < 2:
                continue
            in_use, sig = parts[0].strip(), parts[1].strip()
            if in_use == "*":
                try:
                    return max(0, min(100, int(sig)))
                except ValueError:
                    pass
    # fallback: GENERAL.SIGNAL from device show (may be absent)
    r2 = _run(["nmcli", "-t", "-f", "GENERAL.SIGNAL", "device", "show", dev], timeout=3)
    if r2 and r2.returncode == 0:
        for ln in r2.stdout.splitlines():
            if "SIGNAL" in ln and ":" in ln:
                try:
                    return max(0, min(100, int(ln.split(":")[-1].strip())))
                except ValueError:
                    pass
    return 75  # unknown but connected → mid/ok


def wifi_status():
    """Return state, ssid, ip, dev, label, level (25|50|75|100 or 0 if off)."""
    if not wifi_radio_on():
        return {
            "state": "disabled",
            "ssid": "",
            "ip": "",
            "dev": "",
            "label": "Wi-Fi Off",
            "level": 0,
            "signal": 0,
        }
    r = _run(
        ["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"],
        timeout=4,
    )
    if not r or r.returncode != 0:
        return {
            "state": "disconnected",
            "ssid": "",
            "ip": "",
            "dev": "",
            "label": "Wi-Fi",
            "level": 0,
            "signal": 0,
        }
    wifi_devs = []
    for line in r.stdout.splitlines():
        parts = line.split(":")
        if len(parts) < 4:
            continue
        dev, typ, state, conn = parts[0], parts[1], parts[2], ":".join(parts[3:])
        if typ != "wifi":
            continue
        wifi_devs.append((dev, state, conn if conn != "--" else ""))
    if not wifi_devs:
        return {
            "state": "disconnected",
            "ssid": "",
            "ip": "",
            "dev": "",
            "label": "No Wi-Fi device",
            "level": 0,
            "signal": 0,
        }
    for dev, state, conn in wifi_devs:
        if state == "connected":
            ip = ""
            ri = _run(
                ["nmcli", "-t", "-f", "IP4.ADDRESS", "device", "show", dev], timeout=3
            )
            if ri and ri.returncode == 0:
                for ln in ri.stdout.splitlines():
                    if ln.startswith("IP4.ADDRESS"):
                        ip = ln.split(":", 1)[-1].split("/")[0]
                        break
            ssid = conn or "Wi-Fi"
            sig = wifi_signal_percent(dev)
            lvl = signal_level(sig)
            label = f"{ssid}" + (f"  {ip}" if ip else "") + f"  ({sig}%)"
            return {
                "state": "connected",
                "ssid": ssid,
                "ip": ip,
                "dev": dev,
                "label": label,
                "level": lvl,
                "signal": sig,
            }
    dev, state, conn = wifi_devs[0]
    return {
        "state": "disconnected",
        "ssid": "",
        "ip": "",
        "dev": dev,
        "label": "Wi-Fi Disconnected",
        "level": 0,
        "signal": 0,
    }


def list_wifi_connections(limit=8):
    r = _run(
        ["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show"],
        timeout=4,
    )
    if not r or r.returncode != 0:
        return []
    out = []
    for line in r.stdout.splitlines():
        parts = line.split(":")
        if len(parts) < 2:
            continue
        name, typ = parts[0], parts[1]
        if typ != "802-11-wireless":
            continue
        out.append(name)
        if len(out) >= limit:
            break
    return out


class WifiTray(Gtk.StatusIcon):
    def __init__(self) -> None:
        super().__init__()
        self.set_title("Wi-Fi")
        self.set_tooltip_text("Wi-Fi")
        self._key = None
        self.connect("activate", self.on_click)
        self.connect("popup-menu", self.on_popup)
        self.refresh()
        GLib.timeout_add_seconds(3, self.poll)

    def poll(self):
        self.refresh()
        return True

    def refresh(self):
        st = wifi_status()
        key = (st["state"], st.get("level", 0))
        if key != self._key:
            self._key = key
            if st["state"] == "connected":
                name = LEVEL_FILES.get(st["level"], LEVEL_FILES[75])
                icon = icon_path(name) or icon_path("ps4-wifi-tray-on.png")
            else:
                icon = icon_path(ICON_OFF_NAME) or icon_path("ps4-wifi-tray-25.png")
            if icon:
                self.set_from_file(icon)
            else:
                self.set_from_icon_name(
                    "network-wireless-signal-excellent"
                    if st["state"] == "connected"
                    else "network-wireless-offline"
                )
        self.set_tooltip_text("Wi-Fi — " + st["label"])
        return True

    def on_click(self, *_a):
        self.show_menu(3, Gtk.get_current_event_time())
        return True

    def on_popup(self, _icon, button, time):
        self.show_menu(button, time)

    def show_menu(self, button, time):
        st = wifi_status()
        menu = Gtk.Menu()

        head = Gtk.MenuItem(label=st["label"])
        head.set_sensitive(False)
        menu.append(head)
        menu.append(Gtk.SeparatorMenuItem())

        if st["state"] == "disabled":
            on = Gtk.MenuItem(label="Turn On Wi-Fi")
            on.connect("activate", lambda *_: self.set_radio(True))
            menu.append(on)
        else:
            off = Gtk.MenuItem(label="Turn Off Wi-Fi")
            off.connect("activate", lambda *_: self.set_radio(False))
            menu.append(off)
            if st["state"] != "connected":
                for name in list_wifi_connections():
                    item = Gtk.MenuItem(label=f"Connect: {name}")
                    item.connect(
                        "activate",
                        lambda *_a, n=name: self.connect_name(n),
                    )
                    menu.append(item)

        menu.append(Gtk.SeparatorMenuItem())
        edit = Gtk.MenuItem(label="Edit Connections…")
        edit.connect(
            "activate",
            lambda *_: subprocess.Popen(
                ["nm-connection-editor"], start_new_session=True
            ),
        )
        menu.append(edit)
        refresh = Gtk.MenuItem(label="Refresh")
        refresh.connect("activate", lambda *_: self.refresh())
        menu.append(refresh)

        menu.show_all()
        menu.popup(None, None, None, None, button, time)

    def set_radio(self, on: bool):
        def _job():
            r = _run(["nmcli", "radio", "wifi", "on" if on else "off"], timeout=8)
            if r and r.returncode == 0:
                GLib.idle_add(notify, "Wi-Fi", "On" if on else "Off")
            else:
                err = ((r.stderr if r else "") or "failed").strip()[:160]
                GLib.idle_add(notify, "Wi-Fi", err or "failed")
            GLib.idle_add(self.refresh)

        threading.Thread(target=_job, daemon=True).start()

    def connect_name(self, name: str):
        def _job():
            r = _run(["nmcli", "connection", "up", "id", name], timeout=25)
            if r and r.returncode == 0:
                GLib.idle_add(notify, "Wi-Fi", f"Connected: {name}")
            else:
                err = ((r.stderr if r else "") or "failed").strip()[:160]
                GLib.idle_add(notify, "Wi-Fi", err or "failed")
            GLib.idle_add(self.refresh)

        threading.Thread(target=_job, daemon=True).start()


def already_running() -> bool:
    me = os.getpid()
    needle = b"ps4-wifi-tray-applet.py"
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
    WifiTray()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

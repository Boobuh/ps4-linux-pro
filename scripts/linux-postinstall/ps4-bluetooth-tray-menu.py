#!/usr/bin/env python3
"""Windows-like Bluetooth tray flyout (LMB on JWM TrayButton).

Quick popup under the pointer: paired devices + connect/disconnect.
RMB uses JWM RootMenu ps4-bluetooth-tray (ps4-bluetooth-tray-jwm-menu + settings).
"""
from __future__ import annotations

import os
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk, GLib

UID = os.getuid() or 1000
LOG = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "ps4-bluetooth-tray-menu.log")


def _log(msg: str) -> None:
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(msg + "\n")
    except OSError:
        pass


def _run(cmd, timeout=8):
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


def _env_setup() -> None:
    os.environ.setdefault("DISPLAY", ":0")
    uid = os.getuid()
    os.environ.setdefault("XDG_RUNTIME_DIR", f"/run/user/{uid}")
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        bus = f"/run/user/{uid}/bus"
        if os.path.exists(bus):
            os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={bus}"
    if not os.environ.get("XAUTHORITY"):
        for a in (
            os.path.expanduser("~/.Xauthority"),
            "/home/psxita/.Xauthority",
        ):
            if os.path.isfile(a):
                os.environ["XAUTHORITY"] = a
                break


def ensure_applet() -> None:
    r = _run(["busctl", "--user", "status", "org.blueman.Applet"], timeout=2)
    if r and r.returncode == 0:
        return
    backend = "/usr/local/sbin/ps4-blueman-backend.sh"
    if os.path.isfile(backend):
        subprocess.Popen([backend], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen(
            ["blueman-applet"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    for _ in range(16):
        r = _run(["busctl", "--user", "status", "org.blueman.Applet"], timeout=2)
        if r and r.returncode == 0:
            return
        GLib.usleep(200_000)


def adapter_status() -> tuple[bool, str]:
    r = _run(["bluetoothctl", "show"], timeout=4)
    if not r or r.returncode != 0:
        return False, "Bluetooth unavailable"
    powered = False
    name = "Adapter"
    for line in r.stdout.splitlines():
        if line.startswith("Powered:"):
            powered = "yes" in line.lower()
        if line.startswith("Alias:"):
            name = line.split(":", 1)[1].strip() or name
    label = f"{name} — {'On' if powered else 'Off'}"
    return powered, label


def list_devices():
    """Return [(mac, label, connected), ...]"""
    out = []
    r = _run(["bluetoothctl", "devices"], timeout=6)
    if not r or not r.stdout.strip():
        return out
    for line in r.stdout.splitlines():
        parts = line.split()
        if len(parts) < 2 or parts[0] != "Device":
            continue
        mac = parts[1]
        fallback = " ".join(parts[2:]) if len(parts) > 2 else mac
        name = fallback
        connected = False
        info = _run(["bluetoothctl", "info", mac], timeout=5)
        if info and info.returncode == 0:
            for ln in info.stdout.splitlines():
                if ln.startswith("Name:"):
                    name = ln.split(":", 1)[1].strip() or name
                if ln.startswith("Alias:"):
                    name = ln.split(":", 1)[1].strip() or name
                if ln.strip() == "Connected: yes":
                    connected = True
        out.append((mac, name, connected))
    return out


def pointer_anchor() -> tuple[int, int]:
    x, y = 0, 0
    r = _run(["xdotool", "getmouselocation", "--shell"], timeout=2)
    if r and r.returncode == 0:
        for line in r.stdout.splitlines():
            if line.startswith("X="):
                x = int(line[2:])
            elif line.startswith("Y="):
                y = int(line[2:])
    if x or y:
        return x, y + 8
    return 100, 100


def open_settings():
    for p in ("/usr/local/bin/ps4-bluetooth-gui",):
        if os.path.isfile(p):
            subprocess.Popen([p], start_new_session=True)
            return
    subprocess.Popen(["blueman-manager"], start_new_session=True)


def device_action(mac: str, connect: bool):
    def job():
        cmd = [
            "/usr/local/bin/ps4-bt-device.sh",
            mac,
            "connect" if connect else "disconnect",
        ]
        r = _run(cmd, timeout=25)
        if r and r.returncode != 0:
            _log(f"device {mac} err: {r.stderr or r.stdout}")

    threading.Thread(target=job, daemon=True).start()


def build_menu(full: bool) -> Gtk.Menu:
    _run(["bluetoothctl", "power", "on"], timeout=4)
    powered, adapter_label = adapter_status()
    menu = Gtk.Menu()

    head = Gtk.MenuItem(label=adapter_label)
    head.set_sensitive(False)
    menu.append(head)
    menu.append(Gtk.SeparatorMenuItem())

    devices = list_devices()
    if not devices:
        empty = Gtk.MenuItem(label="No paired devices")
        empty.set_sensitive(False)
        menu.append(empty)
        add = Gtk.MenuItem(label="Add a device…")
        add.connect("activate", lambda *_: open_settings())
        menu.append(add)
    else:
        for mac, name, connected in devices:
            suffix = "  ✓" if connected else ""
            item = Gtk.MenuItem(label=f"{name}{suffix}")
            if connected:
                item.connect(
                    "activate",
                    lambda *_a, m=mac: device_action(m, False),
                )
            else:
                item.connect(
                    "activate",
                    lambda *_a, m=mac: device_action(m, True),
                )
            menu.append(item)

    if full:
        menu.append(Gtk.SeparatorMenuItem())
        if not powered:
            on = Gtk.MenuItem(label="Turn Bluetooth on")
            on.connect(
                "activate",
                lambda *_: _run(["/usr/local/bin/ps4-bt-adapter.sh", "on"], timeout=6),
            )
            menu.append(on)
        else:
            off = Gtk.MenuItem(label="Turn Bluetooth off")
            off.connect(
                "activate",
                lambda *_: _run(["/usr/local/bin/ps4-bt-adapter.sh", "off"], timeout=6),
            )
            menu.append(off)
        pair_ds = Gtk.MenuItem(label="Pair DualShock 4 / DualSense…")
        fix = "/usr/local/sbin/ps4-dualshock-fix.sh"
        if os.path.isfile(fix):
            pair_ds.connect(
                "activate",
                lambda *_: subprocess.Popen(["sudo", fix], start_new_session=True),
            )
        else:
            pair_ds.connect("activate", lambda *_: open_settings())
        menu.append(pair_ds)
        settings = Gtk.MenuItem(label="Bluetooth settings")
        settings.connect("activate", lambda *_: open_settings())
        menu.append(settings)

    menu.show_all()
    return menu


def popup_menu(full: bool) -> None:
    menu = build_menu(full)
    ax, ay = pointer_anchor()
    menu.show_all()

    def _pos_func(*_args):
        return int(ax), int(ay), True

    try:
        menu.popup(None, None, _pos_func, None, 1, Gtk.get_current_event_time())
        return
    except TypeError as exc:
        _log(f"menu.popup fallback: {exc}")

    root = Gdk.Screen.get_default().get_root_window()
    rect = Gdk.Rectangle()
    rect.x = max(0, ax)
    rect.y = max(0, ay)
    rect.width = 1
    rect.height = 1
    if root is not None:
        menu.popup_at_rect(
            rect,
            root,
            Gdk.Gravity.NORTH_WEST,
            Gdk.Gravity.NORTH_WEST,
            None,
        )


def main() -> int:
    _env_setup()
    _log(f"=== start argv={sys.argv}")
    full = "--full" in sys.argv
    if "--quick" in sys.argv:
        full = False
    ensure_applet()
    # Reap stray Dock tray only (keep applet)
    subprocess.run(
        ["pkill", "-u", str(UID), "-x", "blueman-tray"],
        capture_output=True,
    )
    Gtk.init(sys.argv)
    popup_menu(full)
    Gtk.main()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
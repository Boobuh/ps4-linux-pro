#!/usr/bin/env python3
"""LEGACY Dock LAN StatusIcon — DISABLED.

Tray LAN is a JWM TrayButton (ps4-tray.conf). Kept for reference / emergency only.
Set PS4_ALLOW_DOCK_APPLET=1 to run (not supported on the shortcuts-only tray).
"""
import os
import sys

# Default off. Even PS4_ALLOW_DOCK_APPLET=1 is refused while shortcuts-only flag exists.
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
CONN_NAME = "ps4-ethernet"
ICON_ON = [
    os.path.expanduser("~/.icons/jwm/ps4-lan-tray-on.png"),
    os.path.expanduser("~/.icons/jwm/ps4-lan-tray.png"),
    "/usr/local/share/icons/ps4-lan-tray-on.png",
    "/usr/local/share/icons/ps4-lan-tray.png",
]
ICON_OFF = [
    os.path.expanduser("~/.icons/jwm/ps4-lan-tray-off.png"),
    "/usr/local/share/icons/ps4-lan-tray-off.png",
    os.path.expanduser("~/.icons/jwm/ps4-lan-tray.png"),
    "/usr/local/share/icons/ps4-lan-tray.png",
]


def _run(cmd, timeout=5):
    """Short timeouts — never hang the GTK loop / look like a freeze."""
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


def _ssh_uplink_ifaces():
    """Ifaces that currently carry a default route (SSH path). Never kill these."""
    r = _run(["ip", "-4", "route", "show", "default"], timeout=3)
    ifaces = set()
    if r and r.returncode == 0:
        for line in r.stdout.splitlines():
            # default via … dev mlan0 …
            parts = line.split()
            if "dev" in parts:
                ifaces.add(parts[parts.index("dev") + 1])
    return ifaces


def ethernet_devices():
    """Return list of (dev, state, connection) for type=ethernet only.

    Never treat wifi/bridge as LAN. Skip unknown/Baikal ghost probes that hang.
    """
    r = _run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"], timeout=4)
    if not r or r.returncode != 0:
        return []
    out = []
    for line in r.stdout.splitlines():
        parts = line.split(":")
        if len(parts) < 4:
            continue
        dev, typ, state, conn = parts[0], parts[1], parts[2], ":".join(parts[3:])
        if typ != "ethernet":
            continue
        # Ignore pseudo / external bridges mistaken as eth
        if dev.startswith("pan") or dev.startswith("docker") or dev.startswith("veth"):
            continue
        out.append((dev, state, conn if conn != "--" else ""))
    return out


def ipv4_for(dev: str) -> str:
    r = _run(["nmcli", "-t", "-f", "IP4.ADDRESS", "device", "show", dev])
    if not r or r.returncode != 0:
        return ""
    for line in r.stdout.splitlines():
        if ":" in line:
            addr = line.split(":", 1)[1].strip()
            if addr:
                return addr.split("/")[0]
    return ""


def ensure_profile(ifname: str = ""):
    """Create ethernet profile only if missing. Never modify an active profile."""
    r = _run(["nmcli", "-t", "-f", "NAME", "connection", "show"], timeout=4)
    names = set(r.stdout.splitlines()) if r and r.returncode == 0 else set()
    if CONN_NAME in names:
        return True
    # Bind to concrete ifname when known — "*" can poke unbound Baikal and hang.
    iface = ifname if ifname else ""
    cmd = [
        "nmcli",
        "connection",
        "add",
        "type",
        "ethernet",
        "con-name",
        CONN_NAME,
        "ipv4.method",
        "auto",
        "ipv6.method",
        "ignore",
        "connection.autoconnect",
        "yes",
        "connection.autoconnect-priority",
        "50",
    ]
    if iface:
        cmd.extend(["ifname", iface])
    else:
        # No device yet — skip create (status-only). Avoid ifname=* probe storms.
        return False
    r = _run(cmd, timeout=6)
    return bool(r and r.returncode == 0)


def lan_status():
    """dict: state in {connected, disconnected, unavailable, missing}, dev, ip, conn."""
    devs = ethernet_devices()
    if not devs:
        return {
            "state": "missing",
            "dev": "",
            "ip": "",
            "conn": "",
            "label": "No Ethernet adapter",
        }
    # Prefer connected, else first
    connected = [d for d in devs if d[1] == "connected"]
    pick = connected[0] if connected else devs[0]
    dev, state, conn = pick
    ip = ipv4_for(dev) if state == "connected" else ""
    if state == "connected":
        label = f"Connected — {dev}" + (f" ({ip})" if ip else "")
        st = "connected"
    elif state in ("unavailable", "unmanaged"):
        label = f"Cable unplugged — {dev}"
        st = "unavailable"
    else:
        label = f"Disconnected — {dev}"
        st = "disconnected"
    return {"state": st, "dev": dev, "ip": ip, "conn": conn, "label": label}


def notify(summary: str, body: str = ""):
    _run(["notify-send", "-a", "LAN", "-i", "network-wired", summary, body], timeout=3)


def first_icon(paths):
    for p in paths:
        if os.path.isfile(p):
            return p
    return None


class LanTray(Gtk.StatusIcon):
    def __init__(self) -> None:
        super().__init__()
        self.set_title("LAN")
        self.set_tooltip_text("LAN")
        self._state = ""
        self.connect("activate", self.on_click)
        self.connect("popup-menu", self.on_popup)
        self.refresh()
        GLib.timeout_add_seconds(3, self.poll)

    def poll(self):
        self.refresh()
        return True

    def refresh(self):
        st = lan_status()
        key = st["state"]
        if key != self._state:
            self._state = key
            # Connected = solid white PC/LAN glyph.
            # Cable not connected (missing / unplugged / disconnected) = same
            # glyph crossed by a diagonal white slash (ps4-lan-tray-off.png).
            use_off = key != "connected"
            icon = first_icon(ICON_OFF if use_off else ICON_ON)
            if icon:
                self.set_from_file(icon)
            else:
                self.set_from_icon_name("network-wired")
        tip = "LAN — " + st["label"]
        self.set_tooltip_text(tip)
        return True

    def on_click(self, *_a):
        self.show_menu(3, Gtk.get_current_event_time())
        return True

    def on_popup(self, _icon, button, time):
        self.show_menu(button, time)

    def show_menu(self, button, time):
        st = lan_status()
        menu = Gtk.Menu()

        head = Gtk.MenuItem(label=st["label"])
        head.set_sensitive(False)
        menu.append(head)
        menu.append(Gtk.SeparatorMenuItem())

        if st["state"] == "connected":
            off = Gtk.MenuItem(label="Turn Off Ethernet")
            off.connect("activate", lambda *_: self.turn_off(st))
            menu.append(off)
        else:
            on = Gtk.MenuItem(label="Turn On Ethernet")
            on.connect("activate", lambda *_: self.turn_on(st))
            menu.append(on)
            if st["state"] == "missing":
                hint = Gtk.MenuItem(label="(No eth adapter — built-in needs driver)")
                hint.set_sensitive(False)
                menu.append(hint)

        menu.append(Gtk.SeparatorMenuItem())

        # Tray icons show/hide — single SoT: ps4-tray.conf via ps4-tray-sot
        tray_root = Gtk.MenuItem(label="Tray icons")
        tray_sub = Gtk.Menu()
        tray_root.set_submenu(tray_sub)
        for item_id, label, enabled in self._tray_items():
            mi = Gtk.CheckMenuItem(label=label)
            mi.set_active(enabled)
            # Keep at least one icon — still allow toggling lan off from here
            mid = item_id
            mi.connect("toggled", lambda w, i=mid: self._tray_toggle(i, w.get_active()))
            tray_sub.append(mi)
        menu.append(tray_root)

        menu.append(Gtk.SeparatorMenuItem())

        info = Gtk.MenuItem(label="Connection Information")
        info.connect("activate", lambda *_: self.show_info())
        menu.append(info)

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

    def _tray_sot_cmd(self, *args):
        for p in (
            "/usr/local/bin/ps4-tray-sot",
            "/usr/local/bin/ps4-tray-sot.py",
            "/ps4hdd/system/boot/ps4-tray-sot.py",
        ):
            if os.path.isfile(p):
                if p.endswith(".py"):
                    return [sys.executable, p, *args]
                return [p, *args]
        return None

    def _tray_items(self):
        """Return [(id, label, enabled), ...] in L→R menu order from SoT."""
        labels = {
            "language": "Language",
            "lightshot": "Lightshot",
            "wifi": "Wi‑Fi",
            "lan": "LAN",
            "bluetooth": "Bluetooth",
            "sound": "Sound",
        }
        order = ["language", "lightshot", "wifi", "lan", "bluetooth", "sound"]
        enabled_map = {k: True for k in order}
        cmd = self._tray_sot_cmd("list")
        if cmd:
            r = _run(cmd, timeout=5)
            if r and r.returncode == 0:
                for line in r.stdout.splitlines():
                    parts = line.strip().split()
                    # "ON   language   Language"
                    if len(parts) >= 2 and parts[0] in ("ON", "OFF"):
                        enabled_map[parts[1]] = parts[0] == "ON"
        return [(i, labels.get(i, i), enabled_map.get(i, True)) for i in order]

    def _tray_toggle(self, item_id: str, want_on: bool):
        cmd = self._tray_sot_cmd("enable" if want_on else "disable", item_id)
        if not cmd:
            notify("Tray", "ps4-tray-sot missing")
            return
        notify("Tray", f"{'Showing' if want_on else 'Hiding'} {item_id}…")

        def _job():
            r = _run(cmd, timeout=70)
            msg = f"{item_id} {'shown' if want_on else 'hidden'}"
            if r is None or r.returncode != 0:
                err = ((r.stderr if r else "") or (r.stdout if r else "") or "failed").strip()[:160]
                GLib.idle_add(notify, "Tray", err or f"{msg} failed")
            else:
                GLib.idle_add(notify, "Tray", msg)

        threading.Thread(target=_job, daemon=True).start()

    def turn_on(self, st):
        # NEVER-AGAIN: do not run `nmcli networking on/off` — that flaps Wi‑Fi/SSH.
        if not st.get("dev"):
            notify("LAN", "No Ethernet adapter (status only)")
            GLib.timeout_add(500, self.refresh)
            return
        ensure_profile(st["dev"])
        # Only bring up this ethernet device — never touch wifi/mlan.
        r = _run(["nmcli", "device", "connect", st["dev"]], timeout=12)
        if r and r.returncode == 0:
            notify("LAN", f"Connected {st['dev']}")
        else:
            r2 = _run(["nmcli", "connection", "up", CONN_NAME], timeout=12)
            if r2 and r2.returncode == 0:
                notify("LAN", "Ethernet connected")
            else:
                err = ((r.stderr if r else "") or (r2.stderr if r2 else "failed")).strip()
                notify("LAN", err[:200] or "Could not connect")
        GLib.timeout_add(500, self.refresh)

    def turn_off(self, st):
        dev = st.get("dev") or ""
        if not dev:
            notify("LAN", "No Ethernet device")
            return
        # Refuse to kill the active SSH/default-route iface (freeze looked like this).
        uplinks = _ssh_uplink_ifaces()
        if dev in uplinks:
            notify(
                "LAN",
                f"Refused: {dev} is the active network (would drop SSH). Use Wi‑Fi stay-up first.",
            )
            return
        if not uplinks:
            notify("LAN", "Refused: no other uplink — disconnect would isolate the console")
            return
        r = _run(["nmcli", "device", "disconnect", dev], timeout=8)
        if r and r.returncode == 0:
            notify("LAN", f"Disconnected {dev}")
        else:
            err = (r.stderr if r else "failed").strip()[:200]
            notify("LAN", err or "Could not disconnect")
        GLib.timeout_add(500, self.refresh)

    def show_info(self):
        st = lan_status()
        lines = [st["label"]]
        if st["dev"]:
            lines.append(f"Device: {st['dev']}")
        if st["ip"]:
            lines.append(f"IPv4: {st['ip']}")
        if st["conn"]:
            lines.append(f"Profile: {st['conn']}")
        if st["state"] == "missing":
            lines.append(
                "PCI Baikal Ethernet (104d:90d8) unbound — need MTS/ps4_gbe in kernel "
                "(docs/PS4-BAIKAL-LAN.md). sky2 ≠ Baikal."
            )
        body = "\n".join(lines)
        # Prefer zenity dialog if available
        if os.path.isfile("/usr/bin/zenity"):
            subprocess.Popen(
                [
                    "zenity",
                    "--info",
                    "--title=LAN",
                    "--width=360",
                    f"--text={body}",
                ],
                start_new_session=True,
            )
        else:
            notify("LAN", body)


def already_running() -> bool:
    me = os.getpid()
    needle = b"ps4-lan-tray-applet.py"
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
    LanTray()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

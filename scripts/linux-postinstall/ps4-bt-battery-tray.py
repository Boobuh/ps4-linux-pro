#!/usr/bin/python3
"""One tray icon per connected Bluetooth device, with its battery percentage (PS4 Arch, JWM).

Event-driven: BlueZ D-Bus signals (InterfacesAdded/Removed, PropertiesChanged on Device1/Battery1)
add and remove icons the moment a device connects or disconnects. Battery levels that BlueZ cannot see
are re-read every 30 s from files (cheap: a few small reads, no process spawns):

  BlueZ Battery1.Percentage                       headsets, mice, keyboards with the Battery Service
  /sys/class/power_supply/*  (scope Device)        DualShock 4 via hid-sony (sony_controller_battery_<mac>)
  /run/ps4-pad-battery/<mac>  "level status"       DualSense (no hid-playstation on 5.4): written by
                                                   ps4-dualsense-touchpad.py from input report byte 52
Devices without a battery reading get an icon without a number. Left click opens Bluetooth Devices
(blueman-manager). Started by ps4-tray-order-lock.sh (ensure_stock_applets). 2026-12-22.
"""
import glob
import os
import subprocess

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk, Pango, PangoCairo  # noqa: E402
import cairo  # noqa: E402

PAD_DIR = "/run/ps4-pad-battery"
SIZE = 40
GLYPH = 28    # device artwork above a 12 px battery strip
ICON_FOR = {"input-gaming": "input-gaming", "audio-headset": "audio-headset", "audio-headphones": "audio-headphones",
            "audio-card": "audio-speakers", "input-mouse": "input-mouse", "input-keyboard": "input-keyboard",
            "phone": "phone"}
# Sony pads: pick our own artwork by USB product id from BlueZ Modalias (usb:v054Cp0CE6d0100), so a
# DualSense and a DualShock 4 look different in the tray. Installed as theme icons (Papirus/hicolor
# "devices") and as plain files in PAD_ICON_DIR.
PAD_MODEL = {"0ce6": "dualsense", "0df2": "dualsense", "05c4": "dualshock4", "09cc": "dualshock4"}
PAD_ICON_DIR = "/usr/local/share/ps4-linux/icons"


def pad_icon(modalias):
    m = (modalias or "").lower()
    if m.startswith("usb:v054cp"):
        return PAD_MODEL.get(m[10:14])
    return None


def mac_of(path):
    return path.rsplit("/dev_", 1)[-1].replace("_", ":").lower()


def sysfs_battery(mac):
    """hid-sony & co. expose pads as power_supply with scope Device; the MAC is in the name or uevent."""
    for d in glob.glob("/sys/class/power_supply/*"):
        name = os.path.basename(d).lower()
        try:
            if mac.replace(":", "") not in name.replace(":", "").replace("_", ""):
                with open(f"{d}/uevent") as f:
                    if mac not in f.read().lower():
                        continue
            with open(f"{d}/capacity") as f:
                level = int(f.read().strip())
            status = ""
            if os.path.exists(f"{d}/status"):
                with open(f"{d}/status") as f:
                    status = f.read().strip().lower()
            return level, status in ("charging", "full")
        except (OSError, ValueError):
            continue
    return None


def pad_file_battery(mac):
    try:
        with open(f"{PAD_DIR}/{mac}") as f:
            level, status = f.read().split()[:2]
        return int(level), status in ("charging", "full")
    except (OSError, ValueError):
        return None


class Tray:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self.icons = {}          # object path → Gtk.StatusIcon
        self.theme = Gtk.IconTheme.get_default()
        for sig in ("InterfacesAdded", "InterfacesRemoved"):
            self.bus.signal_subscribe("org.bluez", "org.freedesktop.DBus.ObjectManager", sig, "/", None,
                                      Gio.DBusSignalFlags.NONE, lambda *a: self.schedule())
        self.bus.signal_subscribe("org.bluez", "org.freedesktop.DBus.Properties", "PropertiesChanged", None,
                                  None, Gio.DBusSignalFlags.NONE, self.on_props)
        self.pending = False
        self.refresh()
        GLib.timeout_add_seconds(30, self.tick)

    def on_props(self, _conn, _sender, _path, _iface, _sig, params):
        iface = params.unpack()[0]
        if iface in ("org.bluez.Device1", "org.bluez.Battery1"):
            self.schedule()

    def schedule(self):
        if not self.pending:     # coalesce bursts of signals (connect sends many)
            self.pending = True
            GLib.timeout_add(400, self.refresh)

    def tick(self):
        self.refresh()
        return True

    def devices(self):
        try:
            res = self.bus.call_sync("org.bluez", "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects",
                                     None, GLib.VariantType("(a{oa{sa{sv}}})"), Gio.DBusCallFlags.NONE, 3000, None)
        except GLib.Error:
            return {}
        out = {}
        for path, ifaces in res.unpack()[0].items():
            dev = ifaces.get("org.bluez.Device1")
            if not dev or not dev.get("Connected"):
                continue
            mac = mac_of(path)
            bat = None
            if "org.bluez.Battery1" in ifaces:
                bat = (int(ifaces["org.bluez.Battery1"].get("Percentage", 0)), False)
            bat = bat or sysfs_battery(mac) or pad_file_battery(mac)
            name = dev.get("Alias") or dev.get("Name") or mac
            icon = pad_icon(dev.get("Modalias")) or dev.get("Icon", "bluetooth")
            out[path] = (name, icon, bat)
        return out

    def render(self, icon, bat):
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE, SIZE)
        cr = cairo.Context(surf)
        name = ICON_FOR.get(icon, icon)
        pix = None
        for candidate in (name, "bluetooth-active", "bluetooth"):
            try:
                pix = self.theme.load_icon(candidate, GLYPH, Gtk.IconLookupFlags.FORCE_SIZE)
                break
            except GLib.Error:
                if os.path.exists(f"{PAD_ICON_DIR}/{candidate}.png"):
                    pix = GdkPixbuf.Pixbuf.new_from_file_at_size(f"{PAD_ICON_DIR}/{candidate}.png", GLYPH, GLYPH)
                    break
                continue
        if pix is not None:
            Gdk.cairo_set_source_pixbuf(cr, pix, (SIZE - pix.get_width()) / 2, 0 if bat else (SIZE - pix.get_height()) / 2)
            cr.paint()
        if bat:
            level, charging = bat
            text = f"{level}" + ("+" if charging else "")
            cr.rectangle(0, SIZE - 12, SIZE, 12)
            cr.set_source_rgba(0, 0, 0, 0.75)
            cr.fill()
            r, g, b = (0.95, 0.3, 0.25) if level <= 20 and not charging else (1, 1, 1)
            layout = PangoCairo.create_layout(cr)
            layout.set_font_description(Pango.FontDescription("Sans Bold 7"))
            layout.set_text(text, -1)
            w, h = layout.get_pixel_size()
            cr.move_to((SIZE - w) / 2, SIZE - 12 + (12 - h) / 2)
            cr.set_source_rgb(r, g, b)
            PangoCairo.show_layout(cr, layout)
        return Gdk.pixbuf_get_from_surface(surf, 0, 0, SIZE, SIZE)

    def refresh(self):
        self.pending = False
        devs = self.devices()
        for path in list(self.icons):
            if path not in devs:
                self.icons.pop(path).set_visible(False)
        for path, (name, icon, bat) in devs.items():
            si = self.icons.get(path)
            if si is None:
                si = Gtk.StatusIcon()
                si.connect("activate", lambda *_: subprocess.Popen(["blueman-manager"], start_new_session=True))
                self.icons[path] = si
            si.set_from_pixbuf(self.render(icon, bat))
            if bat:
                tip = f"{name} — {bat[0]}%" + (" (charging)" if bat[1] else "")
            else:
                tip = f"{name} — battery level not reported"
            si.set_tooltip_text(tip)
            si.set_title(name)
            si.set_visible(True)
        return False


def main():
    Tray()
    Gtk.main()


if __name__ == "__main__":
    main()

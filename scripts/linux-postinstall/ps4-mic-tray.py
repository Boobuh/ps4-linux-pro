#!/usr/bin/python3
"""Microphone tray icon, Windows-style (PS4 Arch, JWM). 2026-12-22, user request.

Its own tray icon (next to the speaker icon, like Windows), showing the DualSense mic:
  mic-on                              connected, mic live
  mic-off                             muted (pad mic button — PS5-style LED lit — or this icon)
  audio-input-microphone-none-panel   no DualSense connected
Hover   : tooltip = state + which apps are using the mic ("In use by: Discord"), like Windows.
Left    : flyout next to the icon — input device, mute button, level slider, "Sound settings".
Right   : menu — mute toggle, sound settings (pavucontrol Input Devices tab).

Mute = /run/ps4-pad-mic/<pad id> ("1" muted), shared with the pad button (ps4-dualsense-touchpad.py sets the
LED + hardware mute; ps4-dualsense-audio.py mutes PulseAudio "DualSense Mic"). For another input device the
mute button uses PulseAudio's own source mute. Event-driven: `pactl subscribe` + a 0.5 s stat of the state
dir; no process spawns while idle. Started by ps4-tray-order-lock.sh (ensure_stock_applets).
"""
import glob
import os
import subprocess

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

MIC_DIR = "/run/ps4-pad-mic"
PAD_SOURCE = "dualsense_mic"
DUALSENSE_IDS = ("0000054C:00000CE6", "0000054C:00000DF2")
ICON_ON, ICON_OFF, ICON_NONE = "mic-on", "mic-off", "audio-input-microphone-none-panel"
# our own plumbing streams, not "apps using the mic"
OWN_STREAMS = ("DualSense speaker", "DualShock 4 speaker", "DualSense mic", "PulseAudio Volume Control",
               "PulseAudio systray")


def connected_pads():
    """[pad id] for every DualSense hidraw node; id = BT MAC (HID_UNIQ) or hidrawN (USB)."""
    pads = []
    for ue in glob.glob("/sys/class/hidraw/hidraw*/device/uevent"):
        try:
            with open(ue) as f:
                kv = dict(line.rstrip("\n").split("=", 1) for line in f if "=" in line)
        except OSError:
            continue
        if "/devices/virtual/misc/uhid/" in os.path.realpath(ue):   # NOT /devices/virtual/: BT pads live there
            continue                                   # uhid twin for games (ps4_uhid_proxy.py)
        if any(i in kv.get("HID_ID", "").upper() for i in DUALSENSE_IDS):
            pid = kv.get("HID_UNIQ", "").strip().lower() or ue.split("/")[4]
            if pid not in pads:
                pads.append(pid)
    return pads


def pad_muted(pad_id):
    try:
        with open(f"{MIC_DIR}/{pad_id}") as f:
            return f.read().strip() == "1"
    except OSError:
        return False


def set_pad_muted(pad_id, muted):
    try:
        path = f"{MIC_DIR}/{pad_id}"
        data = b"1\n" if muted else b"0\n"
        try:                                   # exists: overwrite the 2 bytes in place — the dir is
            fd = os.open(path, os.O_WRONLY)    # sticky (1777), so renaming over root's file is EPERM
            try:
                os.write(fd, data)
            finally:
                os.close(fd)
            return
        except FileNotFoundError:
            pass
        os.makedirs(MIC_DIR, exist_ok=True)
        tmp = f"{MIC_DIR}/.{pad_id}.{os.getpid()}"
        with open(tmp, "w") as f:
            f.write("1\n" if muted else "0\n")
        os.chmod(tmp, 0o666)
        os.replace(tmp, f"{MIC_DIR}/{pad_id}")
    except OSError as err:
        print(f"ps4-mic-tray: cannot write mute state: {err}", flush=True)


def pactl(*args):
    try:
        return subprocess.run(["pactl", *args], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def sources():
    """[(name, description, index)] of real inputs (no monitors, no our feed sink)."""
    out, name, idx = [], None, None
    for line in pactl("list", "sources").splitlines():
        line = line.strip()
        if line.startswith("Source #"):
            idx, name = line[8:], None
        elif line.startswith("Name:"):
            name = line.split(":", 1)[1].strip()
        elif line.startswith("Description:") and name and not name.endswith(".monitor"):
            out.append((name, line.split(":", 1)[1].strip(), idx))
            name = None
    return out


def default_source():
    for line in pactl("info").splitlines():
        if line.startswith("Default Source:"):
            return line.split(":", 1)[1].strip()
    return ""


def apps_using(source_index):
    """application.name of recording streams on that source (Windows: "In use by …")."""
    apps, cur = [], None
    for line in pactl("list", "source-outputs").splitlines():
        line = line.strip()
        if line.startswith("Source Output #"):
            cur = None
        elif line.startswith("Source:"):
            cur = line.split(":", 1)[1].strip()
        elif line.startswith("application.name") and cur == source_index:
            app = line.split("=", 1)[1].strip().strip('"')
            if app not in OWN_STREAMS and app not in apps:
                apps.append(app)
    return apps


def source_volume(name):
    for tok in pactl("get-source-volume", name).split():
        if tok.endswith("%"):
            try:
                return int(tok[:-1])
            except ValueError:
                pass
    return 100


class MicTray:
    def __init__(self):
        self.icon = Gtk.StatusIcon()
        self.icon.set_title("Microphone")
        self.icon.connect("activate", self.toggle_flyout)
        self.icon.connect("popup-menu", self.popup)
        self.flyout = None
        self.state = None
        self._sig = None
        self.refresh()
        GLib.timeout_add(500, self.poll_files)
        GLib.timeout_add_seconds(10, self.safety_refresh)   # a missed pactl event never sticks
        self.watch_pulse()

    # ------------------------------------------------------------ state
    def current(self):
        """(input name, description, index, connected-DualSense?, muted?)."""
        pads = connected_pads()
        src = sources()
        dflt = default_source()
        chosen = next((s for s in src if s[0] == dflt and s[0] != "dualsense_mic_feed"), None)
        if chosen is None:
            chosen = next((s for s in src if s[0] == PAD_SOURCE), None)
        if chosen and chosen[0] == PAD_SOURCE:
            return chosen + (bool(pads), any(pad_muted(p) for p in pads))
        if chosen:
            return chosen + (bool(pads), pactl("get-source-mute", chosen[0]).strip().endswith("yes"))
        if pads:
            # NEVER-AGAIN 2026-12-22: PulseAudio briefly unreachable (pactl "Connection refused" under WoW
            # load) or the pad mic not loaded yet → the tray said "not connected" for a connected pad.
            # The pad and its mute state come from sysfs + /run files, not from PulseAudio.
            return (PAD_SOURCE, "DualSense Mic", None, True, any(pad_muted(p) for p in pads))
        return ("", "", None, False, False)

    def refresh(self):
        name, desc, idx, pad, muted = self.current()
        if name == PAD_SOURCE and not pad or not name:
            icon, text = ICON_NONE, "Microphone: DualSense not connected"
        elif muted:
            icon, text = ICON_OFF, f"Microphone: {desc} — muted"
        else:
            icon, text = ICON_ON, f"Microphone: {desc}"
        users = apps_using(idx) if idx else []
        if users:
            text += "\nIn use by: " + ", ".join(users)
        if (icon, text) != self.state:
            self.state = (icon, text)
            self.icon.set_from_icon_name(icon)
            self.icon.set_tooltip_text(text)
        if self.flyout:
            self.flyout.sync()
        return False

    def safety_refresh(self):
        try:
            self.refresh()
        except Exception as err:                            # never let the timer die
            print(f"ps4-mic-tray: refresh: {err}", flush=True)
        return True

    def poll_files(self):
        """Pad connect/disconnect (hidraw nodes) and mute flips (state files): one stat pass."""
        sig = []
        for path in sorted(glob.glob(f"{MIC_DIR}/*") + glob.glob("/sys/class/hidraw/hidraw*")):
            try:
                sig.append((path, os.stat(path).st_mtime_ns))
            except OSError:
                pass
        if sig != self._sig:
            self._sig = sig
            self.safety_refresh()
        return True

    def watch_pulse(self):
        try:
            self.sub = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
        except OSError:
            GLib.timeout_add_seconds(10, self._rewatch)
            return
        GLib.io_add_watch(self.sub.stdout, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.on_pulse)

    def _rewatch(self):
        self.watch_pulse()
        return False

    def on_pulse(self, src, cond):
        if cond & GLib.IO_HUP:
            GLib.timeout_add_seconds(5, self._rewatch)          # PulseAudio restarted
            return False
        line = src.readline()
        if "source" in line or "server" in line:               # incl. source-output = app starts/stops
            GLib.idle_add(self.refresh)
        return True

    # ------------------------------------------------------------ actions
    def toggle_mute(self, *_):
        name, _d, _i, _pad, muted = self.current()
        if name == PAD_SOURCE:
            for p in connected_pads():
                set_pad_muted(p, not muted)                    # pad LED + hardware mute follow
        elif name:
            pactl("set-source-mute", name, "0" if muted else "1")
        self.refresh()

    def open_settings(self, *_):
        if self.flyout:
            self.flyout.destroy()
        subprocess.Popen(["pavucontrol", "--tab=4"], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)

    def toggle_flyout(self, *_):
        if self.flyout:
            self.flyout.destroy()
            return
        self.flyout = Flyout(self)
        self.flyout.connect("destroy", lambda *_: setattr(self, "flyout", None))

    def popup(self, icon, button, time):
        name, _d, _i, pad, muted = self.current()
        menu = Gtk.Menu()
        m = Gtk.MenuItem(label="Unmute microphone" if muted else "Mute microphone")
        m.set_sensitive(bool(name) and not (name == PAD_SOURCE and not pad))
        m.connect("activate", self.toggle_mute)
        menu.append(m)
        s = Gtk.MenuItem(label="Sound settings")
        s.connect("activate", self.open_settings)
        menu.append(s)
        menu.show_all()
        menu.popup(None, None, Gtk.StatusIcon.position_menu, icon, button, time)


class Flyout(Gtk.Window):
    """Windows-like quick panel under the tray icon: device, mute, level, settings link."""

    def __init__(self, tray):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self.tray = tray
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_keep_above(True)
        self.set_type_hint(Gdk.WindowTypeHint.DROPDOWN_MENU)
        self.set_border_width(12)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_size_request(380, -1)         # fixed width like Windows: controls never jump
        self.add(box)
        title = Gtk.Label(xalign=0)
        title.set_markup("<b>Microphone</b>")
        box.pack_start(title, False, False, 0)
        self.device = Gtk.ComboBoxText()
        self.device.connect("changed", self.on_device)
        box.pack_start(self.device, False, False, 0)
        row = Gtk.Box(spacing=8)
        self.mute = Gtk.Button()
        self.mute.set_relief(Gtk.ReliefStyle.NONE)
        self.mute.connect("clicked", lambda *_: self.tray.toggle_mute())
        row.pack_start(self.mute, False, False, 0)
        self.level = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 150, 1)
        self.level.set_size_request(240, -1)
        self.level.set_value_pos(Gtk.PositionType.RIGHT)
        self.level.add_mark(100, Gtk.PositionType.BOTTOM, None)
        self.level.connect("value-changed", self.on_level)
        row.pack_start(self.level, True, True, 0)
        box.pack_start(row, False, False, 0)
        self.status = Gtk.Label(xalign=0)
        self.status.set_line_wrap(True)
        self.status.set_max_width_chars(44)
        box.pack_start(self.status, False, False, 0)
        link = Gtk.LinkButton.new_with_label("", "Sound settings")
        link.set_halign(Gtk.Align.START)
        link.connect("activate-link", lambda *_: (self.tray.open_settings(), True)[1])
        box.pack_start(link, False, False, 0)
        self._syncing = False
        self.connect("focus-out-event", lambda *_: self.destroy())
        self.connect("key-press-event", lambda _w, ev: ev.keyval == Gdk.KEY_Escape and self.destroy())
        self.sync()
        self.show_all()
        self.place()
        self.present()

    def place(self):
        ok, screen, rect, _orient = self.tray.icon.get_geometry()
        w, h = self.get_size()
        sw = Gdk.Screen.get_default().get_width()
        if ok:
            x = min(max(0, rect.x + rect.width // 2 - w // 2), sw - w - 4)
            y = rect.y + rect.height + 4                    # JWM tray is at the top
        else:
            x, y = sw - w - 4, 52
        self.move(x, y)

    def sync(self):
        self._syncing = True
        name, desc, idx, pad, muted = self.tray.current()
        self.device.remove_all()
        for n, d, _i in sources():
            if n == "dualsense_mic_feed":
                continue
            self.device.append(n, d)
        if name:
            self.device.set_active_id(name)
        live = bool(name) and not (name == PAD_SOURCE and not pad)
        self.mute.set_image(Gtk.Image.new_from_icon_name(
            ICON_NONE if not live else ICON_OFF if muted else ICON_ON, Gtk.IconSize.LARGE_TOOLBAR))
        self.mute.set_tooltip_text("Unmute" if muted else "Mute")
        self.mute.set_sensitive(live)
        self.level.set_sensitive(live)
        if name:
            self.level.set_value(source_volume(name))
        users = apps_using(idx) if idx else []
        if not live:
            self.status.set_text("DualSense not connected")
        elif muted:
            self.status.set_text("Muted — press the mic button on the pad, or the mic icon here")
        else:
            self.status.set_text("In use by: " + ", ".join(users) if users else "Not in use")
        self._syncing = False

    def on_device(self, combo):
        if not self._syncing and combo.get_active_id():
            pactl("set-default-source", combo.get_active_id())
            self.tray.refresh()

    def on_level(self, scale):
        if not self._syncing:
            name = self.device.get_active_id()
            if name:
                pactl("set-source-volume", name, f"{int(scale.get_value())}%")


if __name__ == "__main__":
    MicTray()
    Gtk.main()

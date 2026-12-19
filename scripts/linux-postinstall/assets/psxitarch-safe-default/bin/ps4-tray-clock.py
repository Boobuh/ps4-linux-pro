#!/usr/bin/env python3
"""Mid-tray clock as its OWN window — only this widget re-paints each second.

NEVER-AGAIN 2026-12-17: JWM <Clock … %S> redraws the entire tray every tick,
so TaskList (Pcmanfm) blinks. This overlay sits on top of a mid-tray Spacer
and updates text in-place; JWM tray stays static.

Weekday/month names follow the *system* language (LANG /etc/locale.conf via
lang-config) — not a hard-coded Ukrainian locale. Keyboard EN↔UA is unrelated.

Font: default Apple-style (SF Pro Text / .SF NS), fully customizable via
~/.config/ps4/tray-clock.conf — see ps4-tray-clock-font.sh.
"""
from __future__ import annotations

import locale
import os
import subprocess
import sys
import time
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango

# Match TrayStyle (safe-default jwmrc)
BG = "#29353B"
FG = "#FFFFFF"
FMT = "%A  %d %B %Y   %H:%M:%S"
TRAY_H = 48
PAD_X = 16
MAX_W = 640
MIN_W = 280
# Re-read locale + font config periodically (manual switch without restart).
LOCALE_POLL_S = 30
FONT_POLL_S = 30
ENSURE_MAPPED_S = 20

# Default: Apple system UI look. Fallbacks if SF not installed yet.
DEFAULT_FAMILY = "SF Pro Text"
DEFAULT_SIZE = 17
FAMILY_FALLBACKS = (
    "SF Pro Text",
    "SF Pro Display",
    ".SF NS",
    "SF NS Text",
    "Helvetica Neue",
    "Yeseva One",
    "Cantarell",
    "Sans",
)

CONF_CANDIDATES = (
    os.environ.get("PS4_TRAY_CLOCK_CONF") or "",
    str(Path.home() / ".config/ps4/tray-clock.conf"),
    "/usr/local/share/ps4/tray-clock.conf",
)


def _read_locale_conf() -> str | None:
    p = Path("/etc/locale.conf")
    if not p.is_file():
        return None
    found: dict[str, str] = {}
    try:
        for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, val = line.partition("=")
            key = key.strip()
            val = val.strip().strip('"').strip("'")
            if key in ("LC_TIME", "LC_ALL", "LANG") and val:
                found[key] = val
    except OSError:
        return None
    return found.get("LC_TIME") or found.get("LC_ALL") or found.get("LANG")


def apply_system_time_locale() -> str:
    """Set LC_TIME from env or /etc/locale.conf. Returns the locale name used."""
    candidates: list[str] = []
    for key in ("LC_TIME", "LC_ALL", "LANG"):
        v = (os.environ.get(key) or "").strip()
        if v and v not in candidates:
            candidates.append(v)
    conf = _read_locale_conf()
    if conf and conf not in candidates:
        candidates.append(conf)
    expanded: list[str] = []
    for c in candidates:
        expanded.append(c)
        if "." not in c and "_" in c:
            expanded.append(f"{c}.UTF-8")
            expanded.append(f"{c}.utf8")
    expanded.append("C.UTF-8")
    expanded.append("C")

    last_err: Exception | None = None
    for loc in expanded:
        try:
            locale.setlocale(locale.LC_TIME, loc)
            return loc
        except locale.Error as e:
            last_err = e
            continue
    if last_err:
        print(f"ps4-tray-clock: locale fallback C ({last_err})", file=sys.stderr)
    return "C"


def _conf_paths() -> list[Path]:
    out: list[Path] = []
    for c in CONF_CANDIDATES:
        c = (c or "").strip()
        if c:
            out.append(Path(c))
    return out


def read_font_conf() -> dict[str, str]:
    """Parse tray-clock.conf (KEY=value). Env overrides: PS4_TRAY_CLOCK_FONT / SIZE."""
    cfg: dict[str, str] = {}
    for p in _conf_paths():
        if not p.is_file():
            continue
        try:
            for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, _, v = line.partition("=")
                cfg[k.strip().lower()] = v.strip().strip('"').strip("'")
        except OSError:
            continue
        break  # first existing file wins
    # Env wins over file
    if os.environ.get("PS4_TRAY_CLOCK_PANGO"):
        cfg["pango"] = os.environ["PS4_TRAY_CLOCK_PANGO"].strip()
    if os.environ.get("PS4_TRAY_CLOCK_FONT"):
        cfg["family"] = os.environ["PS4_TRAY_CLOCK_FONT"].strip()
    if os.environ.get("PS4_TRAY_CLOCK_SIZE"):
        cfg["size"] = os.environ["PS4_TRAY_CLOCK_SIZE"].strip()
    return cfg


def _family_installed(family: str) -> bool:
    fam = (family or "").strip()
    if not fam:
        return False
    try:
        out = subprocess.check_output(
            ["fc-list", f":family={fam}", "family"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
        )
        return bool(out.strip())
    except (OSError, subprocess.SubprocessError):
        # Fallback: ask Pango
        try:
            desc = Pango.FontDescription(f"{fam} 12")
            return bool(desc.get_family())
        except Exception:
            return False


def resolve_font_description(cfg: dict[str, str] | None = None) -> tuple[str, str]:
    """Return (pango_string, source_note)."""
    cfg = cfg if cfg is not None else read_font_conf()
    pango = (cfg.get("pango") or "").strip()
    if pango:
        return pango, "pango"

    family = (cfg.get("family") or cfg.get("font") or DEFAULT_FAMILY).strip()
    try:
        size = int(float(cfg.get("size") or DEFAULT_SIZE))
    except ValueError:
        size = DEFAULT_SIZE
    size = max(10, min(36, size))

    # Prefer configured family if installed; else walk Apple → gothic → sans
    order: list[str] = []
    for f in (family, *FAMILY_FALLBACKS):
        if f and f not in order:
            order.append(f)
    chosen = order[-1]
    for f in order:
        if _family_installed(f):
            chosen = f
            break
    return f"{chosen} {size}", f"family={chosen} size={size}"


def _max_clock_width_px(label: Gtk.Label, fmt: str) -> int:
    """Worst-case string width so we never resize/re-center on tick (NEVER-AGAIN flicker)."""
    samples: list[str] = []
    for day in range(1, 32):
        for hour in (0, 9, 12, 23):
            for minute in (0, 59):
                for sec in (0, 8, 59):
                    t = time.struct_time((2024, 9, day, hour, minute, sec, 0, 0, -1))
                    try:
                        samples.append(time.strftime(fmt, t))
                    except Exception:
                        pass
    for month in range(1, 13):
        for wd in range(7):
            t = time.struct_time((2024, month, 15, 23, 59, 58, wd, 0, -1))
            try:
                samples.append(time.strftime(fmt, t))
            except Exception:
                pass
    # Long weekday/month names in current locale
    try:
        samples.append(time.strftime(fmt))
    except Exception:
        samples.append("Wednesday  31 December 2024   23:59:59")
    w_max = MIN_W
    for s in samples:
        label.set_text(s)
        label.get_preferred_size()
        req = label.get_preferred_width()
        natural = req[1] if req and len(req) > 1 else MIN_W
        w_max = max(w_max, int(natural) + PAD_X * 2)
    return max(MIN_W, min(MAX_W, w_max))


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
        # DOCK + early resize races to 10×10 on this stack; NORMAL + map-event.
        self.set_type_hint(Gdk.WindowTypeHint.NORMAL)
        self.set_app_paintable(True)
        self.stick()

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
        self._label.set_xalign(0.5)
        self._font_key = ""
        self._fixed_w = MIN_W
        self._placed = False
        self._conf_mtime: dict[str, float] = {}
        self._ensure_miss = 0
        self._apply_font(force=True)
        self.add(self._label)

        self.connect("button-press-event", self._on_click)
        self.connect("destroy", Gtk.main_quit)

        self._screen_w = Gdk.Screen.get_default().get_width()
        self.set_default_size(self._fixed_w, TRAY_H)
        self.set_size_request(self._fixed_w, TRAY_H)
        self.connect("map-event", self._on_map)

        self._locale_name = apply_system_time_locale()
        self._recompute_fixed_geometry()
        self._tick()
        # Align to next wall-clock second, then every 1000ms
        delay = max(50, 1000 - (int(time.time() * 1000) % 1000))
        GLib.timeout_add(delay, self._arm_second)
        GLib.timeout_add_seconds(LOCALE_POLL_S, self._poll_locale)
        GLib.timeout_add_seconds(FONT_POLL_S, self._poll_font)
        # NEVER-AGAIN 2026-12-18: after reboot GTK can leave us IsUnmapped while
        # the process still holds the flock — datetime vanishes from the tray.
        GLib.timeout_add_seconds(ENSURE_MAPPED_S, self._ensure_mapped)

    def _conf_mtimes_changed(self) -> bool:
        changed = False
        for p in _conf_paths():
            if not p.is_file():
                continue
            key = str(p)
            try:
                mt = p.stat().st_mtime
            except OSError:
                continue
            if self._conf_mtime.get(key) != mt:
                self._conf_mtime[key] = mt
                changed = True
        return changed

    def _recompute_fixed_geometry(self) -> None:
        self._fixed_w = _max_clock_width_px(self._label, FMT)
        self.resize(self._fixed_w, TRAY_H)
        self.set_size_request(self._fixed_w, TRAY_H)
        self._placed = False

    def _apply_font(self, force: bool = False) -> None:
        pango, note = resolve_font_description()
        if not force and pango == self._font_key:
            return
        self._font_key = pango
        self._label.override_font(Pango.FontDescription(pango))
        print(f"ps4-tray-clock: font → {pango} ({note})", file=sys.stderr)
        self._recompute_fixed_geometry()

    def _poll_font(self) -> bool:
        try:
            if self._conf_mtimes_changed():
                self._apply_font(force=True)
            elif self._font_key:
                self._apply_font(force=False)
        except Exception as e:
            print(f"ps4-tray-clock: font poll: {e}", file=sys.stderr)
        return True

    def _on_map(self, *_args):
        self._place_fixed()
        return False

    def _x_viewable(self) -> bool:
        # GTK get_mapped() can stay True while JWM/X left the window unmapped or
        # iconified (reload/restart right after boot) — check the real X state.
        gdk_win = self.get_window()
        if gdk_win is None:
            return False
        # GDK never learns about an external XUnmapWindow (viewable/state stay
        # "ok"), so ask the X server directly; fall back to GDK flags.
        try:
            out = subprocess.run(
                ["xwininfo", "-name", "ps4-tray-clock"],
                capture_output=True,
                text=True,
                timeout=2,
            ).stdout
            for line in out.splitlines():
                if "Map State:" in line:
                    return "IsViewable" in line
        except Exception:
            pass
        bad = Gdk.WindowState.ICONIFIED | Gdk.WindowState.WITHDRAWN
        return gdk_win.is_viewable() and not (gdk_win.get_state() & bad)

    def _ensure_mapped(self) -> bool:
        try:
            if self._x_viewable():
                self._ensure_miss = 0
                self.set_keep_above(True)
                return True
            self._ensure_miss += 1
            # Debounce: JWM reload can unmap for a few hundred ms — do not flash hide/show.
            if self._ensure_miss < 2:
                return True
            gw = self.get_window()
            print(
                "ps4-tray-clock: window not viewable "
                f"(state={int(gw.get_state()) if gw else None} "
                f"viewable={gw.is_viewable() if gw else None}) — gentle remap",
                file=sys.stderr,
            )
            self.deiconify()
            self.show_all()
            self.present()
            self.stick()
            self.set_keep_above(True)
            self._place_fixed()
            self._ensure_miss = 0
        except Exception as e:
            print(f"ps4-tray-clock: ensure_mapped: {e}", file=sys.stderr)
        return True  # keep polling

    def _place_fixed(self) -> None:
        w = self._fixed_w
        self._screen_w = Gdk.Screen.get_default().get_width()
        self.move(max(0, (self._screen_w // 2) - (w // 2)), 0)
        self._placed = True

    def _place(self, w: int) -> None:
        # Legacy callers — keep fixed geometry only.
        if not self._placed:
            self._place_fixed()

    def _arm_second(self) -> bool:
        self._tick()
        GLib.timeout_add(1000, self._tick)
        return False

    def _poll_locale(self) -> bool:
        name = apply_system_time_locale()
        if name != self._locale_name:
            self._locale_name = name
            self._recompute_fixed_geometry()
            self._tick()
        return True

    def _tick(self) -> bool:
        try:
            text = time.strftime(FMT)
        except Exception:
            text = time.strftime("%Y-%m-%d %H:%M:%S")
        if self._label.get_text() != text:
            self._label.set_text(text)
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
    win = TrayClock()
    win.show_all()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())

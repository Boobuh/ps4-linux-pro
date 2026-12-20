#!/usr/bin/env python3
"""Start-menu Easter egg: mushroom → PS logo while JWM root menu is open.

Pure X11 overlay (no Gtk): one persistent override-redirect window, Map/Unmap
only. Listens for MapNotify on the root so the swap is snappy; short poll as
backup. Click-through via XShape input. No jwm -reload.

If the overlay XID is destroyed (BadWindow), recreate it — never stick in
mapped=True with a dead window. While the menu is open, re-raise + repaint each
poll so JWM hover redraw cannot leave the mushroom on top.
"""
from __future__ import annotations

import os
import sys
import time

from PIL import Image
from Xlib import X, display
from Xlib.error import BadWindow
from Xlib.ext import shape

UID = os.getuid() or 1000
HOME = os.path.expanduser("~")
ICON_ACTIVE = [
    f"{HOME}/.icons/jwm/psxita-tray-start-active.png",
    "/usr/local/share/icons/psxita-tray-start-active.png",
    "/usr/local/share/ps4/psxita-tray-start-active.png",
    "/usr/local/share/ps4/tray-icons/psxita-tray-start-active.png",
    "/usr/local/share/ps4-linux-pro/tray-icons/psxita-tray-start-active.png",
]
CELL = 48
BG = (0x29, 0x35, 0x3B, 255)
# Menu under Start (observed ~170×446+0+47)
MENU_Y_MIN, MENU_Y_MAX = 8, 70
MENU_X_MAX = 48
MENU_MIN_H, MENU_MAX_H = 100, 900
MENU_MIN_W, MENU_MAX_W = 90, 520
# Hide after N consecutive misses (~50–75ms @ 25ms poll)
HIDE_MISS = 2
POLL_S = 0.03  # only used while the menu is open; idle = blocking select, 0% CPU


def resolve_icon() -> str | None:
    for p in ICON_ACTIVE:
        if os.path.isfile(p) and os.path.getsize(p) > 200:
            return p
    return None


def _fix_xauth() -> None:
    os.environ.setdefault("DISPLAY", ":0")
    xa = os.environ.get("XAUTHORITY", "")
    if xa and (not os.path.isfile(xa) or os.path.getsize(xa) == 0):
        os.environ.pop("XAUTHORITY", None)
        return
    default = os.path.join(HOME, ".Xauthority")
    if not xa and os.path.isfile(default) and os.path.getsize(default) == 0:
        os.environ.pop("XAUTHORITY", None)


def already_running() -> bool:
    me = os.getpid()
    needle = b"ps4-start-easter-egg.py"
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


def load_rgba(path: str) -> bytes:
    im = Image.open(path).convert("RGBA")
    if im.size != (CELL, CELL):
        try:
            resample = Image.Resampling.LANCZOS
        except AttributeError:
            resample = Image.LANCZOS  # type: ignore[attr-defined]
        im = im.resize((CELL, CELL), resample)
    # Ensure opaque tray bg behind logo (no accidental full-transparent)
    bg = Image.new("RGBA", (CELL, CELL), BG)
    bg.alpha_composite(im)
    return bg.tobytes()


def geom_is_root_menu(x: int, y: int, w: int, h: int) -> bool:
    if y < MENU_Y_MIN or y > MENU_Y_MAX:
        return False
    if x > MENU_X_MAX:
        return False
    if not (MENU_MIN_H <= h <= MENU_MAX_H):
        return False
    if not (MENU_MIN_W <= w <= MENU_MAX_W):
        return False
    return True


class EasterX:
    def __init__(self, icon_path: str) -> None:
        self.d = display.Display()
        self._win_dead = False

        def _on_xerr(err, _req=None):
            # Flag our overlay if it vanishes; ignore races on short-lived menus.
            try:
                rid = int(getattr(err, "resource_id", 0) or 0)
            except Exception:
                rid = 0
            if self.win is not None and rid == int(self.win.id):
                self._win_dead = True
            return None

        self.d.set_error_handler(_on_xerr)
        self.screen = self.d.screen()
        self.root = self.screen.root
        self.rgba = load_rgba(icon_path)
        self.bgrx = self._rgba_to_bgrx(self.rgba)
        self.win = None
        self.gc = None
        self.pixmap = None
        self.mapped = False
        self.miss = 0
        self.menu_win = None
        self._create_overlay()
        # Fast path: MapNotify/UnmapNotify on children of root
        self.root.change_attributes(event_mask=X.SubstructureNotifyMask)
        self.d.flush()

    @staticmethod
    def _rgba_to_bgrx(rgba: bytes) -> bytes:
        bgrx = bytearray(CELL * CELL * 4)
        for i in range(CELL * CELL):
            o = i * 4
            bgrx[o] = rgba[o + 2]  # B
            bgrx[o + 1] = rgba[o + 1]  # G
            bgrx[o + 2] = rgba[o]  # R
            bgrx[o + 3] = 0
        return bytes(bgrx)

    def _create_overlay(self) -> None:
        # Persistent override-redirect window — Map/Unmap only (snappy).
        self.win = self.root.create_window(
            0,
            0,
            CELL,
            CELL,
            0,
            self.screen.root_depth,
            X.InputOutput,
            X.CopyFromParent,
            override_redirect=1,
            background_pixel=self.screen.black_pixel,
            event_mask=X.ExposureMask,
        )
        self.win.set_wm_name("ps4-start-easter")
        self.win.set_wm_class("ps4-start-easter", "ps4-start-easter")
        self.gc = self.win.create_gc()
        self.pixmap = self.win.create_pixmap(CELL, CELL, self.screen.root_depth)
        depth = self.screen.root_depth
        self.pixmap.put_image(
            self.gc, 0, 0, CELL, CELL, X.ZPixmap, depth, 0, self.bgrx
        )
        # Click-through so Start TrayButton still receives presses
        if self.d.has_extension("SHAPE"):
            try:
                self.win.shape_rectangles(
                    shape.SO.Set, shape.SK.Input, 0, 0, 0, []
                )
            except Exception:
                pass
        self._win_dead = False
        self.mapped = False
        self.d.flush()

    def _ensure_win(self) -> bool:
        if self._win_dead or self.win is None:
            try:
                self._create_overlay()
            except Exception as e:
                print(f"ps4-start-easter: recreate failed: {e}", file=sys.stderr)
                return False
        return self.win is not None

    def _paint(self) -> None:
        if not self._ensure_win():
            return
        try:
            self.win.copy_area(self.gc, self.pixmap, 0, 0, CELL, CELL, 0, 0)
            self.d.flush()
        except BadWindow:
            self._win_dead = True

    def _is_viewable(self) -> bool:
        if not self._ensure_win():
            return False
        try:
            attrs = self.win.get_attributes()
            self.d.sync()
            if self._win_dead:
                return False
            return attrs.map_state == X.IsViewable
        except BadWindow:
            self._win_dead = True
            return False
        except Exception:
            return False

    def show(self) -> None:
        if not self._ensure_win():
            return
        # Always raise + paint while menu open (JWM hover can restack tray above us).
        try:
            self.win.configure(
                x=0, y=0, width=CELL, height=CELL, stack_mode=X.Above
            )
            if not self.mapped or not self._is_viewable():
                self.win.map()
            self._paint()
            self.d.sync()
            if self._win_dead:
                self.mapped = False
                return
            self.mapped = self._is_viewable()
            self.miss = 0
            self.d.flush()
        except BadWindow:
            self._win_dead = True
            self.mapped = False

    def hide(self) -> None:
        if not self.mapped and not self._is_viewable():
            self.mapped = False
            return
        if not self._ensure_win():
            self.mapped = False
            return
        try:
            self.win.unmap()
            self.d.flush()
        except BadWindow:
            self._win_dead = True
        self.mapped = False
        self.miss = 0

    def menu_open_scan(self) -> bool:
        """Backup scan of root children (cheap vs spawning xwininfo)."""
        try:
            tree = self.root.query_tree()
        except Exception:
            return False
        my_id = int(self.win.id) if self.win is not None else -1
        for ch in tree.children:
            if int(ch.id) == my_id:
                continue
            try:
                attrs = ch.get_attributes()
                if attrs.map_state != X.IsViewable:
                    continue
                g = ch.get_geometry()
            except Exception:
                continue
            if geom_is_root_menu(g.x, g.y, g.width, g.height):
                return True
        return False

    def menu_still_open(self) -> bool:
        if self.menu_win is None:
            return False
        try:
            return self.menu_win.get_attributes().map_state == X.IsViewable
        except Exception:
            return False

    def handle_event(self, ev) -> None:
        et = ev.type
        if et == X.Expose and self.win is not None and ev.window.id == self.win.id:
            self._paint()
            return
        if et == X.DestroyNotify and self.win is not None and ev.window.id == self.win.id:
            self._win_dead = True
            self.mapped = False
            return
        if et == X.MapNotify:
            try:
                g = ev.window.get_geometry()
            except Exception:
                return
            if geom_is_root_menu(g.x, g.y, g.width, g.height):
                self.menu_win = ev.window
                self.show()
            return
        if et == X.UnmapNotify or et == X.DestroyNotify:
            # Don't hide immediately — poll confirms; avoids flicker on transient unmaps
            return

    def run(self) -> None:
        import select

        fd = self.d.fileno()
        while True:
            while self.d.pending_events() > 0:
                self.handle_event(self.d.next_event())

            if not self.mapped:
                # Idle: block until X says something (menu map). No timers, ~0% CPU.
                self.miss = 0
                select.select([fd], [], [])
                continue

            # Menu open: short tick — re-raise/repaint, confirm it is still there.
            if self.menu_still_open():
                self.miss = 0
                self.show()
            else:
                self.miss += 1
                if self.miss >= HIDE_MISS:
                    self.hide()
                    self.menu_win = None
            select.select([fd], [], [], POLL_S)


def main() -> int:
    _fix_xauth()
    if already_running():
        return 0
    icon = resolve_icon()
    if not icon:
        print("ps4-start-easter: no PS logo PNG", file=sys.stderr)
        return 1
    lock = f"/run/user/{UID}/ps4-start-easter.lock"
    try:
        os.makedirs(f"/run/user/{UID}", exist_ok=True)
        fd = os.open(lock, os.O_CREAT | os.O_RDWR, 0o644)
        import fcntl

        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # Keep fd open for lock lifetime; close on exit via process end.
        os.write(fd, f"{os.getpid()}\n".encode())
    except OSError:
        return 0

    try:
        EasterX(icon).run()
    except Exception as e:
        print(f"ps4-start-easter: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

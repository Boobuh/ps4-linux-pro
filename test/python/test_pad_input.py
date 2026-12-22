"""Unit tests for the PS pad desktop bindings (scripts/linux-postinstall/ps4_pad_input.py).

Runs on macOS/CI without evdev or X: evdev is replaced by a fake that records uinput writes.
User rules covered (2026-12-22/23): D-pad = arrows, L3/R3 = clicks, cross = Enter, circle = Esc,
square = Tab, triangle = Space, sticks = cursor/window; in a game (WoW …) NONE of them fire.
"""
import os
import sys
import tempfile
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "..", "scripts", "linux-postinstall")


class _Codes:
    _next = [1000]

    def __getattr__(self, name):           # any ecodes.X → stable unique int
        v = self._next[0]
        self._next[0] += 1
        setattr(self, name, v)
        return v


class FakeUInput:
    def __init__(self, caps, **_):
        self.caps = caps
        self.events = []

    def write(self, typ, code, val):
        self.events.append((typ, code, val))

    def syn(self):
        self.events.append("syn")

    def close(self):
        pass


evdev = types.ModuleType("evdev")
evdev.ecodes = _Codes()
evdev.UInput = FakeUInput
sys.modules["evdev"] = evdev
sys.path.insert(0, SRC)
import ps4_pad_input as P  # noqa: E402
import ps4_uhid_proxy as U  # noqa: E402

e = evdev.ecodes


class PadTest(unittest.TestCase):
    def setUp(self):
        self.pad = P.DesktopPad("test")
        self.pad._alive = False               # stop the stick thread loop
        self.pad._wake.set()
        self.game = False
        self.pad.game_focused = lambda: self.game

    def presses(self):
        return [(c, v) for ev in self.pad.ui.events if ev != "syn" for (_, c, v) in [ev]]


class FaceButtons(PadTest):
    def test_caps_include_face_keys(self):
        for k in (e.KEY_ENTER, e.KEY_ESC, e.KEY_TAB, e.KEY_SPACE):
            self.assertIn(k, self.pad.ui.caps[e.EV_KEY])

    def test_each_face_button_maps_to_its_key(self):
        for name, key in (("cross", e.KEY_ENTER), ("circle", e.KEY_ESC),
                          ("square", e.KEY_TAB), ("triangle", e.KEY_SPACE)):
            self.pad.ui.events.clear()
            self.pad.update(**{name: True})
            self.assertEqual(self.presses(), [(key, 1)], name)
            self.pad.ui.events.clear()
            self.pad.update()
            self.assertEqual(self.presses(), [(key, 0)], name)

    def test_dpad_and_sticks_clicks_still_map(self):
        self.pad.update(up=True, l3=True)
        self.assertEqual(sorted(self.presses()), sorted([(e.KEY_UP, 1), (e.BTN_LEFT, 1)]))

    def test_no_repeat_when_state_unchanged(self):
        self.pad.update(cross=True)
        n = len(self.pad.ui.events)
        self.pad.update(cross=True)
        self.assertEqual(len(self.pad.ui.events), n)


class GameGate(PadTest):
    def test_nothing_fires_while_game_focused(self):
        self.game = True
        self.pad.update(up=True, l3=True, r3=True, cross=True, circle=True, square=True, triangle=True)
        self.assertEqual(self.presses(), [])

    def test_key_held_before_game_is_released(self):
        self.pad.update(cross=True)
        self.game = True
        self.pad.ui.events.clear()
        self.pad.update()
        self.assertEqual(self.presses(), [(e.KEY_ENTER, 0)])

    def test_game_class_matches_wow_and_games_not_desktop(self):
        for cls in ("wow.exe", "Wow.exe", "battle.net.exe", "steam_app_320", "hl2_linux", "retroarch"):
            self.assertTrue(P.GAME_CLASS.search(cls), cls)
        for cls in ("Pcmanfm", "discord", "Spotify", "firefox", "Pavucontrol"):
            self.assertFalse(P.GAME_CLASS.search(cls), cls)


class Parsing(unittest.TestCase):
    def test_dualsense_face_bits(self):
        self.assertEqual(P.dualsense_face(0x08), dict(cross=False, circle=False, square=False, triangle=False))
        self.assertEqual(P.dualsense_face(0x28)["cross"], True)       # hat 8 (none) + cross
        self.assertEqual(P.dualsense_face(0x48)["circle"], True)
        self.assertEqual(P.dualsense_face(0x18)["square"], True)
        self.assertEqual(P.dualsense_face(0x88)["triangle"], True)
        self.assertTrue(all(P.dualsense_face(0xF0).values()))

    def test_ds4_face_map(self):
        self.assertEqual(P.DS4_FACE[e.BTN_SOUTH], "cross")
        self.assertEqual(P.DS4_FACE[e.BTN_EAST], "circle")
        self.assertEqual(P.DS4_FACE[e.BTN_WEST], "square")
        self.assertEqual(P.DS4_FACE[e.BTN_NORTH], "triangle")

    def test_hat_dirs(self):
        self.assertEqual(P.hat_dirs(0), (True, False, False, False))
        self.assertEqual(P.hat_dirs(3), (False, True, False, True))
        self.assertEqual(P.hat_dirs(8), (False, False, False, False))

    def test_stick_curve_dead_zone(self):
        self.assertEqual(P.DesktopPad._curve(0.1), 0.0)
        self.assertEqual(P.DesktopPad._curve(1.0), 1.0)
        self.assertEqual(P.DesktopPad._curve(-1.0), -1.0)


class MicState(unittest.TestCase):
    def test_roundtrip_and_in_place_overwrite(self):
        with tempfile.TemporaryDirectory() as d:
            old = P.MIC_DIR
            P.MIC_DIR = d
            try:
                self.assertFalse(P.read_mic_muted("pad"))
                P.write_mic_muted("pad", True)
                ino = os.stat(os.path.join(d, "pad")).st_ino
                self.assertTrue(P.read_mic_muted("pad"))
                P.write_mic_muted("pad", False)
                self.assertFalse(P.read_mic_muted("pad"))
                self.assertEqual(os.stat(os.path.join(d, "pad")).st_ino, ino)   # in place, no rename
            finally:
                P.MIC_DIR = old


class UhidFilter(unittest.TestCase):
    """Games get a twin without mic audio reports (WoW jumped/pinged with the mic on, 2026-12-22)."""

    def test_state_report_passes_mic_audio_dropped(self):
        self.assertFalse(U.is_mic_audio(bytes([0x31, 0x01]) + bytes(76)))
        self.assertTrue(U.is_mic_audio(bytes([0x31, 0x02]) + bytes(76)))
        self.assertFalse(U.is_mic_audio(bytes([0x01]) + bytes(63)))     # USB state report


if __name__ == "__main__":
    unittest.main()

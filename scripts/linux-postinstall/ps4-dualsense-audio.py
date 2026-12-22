#!/usr/bin/env python3
"""PlayStation pad speaker (+ DualSense mic) over Bluetooth for PulseAudio (PS4 Arch, kernel 5.4).

Over USB both pads are normal USB audio cards. Over Bluetooth there is no A2DP/HFP: audio is carried in
vendor HID reports on the same hidraw node as the gamepad. Every BT output report ends in CRC32 (LE)
over 0xA2 + report bytes.

DualSense (054C:0CE6 / Edge 0DF2) — speaker + mic, Opus:
  speaker  output report 0x36 (398 B): one 10 ms stereo Opus frame (48 kHz, CBR 160 kbit/s = 200 B),
           sent every 512/48000 s (10.667 ms). Exactly 10 ms stutters every ~0.5 s.
  mic      input report 0x31 with byte 1 low nibble 2 (gamepad state is 1); bytes 3..73 are one 10 ms
           mono Opus packet (TOC 0xD4). On while each 0x36 carries config mask 0xFF.
DualShock 4 (054C:05C4 / 09CC) — speaker only, SBC:
  speaker  output report 0x17 (462 B): 4 SBC frames (32 kHz, dual channel, 16 blocks, 8 subbands,
           loudness, bitpool 25 → 112 B each) = 16 ms, sent every 16 ms. Armed by output 0x11 with
           byte 2 = 0xA0 and volumes. The DS4 has no built-in mic (headset-jack mic over BT is unverified
           anywhere, so it is not offered).

Protocol facts from GeorgLegato/LinuxAudio4Dualsense5, lorek123/dualsense-linux-tools (DualSense) and
eknowledger/padspeaker, theg4sh/dualshock-sound (DS4); this is an independent implementation.
Details: docs/PS4-DUALSENSE-AUDIO.md.

PulseAudio side (created on start, removed on exit):
  sink   "<Pad> Speaker"   (dualsense_speaker / dualshock4_speaker)
  source "DualSense Mic"   (dualsense_mic) — the pad's mic turns on only while something records from it
Run per pad: ps4-dualsense-audio@hidrawN.service (udev, Bluetooth pads only). Usage: … hidrawN
"""
import array
import ctypes
import ctypes.util
import os
import signal
import subprocess
import sys
import threading
import time
import zlib

TAG = "ps4-pad-audio"
IDLE_SECONDS = 2.0                 # stop streaming after this much silence (and no mic user)
# 0x40 clipped normal speech at full scale in a 2026-12-22 test; DS_MIC_VOLUME=0..64 overrides.
MIC_VOLUME = max(0, min(0x40, int(os.environ.get("DS_MIC_VOLUME", "40"))))


def log(msg):
    print(f"[{TAG}] {msg}", flush=True)


def crc_bt(buf):
    """Bluetooth output reports end in CRC32 (LE) over 0xA2 + report bytes."""
    return zlib.crc32(b"\xa2" + bytes(buf)).to_bytes(4, "little")


# ---------------------------------------------------------------- Opus via ctypes (libopus 1.3)
OPUS_FRAMES = 480                  # 10 ms at 48 kHz
OPUS_BYTES = 200
_opus = None


def opus_lib():
    global _opus
    if _opus is None:
        _opus = ctypes.CDLL(ctypes.util.find_library("opus") or "libopus.so.0")
        _opus.opus_encoder_create.restype = ctypes.c_void_p
        _opus.opus_decoder_create.restype = ctypes.c_void_p
        _opus.opus_encode.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p,
                                      ctypes.c_int32]
        _opus.opus_decode.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int32, ctypes.c_void_p,
                                      ctypes.c_int, ctypes.c_int]
    return _opus


class OpusEncoder:
    def __init__(self):
        lib, err = opus_lib(), ctypes.c_int()
        self.h = lib.opus_encoder_create(48000, 2, 2049, ctypes.byref(err))      # APPLICATION_AUDIO
        if err.value != 0 or not self.h:
            raise RuntimeError(f"opus_encoder_create failed: {err.value}")
        # bitrate 160k CBR (→ exactly 200 B), complexity 0, 10 ms frames
        for req, val in ((4002, OPUS_BYTES * 8 * 100), (4006, 0), (4010, 0), (4040, 5003)):
            lib.opus_encoder_ctl(ctypes.c_void_p(self.h), ctypes.c_int(req), ctypes.c_int(val))
        self.out = ctypes.create_string_buffer(OPUS_BYTES)

    def encode(self, pcm):           # array('h'), 480 stereo frames
        addr, _ = pcm.buffer_info()
        n = opus_lib().opus_encode(self.h, addr, OPUS_FRAMES, self.out, OPUS_BYTES)
        return self.out.raw[:n] if n > 0 else b""


class OpusDecoder:
    def __init__(self):
        lib, err = opus_lib(), ctypes.c_int()
        self.h = lib.opus_decoder_create(48000, 1, ctypes.byref(err))
        if err.value != 0 or not self.h:
            raise RuntimeError(f"opus_decoder_create failed: {err.value}")
        self.pcm = array.array("h", bytes(2 * OPUS_FRAMES))

    def decode(self, packet):
        addr, _ = self.pcm.buffer_info()
        n = opus_lib().opus_decode(self.h, packet, len(packet), addr, OPUS_FRAMES, 0)
        return self.pcm[:n].tobytes() if n > 0 else b""


# ---------------------------------------------------------------- SBC via ctypes (libsbc 1.5)
class _SbcT(ctypes.Structure):
    _fields_ = [("flags", ctypes.c_ulong), ("frequency", ctypes.c_uint8), ("blocks", ctypes.c_uint8),
                ("subbands", ctypes.c_uint8), ("mode", ctypes.c_uint8), ("allocation", ctypes.c_uint8),
                ("bitpool", ctypes.c_uint8), ("endian", ctypes.c_uint8), ("priv", ctypes.c_void_p),
                ("priv_alloc_base", ctypes.c_void_p)]


SBC_FRAME_PCM = 128 * 2 * 2        # 128 samples × 2 ch × s16 per SBC frame
SBC_FRAME_BYTES = 112


class SbcEncoder:
    def __init__(self):
        self.lib = ctypes.CDLL(ctypes.util.find_library("sbc") or "libsbc.so.1")
        self.lib.sbc_encode.restype = ctypes.c_ssize_t
        self.lib.sbc_encode.argtypes = [ctypes.POINTER(_SbcT), ctypes.c_void_p, ctypes.c_size_t,
                                        ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_ssize_t)]
        self.s = _SbcT()
        if self.lib.sbc_init(ctypes.byref(self.s), ctypes.c_ulong(0)) != 0:
            raise RuntimeError("sbc_init failed")
        # 32 kHz, 16 blocks, 8 subbands, dual channel, loudness, bitpool 25, little endian
        self.s.frequency, self.s.blocks, self.s.subbands = 0x01, 0x03, 0x01
        self.s.mode, self.s.allocation, self.s.bitpool, self.s.endian = 0x01, 0x00, 25, 0x00
        self.out = ctypes.create_string_buffer(256)

    def encode(self, pcm_bytes):     # 2048 B = 4 frames of 128 stereo samples → 448 B
        frames = []
        written = ctypes.c_ssize_t()
        for off in range(0, len(pcm_bytes), SBC_FRAME_PCM):
            chunk = pcm_bytes[off:off + SBC_FRAME_PCM]
            used = self.lib.sbc_encode(ctypes.byref(self.s), chunk, len(chunk), self.out, len(self.out),
                                       ctypes.byref(written))
            if used <= 0 or written.value != SBC_FRAME_BYTES:
                raise RuntimeError(f"sbc_encode: used={used} written={written.value}")
            frames.append(self.out.raw[:written.value])
        return b"".join(frames)


# ---------------------------------------------------------------- PulseAudio plumbing
def pactl(*args):
    r = subprocess.run(["pactl", *args], capture_output=True, text=True, timeout=10)
    if r.returncode != 0 and args[0] == "load-module":
        log(f"pactl {args[1]} failed: {r.stderr.strip()}")
    return r


def wait_for_pulse():
    for _ in range(120):
        if pactl("info").returncode == 0:
            return True
        time.sleep(1)
    return False


def unload_by_name(names):
    for line in pactl("list", "short", "modules").stdout.splitlines():
        if any(f"_name={n} " in line + " " for n in names):
            pactl("unload-module", line.split("\t", 1)[0])


def null_sink(name, desc, rate, channels, extra="device.icon_name=input-gaming"):
    pactl("load-module", "module-null-sink", f"sink_name={name}", f"rate={rate}", f"channels={channels}",
          f"sink_properties='device.description=\"{desc}\" {extra}'")


def source_in_use(source):
    """True when any app records from the source (Discord, arecord, pavucontrol meter…)."""
    idx = None
    for line in pactl("list", "short", "sources").stdout.splitlines():
        parts = line.split("\t")
        if len(parts) > 1 and parts[1] == source:
            idx = parts[0]
    if idx is None:
        return False
    return any(len(p) > 1 and p[1] == idx
               for p in (line.split("\t") for line in pactl("list", "short", "source-outputs").stdout.splitlines()))


MIC_STATE_DIR = "/run/ps4-pad-mic"   # written by ps4-dualsense-touchpad.py (mic button, PS5-style)


def pad_id_for(path):
    """Same id as ps4-dualsense-touchpad.py: Bluetooth MAC (HID_UNIQ), else hidrawN."""
    try:
        with open(f"/sys/class/hidraw/{os.path.basename(path)}/device/uevent") as f:
            for line in f:
                if line.startswith("HID_UNIQ=") and line.split("=", 1)[1].strip():
                    return line.split("=", 1)[1].strip().lower()
    except OSError:
        pass
    return os.path.basename(path)


def mic_muted(pad_id):
    try:
        with open(f"{MIC_STATE_DIR}/{pad_id}") as f:
            return f.read().strip() == "1"
    except OSError:
        return False


# ---------------------------------------------------------------- pads
class Pad:
    kind = label = ""
    rate = 48000
    block_frames = 512              # stereo s16 frames per output report (sets the pace)
    preroll = 0
    has_mic = False

    def __init__(self, node):
        self.path = f"/dev/{node}"
        self.wfd = os.open(self.path, os.O_WRONLY)
        self.seq = 0
        self.counter = 0
        self.mic = False
        self.muted = False          # mic button state (LED lit while muted)
        self.pad_id = pad_id_for(self.path)
        self.alive = True
        self.mic_frames = 0
        self.sink = f"{self.kind}_speaker"

    @property
    def period(self):
        return self.block_frames / self.rate

    def module_names(self):
        return [self.sink]

    def load_modules(self):
        unload_by_name(self.module_names())
        null_sink(self.sink, f"{self.label} Speaker", self.rate, 2)

    def write(self, buf):
        try:
            os.write(self.wfd, bytes(buf))
        except BlockingIOError:
            pass                    # BT queue full for a moment: drop this report
        except OSError as err:
            log(f"write failed ({err}) — pad gone")
            self.alive = False

    def start(self):
        pass

    def stop(self):
        pass


class DualSense(Pad):
    kind, label = "dualsense", "DualSense"
    preroll = 24                    # silent reports before audio (avoids a start pop)
    has_mic = True
    MIC_FEED, MIC_SOURCE = "dualsense_mic_feed", "dualsense_mic"
    # Output-state snapshot carried in every 0x36 (DualSense common output struct, 63 B).
    SNAPSHOT = bytearray(63)
    for _i, _v in ((0, 0xFD), (1, 0xE3), (4, 0x7F), (5, 0x64), (7, 0x09), (9, 0x10),
                   (37, 0x0A), (38, 0x04), (42, 0x01), (46, 0xFF)):
        SNAPSHOT[_i] = _v

    def __init__(self, node):
        super().__init__(node)
        self.enc = OpusEncoder()
        self.silence = self.enc.encode(array.array("h", bytes(4 * OPUS_FRAMES)))
        # 512 → 480 frame resampler tables
        self._idx = [int(i * 511 / 479) for i in range(OPUS_FRAMES)]
        self._frac = [i * 511 / 479 - int(i * 511 / 479) for i in range(OPUS_FRAMES)]

    def module_names(self):
        return [self.sink, self.MIC_FEED, self.MIC_SOURCE]

    def load_modules(self):
        super().load_modules()
        null_sink(self.MIC_FEED, "DualSense Mic feed", 48000, 1, "device.class=abstract")
        pactl("load-module", "module-remap-source", f"source_name={self.MIC_SOURCE}",
              f"master={self.MIC_FEED}.monitor", "channels=1",
              "source_properties='device.description=\"DualSense Mic\" device.icon_name=input-gaming'")

    def _to_frame(self, block):
        """512 stereo frames → 480, downmixed to mono on both channels (the pad has one speaker)."""
        out = array.array("h", bytes(4 * OPUS_FRAMES))
        for i in range(OPUS_FRAMES):
            j, f = self._idx[i], self._frac[i]
            k = j + 1 if j < 511 else j
            a = (block[2 * j] + block[2 * j + 1]) * 0.5
            b = (block[2 * k] + block[2 * k + 1]) * 0.5
            out[2 * i] = out[2 * i + 1] = int(a + (b - a) * f)
        return out

    def start(self):
        """0x31: speaker path, speaker volume max, preamp gain 2 (quiet without it)."""
        r = bytearray(78)
        r[0], r[1], r[2] = 0x31, (self.seq & 0x0F) << 4, 0x10
        r[3], r[4] = 0xA0, 0x80      # valid: audio_control + speaker_volume / audio_control2
        r[8], r[10], r[40] = 0x64, 0x30, 0x02   # volume, path = speaker, preamp 2
        r[74:78] = crc_bt(r[:74])
        self.seq += 1
        self.write(r)
        for _ in range(self.preroll):
            self.send(None)
            time.sleep(self.period)

    def send(self, block):
        frame = self.enc.encode(self._to_frame(block)) if block is not None else self.silence
        p = bytearray(398)
        p[0], p[1] = 0x36, (self.seq & 0x0F) << 4
        p[2], p[3] = 0x91, 7                            # config sub-packet
        p[4] = 0xFF if self.mic else 0xFE               # 0xFF = mic duplex on
        p[5:10] = b"\x40" * 5
        p[10] = self.counter & 0xFF
        p[11], p[12] = 0x90, 63                         # state sub-packet
        p[13:76] = self.SNAPSHOT
        if self.mic:
            p[13 + 6] = MIC_VOLUME                      # mic volume (0x40 = max effective)
            if not self.muted:
                p[13 + 9] = 0x00                        # clear mic-mute power-save bit
        p[13 + 8] = 1 if self.muted else 0              # mic LED (snapshot enables LED control)
        p[76], p[77] = 0x92, 64                         # haptics sub-packet (silent)
        p[142], p[143] = 0x93, OPUS_BYTES               # speaker sub-packet (0x96 = headphone jack)
        p[144:144 + len(frame)] = frame
        p[394:398] = crc_bt(p[:394])
        self.seq += 1
        self.counter += 1
        self.write(p)

    def mic_reader(self, stop):
        """hidraw → Opus decode → pacat into the mic feed sink (exposed as DualSense Mic)."""
        rfd = os.open(self.path, os.O_RDONLY)
        dec = OpusDecoder()
        feed = subprocess.Popen(["pacat", "--playback", f"--device={self.MIC_FEED}", "--format=s16le",
                                 "--rate=48000", "--channels=1", "--raw", "--latency-msec=40",
                                 "--client-name=DualSense mic", "--stream-name=DualSense mic"],
                                stdin=subprocess.PIPE)
        while not stop.is_set():
            try:
                d = os.read(rfd, 600)
            except OSError:
                self.alive = False
                break
            if len(d) < 78 or d[0] != 0x31 or (d[1] & 0x0F) != 2:
                continue                                # gamepad state (type 1) or other report
            pcm = dec.decode(d[3:74])
            if pcm:
                self.mic_frames += 1
                try:
                    feed.stdin.write(pcm)
                    feed.stdin.flush()
                except OSError:
                    break
        feed.kill()


class DualShock4(Pad):
    kind, label = "dualshock4", "DualShock 4"
    rate = 32000
    block_frames = 512              # 4 SBC frames × 128 = 16 ms
    preroll = 4
    VOLUME = int(os.environ.get("DS4_VOLUME", str(0x4F)))   # 0x4F = hardware max
    TARGET = 0x24 if os.environ.get("DS4_ROUTE") == "headphones" else 0x02

    def __init__(self, node):
        super().__init__(node)
        self.enc = SbcEncoder()
        self.silence = self.enc.encode(bytes(self.block_frames * 4))
        if self.silence[:2] != b"\x9c\x75":
            log(f"warning: unexpected SBC header {self.silence[:3].hex()}")

    def _control(self, armed):
        r = bytearray(78)
        r[0], r[1] = 0x11, 0xC0                          # HID + CRC
        if armed:
            r[2], r[3] = 0xA0, 0xB0                      # audio on; valid: headset L/R + speaker volume
            r[21] = r[22] = min(self.VOLUME, 0x4F)       # headphone L/R
            r[24] = min(self.VOLUME, 0x4F)               # speaker
        r[74:78] = crc_bt(r[:74])
        self.write(r)

    def start(self):
        self._control(True)
        for _ in range(self.preroll):
            self.send(None)
            time.sleep(self.period)

    def stop(self):
        self._control(False)

    def send(self, block):
        frames = self.enc.encode(block.tobytes()) if block is not None else self.silence
        p = bytearray(462)
        p[0], p[1], p[2] = 0x17, 0x40, 0xA0
        p[3:5] = (self.counter & 0xFFFF).to_bytes(2, "little")
        p[5] = self.TARGET
        p[6:6 + len(frames)] = frames
        p[458:462] = crc_bt(p[:458])
        self.counter += 4
        self.write(p)


def detect(node):
    try:
        with open(f"/sys/class/hidraw/{node}/device/uevent") as f:
            hid_id = next((line.split("=", 1)[1].strip().upper() for line in f if line.startswith("HID_ID=")), "")
    except OSError:
        hid_id = ""
    if hid_id.endswith(("054C:00000CE6", "054C:00000DF2")):
        return DualSense(node)
    if hid_id.endswith(("054C:000005C4", "054C:000009CC")):
        return DualShock4(node)
    sys.exit(f"{node}: not a DualSense / DualShock 4 ({hid_id or 'unknown'})")


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: ps4-dualsense-audio.py hidrawN")
    node = sys.argv[1]
    # systemd stops us with SIGTERM when the pad disconnects: turn it into SystemExit so the
    # finally-block below unloads the PulseAudio sink/source (else "Speaker" lingers in Discord).
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    if not wait_for_pulse():
        sys.exit("PulseAudio not reachable")
    pad = detect(node)
    pad.load_modules()
    if pad.has_mic:
        # user 2026-12-22: the pad mic becomes the default input when the DualSense connects
        pactl("set-default-source", pad.MIC_SOURCE)
    log(f"{node}: {pad.label} Speaker ready" + (" + DualSense Mic (default input)" if pad.has_mic else ""))

    stop = threading.Event()
    if pad.has_mic:
        threading.Thread(target=pad.mic_reader, args=(stop,), daemon=True).start()

    # Monitor of the null sink: PulseAudio's clock drives our reads (one report per block).
    rec = subprocess.Popen(["parec", f"--device={pad.sink}.monitor", "--format=s16le", f"--rate={pad.rate}",
                            "--channels=2", "--raw", "--latency-msec=20",
                            f"--client-name={pad.label} speaker", f"--stream-name={pad.label} speaker"],
                           stdout=subprocess.PIPE)
    idle_after = int(IDLE_SECONDS / pad.period)
    streaming, quiet, next_poll, want_mic = False, 0, 0.0, False
    next_mute_poll = 0.0
    block_bytes = pad.block_frames * 4
    try:
        while pad.alive:
            raw = rec.stdout.read(block_bytes)
            if not raw or len(raw) < block_bytes:
                log("parec ended")
                break
            block = array.array("h", raw)
            loud = any(block)
            if pad.has_mic:
                now = time.monotonic()
                if now >= next_mute_poll:               # mic button state from the touchpad daemon
                    next_mute_poll = now + 0.25
                    m = mic_muted(pad.pad_id)
                    if m != pad.muted:
                        pad.muted = m
                        pactl("set-source-mute", pad.MIC_SOURCE, "1" if m else "0")
                        log(f"mic {'muted' if m else 'unmuted'} (pad button)")
                if now >= next_poll:                    # cheap: 1 pactl pair per second
                    next_poll = now + 1.0
                    want = source_in_use(pad.MIC_SOURCE)
                    if want != want_mic:
                        want_mic = want
                        log(f"mic {'ON (recording app attached)' if want else 'off'}")
                # NEVER-AGAIN 2026-12-22: mic audio arrives as input report 0x31 type 2 on the same
                # hidraw node games read — Wine/WoW parsed it as buttons (jump, R3 pings, walking).
                # Muted → no mic stream at all (games get the filtered uhid pad, see touchpad daemon).
                pad.mic = want_mic and not pad.muted
            if loud or pad.mic:
                quiet = 0
                if not streaming:
                    streaming = True
                    pad.start()
                    log("streaming")
            elif streaming:
                quiet += 1
                if quiet > idle_after:
                    streaming = False
                    pad.stop()
                    log("idle" + (f" (mic frames so far: {pad.mic_frames})" if pad.has_mic else ""))
            if streaming:
                pad.send(block if loud else None)
    finally:
        stop.set()
        rec.kill()
        if streaming:
            pad.stop()
        unload_by_name(pad.module_names())
        log("stopped")
    if pad.alive:
        sys.exit(1)          # PulseAudio went away, pad still here → systemd restarts us


if __name__ == "__main__":
    main()

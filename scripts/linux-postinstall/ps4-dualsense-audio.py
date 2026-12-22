#!/usr/bin/env python3
"""DualSense speaker + microphone over Bluetooth for PulseAudio (PS4 Arch, kernel 5.4, no hid-playstation).

Over USB the pad is a normal USB audio card. Over Bluetooth it is not: there is no A2DP/HFP. Audio is
Opus inside vendor HID reports on the same hidraw node as the gamepad:

  speaker  host → pad  output report 0x36 (398 B), one 10 ms stereo Opus frame (48 kHz, CBR 160 kbit/s
                       = 200 B), sent every 512/48000 s (10.667 ms). Exactly 10 ms stutters every ~0.5 s.
  mic      pad → host  input report 0x31 whose byte 1 low nibble is 2 (gamepad state is 1); bytes 3..73
                       are one 10 ms mono Opus packet (TOC 0xD4). Enabled by config mask 0xFF in each 0x36.

Layout credit: reverse engineering published by GeorgLegato/LinuxAudio4Dualsense5 and
lorek123/dualsense-linux-tools (protocol facts only; this is an independent implementation).
Firmware tested here: 0x0110002a (build Jul 4 2025). Details: docs/PS4-DUALSENSE-AUDIO.md.

PulseAudio side (created on start, removed on exit):
  sink   "DualSense Speaker"  (dualsense_speaker)  — pick it as output in Discord / pavucontrol
  source "DualSense Mic"      (dualsense_mic)      — pick it as input; the pad's mic turns on only
                                                     while something records from it
Run per pad: ps4-dualsense-audio@hidrawN.service (udev, Bluetooth DualSense only). Usage: … hidrawN
"""
import array
import ctypes
import ctypes.util
import os
import subprocess
import sys
import threading
import time
import zlib

RATE = 48000
IN_FRAMES = 512                    # frames read per report (sets the 10.667 ms pace)
OPUS_FRAMES = 480                  # 10 ms Opus frame
PERIOD = IN_FRAMES / RATE
SPK_BYTES = 200
REPORT_LEN = 398
IDLE_AFTER = int(2.0 / PERIOD)     # stop streaming after ~2 s of silence and no mic user
PREROLL = 24                       # silent reports before audio (avoids a start pop)
SINK = "dualsense_speaker"
MIC_SINK = "dualsense_mic_feed"
MIC_SOURCE = "dualsense_mic"
TAG = "ps4-dualsense-audio"
# 0x40 clipped normal speech at full scale in a 2026-12-22 test; DS_MIC_VOLUME=0..64 overrides.
MIC_VOLUME = max(0, min(0x40, int(os.environ.get("DS_MIC_VOLUME", "40"))))

# Output-state snapshot carried in every 0x36 (DualSense common output struct, 63 B).
# Non-zero: 0:fd 1:e3 4:7f 5:64 7:09 9:10 37:0a 38:04 42:01 46:ff. [6]=mic volume, [9] bit4=mic mute.
SNAPSHOT = bytearray(63)
for _i, _v in ((0, 0xFD), (1, 0xE3), (4, 0x7F), (5, 0x64), (7, 0x09), (9, 0x10),
               (37, 0x0A), (38, 0x04), (42, 0x01), (46, 0xFF)):
    SNAPSHOT[_i] = _v


def log(msg):
    print(f"[{TAG}] {msg}", flush=True)


def crc_bt(buf):
    """Bluetooth output reports end in CRC32 (LE) over 0xA2 + report bytes."""
    return zlib.crc32(b"\xa2" + bytes(buf)).to_bytes(4, "little")


# ---------------------------------------------------------------- Opus via ctypes (libopus 1.3)
_opus = ctypes.CDLL(ctypes.util.find_library("opus") or "libopus.so.0")
_opus.opus_encoder_create.restype = ctypes.c_void_p
_opus.opus_decoder_create.restype = ctypes.c_void_p
_opus.opus_encode.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_int32]
_opus.opus_decode.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int32, ctypes.c_void_p,
                              ctypes.c_int, ctypes.c_int]
OPUS_APPLICATION_AUDIO = 2049
OPUS_SET_BITRATE, OPUS_SET_VBR, OPUS_SET_COMPLEXITY, OPUS_SET_FRAME_DURATION = 4002, 4006, 4010, 4040
OPUS_FRAMESIZE_10_MS = 5003


class Encoder:
    def __init__(self):
        err = ctypes.c_int()
        self.h = _opus.opus_encoder_create(RATE, 2, OPUS_APPLICATION_AUDIO, ctypes.byref(err))
        if err.value != 0 or not self.h:
            raise RuntimeError(f"opus_encoder_create failed: {err.value}")
        for req, val in ((OPUS_SET_BITRATE, SPK_BYTES * 8 * 100), (OPUS_SET_VBR, 0),
                         (OPUS_SET_COMPLEXITY, 0), (OPUS_SET_FRAME_DURATION, OPUS_FRAMESIZE_10_MS)):
            _opus.opus_encoder_ctl(ctypes.c_void_p(self.h), ctypes.c_int(req), ctypes.c_int(val))
        self.out = ctypes.create_string_buffer(SPK_BYTES)

    def encode(self, pcm):           # pcm: array('h'), 480 stereo frames
        addr, _ = pcm.buffer_info()
        n = _opus.opus_encode(self.h, addr, OPUS_FRAMES, self.out, SPK_BYTES)
        return self.out.raw[:n] if n > 0 else b""


class Decoder:
    def __init__(self):
        err = ctypes.c_int()
        self.h = _opus.opus_decoder_create(RATE, 1, ctypes.byref(err))
        if err.value != 0 or not self.h:
            raise RuntimeError(f"opus_decoder_create failed: {err.value}")
        self.pcm = array.array("h", bytes(2 * OPUS_FRAMES))

    def decode(self, packet):
        addr, _ = self.pcm.buffer_info()
        n = _opus.opus_decode(self.h, packet, len(packet), addr, OPUS_FRAMES, 0)
        return self.pcm[:n].tobytes() if n > 0 else b""


# ---------------------------------------------------------------- resample 512 → 480 frames
_POS = [i * (IN_FRAMES - 1) / (OPUS_FRAMES - 1) for i in range(OPUS_FRAMES)]
_IDX = [int(p) for p in _POS]
_FRAC = [p - int(p) for p in _POS]


def to_speaker_frame(block):
    """512 stereo s16 frames → 480 frames, downmixed to mono on both channels (the pad has one speaker)."""
    out = array.array("h", bytes(4 * OPUS_FRAMES))
    last = IN_FRAMES - 1
    for i in range(OPUS_FRAMES):
        j, f = _IDX[i], _FRAC[i]
        k = j + 1 if j < last else j
        a = (block[2 * j] + block[2 * j + 1]) * 0.5
        b = (block[2 * k] + block[2 * k + 1]) * 0.5
        m = int(a + (b - a) * f)
        out[2 * i] = m
        out[2 * i + 1] = m
    return out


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


def unload_ours():
    for line in pactl("list", "short", "modules").stdout.splitlines():
        if f"sink_name={SINK} " in line + " " or f"sink_name={MIC_SINK} " in line + " " \
                or f"source_name={MIC_SOURCE} " in line + " ":
            pactl("unload-module", line.split("\t", 1)[0])


def load_modules():
    unload_ours()
    pactl("load-module", "module-null-sink", f"sink_name={SINK}", "rate=48000", "channels=2",
          "sink_properties='device.description=\"DualSense Speaker\" device.icon_name=input-gaming'")
    pactl("load-module", "module-null-sink", f"sink_name={MIC_SINK}", "rate=48000", "channels=1",
          "sink_properties='device.description=\"DualSense Mic feed\" device.class=abstract'")
    pactl("load-module", "module-remap-source", f"source_name={MIC_SOURCE}", f"master={MIC_SINK}.monitor",
          "channels=1", "source_properties='device.description=\"DualSense Mic\" device.icon_name=input-gaming'")


def mic_in_use():
    """True when any app records from DualSense Mic (Discord, arecord, pavucontrol meter…)."""
    idx = None
    for line in pactl("list", "short", "sources").stdout.splitlines():
        parts = line.split("\t")
        if len(parts) > 1 and parts[1] == MIC_SOURCE:
            idx = parts[0]
    if idx is None:
        return False
    for line in pactl("list", "short", "source-outputs").stdout.splitlines():
        parts = line.split("\t")
        if len(parts) > 1 and parts[1] == idx:
            return True
    return False


# ---------------------------------------------------------------- the pad
class Pad:
    def __init__(self, node):
        self.path = f"/dev/{node}"
        self.wfd = os.open(self.path, os.O_WRONLY)
        self.rfd = os.open(self.path, os.O_RDONLY)
        self.seq = 0
        self.counter = 0
        self.mic = False
        self.alive = True
        self.mic_frames = 0

    def write(self, buf):
        try:
            os.write(self.wfd, bytes(buf))
        except OSError as err:
            log(f"write failed ({err}) — pad gone")
            self.alive = False

    def send_setup(self):
        """0x31: speaker path, speaker volume max, preamp gain 2 (quiet without it)."""
        r = bytearray(78)
        r[0], r[1], r[2] = 0x31, (self.seq & 0x0F) << 4, 0x10
        r[3] = 0xA0          # valid_flag0: audio_control + speaker_volume
        r[4] = 0x80          # valid_flag1: audio_control2
        r[8] = 0x64          # speaker_volume
        r[10] = 0x30         # audio_control: output path = speaker
        r[40] = 0x02         # audio_control2: preamp gain 2
        r[74:78] = crc_bt(r[:74])
        self.seq += 1
        self.write(r)

    def send_audio(self, opus_frame):
        p = bytearray(REPORT_LEN)
        p[0], p[1] = 0x36, (self.seq & 0x0F) << 4
        p[2], p[3] = 0x11 | 0x80, 7                     # config sub-packet
        p[4] = 0xFF if self.mic else 0xFE               # 0xFF = mic duplex on
        p[5:10] = b"\x40" * 5
        p[10] = self.counter & 0xFF
        p[11], p[12] = 0x10 | 0x80, 63                  # state sub-packet
        p[13:76] = SNAPSHOT
        if self.mic:
            p[13 + 6] = MIC_VOLUME                      # mic volume (0x40 = max effective)
            p[13 + 9] = 0x00                            # clear mic-mute power-save bit
        p[76], p[77] = 0x12 | 0x80, 64                  # haptics sub-packet (silent)
        p[142], p[143] = 0x13 | 0x80, SPK_BYTES         # speaker sub-packet
        p[144:144 + len(opus_frame)] = opus_frame
        p[394:398] = crc_bt(p[:394])
        self.seq += 1
        self.counter += 1
        self.write(p)


def mic_reader(pad, stop):
    """hidraw → Opus decode → pacat into the mic feed sink (exposed as DualSense Mic)."""
    dec = Decoder()
    feed = subprocess.Popen(["pacat", "--playback", f"--device={MIC_SINK}", "--format=s16le", "--rate=48000",
                             "--channels=1", "--raw", "--latency-msec=40",
                             "--client-name=DualSense mic", "--stream-name=DualSense mic"],
                            stdin=subprocess.PIPE)
    while not stop.is_set():
        try:
            d = os.read(pad.rfd, 600)
        except OSError:
            pad.alive = False
            break
        if len(d) < 78 or d[0] != 0x31 or (d[1] & 0x0F) != 2:
            continue                                    # gamepad state (type 1) or other report
        pcm = dec.decode(d[3:74])
        if pcm:
            pad.mic_frames += 1
            try:
                feed.stdin.write(pcm)
                feed.stdin.flush()
            except (BrokenPipeError, OSError):
                break
    feed.kill()


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: ps4-dualsense-audio.py hidrawN")
    node = sys.argv[1]
    if not wait_for_pulse():
        sys.exit("PulseAudio not reachable")
    pad = Pad(node)
    load_modules()
    log(f"{node}: sinks ready (DualSense Speaker / DualSense Mic)")

    stop = threading.Event()
    threading.Thread(target=mic_reader, args=(pad, stop), daemon=True).start()

    # Monitor of the null sink: PulseAudio's clock drives our reads (512 frames = 10.667 ms).
    rec = subprocess.Popen(["parec", f"--device={SINK}.monitor", "--format=s16le", "--rate=48000",
                            "--channels=2", "--raw", "--latency-msec=20",
                            "--client-name=DualSense speaker", "--stream-name=DualSense speaker"],
                           stdout=subprocess.PIPE)
    enc = Encoder()
    silent_pcm = array.array("h", bytes(4 * OPUS_FRAMES))
    silence = enc.encode(silent_pcm)
    streaming, quiet, next_poll = False, 0, 0.0
    want_mic = False
    block_bytes = IN_FRAMES * 4
    try:
        while pad.alive:
            raw = rec.stdout.read(block_bytes)
            if not raw or len(raw) < block_bytes:
                log("parec ended")
                break
            block = array.array("h", raw)
            loud = any(block)
            now = time.monotonic()
            if now >= next_poll:                        # cheap: 1 pactl pair per second
                next_poll = now + 1.0
                want = mic_in_use()
                if want != want_mic:
                    want_mic = want
                    log(f"mic {'ON (recording app attached)' if want else 'off'}")
            pad.mic = want_mic
            if loud or want_mic:
                quiet = 0
                if not streaming:
                    streaming = True
                    pad.send_setup()
                    for _ in range(PREROLL):
                        pad.send_audio(silence)
                        time.sleep(PERIOD)
                    log("streaming")
            elif streaming:
                quiet += 1
                if quiet > IDLE_AFTER:
                    streaming = False
                    log(f"idle (mic frames so far: {pad.mic_frames})")
            if streaming:
                pad.send_audio(enc.encode(to_speaker_frame(block)) if loud else silence)
    finally:
        stop.set()
        rec.kill()
        unload_ours()
        log("stopped")
    if pad.alive:
        sys.exit(1)          # PulseAudio went away, pad still here → systemd restarts us


if __name__ == "__main__":
    main()

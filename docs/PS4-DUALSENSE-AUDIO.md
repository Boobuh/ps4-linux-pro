# DualSense speaker + microphone over Bluetooth (PS4 Arch, kernel 5.4)

**Proven 2026-12-22 on hardware:**
- **Speaker:** the user heard test sounds from the pad.
- **Mic:** 30 s recording, continuous, speech audible on playback.

Pad tested: DualSense CFI-ZCT1 (054C:0CE6), firmware 0x0110002a (build Jul 4 2025).

## Use it

Connect the pad over Bluetooth and two PulseAudio devices appear:

| Device | PulseAudio name | Use |
|---|---|---|
| **DualSense Speaker** (output) | `dualsense_speaker` | Discord → Voice & Video → Output, or move any stream to it in pavucontrol |
| **DualSense Mic** (input) | `dualsense_mic` | Discord → Input (it also becomes the default source: no other mic on the console) |

The pad's mic is switched on **only while some app records from "DualSense Mic"**. The daemon checks the
source-outputs once a second. Speaker streaming stops after 2 s of silence, so an idle pad costs no
Bluetooth bandwidth.

Install (in `fix-bluetooth-ps4.sh`; needs the `opus` package):

```bash
sudo bash scripts/linux-postinstall/fix-bluetooth-ps4.sh
```

| Piece | Path |
|---|---|
| Daemon | `scripts/linux-postinstall/ps4-dualsense-audio.py` → `/usr/local/sbin/` |
| Service (per pad, runs as the desktop user) | `ps4-dualsense-audio@hidrawN.service` |
| Trigger | `72-ps4-dualsense.rules`: Bluetooth DualSense / Edge hidraw only |
| Log | `journalctl -u 'ps4-dualsense-audio@*'` |
| Mic gain | `DS_MIC_VOLUME=0..64` (default 40; 64 clipped normal speech at full scale) |

Over **USB** none of this is needed. The pad is a standard USB audio card (`CONFIG_SND_USB_AUDIO=y`).

## How it works (protocol, reverse engineered)

Bluetooth has no A2DP or HFP on the DualSense. Audio travels as **Opus inside vendor HID reports** on
the same hidraw node as the gamepad. Every Bluetooth output report ends in a CRC32 (little-endian) over
`0xA2` + the report bytes.

**Speaker: output report 0x36, 398 bytes, one per 512/48000 s (10.667 ms, 93.75/s)**

| Offset | Value |
|---|---|
| 0 | `0x36` |
| 1 | `seq << 4` (seq increments per report) |
| 2..10 | config sub-packet `0x91, 7, mask, 0x40×5, counter`. mask `0xFE` = speaker, `0xFF` = speaker + mic |
| 11..75 | state sub-packet `0x90, 63, <63-byte output state>`: the DualSense common output struct. Non-zero bytes 0:fd 1:e3 4:7f 5:64 7:09 9:10 37:0a 38:04 42:01 46:ff. Mic on: byte 6 = mic volume, byte 9 = 0 (clears mic mute) |
| 76..141 | haptics sub-packet `0x92, 64, 64×int8` (zeros) |
| 142..343 | speaker sub-packet `0x93, 200, <Opus frame>` (`0x96` = headphone jack) |
| 394..397 | CRC32 |

- **Opus:** 48 kHz stereo, 10 ms (480 samples), CBR 160 kbit/s, which gives exactly 200 bytes. Complexity 0.
- **Pacing:** each 512-frame block from PulseAudio is resampled to 480 frames and downmixed to mono.
  Sending at exactly 10 ms stutters every ~0.5 s (upstream finding). 512 frames per report sets the right rate.
- **Setup:** before streaming, send one 78-byte output report 0x31: `[1]=seq<<4 [2]=0x10`,
  `[3]=0xA0` (audio_control + speaker_volume valid), `[4]=0x80` (audio_control2 valid), `[8]=0x64` (volume),
  `[10]=0x30` (path = speaker), `[40]=0x02` (preamp). The speaker is quiet without the preamp byte.
- **Start pop:** 24 silent reports go out before the first audio.

**Mic: input report 0x31, 78 bytes, low nibble of byte 1 = 2**

Gamepad state reports have low nibble 1. Bytes `[1]` cycle `0x01, 0x11, … 0xF1`, as sniffed on this pad.
A mic frame's bytes 3..73 are one 10 ms mono Opus packet (TOC `0xD4`) at 48 kHz, about 100 per second. Bytes 74..77 are the CRC.
The pad only sends them while 0x36 reports with mask `0xFF` keep flowing. In the 30 s test the mic did not
stop, so this firmware needs no extra keepalive. One project reports a stop after 7–15 s without a 0x32 keepalive.

**PulseAudio plumbing:**
- `module-null-sink dualsense_speaker`, read back with `parec` from its monitor, which supplies the clock.
- Mic: `pacat` writes into `module-null-sink dualsense_mic_feed`; `module-remap-source dualsense_mic` exposes it to apps.
- Module property quoting that PulseAudio 15 accepts:
  `sink_properties='device.description="DualSense Speaker"'`. Backslash-escaped spaces fail with "Invalid properties".

## Side effects and limits

- **Touchpad:** mic frames are report 0x31 too. `ps4-dualsense-touchpad.py` now skips type-2 frames;
  before the fix they would have moved the cursor.
- **Wine/WoW reads the same hidraw:** while the mic is on, games that parse report 0x31 themselves may
  see the mic frames as phantom input. Close the recording app, or pick another input, if a game acts up.
- **Rumble:** the state block in every 0x36 sets compatible-vibration with motors 0. While audio streams,
  game rumble on that pad is overridden. Not yet tested whether `valid_flag0 = 0xE0` (audio-only) is enough.
- **CPU:** ~15 % of one Jaguar core while streaming (pure Python resampler); idle ≈ 0.
- **Speaker is mono:** one speaker. The headphone jack (`0x96`, stereo) is not wired up yet.
- **Haptics:** sent as silence. HD haptics through the same report is possible and not done yet.

## Sources

Protocol facts only; this is an independent implementation, not their code.
- [GeorgLegato/LinuxAudio4Dualsense5](https://github.com/GeorgLegato/LinuxAudio4Dualsense5) (AGPL-3.0): 0x36 layout, state snapshot, 0x31 setup.
- [lorek123/dualsense-linux-tools](https://github.com/lorek123/dualsense-linux-tools) (MIT), `docs/PROTOCOL.md`: 0x39 variant, mic type nibble, keepalive report.

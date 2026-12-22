# PS4 psxitarch Bluetooth tray — what works / what does not

## Working (keep forever)

| Control | What it is | Action |
|---------|------------|--------|
| **JWM white `TrayButton` → `ps4-bluetooth-tray-menu.py --quick`** | `bluetooth-tray-white.png` next to the clock (not Start) | **LMB:** GTK flyout (adapter status + **clickable** Turn on/off, devices, Add a device). **RMB:** JWM menu `ps4-bluetooth-tray` (full rows + Pair DS + settings). Applet DBus via `ps4-blueman-backend.sh`; **no `blueman-tray` Dock**. |
| **Start menu → “Bluetooth devices”** | Same wrapper | Same |
| **`ps4-blueman-backend.sh` on JWM startup** | Runs `blueman-applet` then reaps `blueman-tray` | Needed because **manager refuses to start without the applet** (`Blueman applet needs to be running`) |
| **`bluetooth.service` + `bluetoothctl power on`** | BlueZ daemon | Autostart on boot |

## Non-working on this image (do not use)

| Control | Why it fails on PS4 JWM |
|---------|-------------------------|
| **`blueman-tray` Dock icon** (spawned by unloadable `StatusIcon` plugin) | Looks like a tray BT icon but clicks are unreliable / blank; can wedge Dock after I/O pressure. **Always kill this process** — keep applet only. |
| **`blueman-manager` alone** | Exits immediately with *“Blueman applet needs to be running”* if applet DBus is down |
| **Extra `TrayButton` next to the Start (mushroom) icon** | Duplicate UX — never put BT next to Start |

`StatusIcon` has `__unloadable__ = False` in Blueman 2.2, so gsettings cannot hide the Dock icon. **Durable fix:** divert `/usr/bin/blueman-tray` → `ps4-blueman-tray-noop.sh` (`ps4-blueman-divert-tray.sh`) so `launch('/usr/bin/blueman-tray')` from the applet is a no-op. Order-lock / backend still `pkill` stray tray procs after pacman restores the binary.

## Golden restore (known-good stack)

**2026-12-20 Baikal:** tray adapter status correct, LMB flyout, DualShock 4 Alias/icons, blueman backend without Dock tray.

```bash
# on console as root (from repo or after sync to HDD)
sudo bash scripts/linux-postinstall/restore-bluetooth-golden-ps4.sh psxita
# or when only /usr/local + HDD copies exist:
sudo /usr/local/sbin/restore-bluetooth-golden-ps4.sh psxita
```

Snapshot: `scripts/linux-postinstall/assets/psxitarch-safe-default/bluetooth-golden/`  
(`BLUETOOTH-GOLDEN-MANIFEST.txt`, mirrored under `/ps4hdd/system/boot/bluetooth-golden/`).  
Agent memory: `graphify-out/memory/bluetooth-golden-restore-2026-12-20.md` — graph seeds `restore-bluetooth-golden-ps4.sh`, `adapter_status`, `ps4-playstation-bt-icons.sh`.  
Gate: `bash scripts/check-bluetooth-golden.sh`.

## Apply / repair

```bash
# on console as root
bash scripts/linux-postinstall/fix-bluetooth-ps4.sh psxita
# names + PlayStation icons in Blueman (Modalias → Alias DualShock 4 / DualSense):
sudo bash /usr/local/sbin/ps4-playstation-bt-icons.sh psxita
```

### Linux / upstream (names + “full” pad support)

Sony always advertises BT **Name: Wireless Controller**. For menus use BlueZ **Alias** (`bluetoothctl set-alias` or our `ps4-bt-alias-playstation.sh` from **Modalias** `054c:09cc` → DualShock 4, `0ce6` → DualSense). evdev `NAME=` stays “Wireless Controller” on older kernels — games use `/dev/input/js*` or Steam Input; udev cannot rename that sysfs string ([Ask Ubuntu](https://askubuntu.com/questions/1468481/udev-rule-to-change-bluetooth-controller-name)).

| Layer | What works on psxitarch |
|-------|-------------------------|
| **HID + input** | Kernel **5.4** + `hid-sony` / generic HID — DS4 connects with gamepad + touchpad + motion nodes when bond is good |
| **hid-playstation** | Mainline **≥ 5.12** (DualSense LED/FF extras); not on stock psxitarch 5.4 |
| **BlueZ** | **5.60** here; DualSense on desktop Arch sometimes needs `UserspaceHID=true` in `/etc/bluetooth/input.conf` + newer kernel — see [Gentoo DualShock wiki](https://wiki.gentoo.org/wiki/Sony_DualShock), [BlueZ #614](https://github.com/bluez/bluez/issues/614) |
| **Re-pair / broken bond** | Empty UUIDs → I/O error — `ps4-dualshock-fix.sh` (SHARE+PS) |
| **BT mic / headset** | Open — `docs/PS4-DUALSHOCK-BT-MIC.md` |

That script now enforces: daemon on, applet DBus backend **without** Dock tray, **one** working clock-side TrayButton + menu entry.

## Goal: DualShock BT mic / chat audio

**Open (2026-12-18):** Investigate Orbis pad Bluetooth mic + chat audio, then port to Arch — see **`docs/PS4-DUALSHOCK-BT-MIC.md`**. Pairing/HID below is necessary but not sufficient for headset/mic.

## DualShock 4 / DualSense icons + names

Sony advertises both as **Wireless Controller**. We set Alias from Modalias and teach blueman to use dedicated **light** icons (readable on Papirus-Dark / blueman):

| Modalias product | Alias | Icon |
|------------------|-------|------|
| `0CE6` / `0DF2` | DualSense | `dualsense` (first; uses Name when Modalias empty after disconnect) |
| `05C4` / `09CC` / `0BA0` | DualShock 4 | `dualshock4` |

```bash
sudo bash scripts/linux-postinstall/ps4-playstation-bt-icons.sh
# icons: scripts/linux-postinstall/icons/dualshock4-light-*.png
#         scripts/linux-postinstall/icons/dualsense-light-*.png
```

### DualShock 4 pairing (CUH-ZCT2 / `usb:v054Cp09CC`)

**Broken bond symptom:** Blueman Connect → *Input/output error*; `bluetoothctl` shows `Paired: yes` but **`UUIDs` empty** / `ServicesResolved: no`. `bluetoothd` then logs *Refusing input device connect: No such file or directory* (missing HID SDP `ServiceRecords`).

**Repair (on console as root):**

```bash
sudo bash /usr/local/sbin/ps4-dualshock-fix.sh
# or from repo:
sudo bash scripts/linux-postinstall/ps4-dualshock-fix.sh
```

1. Script removes the bad bond and opens a ~90s window  
2. Hold **SHARE + PS** until the light bar **flashes quickly**  
3. Pad should end **Connected** with HID UUID `00001124-…` and Alias **DualShock 4**  
4. Later wake with the **PS** button (host Connect while asleep still fails with *Host is down* / I/O error)

Menu: **Pair DualShock 4** (`ps4-dualshock-pair.desktop`) — same script works for **DualSense** (SHARE+PS).

### Autoreconnect after reboot

BlueZ does **not** reliably wake a sleeping DualShock/DualSense by itself. We install:

- `AutoEnable=true` in `/etc/bluetooth/main.conf`
- `ps4-bt-autoreconnect.service` → `/usr/local/sbin/ps4-bt-autoreconnect.sh`

After boot: adapter powers on and every paired device is **Trusted**. **Sony pads are never connected from
the host** — press **PS** and the pad connects itself. Broken bonds (empty UUIDs) are skipped — re-pair first.

**NEVER-AGAIN — host-paging pads (2026-12-23, btmon-proven):** after a reboot the DualSense "connected and
disconnected instantly" on every PS press. Chain: the pad's own link-up → `99-ps4-bt-heal.rules` → 
`ps4-bt-autoreconnect.service` → 3 s later `bluetoothctl connect` paged every paired pad → the outgoing
page collided with the pad's incoming connection (btmon: `Connect Complete … Page Timeout`, MGMT `Connect
Failed`, bluetoothd `Can't get HIDP connection info` / `Host is down`) → the pad dropped. Fix:
`ps4-bt-autoreconnect.sh` trusts pads but never pages them; the link-up rule starts
`ps4-bt-trust.service` (`--trust-only`, pages nothing). Verified: trust + reconnect passes ran with the
DualSense connected → 0 `Create Connection` in btmon, pad stayed connected. Guarded by boot heal
(script, trust unit, rule on `/ps4hdd/system/boot`) and `scripts/check-golden-tray-bt-2026-12-22.sh`.

```bash
sudo bash scripts/linux-postinstall/fix-bluetooth-ps4.sh psxita
systemctl status ps4-bt-autoreconnect.service
```

## Sanity check

```bash
systemctl is-active bluetooth
bluetoothctl show | grep Powered   # yes
pgrep -a blueman-applet            # should be running (DBus backend)
pgrep -a blueman-tray              # must be empty
# tray: only one BT icon, beside the clock — click opens Devices
```
## Bluetooth dies hours after boot → self-heal (2026-12-22, proven on HW)

**Symptom:** tray Bluetooth "won't turn on"; `bluetoothctl show` → *No default controller available*;
`btmgmt info` → *Index list with 0 items* while `/sys/class/bluetooth/hci0` still exists.

**Root cause (same in the last 3 boots):** boot is fine (BT + Wi-Fi up at ~13 s). Hours later the shared
Marvell 88W8897 Wi-Fi firmware hangs in **power-save** (`mwifiex … Timeout cmd id = 0xa4`, `ps_mode=1`,
`FW is in bad state`) → driver resets the whole SDIO card → `mlan0` disappears and Bluetooth re-probe fails
(`Bluetooth: module_cfg_cmd(f1) failed`).

**Prevent:** Wi-Fi power-save off — `/etc/NetworkManager/conf.d/ps4-wifi-powersave-off.conf`
(`wifi.powersave = 2`, next NM start) + `802-11-wireless.powersave 2` on **inactive** profiles only
(never modify an active profile / restart NM — `ps4-never-freeze-linux.mdc`).

**Self-heal (event-driven, no daemon):** `/etc/udev/rules.d/99-ps4-bt-heal.rules` → on every `btmrvl_sdio`
bind / `hci` add (boot coldplug + every card reset) → `systemctl --no-block start ps4-bt-heal.service` →
`ps4-bt-heal.sh` rebinds **only SDIO fn2** (`mmc0:0001:2`, Wi-Fi fn1 untouched) up to 3×, then
`bluetoothctl power on`. `--no-block` keeps it off the boot path (NEVER-BREAK: no blocking bluetoothctl).
Gotcha: `btmgmt` prints nothing with stdin closed (systemd) → the check pipes `sleep 3 |` into it.

Proof 03:27–03:29: fn2 unbound (0 controllers) → heal: "controller back after 1 rebind(s)", Powered: yes;
raw unbind+bind → udev started the heal by itself → OK, unit back to inactive.
Install: `sudo bash scripts/linux-postinstall/fix-bluetooth-ps4.sh psxita`. Log: `journalctl -u ps4-bt-heal`.

## Wi-Fi self-heal (same card, 2026-12-22)

`99-ps4-wifi-heal.rules` (netdev `mlan*` removed / `mwifiex_sdio` bind) → `ps4-wifi-heal.service` →
`ps4-wifi-heal.sh`. **Fail-safe:** acts only when the card has **no** Wi-Fi netdev (cannot drop a live
path), never touches eth0 / NetworkManager / active profiles; kill switch `/etc/ps4-wifi-heal.disable`.
Wi-Fi and BT heals share `/run/ps4-sdio-heal.lock` (a udev run once overlapped a manual run).

**Proven: a driver rebind does NOT fix a hung FW** — probe logs `WLAN FW already running! Skip FW dnld`,
then `Timeout cmd id = 0xa9` → `_mwifiex_fw_dpc: unregister device`. A card power-cycle via the SD host
is **unsafe** (kernel oops, see NEVER-AGAIN below), so the heal stops after one rebind; **a reboot clears it**.

## Every paired device: trust + auto-reconnect (2026-12-22, proven)

After the 21:31 card reset the DualSense never came back: it was **not Trusted** → bluetoothd
`Refusing connection from 14:3A:9A:FA:47:CA: unknown device`. And `ps4-bt-autoreconnect.service` did not
exist on the console at all; the installers' unit had `RemainAfterExit=yes` (later starts ignored) and
`WantedBy=multi-user.target` (bluetoothctl on the boot path).

Now `ps4-bt-autoreconnect.sh` trusts + connects **every paired device** (Sony pads keep the HID-bond check),
and the unit is **trigger-only**: `99-ps4-bt-heal.rules` (any device link up → newly paired devices get
Trusted) and `ps4-bt-heal.sh` (controller back after boot / card reset). Proof 03:5x: chain
heal → autoreconnect → "already connected" DualSense; DualShock 4 trusted, asleep (PS button reconnects).

**DualSense in WoW/Wine:** kernel 5.4 has no `hid-playstation` → DualSense binds to `hid-generic`; Wine needs
`/dev/hidraw*`, which stayed root 0600 because the JWM session has **no logind seat** (uaccess never
applies). `71-ps4-playstation-hidraw.rules` → group `input` 0660 for 054C:05C4/09CC/0CE6/0DF2.
Proof: WoW chat "GamePad 1 connected: DualSense Wireless Controller" (listed twice: hidraw + evdev).

**DualSense touchpad = mouse (DS4-like):** hid-generic exposes no touchpad for the DualSense on 5.4, so
`ps4-dualsense-touchpad.py` (`/usr/local/sbin`) reads `/dev/hidrawN`, switches BT to full reports
(feature 0x05 → input 0x31), and creates a uinput touchpad "DualSense Wireless Controller Touchpad"
(libinput: pointer + tap). Click the pad: **left half → left button, right half → right button**.
Started per pad by `72-ps4-dualsense.rules` → `ps4-dualsense-touchpad@hidrawN.service` (BindsTo the
hidraw device: exits on disconnect, no polling). The same rule hides the hid-generic event/js duplicate
(root 0600) so WoW lists the pad once (Wine uses hidraw). Installed by `fix-bluetooth-ps4.sh`.
Proof 2026-12-22: udev `ID_INPUT_TOUCHPAD=1`, `xinput` shows it as slave pointer, 0x31 reports flowing.

**NEVER-AGAIN — SD host power-cycle (2026-12-22):** unbinding `0000:00:14.3` from `sdhci-pci` (the old
opt-in step 2 of `ps4-wifi-heal.sh`, `/etc/ps4-wifi-heal.allow-host-reset`) **oopses kernel 5.4.247-neocine**:
`bpcie_msi_free(43)` → `BUG: NULL pointer dereference` in `free_msi_irqs` ← `pcim_release`. The host then
refuses to bind again (`ENODEV`, `drivers_probe` no-op) → Wi-Fi **and** Bluetooth (pads) gone until reboot.
Step removed from the script; the opt-in file is deleted. A hung Marvell FW = reboot. Ethernet unaffected.


## Bluetooth Devices window would not open (2026-12-22)

The stock blueman tray icon opens the manager by **D-Bus activation** → `blueman-manager.service` under
`systemd --user`, whose environment had **no `DISPLAY`** → `cannot open display`, exit 1 (journal 13:47, 13:57).
Fix: `~/.config/environment.d/50-ps4-display.conf` with `DISPLAY=:0` (installed by `fix-bluetooth-ps4.sh`;
live: `systemctl --user set-environment DISPLAY=:0; dbus-update-activation-environment --systemd DISPLAY=:0`).
`XAUTHORITY` deliberately not set (empty `~/.Xauthority` after reboot breaks Gtk). Verified: window opens,
DualSense shows connected.

"DualSense not connecting": bluetoothd's outgoing reconnects log `Host is down` while a pad sleeps — normal.
Press PS; it connected 13:58:34 (`hidraw2`, touchpad service started).

## DualSense info over Bluetooth (read-only, `HIDIOCGFEATURE` report 0x20)

Firmware build `Jul  4 2025 10:38:40`, fw_type 0x0002, sw_series 0x000b, hw_info 0x00000811,
firmware 0x0110002a, update 0x0630. Report IDs in the BT descriptor: 0x01 0x05 0x08 0x09 0x0b 0x20 0x22
0x31–0x39 0x80–0x83 0xf0–0xf7. 0x32–0x39 are the extended output reports the community uses for
Bluetooth speaker/haptics audio and mic enable — done: [`PS4-DUALSENSE-AUDIO.md`](PS4-DUALSENSE-AUDIO.md).

## Battery tray icon per connected device (2026-12-22)

`ps4-bt-battery-tray.py` (GTK StatusIcon, started by `ensure_stock_applets` in `ps4-tray-order-lock.sh`,
installed by `fix-bluetooth-ps4.sh`) shows **one icon per connected Bluetooth device**: the device's icon
plus its battery % on a dark strip. `+` means charging, and the number turns red at 20 % or below. The tooltip has the name and
status; left click opens Bluetooth Devices. Verified on the TV: DualSense "15+" and DualShock 4 "10+" side by side.
hid-sony reports capacity 0 for the first seconds after a connect, so the DS4 shows "0+" until the next 30 s refresh.

- **Event-driven:** BlueZ D-Bus signals (InterfacesAdded/Removed, PropertiesChanged on Device1/Battery1)
  add or remove icons at connect/disconnect, coalesced to one refresh per 400 ms. Battery files are re-read every 30 s.
- **Battery sources, in order:**
  1. BlueZ `Battery1.Percentage` (headsets, mice).
  2. `/sys/class/power_supply/*` matched by MAC (DualShock 4 via hid-sony).
  3. `/run/ps4-pad-battery/<mac>` = `"<level> <discharging|charging|full>"` (DualSense). `ps4-dualsense-touchpad.py`
     writes it from input report state byte 52: low nibble × 10 + 5 %, high nibble 0/1/2 = discharging/charging/full.
     Written only when the value changes; removed on disconnect.
- **Pad artwork:** Sony pads get our own icon chosen by USB product id from BlueZ `Modalias`
  (`usb:v054Cp0CE6…`): 0CE6/0DF2 → `dualsense`, 05C4/09CC → `dualshock4`. BlueZ reports both as plain
  `input-gaming`, so without this you can't tell which pad has which charge. Loaded from the icon theme (Papirus/hicolor
  `devices`), falling back to `/usr/local/share/ps4-linux/icons/<name>.png`. Icon is 40 px: 28 px glyph above a 12 px strip.
  Verified on the TV 2026-12-22: DualSense and DS4 side by side, each "100+".
- **Memory:** one Python GTK process (~30 MB) for all devices.

## Paired pad blinks and turns off after a reboot (2026-12-22)

btmon showed the pad authenticating with the stored link key, then opening HID control (PSM 17) before
encryption was up; BlueZ answered **"Connection refused - security block"** and the pad disconnected.
Cause: `/etc/bluetooth/input.conf` missing (image rebuild) → `ClassicBondedOnly=true` default.
Fix: `ps4-bt-input-conf.sh` as `ExecStartPre=-+` drop-in of `bluetooth.service` (installed by
`fix-bluetooth-ps4.sh`) writes `UserspaceHID=false`, `ClassicBondedOnly=false`, `IdleTimeout=0` before every
bluetoothd start. The `+` is required: the unit has `ProtectSystem=full`, so `/etc` is read-only inside it.
Diagnose read-only with `btmon -w file` (never `bluetoothctl` on the boot path); never print the link key.

## Pad desktop buttons: D-pad, L3/R3, mic button (2026-12-22)

User rules: **D-pad → arrow keys**, **L3 → left click**, **R3 → right click**, and the DualSense
**mic button works like on the PS5**: press = mute, mic LED lit while muted; press again = unmute.

**Face buttons (user 2026-12-23):** ✕ → **Enter**, ○ → **Esc**, □ → **Tab**, △ → **Space**, both pads.
DualSense: `buttons[0]` high nibble (□ 0x10, ✕ 0x20, ○ 0x40, △ 0x80) via `dualsense_face()`;
DualShock 4: hid-sony keymap `DS4_FACE` (BTN_SOUTH ✕, BTN_EAST ○, BTN_WEST □, BTN_NORTH △). Live device
"DualSense Desktop Buttons" advertises Enter/Esc/Tab/Space (verified 2026-12-23).

**In games (WoW, Steam, HL2, RetroArch): none of the bindings fire** — D-pad, L3/R3, face buttons, sticks
are all gated by the focused window class (`GAME_CLASS`); keys held before a game took focus are still
released. Only the **touchpad mouse** and the **mic mute** button keep working (the game has its own
bindings; mute is no key). Unit tests: `test/python/test_pad_input.py` (game gate, every face key, parsing,
uhid filter, mic state file).

| Pad | How |
|-----|-----|
| DualSense | `ps4-dualsense-touchpad.py` (raw hidraw, kernel 5.4 has no hid-playstation): sticks = bytes 0..3, hat = `buttons[0] & 0x0F`, L3/R3 = `buttons[1]` bits 6/7, mic = `buttons[2]` bit 2. Virtual device "DualSense Desktop Buttons". |
| DualShock 4 | `ps4-pad-desktop-keys.py` per hid-sony evdev node (`ABS_X/Y/RX/RY`, `ABS_HAT0X/Y`, `BTN_THUMBL/R`), not grabbed; started by udev (`72-ps4-dualsense.rules` → `ps4-pad-desktop-keys@eventN`). Virtual device "DualShock 4 Desktop Buttons". |

**Sticks (user 2026-12-22):** left stick → mouse cursor (dead zone 0.14, quadratic curve, 1500 px/s at
full tilt); right stick → moves the focused window (1100 px/s). Not moved: fullscreen, **maximized**
(nowhere to go, and a move un-maximizes it in JWM), desktop and dock windows, or anything covering the
whole screen. JWM places the *frame* at a ConfigureRequest's x/y, so the mover reads the client's offset
inside its frame (reparent parent) once per press — without it the window drifts ~21 px down per press.
Proven over SSH with synthetic stick input: cursor +100/−100 px; test window moved right/down exactly, no
drift; maximized Spotify untouched.

Shared code: `ps4_pad_input.py` (`DesktopPad`, `WindowMover`). **While a game window has focus** (WM_CLASS `*.exe` = Wine
/ WoW / Battle.net, `steam_app_*`, `hl2*`, RetroArch) no new key or click is injected: games read the pad
themselves, and arrows would turn the WoW character.

Mic mute: the touchpad daemon sends an output report that only sets the mic LED + the hardware mic-mute
power-save bit (hid-playstation layout: `valid_flag1` bits 0+1, common[8] LED, common[9] bit 4), and writes
`/run/ps4-pad-mic/<pad MAC>` (`1` = muted; kept across a reconnect, cleared at boot).
`ps4-dualsense-audio.py` reads it every 0.25 s: its 10 ms speaker/mic reports carry the same LED state
(else streaming would switch the LED off) and it mutes PulseAudio source "DualSense Mic", so Discord
hears silence too. The DS4 has no mic button.

Golden: installed by `fix-bluetooth-ps4.sh` (also in `bluetooth-golden/bin`), restored by boot heal
(`ps4-ui-boot-heal.sh` manifest, HDD copies in `/ps4hdd/system/boot`), guarded by
`scripts/check-golden-tray-bt-2026-12-22.sh`.

## Microphone tray icon, Windows-style (2026-12-22)

`ps4-mic-tray.py`: its own tray icon (started by `ps4-tray-order-lock.sh` with the stock applets).

| Icon | Meaning |
|------|---------|
| `mic-on` (green mic) | DualSense connected, mic live |
| `mic-off` (mic + red ✕) | muted — pad mic button (LED lit) or this icon |
| `audio-input-microphone-none-panel` | no DualSense connected |

Like Windows: **hover** = state + "In use by: <apps recording>"; **left click** = fixed-width flyout under
the icon (input device, mute button, level slider 0–150 %, "Sound settings" → pavucontrol Input Devices);
Esc / click elsewhere closes it; **right click** = Mute/Unmute + Sound settings.
Mute from the tray writes the same `/run/ps4-pad-mic/<pad>` file as the pad button; the touchpad daemon
polls it (0.25 s) and sets the pad LED + hardware mute, the audio daemon mutes PulseAudio. For a non-pad
input device the button uses PulseAudio's source mute. Event-driven (`pactl subscribe` + a cheap stat).

NEVER-AGAIN: `/run/ps4-pad-mic` is sticky (1777) so root and the desktop user can both write; the user may
NOT rename over root's file (EPERM, tray mute silently did nothing). Writers overwrite the 2-byte file in
place. Proven 2026-12-22: tray mute → file 1, `dualsense_mic` Mute: yes, daemon "mic MUTED (tray)", icon ✕;
unmute reverses all.

## WoW jumped / pinged / walked by itself with the DualSense mic on (fixed 2026-12-22)

Cause: the DualSense sends its mic audio as input report **0x31 with type nibble 2** on the same hidraw
node as the gamepad state (type 1). Discord ("WEBRTC VoiceEngine") records the pad mic all the time, so
the audio stream ran constantly; Wine/WoW read the raw node and parsed audio bytes as buttons and sticks
(cross = jump, R3 = ping, random stick). It also ran while muted: the audio daemon kept mic duplex on
whenever an app was listening.

Fix:
- `ps4_uhid_proxy.py`: the touchpad daemon creates a **uhid twin** (same report descriptor, VID/PID, MAC)
  and forwards only non-audio input reports; output reports (rumble, lightbar) and feature get/set go
  back to the real pad. Verified: 1262 reports / 2 s on the twin, all `0x31` type 1.
- `72-ps4-dualsense.rules`: real DualSense hidraw `root:ps4pad 0660` (desktop user cannot open it; the
  audio daemon has `SupplementaryGroups=ps4pad`), twin `root:input 0660`; our services skip the twin.
- Muted → no mic stream at all (`pad.mic = want_mic and not pad.muted`).
- Pad connect → `dualsense_mic` becomes the default input.
- Wine keeps an already-open old raw node: once after installing, the pad must really disconnect (hold PS
  ~10 s, restart WoW, or unbind/rebind its hid-generic device). Proven 2026-12-22: after the rebind Wine read
  only the twin; WoW kept polling the dead node for a while (EIO) and then picked up the twin by itself —
  unmuted mic in WoW: no jumping/pings, controls work (user).

NEVER-AGAIN: Bluetooth pads live under **`/devices/virtual/bluetooth/…`** on this kernel. Match the uhid
twin with `DEVPATH=="/devices/virtual/misc/uhid/*"` only — `DEVPATH!="/devices/virtual/*"` excluded the
real pad, udev dropped its services and the touchpad/audio/twin all stopped.

NEVER-AGAIN (2026-12-22, measured): never run `udevadm trigger --action=change --subsystem-match=hidraw`
(or unbind/rebind a pad) while Wine runs. Wine opened a second fd on the raw node; after the node went
away `winedevice.exe` kept reading it — ~10 000 EIO reads / 2 s, one thread at ~90 % CPU — and WoW FPS
dropped by about half until WoW (the whole wineserver) was restarted. Deploy udev rule changes with WoW closed.

Mic tray: showed "not connected" for a connected pad after boot — PulseAudio refused connections for a
moment under WoW load and the tray kept that view. Pad presence + mute now come from sysfs and
`/run/ps4-pad-mic`; a 10 s safety refresh can never die on an exception.

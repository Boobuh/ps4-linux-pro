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

After boot: adapter powers on, **Trusted** pads with a **good HID bond** get a connect attempt. If the pad is asleep, press **PS** once. Broken bonds (empty UUIDs) are skipped — re-pair first.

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
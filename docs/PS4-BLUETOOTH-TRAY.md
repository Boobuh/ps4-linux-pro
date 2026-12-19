# PS4 psxitarch Bluetooth tray — what works / what does not

## Working (keep forever)

| Control | What it is | Action |
|---------|------------|--------|
| **JWM white `TrayButton` → `ps4-bluetooth-tray-menu.py --quick`** | `bluetooth-tray-white.png` next to the clock (not Start) | **LMB:** GTK flyout under the icon (paired devices, connect/disconnect). **RMB:** JWM menu `ps4-bluetooth-tray` (dynamic device rows + settings). Applet DBus via `ps4-blueman-backend.sh`; **no `blueman-tray` Dock**. |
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

## Apply / repair

```bash
# on console as root
bash scripts/linux-postinstall/fix-bluetooth-ps4.sh psxita
```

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
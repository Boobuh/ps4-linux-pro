# PS4 desktop + Start + tray + datetime — golden safe-default (2026-12-18)

Canonical known-good **desktop**, **Start bar**, **tray**, and **datetime string** for this console. Lightshot + motion-proven.

Visual example: [`restoration-example-hdmi.png`](restoration-example-hdmi.png) (full HDMI frame from the freeze session).

## What “golden” means

| Piece | Spec |
|-------|------|
| Start | Mushroom `psxita-tray` → `root:8`; open menu → PS logo Easter egg (`ps4-start-easter-egg`, X11 Map/Unmap) |
| Tray height | 48, **Opacity 1.0** (solid bar); shortcut TrayButtons **width/height 48** |
| Clock / datetime | Mid-tray overlay `ps4-tray-clock` (NOT JWM `<Clock>`), **Apple SF Pro Text 17** via `tray-clock.conf`; weekday/month from **system language** (`/etc/locale.conf` / lang-config) |
| Pager 1–4 | JWM `TrayStyle` + `PagerStyle` **SF Pro Text-12** (never gothic Yeseva on TrayStyle) |
| Shortcuts | lightshot \| wifi \| lan \| bluetooth \| sound — **Segoe Fluent** PNGs (`assets/tray` + `apply-fluent-tray-icons-ps4.sh`) |
| Language | `ps4-kb-tray` StatusIcon in `<Dock/>` — EN↔UA **without** `jwm -reload`; **`ps4-desktop-ensure`** re-arms it whenever desktop is up (2026-12-18: early-exit used to skip it) |
| Desktop | pcmanfm wallpaper + icon positions, `sort=none`, full names |
| RMB | Align Icons + **Refresh UI** (Windows-like view refresh) |
| Conf | `/usr/local/share/ps4/ps4-tray.conf` |
| Helpers | `bin/` — clock, kb-tray, easter egg, order-lock, restore scripts (real wrappers, never wrap→py symlink) |

## Restore (any break)

```bash
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh
# or full desktop+icons+actions+helpers:
sudo /usr/local/sbin/restore-jwm-safe-default-ps4.sh
```

Also on Start menu: **Restore safe desktop**.

Restores from (first good hit): `~/.ps4-linux-pro-ui-safe/` → `/ps4hdd/system/boot/` → this folder → `/usr/local/share/ps4-linux-pro/`.

## Re-freeze after a proven good session

```bash
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
# or
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot
```

Writes to **everywhere**:

- `~/.ps4-linux-pro-ui-safe/` (`.jwmrc`, `tray-icons/`, `desktop-ui/`, `file-manager-actions/`, `bin/`)
- `/ps4hdd/system/boot/` (same + `jwmrc-safe-default.xml`)
- `/usr/local/share/ps4-linux-pro/`
- this repo folder when mounted on the console

## Files in this folder

| File / dir | Role |
|------------|------|
| `jwmrc-default.xml` | Golden `.jwmrc` (Start + tray + Dock + clock spacer) |
| `ps4-tray.conf` | Golden tray SoT |
| `tray-icons/` | Golden shortcut + Start + language PNGs |
| `desktop-ui/` | pcmanfm / libfm / desktop-items |
| `file-manager-actions/` | Align Icons + Refresh UI |
| `bin/` | Golden helpers (clock, language, easter egg, restore) |
| `TRAY-SAFE-MANIFEST.txt` | Snapshot stamp + restore cmds |
| `restoration-example-hdmi.png` | Lightshot reference of this golden state |

Do not replace with truncated configs (< ~10KB or missing `</Tray>` / `</JWM>` / shortcuts / Dock / `ps4-kb-tray` / overlay clock).

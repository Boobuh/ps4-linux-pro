# PS4 desktop + Start + tray — golden safe-default (2026-12-17)

Canonical known-good **desktop**, **Start bar**, and **tray** for this console. Lightshot-proven.

## What “golden” means

| Piece | Spec |
|-------|------|
| Start | Mushroom `psxita-tray` → `root:8`, favorites + nested Applications |
| Tray height | 48, **Opacity 1.0** (solid bar) |
| Clock | Mid-tray overlay `ps4-tray-clock` (NOT JWM `<Clock>`), Ukrainian `LC_TIME=uk_UA`, **Yeseva One-21** |
| Shortcuts | lightshot \| wifi \| lan \| bluetooth \| sound (TrayButtons, good-ink PNGs) |
| Language | `ps4-kb-tray` StatusIcon in `<Dock/>` — EN↔UA **without** `jwm -reload` |
| Desktop | pcmanfm wallpaper + icon positions, `sort=none`, full names |
| RMB | Align Icons + **Refresh UI** (Windows-like view refresh) |
| Conf | `/usr/local/share/ps4/ps4-tray.conf` |

## Restore (any break)

```bash
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh
# or full desktop+icons+actions:
sudo /usr/local/sbin/restore-jwm-safe-default-ps4.sh
```

Also on Start menu: **Restore safe desktop**.

## Re-freeze after a proven good session

```bash
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
# or
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot
```

Writes to **everywhere**:

- `~/.ps4-linux-pro-ui-safe/` (`.jwmrc`, `tray-icons/`, `desktop-ui/`, `file-manager-actions/`)
- `/ps4hdd/system/boot/` (same + `jwmrc-safe-default.xml`)
- `/usr/local/share/ps4-linux-pro/`
- this repo folder (`assets/psxitarch-safe-default/`) when mounted

## Files in this folder

| File / dir | Role |
|------------|------|
| `jwmrc-default.xml` | Golden `.jwmrc` (Start + tray) |
| `ps4-tray.conf` | Golden tray SoT |
| `tray-icons/` | Golden shortcut PNGs |
| `desktop-ui/` | pcmanfm / libfm / desktop-items |
| `file-manager-actions/` | Align Icons + Refresh UI |
| `TRAY-SAFE-MANIFEST.txt` | Snapshot stamp + restore cmds |

Visual HDMI crops: `assets/tray/reference/` (full bar + icons strip).

Do not replace with truncated configs (< ~10KB or missing `</Tray>` / `</JWM>` / shortcuts / Dock / `ps4-kb-tray` / overlay clock).

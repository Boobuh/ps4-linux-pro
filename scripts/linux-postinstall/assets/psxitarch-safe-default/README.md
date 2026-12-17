# PS4 Start/tray — golden safe-default (2026-12-17)

Canonical known-good JWM Start menu + tray for this console. Lightshot-proven.

## What “golden” means

| Piece | Spec |
|-------|------|
| Start | Mushroom `psxita-tray` → `root:8`, favorites + nested Applications |
| Tray height | 48 |
| Clock | Mid-tray (Spacer–Clock–Spacer), Ukrainian `LC_TIME=uk_UA`, **Yeseva One-21** |
| Shortcuts | lightshot \| wifi \| lan \| bluetooth \| sound (TrayButtons, icons only) |
| Language | `ps4-kb-tray` StatusIcon in `<Dock/>` (rightmost) — EN↔UA **without** `jwm -reload` |
| Conf | `/usr/local/share/ps4/ps4-tray.conf` (`language\|applet\|…`) |

## Restore (any break)

```bash
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh
# or
sudo bash scripts/linux-postinstall/restore-jwm-safe-default-ps4.sh
```

Also on Start menu: **Restore safe desktop**.

## Re-freeze after a proven good session

```bash
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
# or
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot
```

## Files in this folder

| File | Role |
|------|------|
| `jwmrc-default.xml` | Golden `.jwmrc` |
| `ps4-tray.conf` | Golden tray SoT |
| `TRAY-SAFE-MANIFEST.txt` | Snapshot stamp + restore cmds |

Visual HDMI crops: `assets/tray/reference/` (full bar + icons strip).

Do not replace with truncated configs (< ~10KB or missing `</Tray>` / `</JWM>` / shortcuts / Dock / `ps4-kb-tray`).

# PS4 tray — source of truth

## Model (2026-12-18): shortcuts + live language + Fluent icons

**Golden restore:** `scripts/linux-postinstall/assets/psxitarch-safe-default/` (HDMI example: `restoration-example-hdmi.png`). Freeze with `sudo snapshot-jwm-tray-safe-ps4.sh`; restore with `sudo ps4-jwmrc-failsafe.sh` / `restore-jwm-safe-default-ps4.sh`.

Locked tray icons are **JWM `<TrayButton>` shortcuts**, except **language**:

| Slot | How | Click |
|------|-----|-------|
| lightshot, wifi, lan, sound | TrayButton (instant with bar); **Segoe Fluent** PNGs | `ps4-tray-shortcut.sh <id>` |
| **bluetooth** | TrayButton + JWM `popup="ps4-bluetooth-tray"` | **LMB** → `ps4-bluetooth-tray-menu.py --quick` (device flyout); **RMB** → device rows + settings |
| **language** | `ps4-kb-tray` StatusIcon in `<Dock/>` | toggles layout; glyph updates in place |

Mid-tray clock (`ps4-tray-clock`): Yeseva One 21; weekday/month follow **system language** (`/etc/locale.conf`), not a forced `uk_UA`.

### Start mushroom Easter egg

While the Start (`root:8`) menu is open, `ps4-start-easter-egg` overlays a white **PS** glyph on the mushroom (`psxita-tray-start-active.png`). Closing the menu restores the mushroom. No `jwm -reload`.

### Language EN/UA glyphs

Language is **text PNGs** (`ps4-kb-tray-en.png` / `ps4-kb-tray-ua.png`), not Fluent `language.svg`. Never run FILL-normalize on those files — it crushes letterforms. `apply-fluent-tray-icons-ps4.sh` also skips them.

**Why language is special:** JWM cannot refresh one TrayButton icon without `jwm -reload`, which flashes the whole Start/tray bar. Language therefore uses a StatusIcon that swaps EN/UA PNGs only.

`ps4-kb-layout.sh` must **never** call `jwm -reload` / `jwm -restart`.

`ps4-tray-order-lock.sh` kills leftover Dock applets **except** `ps4-kb-tray-applet.py`, restores the shortcut block, and ensures the language StatusIcon is running.

## One file

Edit **`scripts/linux-postinstall/ps4-tray.conf`** (live: `/usr/local/share/ps4/ps4-tray.conf`).

```bash
sudo /usr/local/sbin/ps4-tray-apply.sh
/usr/local/sbin/ps4-tray-order-lock.sh status
```

## Desired order (L→R)

lightshot | wifi | lan | bluetooth | sound | **language**

Language is last because JWM `<Dock/>` packs StatusIcons at the tray end — that is what lets EN↔UA update without reloading the bar. Conf still lists items **right → left**; `|enabled=0` hides a shortcut.

## Rule

Do **not** start `pasystray` / `nm-applet` / `blueman-tray` / lightshot/lan/wifi `*-tray-applet.py` for the panel.  
Do start **`ps4-kb-tray`** for the language glyph.  
Do start **`blueman-applet`** (via `ps4-blueman-backend.sh`) for DBus only — **`/usr/bin/blueman-tray` must be the noop divert** (`ps4-blueman-divert-tray.sh`) so a second Dock Bluetooth icon cannot appear.  
Shortcut buttons — **never** `label=` (no LS/WF/LAN/BT/VOL text).

### NEVER-AGAIN: foreign Dock icons

Boot must call **`ps4-tray-dock-forbid.sh`** (from `ps4-desktop-pre.sh`):

- Flag: `/usr/local/share/ps4/PS4-TRAY-SHORTCUTS-ONLY`
- Noop wrappers: `ps4-nm-applet`, `ps4-pasystray`, `ps4-lan-tray`, `ps4-wifi-tray`, `ps4-lightshot-tray`
- Divert: `/usr/bin/blueman-tray` → noop (StatusIcon is unloadable)
- Hide xdg autostart for nm/pasystray/blueman
- `order-lock` still `pkill`s stray Dock procs + `clear_dock_plugs` (keeps language only)

Lint gate: `scripts/check-tray-dock-forbid.sh`.

## Uniform icon scale

All shortcut PNGs + EN/UA language assets: **48×48**, content max-edge **~82%** of canvas. Run:

`python3 scripts/linux-postinstall/ps4-tray-normalize-shortcut-icons.py`

### Fluent / Segoe Fluent look (2026-12-18)

Tray shortcut art is **Microsoft Fluent UI System Icons** (MIT) — same design language as Segoe Fluent Icons (the font cannot be redistributed cross-platform). White glyphs in `assets/tray/`; SVG sources + attribution in `assets/tray/fluent-src/`. Apply live:

`sudo bash scripts/linux-postinstall/apply-fluent-tray-icons-ps4.sh`

Then Lightshot before/after (`ps4-lightshot-before-after.mdc`).

(`ps4-tray-apply.sh` runs this automatically.)

## Layout

`… TaskList → Spacer → Clock → Spacer → shortcuts → Dock(language)` so the clock sits in the middle; language StatusIcon is rightmost.

## Golden restore (when Start/tray breaks)

```bash
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh          # auto-check + restore
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh  # re-freeze after proven good
```

Saved default: `~/.ps4-linux-pro-ui-safe/`, `/ps4hdd/system/boot/jwmrc-safe-default.xml`,
`scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml`.

## Visual restore reference

Known-good tray bar crops (golden 2026-12-17): `assets/tray/reference/ps4-tray-full-bar.png`, `assets/tray/reference/ps4-tray-icons-right.png`.

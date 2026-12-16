# PS4 tray — source of truth

## One file

Edit **`scripts/linux-postinstall/ps4-tray.conf`** (live: `/usr/local/share/ps4/ps4-tray.conf`).

```bash
# geometry / scale
height=48
icon_size=48
x=0
y=0
autohide=off

# then locked icon lines (RIGHT → LEFT) …
```

Apply:

```bash
sudo /usr/local/sbin/ps4-tray-apply.sh
# or just order:
/usr/local/sbin/ps4-tray-order-lock.sh once
/usr/local/sbin/ps4-tray-order-lock.sh status
```

| Setting | Effect |
|---------|--------|
| `height` | JWM `<Tray height="…">` |
| `icon_size` | GTK panel / StatusNotifier size + language glyph |
| (auto) | `ps4-tray-scale-panel-icons.py` zooms Papirus **wifi + volume** glyphs to match LAN/EN fill |
| `x` `y` `autohide` | JWM tray placement |
| `gtk_*` | GTK theme hints for Dock applets |
| `id\|match\|cmd` lines | Locked icon set + embed order |

## Desired order

**L→R:** language | lightshot | wifi | lan | bluetooth | sound  
**Toggle:** `ps4-tray-sot enable|disable|toggle <id>` (or LAN tray → *Tray icons*) — single SoT `ps4-tray.conf` `|enabled` field  
(conf lists them **right → left**)

## Reorder

Before every reorder, `ps4-tray-order-lock.sh` **fully clears** the tray icon strip (kill locked applets + `DestroyWindow` on all dock plugs), waits until empty, then embeds in conf order.

## Boot failsafe (no empty Dock)

`once` **waits for X + JWM tray** (up to ~90s) before embedding, retries reorder up to **5** times, then starts **`watch`**.  
`watch` only full-reorders when the Dock is **empty / wrong / applets dead** (cooldown ~15s) — not on every tick — so a boot race cannot leave the strip blank permanently.

## Failsafe / safe default

Start menu **and** tray are one restore point. Current frozen SoT (2026-12-16):

**L→R:** language | lightshot | wifi (`ps4-wifi-tray`) | lan | bluetooth | sound  
**height/icon_size:** 48

```bash
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh    # install + freeze THIS state
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot   # freeze current good state
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh            # check; restore if broken
```

Saved under `~/.ps4-linux-pro-ui-safe/` + `/ps4hdd/system/boot/jwmrc-safe-default.xml` + `ps4-tray.conf`.  
Repo mirror: `scripts/linux-postinstall/assets/psxitarch-safe-default/`. Boot units re-run the failsafe automatically.

## Rule

Do **not** start locked tray icons from `.jwmrc` / `desktop-launch` except via `ps4-tray-order-lock.sh once`.

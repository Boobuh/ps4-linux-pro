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
| `x` `y` `autohide` | JWM tray placement |
| `gtk_*` | GTK theme hints for Dock applets |
| `id\|match\|cmd` lines | Locked icon set + embed order |

## Desired order

**L→R:** language | lightshot | lan | wifi | bluetooth | sound  
(conf lists them **right → left**)

## Reorder

Before every reorder, `ps4-tray-order-lock.sh` **fully clears** the tray icon strip (kill locked applets + `DestroyWindow` on all dock plugs), waits until empty, then embeds in conf order.

## Failsafe / safe default

Start menu **and** tray are one restore point:

```bash
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot   # freeze current good state
sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh            # check; restore if broken
sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh    # install + freeze
```

Saved under `~/.ps4-linux-pro-ui-safe/` + `/ps4hdd/system/boot/jwmrc-safe-default.xml` + `ps4-tray.conf`. Boot units re-run the failsafe automatically.

## Rule

Do **not** start locked tray icons from `.jwmrc` / `desktop-launch` except via `ps4-tray-order-lock.sh once`.

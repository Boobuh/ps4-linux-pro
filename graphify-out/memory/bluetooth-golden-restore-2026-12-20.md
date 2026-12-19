# Bluetooth golden restore — graphify memory (2026-12-20)

## One-line restore (console)

```bash
sudo /usr/local/sbin/restore-bluetooth-golden-ps4.sh psxita
```

## When

- Tray flyout shows **Adapter — Off** while pad connects → tab-parse bug (fixed in golden `ps4-bluetooth-tray-menu.py`: `_bt_field`, `_adapter_powered_dbus`)
- **Wireless Controller** in Blueman → run golden includes `ps4-playstation-bt-icons.sh` (Alias DualShock 4 / DualSense from Modalias `054c:09cc` etc.)
- Clicks do nothing → `ps4-tray-shortcut.sh bluetooth` → `ps4-bluetooth-tray-menu.py --quick`
- Broken bond (empty UUIDs) → **`ps4-dualshock-fix.sh`** (SHARE+PS), not golden alone

## Graph seeds

| Symbol / file | Role |
|---------------|------|
| `restore-bluetooth-golden-ps4.sh` | Installs golden `bin/` + icons → `/usr/local`, HDD mirrors |
| `fix-bluetooth-ps4.sh` | Daemon, polkit, blueman backend, JWM hooks |
| `ps4-playstation-bt-icons.sh` | Alias + Blueman `ps4_linux_gamepad_icon` patch |
| `ps4-bluetooth-tray-menu.py` | `adapter_status()`, `build_menu()`, `playstation_friendly_name()` |
| `ps4-bt-autoreconnect.sh` | trust + connect Sony pads after boot |
| `ps4-blueman-backend.sh` | applet DBus, kill `blueman-tray` |

## Golden tree

`scripts/linux-postinstall/assets/psxitarch-safe-default/bluetooth-golden/`  
Manifest: `BLUETOOTH-GOLDEN-MANIFEST.txt`

## Agent

- Docs: `docs/PS4-BLUETOOTH-TRAY.md`
- Gate: `bash scripts/check-bluetooth-golden.sh`
- Do **not** enable `blueman-tray` Dock (`ps4-tray-shortcuts-only.mdc`)
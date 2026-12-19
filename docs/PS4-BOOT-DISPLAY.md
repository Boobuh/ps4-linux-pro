# PS4 boot display — logs vs animation

Two **HDMI products**, one **file log** stack.

| Layer | Shared | Logs product | Animation product |
|-------|--------|--------------|---------------------|
| **File SoT** | `ps4_boot_log` → `/ps4hdd/system/boot/ps4-boot.log` | always appends | always appends (no `>>>` on HDMI) |
| **Mode** | `ps4_boot_resolve_mode` in `ps4-boot-paths.sh` | `logs` | `animation` |
| **HDMI** | — | `ps4-boot-display.sh apply-logs` / `arch-pre-logs` | `apply-anim` / `arch-pre-anim` |
| **Hush** | `ps4-hush-console.sh` | vtcon on, `start-logs` | vtcon off, printk 0 |
| **Splash** | — | masked / stopped | `ps4-init-splash.sh` / `ps4-boot-splash.sh` |

## Rules

1. **Never** call `start-logs` / `continue-logs` HDMI from animation helpers.
2. **Never** call `init-splash animate` from logs helpers.
3. **All** mode checks go through `ps4_boot_is_logs` / `ps4_boot_is_anim` (or `ps4_boot_resolve_mode`).
4. Tuning animation frames/fps lives in splash scripts only — logs path must stay untouched.

## Entry points

- **Initramfs:** `ps4-boot-display.sh resolve` → `apply` → P5 `handoff`
- **Arch prep:** `ps4-desktop-pre.sh` → `arch-pre-logs` | `arch-pre-anim`
- **Launcher:** `ps4_bootdisp=logs|anim` + `ps4-boot-display.txt`

Gate: `bash scripts/check-boot-display-two-products.sh`

Initramfs packing and the logs-mode first-paint sequence: [`PS4-INITRAMFS.md`](PS4-INITRAMFS.md), [`PS4-BOOT-LOGS.md`](PS4-BOOT-LOGS.md).
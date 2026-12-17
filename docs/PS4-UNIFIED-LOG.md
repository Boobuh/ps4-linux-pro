# Unified logging (Ps4Log)

**Not C#** — Orbis / initramfs / Mac tools have no .NET runtime. The shared core is a **C ABI** (`Ps4Log`) plus thin adapters.

## One line format (SoT)

```text
[YYYY-MM-DD HH:MM:SS] [stage] message
```

**One durable file:** `/ps4hdd/system/boot/ps4-boot.log` (Linux) / `/data/linux/boot/ps4-boot.log` (Orbis).  
Aliases are **symlinks**, never a second body. See `docs/PS4-BOOT-LOGS.md`.

| Stage | Who |
|-------|-----|
| `orbis` | Launcher BootTrace / Ps4Log on PS4 |
| `app` | `APP_LOG_*` / UI |
| `init` `splash` `grow` `watchdog` `fail` `desktop` … | Shell `ps4_boot_log` |
| `tool` `sync` | Mac Swift tools |

## APIs

| Language | Entry |
|----------|--------|
| **C / C++ (Orbis)** | `#include "Ps4Log.h"` → `ps4_log` / `PS4_LOG_*` / `APP_LOG_*` |
| **Swift (PS4LinuxCore)** | `Ps4Log.info("…", stage: "sync")` — stderr; optional `PS4_LOG_FILE` |
| **Shell** | `ps4_boot_log <stage> "…"` in `ps4-boot-paths.sh` |

`bootTrace()` and `AppFileLog` are thin wrappers over `Ps4Log` (same SoT).

## Rules

1. **No new side log files** for boot/app traffic (`ps4-linux-app.log` is a legacy alias → SoT).
2. **No dual append** to `/data` + `/ps4hdd` bodies.
3. Prefer `APP_LOG_*` / `Ps4Log.*` / `ps4_boot_log` — do not add raw `fprintf`/`print` for durable diagnostics.
4. HDMI Boot logs paint the **same** events (`ps4-boot-log.sh` → SoT).

## Migration

1. Orbis: done for BootTrace + `APP_LOG_*` macros → `Ps4Log`.
2. Swift package code: call `Ps4Log` instead of bare `print`.
3. Standalone `tools/*.swift` scripts: use `Ps4Log` when linked to `PS4LinuxCore`, or match the line format when printing.
4. Shell: already `ps4_boot_log` for boot writers.

# HDMI + logger + initramfs (2026-12-19)

Canonical prose: `docs/PS4-INITRAMFS.md`, `docs/PS4-BOOT-LOGS.md`, `docs/PS4-BOOT-DISPLAY.md`.

## How it should work

1. Launcher / sync write matching `/data` + `/user` `bootargs.txt` with `ps4_bootdisp=logs` (no `quiet` / `fbcon=defer`).
2. Kexec loads LIVE `/data/linux/boot/bzImage` + `initramfs.cpio.gz`.
3. Initramfs P1–P2: hush logs, bind real fbcon, printk `1 4 1 7`, `start-logs-bg`.
4. Logger waits for fbcon, clears, paints `Welcome To Linux!`, replays dmesg with datetime or `T+uptime`.
5. All later HDMI text is `ps4_blog_emit` (`>>>`). Same events go to `ps4-boot.log`.
6. After `switch_root`: `continue-logs` only.

## TV proof 2026-12-19 ~05:33

User photo: logs visible during unfinished-root resume. `Arch.img` 171798691840 B (160 GiB). Step 2/3 `mkfs.ext2`. Stamp was `T+` because clock was not set.

## Graphify seeds

| Topic | Symbols / files |
|-------|-----------------|
| Pack | `buildAutoInitramfs`, `ps4-linux-sync.swift`, `initramfs.cpio.gz` |
| Mode | `BootDisplayMode`, `ps4-boot-display.sh`, `ps4_bootdisp` |
| HDMI hush | `ps4-hush-console.sh`, `apply_logs`, `ps4-console-live` |
| Logger | `ps4_blog_start_logs_bg`, `ps4_blog_await_video`, `ps4_blog_emit`, `ps4_blog_welcome` |
| Init | `init-auto-install.snippet`, `PS4-BOOT-ORDER` |

Do not treat FTP silence during this Boot as failure. FTP is Orbis-only.

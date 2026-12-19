# PS4 Baikal initramfs (`initramfs.cpio.gz`)

This is the early Linux userspace that the kexec payload loads with `bzImage`. It is **not** the Arch root. Arch lives in `/user/home/Arch.img`. The initramfs unpacks into RAM, brings up HDMI, mounts the encrypted internal HDD, then either boots the existing root or resumes an unfinished install.

Canonical boot order: `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER`.  
HDMI products: `docs/PS4-BOOT-DISPLAY.md`. Logger: `docs/PS4-BOOT-LOGS.md`. Slots: `docs/PS4-LINUX-BOOT-SLOTS.md`.

---

## What the file is

| Item | Value |
|------|--------|
| Live kexec file | `/data/linux/boot/initramfs.cpio.gz` |
| HDD mirror (GoldHEN FTP) | `/user/system/boot/initramfs.cpio.gz` |
| Last-known-good | `initramfs.cpio.gz.known-good` on **both** slots |
| Local Mac build | `downloads/ps4-linux-baikal/initramfs.cpio.gz` |
| Stock base | `downloads/ps4-linux-baikal/initramfs.nazky.cpio.gz` |
| Format | gzip + cpio. Kernel `rdinit=/init`. |
| 2026-12-19 pack | **6633756** bytes, SHA-256 `0a825f90801374f450ec834b188fc65b03675d109a6ccd2ef27c7d0fa6f02a00`, `install-HDD` rev **16** |

The launcher **Initramfs** menu can activate another local `initramfs*.cpio.gz`, but product Boot uses the live `/data` copy. Mac `sync` / `upload` must write LIVE, HDD mirror, and both LKG files to the **same size**.

---

## How it is built

```bash
swift tools/ps4-linux-sync.swift prepare   # pack + guard + lint
swift tools/ps4-linux-sync.swift upload    # FTP while Orbis/GoldHEN is up
swift tools/ps4-linux-sync.swift verify-slots
```

`prepare` / `buildAutoInitramfs` in `tools/ps4-linux-sync.swift`:

1. Start from Nazky `initramfs.nazky.cpio.gz`.
2. Patch `/init` with `overlays/init-auto-install.snippet` (UFS unlock, display products, slot boot, installer).
3. Copy boot helpers. **Prefer `scripts/linux-postinstall/` (SoT).** Fall back to `overlays/bin/` only if the scripts file is missing.
4. Pack `overlays/bin/install-HDD.sh` and `ps4-linux-slot.sh`. Stamp `etc/ps4-linux-install-hdd.rev` (must match `InstallHddScriptGuard.scriptRevision`).
5. Link busybox applets including `sleep`. Missing `sleep` CPU-spins and can drop HDMI.
6. Inject Nazky `einfo` so logs mode paints through `ps4-boot-log.sh`.
7. Bundle musl `e2fsck` / `resize2fs` and firmware needed for HDMI.
8. Run `InstallHddScriptGuard` and `scripts/lint-all.sh --quick`.

Editing `overlays/bin/` while the pack prefers `scripts/` leaves a stale helper in the image. That is a NEVER-AGAIN (stub e2fsck, no grow).

---

## What is inside (product pack)

Top of the cpio: `init`, `functions.sh`, `VERSION`, `bin/`, `etc/`, `lib/`, `sbin/`, `dev/`.

| Path in initramfs | Role |
|-------------------|------|
| `/init` | PID 1 until `switch_root`. Ash. Markers `# PS4_BOOT_ORDER:P0`…`P5`. |
| `/bin/busybox` + applet links | `sleep`, `mount`, `dd`, … |
| `/bin/install-HDD.sh` | Internal install / resume unfinished zeros. Rev stamped in `/etc/ps4-linux-install-hdd.rev`. |
| `/bin/ps4-linux-slot.sh` | Active slot, size SoT MAX, ext magic probe, UFS-safe extend. |
| `/bin/ps4-boot-display.sh` | Resolve logs vs anim; `apply` / `handoff`. |
| `/bin/ps4-hush-console.sh` | Mode-aware vtcon + printk. |
| `/bin/ps4-boot-log.sh` | HDMI logger: await fbcon, Welcome, dmesg replay, `>>>` emit. |
| `/bin/ps4-boot-paths.sh` | SoT paths, `ps4_boot_log`, mode helpers. |
| `/bin/ps4-boot-handler.sh` | Fail / catch / heal wrapper. |
| `/bin/ps4-e2fsck-arch.sh` | e2fsck + grow / unfinished size align **before** mount. |
| `/bin/ps4-boot-watchdog.sh` | Early + post-UFS watchdog. Handoff kill before `switch_root`. |
| `/bin/ps4-init-splash.sh` | Animation product only. |
| `/bin/ps4-linux-install-netdebug.sh` | Optional HTTP `:8765` `install-status.txt` during install. |
| `/bin/cryptsetup` | EAP unlock of `/dev/sd?27` → `/ps4hdd`. |
| `/lib/firmware/` | Regulatory + optional 1080p EDID blob (cmdline must **not** force `drm.edid_firmware=`). |

No dropbear / `ps4-initramfs-ssh` in product boot. SSH starts only after Arch NetworkManager is up.

---

## Boot sequence (how this file should run)

```
Orbis app / GoldHEN kexec
  payload reads LIVE /data/linux/boot/{bzImage,initramfs.cpio.gz,bootargs.txt}
        │
        ▼
P0  Kernel + bootargs (acpi=noirq, amdgpu.dpm=0, video=HDMI-A-1:1920x1080@60,
    ps4_bootdisp=logs|anim). /data and /user bootargs must match.
P1  Mount /proc /sys. Mode-aware hush. Logs: quiet raw printk, keep vtcon.
P2  Mount /dev. Early watchdog. ps4-boot-display.sh apply.
    Logs: bind real fbcon, start-logs-bg (never join/wait here).
P3  Wait sd*27, cryptsetup, mount UFS /ps4hdd.
P4  Failsafe / health BOOTING. Display apply again. SoT log begin.
    Slot probe. e2fsck / size align. Mount Arch.img or resume installer.
P5  Heal. Display handoff. Kill initramfs watchdog. switch_root /sbin/init.
P6–P7  Arch hush continue-logs, desktop. Not initramfs anymore.
```

Baikal has no HDMI pixels until **amdgpu → fbcon** (~10–12s). The logger **buffers** early lines and **replays** after video is ready. First HDMI line after clear is `Welcome To Linux!`.

---

## HDMI + logger inside the initramfs

Two products. Do not mix.

| Product | Cmdline | Initramfs HDMI |
|---------|---------|----------------|
| **Logs** | `ps4_bootdisp=logs`, `loglevel=6`, no `quiet` / `fbcon=defer` | Console owns HDMI. Logger paints `>>>`. |
| **Animation** | `ps4_bootdisp=anim`, `quiet`, `fbcon=defer`, `loglevel=0` | Splash owns HDMI. Logger writes SoT only. |

Logs-mode init (the path that put text on the TV 2026-12-19):

1. `ps4-boot-display.sh resolve` → `logs`.
2. `apply-logs`: stamp `/run/ps4-console-live`, printk **`1 4 1 7`**, bind real vtcon (never dummy), unblank `fb0`.
3. `ps4-hush-console.sh logs` and `ps4-boot-log.sh start-logs-bg`. **Do not** foreground-wait on `start-logs` during UFS unlock.
4. Background logger: `await-video` (fb0 sized **and** fbcon bound) → geom **240×67** → clear → `Welcome To Linux!` → dmesg replay with `[uptime]` stripped → flush queued early lines.
5. Every later HDMI line goes through `ps4_blog_emit` only. Same event also appends to `/ps4hdd/system/boot/ps4-boot.log`.
6. After UFS, keep printk quiet. Never raise printk 8; that reprints raw `[  11.609590]` and breaks the format after `Unmounting /proc`.
7. `switch_root`: `continue-logs` only. No second Welcome, no second clear.

Stamp: Orbis wall clock when `ps4_orbis_utc=` / utc file is set. If the clock is not set, HDMI shows **`T+<uptime>`** (example `[8:05+0008]`). That is the logger fallback, not a dead console.

---

## Install / boot branches after UFS

| Root image | Initramfs action |
|------------|------------------|
| Confirmed **ext** superblock | Preserve. e2fsck/grow if size SoT is larger. Mount. `switch_root`. |
| Confirmed **zeros / no ext** | Keep the file. Align size to SoT. Resume `install-HDD.sh` (mkfs + extract). Do not `rm` the image. |
| **Unreadable** superblock | Retry / e2fsck. Never mkfs. |
| Missing image | Installer. |

Size SoT is `ps4-arch-size-gb` / `ps4-install-gb.txt` MAX across `/data` then UFS. Never shrink. UFS extend is `truncate -s Ng` or `dd bs=1 count=1 seek=$((bytes-1))`. `dd count=0` is a no-op.

---

## How to inspect a packed image

```bash
gzip -dc downloads/ps4-linux-baikal/initramfs.cpio.gz | cpio -t | sort
# Must contain: init, bin/install-HDD.sh, bin/ps4-boot-log.sh,
# bin/ps4-hush-console.sh, bin/ps4-e2fsck-arch.sh, bin/sleep
```

On Orbis (FTP): LIVE `/data/linux/boot/initramfs.cpio.gz` size must equal the HDD mirror and both `.known-good` copies.

During Linux Boot, GoldHEN FTP is down. Read the TV (logs mode) or wait for Arch SSH. `install-status.txt` is also served on `:8765` when netdebug is enabled.

---

## NEVER-AGAIN

| Do not | Why |
|--------|-----|
| Pack only `overlays/bin` while SoT is in `scripts/` | Stale helpers in the live initramfs |
| Foreground `start-logs` in P2 `apply` | Stalls UFS; HDMI can stay dark |
| Unbind vtcon / bind dummy in logs mode | Black HDMI, SSH may still work later |
| Raise printk 8 after logger takeover | Raw uptime stamps; format cliff |
| Second `start-logs` after `switch_root` | Black HDMI, looks frozen on PnP |
| Ship without busybox `sleep` | Splash/watchdog spin, HDMI no-signal |
| Write `/ps4hdd` stamps in P2 before UFS | Hang / no-signal (2026-12-19) |
| Treat initramfs as the Linux install | Root is `Arch.img`; initramfs is RAM-only |

Gates: `bash scripts/check-logger-only.sh`, `bash scripts/check-boot-order.sh`, `bash scripts/check-boot-display-two-products.sh`, `InstallHddScriptGuard`.

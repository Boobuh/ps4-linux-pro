# PS4 Boot logs (HDMI console) — how it works

**Proven 2026-12-17** by comparing our initramfs to **stock Nazky** (`initramfs.nazky.cpio.gz`).  
**HDMI logs on TV 2026-12-19 ~05:33 UTC+2:** user photo during internal install — readable console, `>>>` steps, `mkfs.ext2` heartbeat. Initramfs file: [`PS4-INITRAMFS.md`](PS4-INITRAMFS.md).

Authority for mode selection: `BootDisplayMode.cpp` + `ps4-boot-display.sh`.  
Never-again table: `docs/PS4-AGENT-NEVER-BREAK.md`. Live scoreboard: `docs/PS4-BOOT-STATE.md`.

---

## Two products (do not mix)

| Mode | Cmdline | HDMI |
|------|---------|------|
| **Boot logs** | `ps4_bootdisp=logs` (+ `loglevel=6`, `fbcon=scrollback:1024k`) | Kernel + init text on TV |
| **Boot animation** | `ps4_bootdisp=anim` (+ `quiet`, `fbcon=defer`, `loglevel=0`) | Splash owns HDMI |

Launcher **Boot logs / Boot animation** menu writes both `bootargs.txt` and `ps4-boot-display.txt`.  
FTP sync **must not** stomp logs mode with anim’s `quiet`/`fbcon=defer` (`canonicalLogs` ≡ `BootDisplayMode.cpp`).

---

## Unified HDMI logs — how we got there (2026-12-18)

**Goal:** one style on the TV from first paint through init → grow → switch_root → Arch:  
`[YYYY-MM-DD HH:MM:SS] >>> message` (Nazky colors) + the **same** events in `/ps4hdd/system/boot/ps4-boot.log`.

### Issues we hit

| Symptom | Root cause |
|---------|------------|
| Raw `[  11.609590]` + half-screen wraps | Live **printk 8** owned HDMI; fbcon ~80-col / fat font |
| Formatted lines only **mid-boot** | `start-logs` waited for post-UFS `apply-logs` |
| Bare `ps4-linux:` / no stamps | `ps4_blog` raw `printf` to `/dev/console` |
| Mixed styles / seconds not datetime | Kernel uptime stamps; Orbis clock only after UFS |
| Format **dies after `Unmounting /proc…`** | (1) handoff re-raised **printk 8**; (2) Nazky `einfo` only grepped **`/proc/cmdline`** — after `eumount /proc` that check fails; (3) `switch_root` drops initramfs `/bin` + `/run`, Arch/systemd paints raw |

### How we achieve unified output (LOGGER-ONLY)

**Hard rule:** in Boot logs mode, HDMI text comes **only** from `ps4-boot-log.sh` / `ps4_blog_emit`. No raw printk, no bare `>>>`, no systemd status lines, no `printf` to `/dev/console`.

1. **Quiet raw kernel** (`printk 1 4 1 7`) once logs product is active — ring buffer still fills for replay.
2. **`start-logs-bg` at post-emount hush** — await fbcon in parallel with EAP unlock; stamp `/run/ps4-logger-only`.
3. **Clear → `Welcome To Linux!` → dmesg replay** (uptime stripped); wall clock from `ps4_orbis_utc=` / Orbis utc file.
4. **Single emitter:** init `ps4_blog`, Nazky `einfo`, grow/e2fsck → `ps4-boot-log.sh` only (file fallback to `/init.log` if missing — **never** HDMI).
5. **Geom:** ~240×67 + `fbcon=font:VGA8x16`.
6. **Survive `/proc` umount + switch_root:** `/run/ps4-cmdline`, mirror logger into Arch, early quiet unit, `systemd.show_status=false systemd.log_target=journal udev.log_level=err`, Manager drop-in `ShowStatus=no`.
7. **Never second Welcome/clear after switch_root** (`continue-logs` if `/run/ps4-dmesg-replayed` or `ps4-logger-only`) — re-replay caused black HDMI + apparent freeze on `pnp: PnP ACPI: disabled` (2026-12-18).
8. **`/data` and `/user` bootargs must match** — Orbis prefers `/data/linux/boot/bootargs.txt`. Stale `/data` without `systemd.show_status=false` → raw “configuration file” / multi-user target lines on HDMI (not in SoT — PID1 console bypass). Sync always dual-writes; diverge is a NEVER-AGAIN.
9. **Desktop cover:** X steals vt1 → splash bg **immediately** (before wallpaper helpers); logger continues until then.

Contract: `bash scripts/check-logger-only.sh`.

### SoT file coverage (2026-12-18 Boot F)

**HDMI cliff (raw systemd / audit after switch_root):** units 644 + logger continue. **`audit: type=1130/1131/1138`** still painted raw while `loglevel=6` before Arch hush — **fix:** cmdline `audit=0`, `auditctl -e 0` in hush/quiet_raw, dmesg-replay drops `audit:*`, heal stamps bootargs + `kernel.printk`.

**Unstamped lines in SoT (~30% of last-boot file)** were helper stdout, not PID1 cliff:

| Gap | Source | Fix |
|-----|--------|-----|
| `OK`/`BAD`/`HEAL` + `key=value` spam | `ps4-jwmrc-failsafe.sh` `log()` / `write_status` → often `>>ps4-boot.log` | **DEPLOYED** — `_blog` → `ps4_boot_log jwmrc`; status = one stamped summary |
| `=== desktop-launch … ===` | `ps4-desktop-launch.sh` bare echo | **DEPLOYED** — `step "=== begin …"` |
| `=== ps4-e2fsck` / `img=` / `e2fsck_rc=` | `ps4-e2fsck-arch.sh` bare `echo >>LOG` | **In tree** — `grow_log` (needs initramfs/PKG pack for next Boot) |
| `heal: …` / `[heal] ===` | `init-auto-install.snippet` heal block | **In tree** — `_he` stamped (needs initramfs/PKG pack) |

**Target:** 100% of SoT lines match `[date] [tag] …` (or `[T+Ns]` console twin). Re-measure after next Boot with packed initramfs.

### First paint

Baikal still needs **amdgpu → fbcon** (~10–12s) before pixels exist. We cannot invent earlier text; we **buffer + replay from t≈0** so the top of the screen is Welcome, then early kernel lines (datetime stamps), not live `[11.x]`.

## How HDMI + logger should initialize (logs product)

This is the working path. Graphify memory: `graphify-out/memory/hdmi-logger-initramfs-2026-12-19.md`.

```
bootargs ps4_bootdisp=logs  (no quiet / fbcon=defer)
    → P1 hush logs: printk 1 4 1 7, vtcon stays bound
    → P2 apply-logs: /run/ps4-console-live, unblank fb0, real fbcon
    → start-logs-bg  (do not join during cryptsetup)
         await fbcon+fb0
         geom 240×67
         clear
         Welcome To Linux!
         dmesg replay (strip [uptime])
         stamp /run/ps4-logger-only
    → later lines: ps4_blog_emit only  → HDMI >>>  +  ps4-boot.log
    → switch_root: continue-logs only
```

**HDMI line shape:** `[stamp] >>> message`  
- Wall clock when Orbis UTC is applied.  
- Else `T+<uptime>` (2026-12-19 TV: `[8:05+0008]` while `install-HDD: clock not set`).

**2026-12-19 TV output (user photo):** internal-install banner, `install-HDD` resume unfinished `Arch.img` **171798691840** B (160 GiB), Step 1/3 skip allocate, Step 2/3 `mkfs.ext2 in progress`. That is logger HDMI, not a black screen.

Do **not** call this path in animation mode. Initramfs packing of these helpers: [`PS4-INITRAMFS.md`](PS4-INITRAMFS.md).

---

## What we do now (logs mode)

### Policy (unified logger owns HDMI)

| Knob | Value | Where |
|------|--------|--------|
| Console printk | **Quiet raw** (`1 4 1 7`) | hush / apply-logs / handoff / desktop-pre — **never** re-raise 8 |
| First line | **`Welcome To Linux!`** | `ps4_blog_welcome` after clear |
| einfo / ewarn / eerror | Unified emit | `functions.sh` → `ps4-boot-log.sh` (checks `/run/ps4-console-live` too) |
| vtcon | Bind real **frame buffer**; never dummy | `ps4-hush-console.sh` |
| stty geom | ~**240×67** @ 1080p (`fbcon=font:VGA8x16`) | `ps4-boot-log.sh geom` |
| Line format | **`[YYYY-MM-DD HH:MM:SS] >>> message`** | `ps4_blog_emit` |
| Extra | Full-width wrap; dmesg replay strips `[uptime]` | `ps4_blog_wrap` / `replay_dmesg` |
| Line stamp | Orbis wall clock (`ps4_orbis_utc=` + utc file) | `ps4_blog_stamp` |
| After switch_root | hush @ sysinit + mirrored logger + `systemd.show_status=false` | heal units / bootargs |

### Anim mode (unchanged)

`printk 0`, vtcon unbound, splash owns HDMI. Never call logs helpers from anim.

---

## NEVER-AGAIN (logs)

| Don’t | Why |
|-------|-----|
| Sync `start-logs` at post-emount / `apply_logs` | Stalls UFS unlock — use **`start-logs-bg`** only. P2 `apply` is foreground; a join froze Boot with no HDMI and no SoT line (2026-12-19). |
| Re-raise **`printk 8`** after takeover | Raw `[uptime]` + format cliff (esp. after `Unmounting /proc`) |
| `einfo` that only greps **`/proc/cmdline`** | Broken after `eumount /proc` — use `/run/ps4-console-live` + `/run/ps4-cmdline` |
| Leave hush on **multi-user** only | Arch paints raw before hush — want **sysinit** + mirror logger into `/newroot` |
| Splash still paints in logs until P5 | `unbind`+`printk 0` re-mutes; forbid on `ps4_bootdisp=logs` immediately |
| `resolve_mode` anim-after-logs | Wrong product → apply-anim in Boot logs |
| xorg-log-prep / desktop-pre raising printk in logs | Drops unified style — keep quiet raw |
| Editing `scripts/` while packing only `overlays/bin/` | Stale stub e2fsck (3330b, no grow) stayed in initramfs — sync now prefers scripts SoT |
| Init snippet HUSH heredoc (`printk→logs`, `printk 6`) | Overwrote Arch hush every Boot logs heal — now `cp` SoT `/bin/ps4-hush-console.sh` |
| FTP `canonicalLogs` with `quiet` / `fbcon=defer` | Same cutoff; must match launcher |
| Unconditional `einfo` → `/init.log` only in logs mode | Nazky painted `>>>` on HDMI |
| Unbind all vtcon / bind **dummy** in logs mode | Black HDMI while SSH alive |
| Leave console at stty **80×25** | Mid-word wrap mess |
| Alias hush argv `printk` → logs | Rebound vtcon mid-animation |
| Treat sized **fb0 alone** as video-ready | Replay stamps before paint → top line ≈ `[11.x]` with free space above |
| Skip **`Welcome To Linux!`** as first HDMI/SoT line after clear | Top of screen must always be Welcome, then dmesg / boot steps |
| Re-raise **`printk 8`** at handoff / eumount / desktop-pre | Format drops after `Unmounting /proc…` — raw kernel + unstamped lines |
| Fake / rewrite dmesg timestamps to “1s” | Wall-clock until paint stays ~11s; keep real `[0.x]`… after clear+replay |
| `apply >/dev/null` in logs mode | Hides failures; prefer sink only for anim |

---

## Unified durable boot log (one SoT)

Cross-language API (C / Swift / shell): **`docs/PS4-UNIFIED-LOG.md`** (`Ps4Log` — not C#).

**Canonical file (only real body):** `/ps4hdd/system/boot/ps4-boot.log` (mode **0666**)  
**Aliases (symlinks → same inode, never a second copy):**  
`/ps4hdd/data/linux/boot/ps4-boot.log`, `/data/linux/boot/ps4-boot.log`, plus legacy names (`ps4-splash.log`, `ps4-e2fsck.log`, …).

**No duplicate logging.** Writers append **once** via `ps4_boot_log`. HDMI Boot logs (`ps4-boot-log.sh` `>>>` / status strip) paint the **same** events that land in that SoT — never a parallel log body on Arch `/data` (loop root ≠ UFS).

All boot stages append to that one file (line format `[YYYY-MM-DD HH:MM:SS] [stage] message`):

| Stage | Writers |
|-------|---------|
| `orbis` | `BootTrace.c` (truncate on RUN START, then append until kexec) |
| `init` / `console` | init snippet, `ps4-boot-log.sh` HDMI/Nazky lines |
| `splash` | `ps4-init-splash.sh` |
| `grow` | `ps4-e2fsck-arch.sh` |
| `watchdog` | `ps4-boot-watchdog.sh`, `ps4-boot-watchdog-arch.sh` |
| `fail` | failsafe, orbis-reboot, WD timeout |
| `desktop` / `timeline` | `ps4-boot-opt.sh`, desktop-pre/launch/ensure |

Helper API: `ps4_boot_log` / `ps4_boot_log_aliases` / `ps4_boot_log_begin_linux` in `ps4-boot-paths.sh`.

## Unified boot handler (SoT + error wrapper)

`scripts/linux-postinstall/ps4-boot-handler.sh` is the **error/health wrapper** for initramfs and Arch boot helpers. Durable lines still go through LOGGER-ONLY (`ps4_boot_log` / `ps4-boot-log.sh`). Call:

| API | Effect |
|-----|--------|
| `ps4_boot_ok` / `ps4_boot_warn` | SoT + HDMI via logger |
| `ps4_boot_fail CODE MSG` | classify type/severity/action, stamp reason, SoT `CATCH[CODE]` |
| `ps4_boot_catch CODE MSG [IMG]` | catch immediately → heal or skip → continue boot |
| `ps4_boot_heal` | restore helpers, e2fsck, remount, extract, installer (zeros only), sibling |
| `ps4_boot_root_state IMG` | `missing\|unreadable\|ext\|none` |
| `ps4_boot_archive_ready PATH` | archive present and >8 MiB |

Init sources the handler after slot helpers. **STOP is not a boot outcome.** Confirmed zeros (`none`) resume `install-HDD.sh` (keep the file; mkfs only when the superblock is confirmed empty). Unreadable probes retry / e2fsck — never mkfs. If the root is already mounted and populated, boot continues.  
Legacy filenames (`ps4-boot-console.log`, `ps4-e2fsck.log`, `ps4-splash.log`, `ps4-desktop-start.log`, `ps4-boot-fail.log`, `ps4-boot-watchdog.log`, `ps4-boot-timeline.log`, `ps4-linux-app.log`, …) are **symlinks** to the SoT (merged once if a leftover separate file exists).

Contract: `bash scripts/check-boot-log-sot.sh`. Never truncate the SoT mid-boot except Orbis `RUN START`.

**Permissions:** every `ps4_boot_log` / `ps4_boot_log_ensure` forces the file to **0666** (`a+rw`) and boot dirs to **0777**. Boot writers must not create side logs under `/tmp` or separate names under `/ps4hdd/system/boot/` — legacy names are symlinks only. Pre-UFS may use `/run/*.log` only until mounts exist; `ps4_boot_log_begin_linux` flushes those into the SoT.

---

## Files

| Path | Role |
|------|------|
| `ps4-linux-launcher-app/.../BootDisplayMode.cpp` | Logs vs anim bootargs |
| `ps4-linux-launcher-app/.../BootTrace.c` | Orbis bootTrace → SoT |
| `scripts/linux-postinstall/ps4-boot-paths.sh` | SoT paths + `ps4_boot_log*` |
| `scripts/linux-postinstall/ps4-boot-handler.sh` | Unified error/health wrapper (FAILED + fail-reason + STOPPED) |
| `scripts/linux-postinstall/ps4-hush-console.sh` | Mode-aware console (logs → quiet raw `1 4 1 7`; logger owns HDMI) |
| `docs/PS4-INITRAMFS.md` | What `initramfs.cpio.gz` is, how it is packed, HDMI/logger inside it |
| `scripts/linux-postinstall/ps4-boot-log.sh` | Geom, colors, await, dmesg replay → SoT |
| `scripts/linux-postinstall/ps4-boot-display.sh` | resolve / apply / handoff |
| `tools/ps4-linux-sync.swift` | Packs overlays; mode-aware Nazky printk line; einfo inject |
| `downloads/ps4-linux-baikal/overlays/bin/` | Initramfs copies of the above |
| `downloads/ps4-linux-baikal/initramfs.nazky.cpio.gz` | Stock reference (3.9M, no hush/splash) |

---

## Arch.img size SoT (100 → 150G) on UFS

**One control file:** `ps4-arch-size-gb` (plain GB integer, e.g. `150`)

| Path | Role |
|------|------|
| `/ps4hdd/system/boot/ps4-arch-size-gb` | Canonical (initramfs + Arch) |
| `/data/linux/boot/ps4-arch-size-gb` | GoldHEN / Orbis mirror |
| `ps4-install-gb.txt` | Same value (Orbis WriteBootFiles) — accepted as fallback |
| `ps4-arch-grow-gb` | Legacy pending flag — cleared only after **verified** grow |

Handled by `ps4-e2fsck-arch.sh` **before** mounting the image. Size SoT is **never** deleted on success — grow re-checks every Boot until `stat(Arch.img) >= target`.

| Method | On PS4 UFS |
|--------|------------|
| `dd count=0 seek=` / `sparse-extend` | **NO-OP** — file stays 100G; `resize2fs` says “already 26214400 blocks” |
| `truncate -s Ng` | Works (when binary present; often **missing** in initramfs) |
| `dd bs=1 count=1 seek=$((bytes-1))` | Works — forces EOF |

**NEVER-AGAIN (2026-12-18):** live initramfs `/init` called only `/bin/ps4-e2fsck-arch.sh` (3330-byte `sparse-extend` stub) and ignored the good HDD script → five Boots, still 100G. Pack must prefer `/ps4hdd/system/boot/ps4-e2fsck-arch.sh` and ship UFS-safe grow + musl `resize2fs`.

**NEVER-AGAIN (2026-12-18, status confusion):** “this Boot skipped grow” (empty size SoT at init) is **not** “still 100G / grow failed.” After online grow or a later Boot, check:

| Source of truth | Path / command |
|-----------------|----------------|
| **Grow verdict stamp** | `/ps4hdd/system/boot/ps4-arch-grow-status` → `STATE=` + `VERDICT:` |
| Boot log (grep this) | `grep 'VERDICT:' /ps4hdd/system/boot/ps4-boot.log \| tail -1` |
| Live sizes | `stat` Arch.img + `df -h /` |
| Disk space UI | shows Grow status / Verdict (not only “Pending stamp”) |

Do **not** treat older `cur_mb=102400` log lines as current state. Missing SoT with img &lt; 150G now defaults target **150** (logged) instead of a silent skip.

---

## Quick verify (after Boot logs boot)

On Arch (or from initramfs log):

```bash
grep -o 'ps4_bootdisp=[^ ]*' /proc/cmdline
# expect: ps4_bootdisp=logs

# ONE SoT — aliases must share the inode (never a second body on /data)
ls -li /ps4hdd/system/boot/ps4-boot.log /data/linux/boot/ps4-boot.log
[ /data/linux/boot/ps4-boot.log -ef /ps4hdd/system/boot/ps4-boot.log ] && echo SAME_INODE

# Console should be loud (first field often 8 or high)
cat /proc/sys/kernel/printk

# Helpers present in running initramfs era:
[ -x /ps4hdd/system/boot/ps4-hush-console.sh ] && grep -n 'printk "8"' /ps4hdd/system/boot/ps4-hush-console.sh
```

On TV you want: early **`>>>`** / kernel lines as soon as the picture appears, not a long black stretch then a sudden dump starting at ~11.6s with no prior context. Those `>>>` lines are the HDMI view of the same SoT appends (`ps4-boot-log.sh` → `ps4_boot_log`).

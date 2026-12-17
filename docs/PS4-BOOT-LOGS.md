# PS4 Boot logs (HDMI console) — how it works

**Proven 2026-12-17** by comparing our initramfs to **stock Nazky** (`initramfs.nazky.cpio.gz`).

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

## Why Nazky showed logs “from the start”

Stock Nazky `init` (internet / `initramfs.nazky.cpio.gz`) does **not** hush the console:

1. Comment: **keep console visible**
2. One `clear`, then colored **`einfo` / `ewarn` / `eerror`** (`>>>` cyan / yellow / red)
3. **`echo 8 > /proc/sys/kernel/printk`** — maximum console verbosity

It does **not** run `ps4-hush-console`, does **not** unbind vtcon, and does **not** force `printk 0` after enabling the console.

Baikal Pro still needs **amdgpu → fbcon** before *pixels* exist (~10–12s wall-clock). That delay is **real hardware** — we cannot paint HDMI text at 1s. Nazky’s trick is: **never mute** while waiting — as soon as fbcon binds, the loud console is already configured, and userspace `>>>` lines keep painting.

**Timestamps vs wall-clock:** when text first appears, the **top of the screen** must show buffered dmesg from **t≈0 / ~1s** (real kernel time), not live printk starting at `[11.x]`. Empty space above a first line of `[11.x]` means replay never painted (or painted before fbcon). Fix: require **bound** fbcon → **clear screen** → **replay from t=0**.

Our older bug was the opposite of Nazky: we enabled logs, then stomped **`printk 0`**, so the TV stayed quiet until something late raised loglevel again (~11.6s “first visible line”).

---

## What we do now (logs mode)

### Policy (match Nazky)

| Knob | Value | Where |
|------|--------|--------|
| Console printk | **`8`** (Nazky) | `ps4-hush-console.sh logs`, mode-aware Nazky “Disable kernel messages” line in packed `init` |
| einfo / ewarn / eerror | Nazky **`>>>`** ANSI on HDMI | `functions.sh` inject in `ps4-linux-sync.swift` (anim = file-only) |
| vtcon | Bind real **frame buffer**; never dummy | `ps4-hush-console.sh` |
| stty geom | ~**240×67** @ 1080p (8×16 cell) | `ps4-boot-log.sh geom` |
| Line format | **Nazky `>>>` only** (exact `functions.sh` ANSI): cyan info/ok, yellow warn, red err. **Never** `[OK]` / `[!!]` / `[ERR]` or bare `ps4-linux:` on HDMI. | `ps4-boot-log.sh` + grow/unlock |
| Extra | Word-wrap; optional dmesg replay after fb ready (each line still `>>>`) | `ps4-boot-log.sh` |
| Line stamp | **`[YYYY-MM-DD HH:MM:SS]`** on every userspace log line — no “still running (Ns)” heartbeats; duration = stamp delta | `ps4_blog_stamp` / grow |

### Explicit wait (optional, does **not** mute)

`ps4-boot-log.sh start-logs` → `await-video` (poll fb0 / fbcon, heartbeat every 5s) → loud printk → buffered **dmesg replay from t=0** → live printk continues.

Mute-during-wait was tried and **rejected**: it fought Nazky’s “keep console visible” and recreated the 11.6s cutoff.

### Anim mode (unchanged)

`printk 0`, vtcon unbound, splash owns HDMI. Never call logs helpers from anim.

---

## NEVER-AGAIN (logs)

| Don’t | Why |
|-------|-----|
| `printf '0' >/proc/sys/kernel/printk` after enabling logs | HDMI text only after ~11s; Nazky used **8** |
| Unconditional post-`emount /proc /sys` `printk 0` (even in logs) | Same ~11s cutoff — must be mode-aware (`8` if `ps4_bootdisp=logs`) |
| Sync rewriting Nazky `echo 8 > printk` → always `printf 0` | First HDMI line = late probe (`snd_hda_intel` can't find irq); keep mode-aware 8/0 |
| Calling full `hush logs` / `start-logs` at post-emount | Awaits fbcon up to 45s and stalls init before UFS — printk 8 only there; replay later |
| Splash still paints in logs until P5 | `unbind`+`printk 0` re-mutes; forbid on `ps4_bootdisp=logs` immediately |
| `resolve_mode` anim-after-logs | Wrong product → apply-anim in Boot logs |
| xorg-log-prep / desktop-pre `printk 6` in logs | Demotes Nazky 8; keep `8` |
| Editing `scripts/` while packing only `overlays/bin/` | Stale stub e2fsck (3330b, no grow) stayed in initramfs — sync now prefers scripts SoT |
| Init snippet HUSH heredoc (`printk→logs`, `printk 6`) | Overwrote Arch hush every Boot logs heal — now `cp` SoT `/bin/ps4-hush-console.sh` |
| FTP `canonicalLogs` with `quiet` / `fbcon=defer` | Same cutoff; must match launcher |
| Unconditional `einfo` → `/init.log` only in logs mode | Nazky painted `>>>` on HDMI |
| Unbind all vtcon / bind **dummy** in logs mode | Black HDMI while SSH alive |
| Leave console at stty **80×25** | Mid-word wrap mess |
| Alias hush argv `printk` → logs | Rebound vtcon mid-animation |
| Treat sized **fb0 alone** as video-ready | Replay stamps before paint → top line ≈ `[11.x]` with free space above |
| Fake / rewrite dmesg timestamps to “1s” | Wall-clock until paint stays ~11s; keep real `[0.x]`… after clear+replay |
| `apply >/dev/null` in logs mode | Hides failures; prefer sink only for anim |

---

## Files

| Path | Role |
|------|------|
| `ps4-linux-launcher-app/.../BootDisplayMode.cpp` | Logs vs anim bootargs |
| `scripts/linux-postinstall/ps4-hush-console.sh` | Mode-aware console (logs → printk 8) |
| `scripts/linux-postinstall/ps4-boot-log.sh` | Geom, colors, await, dmesg replay |
| `scripts/linux-postinstall/ps4-boot-display.sh` | resolve / apply / handoff |
| `tools/ps4-linux-sync.swift` | Packs overlays; mode-aware Nazky printk line; einfo inject |
| `downloads/ps4-linux-baikal/overlays/bin/` | Initramfs copies of the above |
| `downloads/ps4-linux-baikal/initramfs.nazky.cpio.gz` | Stock reference (3.9M, no hush/splash) |

---

## Arch.img grow (100 → 150G) on UFS

Stamp: `/ps4hdd/system/boot/ps4-arch-grow-gb` (e.g. `150`). Handled by `ps4-e2fsck-arch.sh` **before** mounting the image.

| Method | On PS4 UFS |
|--------|------------|
| `dd count=0 seek=` | **NO-OP** — file stays 100G; `resize2fs` says “already 26214400 blocks” |
| `truncate -s Ng` | Works (when binary present) |
| `dd bs=1 count=1 seek=$((bytes-1))` | Works — forces EOF |

Grow only clears the stamp after **verified** file size ≥ target and resize2fs actually grew the FS. Otherwise stamp is **kept** for the next Boot.

---

## Quick verify (after Boot logs boot)

On Arch (or from initramfs log):

```bash
grep -o 'ps4_bootdisp=[^ ]*' /proc/cmdline
# expect: ps4_bootdisp=logs

# Console should be loud (first field often 8 or high)
cat /proc/sys/kernel/printk

# Helpers present in running initramfs era:
[ -x /ps4hdd/system/boot/ps4-hush-console.sh ] && grep -n 'printk "8"' /ps4hdd/system/boot/ps4-hush-console.sh
```

On TV you want: early **`>>>`** / kernel lines as soon as the picture appears, not a long black stretch then a sudden dump starting at ~11.6s with no prior context.

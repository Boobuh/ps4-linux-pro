# Boot animation + init — snapshot (2026-12-19)

Baikal Pro, **`ps4_bootdisp=anim`**, PKG **`PS4-Linux-v0.7.216-b279-APP02210`**, sync from Mac via GoldHEN FTP **`10.0.1.7:2121`**.

This is the honest state after your **2026-12-19** sessions: anim mostly good on HDMI, but **full Linux boot to desktop is not proven stable** yet.

Canonical living lists: [`PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md). Agent connectivity: [`.cursor/rules/ps4-agent-connectivity.mdc`](../.cursor/rules/ps4-agent-connectivity.mdc).  
Later same-day FTP result (Orbis, zeros `Arch.img`, rev 14 uploaded / rev 15 repo-only): [`PS4-SESSION-STATUS-2026-12-19.md`](PS4-SESSION-STATUS-2026-12-19.md).

---

## What clearly **works** (hardware / user-confirmed this arc)

| Item | How you know |
|------|----------------|
| **Boot animation on HDMI** | You reported anim **works almost perfect and consistent most of the time** after recent sync (spinner + blue status band). |
| **Payload → Linux kexec** | GoldHEN Payload Guest / `linux-1024mb.bin` + `/data/linux/boot/` slots; you reach init (`Welcome To Linux!` in SoT). |
| **Mac deploy while on Orbis** | FTP up on GoldHEN; `swift tools/ps4-linux-sync.swift sync` mirrors initramfs + boot tree + single PKG. |
| **Orbis return after failure** | Ctrl+Alt+Del from init error screen → back to GoldHEN (expected path for `ps4-init-splash.sh fail`). |
| **Desktop stack (when boot completes)** | Scoreboard: Xorg+jwm, tray shortcuts, Lightshot, Wi‑Fi/LAN SSH, wallpaper/icons — proven on **earlier** good boots (2026-12-16–18), not re-proven after every 2026-12-19 anim attempt. |
| **Repo fixes shipped** | `b203a27` (e2fsck_probe_fs ash order), `cff31c0` (polish vs ensure grace), `a6f73f8` (anim status timer) — on `main` and synced to FTP when sync completed. |

---

## What clearly **does not work** (or not yet proven)

| Item | What happens | Evidence |
|------|----------------|----------|
| **Mount `Arch.img` every boot** | Init **stops** with red error banner: *PS4 Linux boot — STOPPED* → **Ctrl+Alt+Del** to Orbis. | 2026-12-19 ~01:17 UTC: Welcome then `mount loop0` **I/O error**. FTP: `/user/home/Arch.img` is **100 GiB zeros**. Cause: 00:43 **Boot** (`intent=boot`) entered rev 10 installer, wiped the previous image, allocated **100G** (not the **160G** partition) and never reached mkfs. Fix: boot never wipes; size SoT MAX 160; resume unfinished at 160; rev 13 refuses mkfs on a confirmed ext root or an unreadable probe. **Await next Boot proof.** |
| **Reliable boot all the way to desktop** | Not claimed for 2026-12-19 night; post-launch **ensure/watchdog dogpile** still in log from ~01:21 boot. | SoT: `xset fail`, `ensure already in progress`, X relaunch loops — polish grace fix **deployed but not TV/SSH proven** after mount works. |
| **FTP during Arch boot / desktop** | FTP **down** — normal, not a boot failure. | Policy 2026-12-19; do not poll FTP as “health” mid-Boot. |
| **SSH on Orbis** | No Linux sshd on GoldHEN. | Use FTP on Orbis only. |
| **FTP write to some `/user/system/boot/*` files** | Intermittent **550** (e.g. `ps4-boot-health`). | `verify-slots` may warn; `/data/linux/boot/` is the primary deploy path. |
| **Anim status line (before `a6f73f8`)** | Counter could sit **10s+** on same second; phase text could **vanish** during slow strip rebuild. | Fixed in repo; needs **one clean boot** on TV to confirm. |
| **`e2fsck_probe_fs` on old initramfs** | Grow path crashed with `e2fsck_probe_fs: not found` (busybox ash). | Log lines before mount I/O; fixed in packed `/bin` (`b203a27`). |

**Still open product goals (not “broken boot”, just not done):** CEC Bravia TX kick, DualShock BT mic, Forever/WoW GPU hang class, sick `Arch.img` long-term health after heavy I/O.

---

## How it **exactly works** (animation boot path)

### Two HDMI products (never mix)

| Mode | Cmdline | HDMI |
|------|---------|------|
| **Animation** | `ps4_bootdisp=anim` | Spinner **fbraw** frames + **one status line** under spinner. **No** `>>>` Nazky console on HDMI during init. |
| **Logs** | `ps4_bootdisp=logs` | Full-width console, `>>> ` lines, wall-clock stamps — see [`PS4-BOOT-LOGS.md`](PS4-BOOT-LOGS.md). |

Resolver: `ps4-boot-display.sh` + launcher `BuildBootargs`. Mac sync must not stomp anim with logs quiet tokens.

### Initramfs timeline (anim)

```text
kexec → init (busybox ash)
  → ps4_blog_welcome  → SoT "[init] Welcome To Linux!"
                      → /run/ps4-boot-status (phase text for strip)
                      → /run/ps4-splash-t0 once (boot counter anchor; a6f73f8)
  → ps4_boot_display apply anim → ps4-init-splash fill + start animate (bg)
  → UFS /ps4hdd mount, pick Arch.img
  → /bin/ps4-e2fsck-arch.sh  (check/grow on file BEFORE loop mount)
  → mount loop0 → /newroot  — FAIL HERE = STOPPED screen (your recent boots)
  → switch_root → Arch systemd → desktop-prep → X+jwm
```

**STOPPED screen:** `init` calls `ps4-init-splash.sh fail "cannot mount root image — STOPPED"`, sets health FAILED, infinite sleep until **Ctrl+Alt+Del** (Orbis).

### Animation subsystem

| Piece | Role |
|-------|------|
| **`ps4-init-splash.sh animate`** | Loop: paint 12 fbraw frames @ ~1 spin/sec; after each full frame, **`paint_status`** blits status strip. |
| **`/run/ps4-boot-status`** | Short phase string (`Welcome…`, `Checking root image…`, from `e2fsck_splash` / `ps4_status` writers). |
| **`ps4-fbstatus.sh`** | Builds 1920×16 RGBA strip from font glyphs + blue line; appends **`(42.3s)`** from `/proc/uptime` − `ps4-splash-t0`. Worker runs ~1 Hz with `PS4_STATUS_NO_BLIT=1` while animator holds FB. |
| **`ps4-boot-log.sh` in anim** | **`ps4_blog_emit`** writes **SoT only** — does not print `>>>` to console (would steal splash). |
| **Handoff to desktop** | `ps4_splash_handoff_freeze` → stop animator → one static frame + final status → X takes over. |

### Root image check (`ps4-e2fsck-arch.sh`)

1. Re-exec newest script: **initramfs `/bin` wins** over stale FTP/HDD copy.
2. **`e2fsck_decide`:** skip / journal / full from superblock + **previous** boot health + optional **`ps4-arch-e2fsck-force`**.
3. Optional **grow** if size SoT says image &lt; target (long HDMI progress; arms 1200s watchdog).
4. Then init tries **`mount -o loop`** — if ext2 inside image is corrupt or block device I/O sick → **I/O error** → STOPPED.

**Armed on FTP (2026-12-19):** empty **`ps4-arch-e2fsck-force`** on `/data/linux/boot/` and `/user/system/boot/` so next boot prefers **full repair** before mount.

### Post-desktop (when mount succeeds)

| Piece | Role |
|-------|------|
| **`ps4-desktop-pre.sh`** | Early X+jwm; async **`ps4-desktop-polish.sh`**. |
| **`ps4_desktop_polish_active`** | While polish runs: **`desktop-ensure`** and **`x-input-watchdog`** defer X kill/probes (avoids 01:21 freeze). |
| **`desktop-ensure.timer`** | Starts **after** polish finishes, not at prep exit. |
| **Success** | `desktop-launch SUCCESS` + watchdog cancel + `ps4-boot-health=SUCCESS` on durable paths. |

### Agent rules (Mac)

| Path | When |
|------|------|
| **FTP `10.0.1.7:2121`** | Orbis / GoldHEN — sync, read `ps4-boot.log`, health stamps. |
| **SSH `psxita@10.0.1.11` / `.7`** | Arch after NetworkManager — diagnose desktop; **one** light probe unless you allow live heal. |
| **No agent reboot** to Orbis unless you explicitly allow that message. |

---

## What to do next (order)

1. **Boot Linux** on GoldHEN (fresh sync + force marker + fixed initramfs).
2. On HDMI: anim + status line with **ticking `(Ns)`**; expect possible **long e2fsck** pass.
3. **Pass:** reach desktop; optional SSH + Lightshot.
4. **Fail again on mount I/O:** pull FTP log tail; we escalate **offline/fs repair** or LKG rootfs — do not stack live SSH heals.

---

*Last updated: 2026-12-19 (session notes + FTP `ps4-boot.log` tail).*
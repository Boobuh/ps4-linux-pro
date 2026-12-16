# PS4 Pro (Baikal) “no signal” postmortem — 2026-12-15

## What the logs proved

| Source | Finding |
|--------|---------|
| `/user/system/boot/ps4-initramfs-console.log` | Initramfs **succeeded**: UFS → e2fsck → Arch mount → heal → `switch_root`. Not stuck on cryptsetup. |
| `ps4-startx.log` | `openvt: Unable to open file: /dev/tty1: No such file or directory` |
| `ps4-desktop-start.log` | Wait loop corrupted: `wait ]s`, `[: persist_logs: integer expression expected` — bash `$_` special var clobbered loop counter; Xorg/jwm never came up |
| `bootargs.txt` | Contained **`acpi=off pci=noacpi`** (our mutex “fix”) |
| Dual health | `/data` = SUCCESS (Mac sync), `/user` = BOOTING (desktop never marked success) |

## Causal chain (Pro / Baikal / Gladius)

1. Orbis → kexec → feeRnt **5.4.247-neocine** (Pro GPU “Gladius” path).
2. HDMI is driven by **amdgpu + MN864729 bridge**; Baikal ACPI SCI/IRQ9 is **known-broken** and prints `ACPI_MTX_Tables` / “can't find IRQ” — **non-fatal** on neocine (historical Pro dmesg: ACPI interpreter fails, amdgpu still takes MSI and lights HDMI-A-1).
3. We forced **`acpi=off`** to silence mutex spam. That is the **wrong lever** on this stack: feeRnt’s own Baikal bootargs keep ACPI up and use `amdgpu.dpm=0`, `drm.edid_firmware=…`, `clocksource=tsc` — **not** `acpi=off`.
4. After `switch_root`, splash/console handoff in **logs** mode leaves HDMI depending on DRM/fbcon staying alive; desktop then tried `openvt -c 1` → **no `/dev/tty1`** → startx never launched → TV **no signal** (blank after last kernel/fb paint).
5. Broken `for _ in …; $_` loop meant even a late recovery path could not correctly wait/mark failure.

## What must never happen again

- **Do not ship `acpi=off` / `pci=noacpi` on neocine Baikal Pro** — mutex lines are noise; blank HDMI is a hard fail.
- **Do not use bash `$_` as a loop variable** in desktop-start.
- **Never call `openvt -c 1` without `/dev/tty1`**; fall back to `runuser`/`sudo -u` startx.
- Launcher `BuildBootargs()` stomps FTP bootargs every Boot — HDMI-safe cmdline must live in the **PKG**.

## Round 2 — order (still no-signal after acpi revert)

**Dual-slot bootargs diverged:** `/data` had logs; `/user` had `fbcon=defer quiet` (anim). LIVE kexec uses `/data`, so cmdline was logs — but Arch heal still ran **unconditional vtcon unbind** in `ps4-hush-console.sh` immediately after `switch_root`. That blanks HDMI while desktop `openvt` failed on missing `/dev/tty1` → permanent no-signal.

**LinuxBootConfig.cpp** also baked `fbcon=defer` into the *shared* base string (even Boot logs). Fixed: defer only on anim branch.

### Required HDMI order (never invert)

**Authority:** `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER` (P0–P7).  
Do not redefine phases in sync/snippet/docs — update that file, then consumers.

Summary (see SoT for MUST / MUST_NOT):

1. P1 `emount /proc /sys` → printk only (logs: 6; anim: 0) — **never** vtcon unbind  
2. P2 `emount /dev` → anim: blue fill; **logs: leave fbcon bound, no splash**  
3. P3–P4 UFS `/ps4hdd` → anim: once+animate; logs: console stays  
4. P5–P6 `switch_root` → Arch: `ps4-ensure-ttys` → mode-aware hush (**logs: re-bind vtcon, unblank fb0**; anim: unbind) → desktop  
5. P7 Desktop: openvt/tty1 or runuser fallback → X; only then release console  

## Boot-speed notes (Pro)

- Silent `sleep 10` before cryptsetup → replaced with ≤20s poll for `/dev/sd*27` (already).
- Skip e2fsck when skip marker present (already).
- Avoid failsafe LKG restore when LIVE is newer Mac build (already).
- Next wins: shorter EAP poll once `sd*27` is hot; don’t run openvt retry storms; keep logs mode from unbinding vtcon early (already).

## Screenshot triage — 2026-12-15 evening (Boot logs)

| Line | Severity | Action |
|------|----------|--------|
| `can't find IRQ for PCI INT` + `ACPI_MTX_Tables` | Noise if `acpi=noirq` on cmdline | P0 canary on HDMI; never `acpi=off` |
| `usbN-port1 over-current` | Phantom Baikal | Ignore |
| `sda` HGST Attached | OK | — |
| `amdgpu … clock recovery failed` | Real | Bake `lib/firmware/edid/1920x1080.bin` into initramfs |
| `ahci 0000:00:14.2 probe -22` | Ghost AHCI | Ignore when `sda` already up |
| Blank after `/ps4hdd OK` | Real UX bug | Console `ps4_blog`; never full hush/`printk=0` after e2fsck in logs |

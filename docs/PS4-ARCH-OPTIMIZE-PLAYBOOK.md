# PS4 Arch optimize playbook (Baikal Pro)

**Purpose:** After the big Arch/game download settles, apply **safe** performance and hygiene wins for Arch on this console — without HDMI blank, USB death, SSH drop, or another swap panic.

**Hardware baseline (this project):** PS4 Pro Baikal · Gladius `1002:9924` · kernel `5.4.247-neocine-1.1-mts` · ~3.9 GiB system RAM · root = `Arch.img` loop on internal HDD · desktop = JWM + RADV.

**Companions (do not duplicate):**

| Doc | Role |
|-----|------|
| [`PS4-ARCH-PERF-SAFE.md`](PS4-ARCH-PERF-SAFE.md) | Live bottlenecks + ranked safe wins (measured 2026-12-17) |
| [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) | WoW Forever potato / DXVK / Config.wtf |
| [`PS4-PSXITARCH-BEST-PRACTICES.md`](PS4-PSXITARCH-BEST-PRACTICES.md) | Install hygiene, harden script, UI policy |
| [`PS4-SWAP-PANIC-2026-12-15.md`](PS4-SWAP-PANIC-2026-12-15.md) | Why huge disk/`dd` swap + oversized zram is banned |
| [`PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md) | Live WORKS / BREAKS scoreboard |
| [`PS4-AGENT-NEVER-BREAK.md`](PS4-AGENT-NEVER-BREAK.md) | Freeze-class bans |

**Rule of thumb:** Prefer **file / next-boot** changes. Community tips that fight our BREAKS table lose.

---

## Community sources (researched 2026-12-18)

| Source | What they push | Our take |
|--------|----------------|----------|
| [dionkill — Post install](https://dionkill.github.io/ps4-linux-tutorial/postinstall.html) | zram-generator (zstd), **no HDD swap**, `mitigations=off`, PS4 Mesa pacman repo, light WMs, VAAPI | **Adopt** zram + light desktop + Mesa-pin mindset. **Cap** zram ≤1536 M (panic history). HDD swap only as ≤2 GiB last resort on `/ps4hdd`, never on loop root. `mitigations=off` = optional next-boot experiment only. |
| [feeRnt/ps4-linux-12xx #9](https://github.com/feeRnt/ps4-linux-12xx/discussions/9) | Our neocine Baikal line; Gladius register fix; zram/zswap; `btver2`/`-O3` builds; **Mesa ≤25.1** on 5.4 (newer libdrm breaks GPU) | Stay on this kernel family until a proven upgrade. Do **not** `-Syu` into Mesa that needs newer libdrm. |
| [rtyker/ps4-linux-baikal](https://github.com/rtyker/ps4-linux-baikal) + [forum](https://ps4linux.com/forums/d/447-ps4-archlinux-baikal) | Kernel 7.0 Neo GPU, patched Mesa, **SPM DDR3 swap via DMA (~20× vs CPU)**, IgnorePkg mesa/vulkan, single-thread ~25–30 FPS combat ceiling | Future kernel track — **not** live on our 5.4 image yet. Copy the **IgnorePkg / sidecar Mesa** idea. Expect CPU, not GPU, to cap Forever. |
| [blue0x1/PS4-Multiboot](https://github.com/blue0x1/PS4-Multiboot) | `amdgpu.gttsize=5120 ttm.pages_limit=1310720` (GPU may use up to 5 GB system RAM as GTT; limit only) | **Candidate** next-boot bootargs add — helps large DXVK titles OOM. Measure MemAvailable before/after. |
| [Ps3itaTeam/ps4linux-video-drivers](https://github.com/Ps3itaTeam/ps4linux-video-drivers) / [dionkill ps4-video repo](https://dionkill.github.io/ps4-video-archlinux/repo/) | Pacman repos for patched Mesa/libdrm/xf86-video-amdgpu | Prefer **known-good PS4 Mesa** over stock Arch Mesa. Never blind `-Syu` over it. |
| [hippie68/psxitarch-how-to](https://github.com/hippie68/psxitarch-how-to/) | Partition alignment; Pulse `fragment-size-msec=10` | Audio latency tweak is safe (file edit). Alignment is install-time only. |
| Generic Arch “optimizers” (PlatinumArch, etc.) | CPUFreq performance, Zen kernel, AMD DPM high, extreme sysctl | **Skip.** Our neocine build has **no cpufreq sysfs** and **no amdgpu DPM sysfs**; Zen kernel is not PS4. |

---

## Reality map (what actually binds)

```
Jaguar IPC ──► combat / cities (~25–30 FPS ceiling even with free GPU)
~4 GiB RAM ──► thrash kills FPS before GPU does (quit BN/Steam first)
Loop0 root ──► EIO / Buffer I/O under heavy writers → keep games on /ps4hdd
Internal HDD ──► swap-on-HDD is slow; zram first; SPM DMA swap = future kernel
Gladius + patched Mesa ──► RADV for games; never llvmpipe on Wow.exe
```

---

## Tiered plan (after download finishes)

### Tier 0 — Do first (zero risk, same session)

1. **Quit Battle.net completely** (setting: exit launcher when game starts). Pause Agent.
2. Quit Steam / browsers / Soft / Docker clients if idle.
3. Confirm GPU path: `vulkaninfo --summary` → Gladius / RADV, **not** llvmpipe.
4. Journal vacuum (frees loop0 write pressure):

```bash
sudo journalctl --vacuum-size=80M
```

5. Pacman cache trim (optional):

```bash
sudo paccache -rk2   # if paccache present
# else: sudo pacman -Sc   # interactive; keep recent
```

6. Read-only health:

```bash
free -h; swapon --show; zramctl
df -h / /ps4hdd /home
ps aux --sort=-%mem | head -20
systemctl is-enabled ps4-hdmi-guard docker smb nmb packagekit 2>/dev/null
```

### Tier 1 — Next boot only (file edits / `disable` without `--now`)

| Change | How | Why |
|--------|-----|-----|
| Mask HDMI guard | `systemctl mask ps4-hdmi-guard` (no unmask of HPD loops) | Stability; HPD spam → no-signal |
| Keep stay-on | `ps4-display-stay-on` enabled | DPMS blank ≠ “perf” |
| Disable idle fat | `systemctl disable docker smb nmb packagekit` **without `--now`** | RAM/CPU for games |
| zram **1024 → 1536 MiB** | Edit `ps4-zram-swap.service` (harden max) | Headroom for Wine; **never** 4 GiB |
| Optional zstd zram | If unit supports; more CPU, better ratio | Test after BN closed |
| Optional GTT raise | Append to **canonical** bootargs (launcher/SoT): `amdgpu.gttsize=5120 ttm.pages_limit=1310720` | Large DXVK titles; limit only |
| Optional CPU mitigations | Append `mitigations=off` to same SoT bootargs | Community FPS bump; jailbroken box already; **revert if odd hangs** |
| Keep `amdgpu.dpm=0` / `tsc=reliable` | Already required on Baikal path | Do not “optimize away” |

**Bootargs discipline:** Edit only through this project’s dual-slot / launcher SoT (`assertBaikalHdmiBootargs`). Never invent a lone `bootargs.txt` that drops `acpi=noirq` or adds `drm.edid_firmware=`.

### Tier 2 — Game stack (WoW Forever)

Follow [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) in order:

1. Memory gate (≥1.5 GiB MemAvailable).
2. D3D11 + DXVK + RADV; dedicated launcher env (no soft-GL bleed from BN).
3. Potato Config.wtf (GI/Secondary Lighting first).
4. 720p / render scale / FPS cap 30.
5. `gamemoderun` only if package already present (no heal-time `-Syu`).

### Tier 3 — Storage / I/O hygiene

| Do | Don’t |
|----|-------|
| Keep Wine prefixes + game data under **`/ps4hdd` or home on HDD** | Let Agent write huge caches onto **loop0 /** |
| `ionice -c3` / `nice` for background downloads | Concurrent multi‑GB copies on `/` while gaming |
| `bfq` / leave `mq-deadline` alone unless measuring | Random scheduler churn mid-session |
| Optional `commit=60` on healthy ext4 **after** fsck | Remount experiments while root is sick |
| Align partitions only at **reinstall** (hippie68) | Re-partition live |

### Tier 4 — Mesa / pacman (careful)

Community practice we **want**:

```ini
# /etc/pacman.conf — illustrative; match whatever PS4 Mesa source you trust
IgnorePkg = mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon libdrm lib32-libdrm
# or pin packages from a PS4 video repo (dionkill / psxita) instead of stock Arch
```

- Prefer **PS4-patched Mesa** (pacman `[ps4]` / `[ps4-video]` / `/opt/mesa-ps4-patched` + `LD_LIBRARY_PATH`) over stock.
- On **5.4.247**, feeRnt: keep Mesa **≤ ~25.1** or GPU accel dies (libdrm mismatch).
- **Never** live `pacman -Syu` “for FPS” over SSH (`ps4-net-failsafe` / never-freeze).
- Landlock: if pacman complains, `DisableSandbox` in pacman.conf (dionkill).

### Tier 5 — Future / kernel-class (document only until proven)

| Idea | Status on **our** box |
|------|------------------------|
| rtyker Linux **7.0** + Neo Mesa | Separate boot slot / image project — not a live tweak |
| **SPM DDR3 swap** via `baikal-dmac` (~20×) | Needs that kernel + service; not on neocine-1.1-mts |
| CPUFreq `performance` / amdgpu DPM `high` | **Sysfs missing** on current kernel — skip |
| Hardware VAAPI encode/decode | Needs newer “Strawberry”/UVD kernels; probe with `vainfo` if available |
| Desktop → sway/labwc/mangoWM | Lighter than GNOME/KDE; we already use **JWM** — keep unless user asks |

---

## Memory policy (hard)

| Cap | Reason |
|-----|--------|
| zram **≤ 1536 MiB** | `harden-psxitarch-stability-ps4.sh`; 4 GiB zram + `dd` → panic 2026-12-15 |
| Prefer zram over HDD swap | Dionkill + our I/O reality |
| Optional ≤**2 GiB** swap **file on `/ps4hdd`**, priority **below** zram | Last resort only; never on Arch.img `/` |
| Ban unthrottled multi‑GB `dd` swap images | Same panic |
| Keep **earlyoom** | Prefer killing BN CEF / Agent / `dd` over kernel death |

Community `zram-size=ram` (whole RAM as zram) is **too aggressive** here — do not copy blindly.

---

## Forbidden “optimizations” (will hurt more than help)

Copied from never-break / BOOT-STATE — if a forum tip conflicts, **we win**:

- HDMI HPD / `force` / `xrandr --off` / continuous `ps4-hdmi-guard`
- USB `authorized` / xHCI unbind
- Kill/restart NetworkManager / `nmcli` disconnect / `ip addr flush` while online
- `acpi=off`, `pci=noacpi`, `drm.edid_firmware=…`, legacy cgroup cmdline
- Live `pacman -Syu` in heal / over fragile SSH
- Huge disk swap on `/` or Arch.img
- Soft-GL on the **game** binary
- Generic PC Arch “extreme” optimizers / Zen kernel swaps

---

## Post-download checklist (printable)

When Battle.net says Forever is ready:

- [ ] Quit BN + pause Agent; confirm MemAvailable
- [ ] `vulkaninfo --summary` = RADV/Gladius
- [ ] Journal vacuum + optional `paccache`
- [ ] `systemctl disable` idle services (no `--now`) if still enabled
- [ ] Confirm zram ≤1536 M and healthy (`zramctl`)
- [ ] Mask `ps4-hdmi-guard` if still enabled
- [ ] Optional next Boot: GTT + `mitigations=off` via SoT bootargs only
- [ ] Seed potato `Config.wtf` **before** first world entry
- [ ] Launch via dedicated RADV/DXVK wrapper (not BN soft-GL env)
- [ ] First session: HUD FPS; if hang on Stormwind, drop `giQuality` further
- [ ] Lightshot / note FPS + settings into `WOW-FOREVER-PS4-OPT.md` when proven

---

## Suggested order of ops (one weekend)

```
1) Hygiene (Tier 0)           ← same day as download ends
2) Service trim + zram 1536  ← next Boot
3) WoW potato + RADV launch  ← first play session
4) Optional GTT / mitigations ← only if still GPU-OOM or CPU-bound
5) Mesa pin audit            ← before any big pacman upgrade
6) Kernel 7.0 / SPM swap     ← separate project, hardware-proven only
```

---

## Cross-check commands (read-only)

```bash
uname -r
free -h; swapon --show; zramctl
cat /sys/module/zswap/parameters/enabled 2>/dev/null || echo 'no zswap'
ls /sys/devices/system/cpu/cpu0/cpufreq 2>/dev/null || echo 'no cpufreq (expected)'
ls /sys/class/drm/card*/device/power_dpm_force_performance_level 2>/dev/null || echo 'no DPM sysfs (expected)'
ls /usr/share/vulkan/icd.d/
vulkaninfo --summary 2>/dev/null | head -40
cat /proc/cmdline
systemctl is-enabled ps4-hdmi-guard ps4-zram-swap earlyoom 2>/dev/null
df -h / /ps4hdd
```

---

## Changelog

| Date | Note |
|------|------|
| 2026-12-18 | Initial playbook from dionkill / feeRnt / rtyker / multiboot / hippie68 + this repo’s panic & freeze history. Prep for post–WoW-Forever-download optimize pass. |
| 2026-12-18 | Parallel track: `-mts-cec` `/dev/cec0` adapter live (Sync TX still open); launcher 0.7.213 catalog-first bzImage size gate. |

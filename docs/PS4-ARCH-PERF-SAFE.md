# PS4 Arch — safe performance improvements (Baikal Pro)

**Date:** 2026-12-17 (hub: 2026-12-18)  
**Scope:** Improve responsiveness / gaming headroom **without** HDMI blank, USB death, or SSH drop.  
**Live snapshot:** `5.4.247-neocine-1.1-mts`, ~3.9 GiB RAM, **zram 1 GiB** (lzo-rle, ~740 MiB used), load ~7–8 under Battle.net download.  
**Hub playbook (community + tiers):** [`PS4-ARCH-OPTIMIZE-PLAYBOOK.md`](PS4-ARCH-OPTIMIZE-PLAYBOOK.md).  
**Companion:** WoW Forever settings → [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md). Freeze bans → [`PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md) BREAKS + `.cursor/rules/ps4-never-freeze-linux.mdc`.

This is an investigation note. Prefer **file / next-boot** changes. Do **not** apply freeze-class ops “to go faster.”

---

## Live bottlenecks (measured)

| Finding | Evidence | Meaning |
|---------|----------|---------|
| **Battle.net dominates CPU+RAM** | Agent ~630 MiB RSS / 30% CPU; CEF gpu+renderers 20–50% CPU each; wineserver ~36% | Download UI is the current perf cliff — not the desktop. Quit BN completely before gaming. |
| **zram nearly full** | `zram0` 1 GiB, ~742 MiB data / ~297 MiB compr | Working as designed; little headroom left under BN. Cap raise to **≤1536 MiB** is already policy-safe. |
| **Swap pressure** | MemAvailable ~0.9 GiB while BN runs; zram used ~740 MiB | Thrash before GPU limits. |
| **No CPUFreq** | `/sys/devices/system/cpu/cpu0/cpufreq` missing | Cannot set `performance` governor on this kernel — skip that lever. |
| **No amdgpu DPM sysfs** | No `power_dpm_force_performance_level` | Cannot force `high` clocks via Arch wiki path on this build — skip. |
| **Background fat** | `docker`, `smb`+`nmb`, `gnome-software`, `packagekit` running | Idle RAM/CPU tax; safe to disable **without `--now`** (next boot) or stop only when user OK. |
| **Journal ~465 MiB** | `journalctl --disk-usage` | Root loop is fragile — vacuum is safer than growing. |
| **THP = always** | `/sys/kernel/mm/transparent_hugepage/enabled` | Usually fine; changing can regress Wine — leave alone unless measuring. |
| **`ps4-hdmi-guard` ENABLED + RUNNING** | `active` since boot; udevadm drm monitor + 0.5 s sleep | **Against policy** (HPD loops → `clock recovery failed` / no-signal). Not a perf win — a **stability** fix to mask. |

I/O: root is `/dev/loop0` on HDD (`mq-deadline`); `/ps4hdd` UFS. Heavy writers on loop0 are worse than on `/ps4hdd`.

---

## Safe wins (ranked)

### A. Free RAM / CPU for games (highest impact, lowest risk)

1. **Before Play:** exit Battle.net completely; pause Agent download; quit Steam / gnome-software / browsers.  
2. **Disable unused services (next boot, no `--now`):**  
   - `docker.service` (unless actively used)  
   - `smb.service` + `nmb.service` (unless sharing)  
   - `packagekit.service` (Software store can start on demand)  
3. **Stop gnome-software** when not installing packages (`pkill` of that process is UI-only, not freeze-class).  
4. **earlyoom** already enabled — keep; ensure prefer-list includes Battle.net CEF / Agent when gaming (optional tweak to `/etc/default/earlyoom`).  
5. **Journal vacuum** (one-shot, low risk): `journalctl --vacuum-size=80M` — frees loop0 space, less write pressure.

### B. Memory / swap (within existing safety caps)

| Action | Safe? | Notes |
|--------|-------|-------|
| Keep **zram**, never huge disk `dd` swap | **Required** | 25 G swap panic 2026-12-15; harden script caps zram ≤1536 M |
| Raise zram **1024 → 1536 MiB** via `ps4-zram-swap.service` | **Yes (next boot)** | Already documented max; better cushion for Wine |
| Optional **≤2 GiB** swap **file on `/ps4hdd`** (low priority) | **Yes if careful** | `apply-pending-after-freeze-ps4.sh` path; priority **below** zram; HDD swap is slow — last resort |
| Raise `vm.swappiness` aggressively | **No** | Already 40; harden wanted 60 for Electron kill path — small change only via sysctl.d, not live experiments |
| zstd instead of lzo-rle | **Maybe next boot** | Better ratio, more CPU; test after BN download |

### C. Desktop / compositor cost

- JWM is already light — keep.  
- Avoid compositors / Picom.  
- Don’t thrash `pcmanfm` / `jwm -restart` (wallpaper black / tray loss).  
- Lightshot watch is fine; don’t run Steam + BN + Soft together.

### D. Gaming stack (see WoW doc)

- Game on **RADV**, not llvmpipe.  
- DX11+DXVK, potato Config.wtf, 720p, FPS cap 30.  
- `gamemoderun` once package available (no pacman `-Syu` in heal).  
- Separate launch env from BN soft-GL.

### E. Storage hygiene

- Keep Wine/WoW data on **`/ps4hdd` or home on HDD**, minimize Agent writes to **loop0 root**.  
- After download: avoid concurrent large copies on `/`.  
- `ionice -c3` / `nice` for background Agent if we must leave it running (`ps4-run-heavy` already uses this).

---

## Do **not** touch (breaks / false “perf”)

| Forbidden | Why |
|-----------|-----|
| HDMI HPD / `force` / `xrandr --off` / unmask continuous guard | No-signal until cable unplug |
| USB `authorized` / xHCI rebind | Dead KB/mouse until power-hold |
| Kill/restart NM, `ip addr flush`, modify active Wi‑Fi | Drop SSH |
| `acpi=off`, `pci=noacpi`, `drm.edid_firmware=` cmdline | Proven freezes / blank |
| Live `pacman -Syu` “for Mesa” | Lock / drop session |
| Huge disk swap on Arch.img / `/` | Panic / I/O death |
| Force soft-GL on Wow.exe | Kills GPU path |
| `amdgpu` reset / softreset experiments | Matches Android CLEARLY BREAKS class |
| CPUFreq / DPM sysfs “performance” on this kernel | **Interfaces absent** — chasing ghosts |

---

## Recommended next actions (file / next-boot only)

1. **Mask `ps4-hdmi-guard`** (stability, not FPS) — align with BOOT-STATE; keep `ps4-display-stay-on` + Space+Enter bounce.  
2. **Bump zram unit to 1536 M** (edit `ps4-zram-swap.service`, reboot or carefully recreate zram when BN closed).  
3. **`systemctl disable` docker smb nmb packagekit`** without `--now`.  
4. **Journal vacuum** once.  
5. Implement WoW launch/Config scripts from [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md) after download.  
6. Optional: earlyoom `--prefer` add `Battle.net|Agent|wine`.

### Explicit non-goals right now

- Rebuilding Mesa / kernel for clocks  
- Enabling HDD swap while BN is mid-download  
- Any live DRM/USB/NM surgery  

---

## Cross-check commands (read-only)

```bash
free -h; swapon --show; zramctl
ps aux --sort=-%mem | head
systemctl is-enabled ps4-hdmi-guard docker smb nmb packagekit
ls /sys/devices/system/cpu/cpu0/cpufreq  # expect missing
ls /usr/share/vulkan/icd.d/
```

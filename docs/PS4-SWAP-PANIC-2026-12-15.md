# PS4 Arch kernel panic — 2026-12-15 (swap / OOM)

## Journal evidence (previous boot `-1`, ended ~02:40 CET)

| Time | Detail |
|------|--------|
| RAM | ~**3.9 GiB** |
| Before | **1 GiB zram** |
| **02:30:37** | `zram0` capacity **1 GiB → 4 GiB**; `Adding 4194300k swap` (prio 100) |
| Trigger | Concurrent **`dd if=/dev/zero`** of **25 GiB** swap image on `/ps4hdd` (after failed `/swapfile` on ext2-loop) |
| **02:39:36** | `earlyoom`: mem avail still ~3.3 GiB; swap free ~3.8/4.0 GiB — **not a classic slow OOM drain in journal** |
| **02:40:46** | Last journal lines (sshd); **no** `Out of memory` / `Kernel panic` lines flushed |
| User | HDMI **kernel panic**; host unreachable until reboot |
| SSH job | **exit 137** on Mac side |

**Interpretation:** hard lockup/panic under **heavy UFS write + oversized zram**, with logs not flushed. Treat as **unsafe combo**: multi‑GB unthrottled `dd` + zram ≈ RAM on this 4 GiB neocine kernel.

## Prevention (in repo)

1. **`scripts/linux-postinstall/recover-after-swap-panic-ps4.sh`** — on next boot: delete huge swap images, disable `ps4-swapfile.service`, restore **≤1.5 GiB zram**, enable **earlyoom** (prefers killing `dd`), block >2 G disk swap.
2. **`harden-psxitarch-stability-ps4.sh`** — zram capped at **1536 M**; earlyoom prefers `dd`; removes unsafe swapfile unit.
3. **Do not** recreate 25 G swap with unthrottled `dd` on this console.

## After reboot into Arch

```bash
sudo bash scripts/linux-postinstall/recover-after-swap-panic-ps4.sh
# optional: pull panic crumbs off box
scp ps4arch:/var/log/ps4-linux/last-panic-recover.log tmp/logs/
```

## Update 2026-12-20 — bounded 2 GiB disk swap allowed

`create-disk-swap-ps4.sh` (≤2 GiB, O_DIRECT chunked, below zram priority). Still **no** 25 G / unthrottled `dd`. See `PS4-FREE-MEMORY-WINKEY.md`.

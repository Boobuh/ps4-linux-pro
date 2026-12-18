# PS4 Arch boot speed map

**Evidence boot:** 2026-12-18 (live Arch on Baikal Pro)  
**Sources:** `systemd-analyze`, `dmesg` mono, `/ps4hdd/system/boot/ps4-boot.log` desktop-pre mono stamps, unit journals  
**Canvas:** `ps4-boot-speed-map.canvas.tsx` (IDE canvas beside chat)

## Verdict

| Metric | Measured | 10× target |
|--------|----------|------------|
| systemd-analyze total | **10m 55s** (kernel 5m15 + userspace 5m39) | **~65s** |
| Time to usable desktop (Xorg+jwm SUCCESS) | **~7.5 min** (mono ~450) | **~45s** |
| Time until `desktop-pre` exits / graphical | **~11 min** (mono ~652) | must not gate UI |

Boot is not “slow Xorg.” Two walls dominate:

1. **~288s** between initramfs “Arch boot path start” (24s) and `EXT4` loop mount (312s).
2. **~5 min** `ps4-desktop-prep.service` that **keeps running after the desktop is already up**.

---

## End-to-end timeline (monotonic seconds)

| t (s) | Stage | Evidence |
|------:|-------|----------|
| 0 | Kernel start | `dmesg` |
| ~1–12 | amdgpu + xhci_aeolia + SATA | DRM fb0 ~12.5s |
| ~14 | `Run /init` | dmesg |
| ~24 | `ps4-linux: Arch boot path start` | kmsg |
| **24→312** | **BLACK HOLE (~288s)** | no kmsg; next event is loop mount |
| 312 | `EXT4-fs (loop0): mounted … without journal` | **root is ext2** |
| 312–333 | remount / heal / switch_root | remount spam |
| ~333 | systemd userspace | journal begins |
| ~334 | failsafe sees `previous health=BOOTING` → LKG repair | journal |
| ~344–399 | heal-boot-warnings (~55s, vacuum) | journal |
| ~348 | desktop-pre begins | mono 350 |
| ~402 | getty unmask (first prep stamp after begin) | **+52s** |
| ~420 | jwmrc failsafe #1 BAD→RESTORE | log |
| ~451 | **WM SUCCESS** (X+jwm) | desktop-launch |
| 508→593 | language-tray step | **+85s** |
| 593→652 | ensure + jwmrc #3 BAD→RESTORE | +59s |
| 652 | desktop-pre done | mono 651.89 |
| 655 | graphical.target | systemd-analyze |

---

## `systemd-analyze blame` (this boot)

| Seconds | Unit | Class |
|--------:|------|-------|
| 304.5 | `ps4-desktop-prep.service` | **critical path (wrong)** |
| ~288 | initramfs pre-mount gap (dmesg) | **critical path** |
| 80.8 | `ps4-boot-failsafe.service` | every-boot tax (BOOTING) |
| 64.3 | `ps4-heal-boot-warnings.service` | every-boot tax (vacuum) |
| 50.9 | `user@1000.service` | parallel OK |
| 49.6 | `wpa_supplicant.service` | parallel OK |
| 23.4 | `ps4-desktop-ensure.service` | after desktop |
| 20.3 | `ps4-jwmrc-failsafe.service` | **duplicate** of prep |
| 17.4 | `dev-loop0.device` | OK |
| 11.6 | `bluetooth.service` | parallel OK |
| 11.5 | `NetworkManager.service` | parallel OK |
| 7.4 | `NetworkManager-wait-online` | should stay off critical path |

**Note:** “kernel 5m15s” in analyze ≈ time until switch_root / first systemd, **not** bare kernel. Bare kernel reaches `/init` by ~14s.

---

## Critical path map (what blocks HDMI desktop)

```
Orbis Boot
  → kernel (~14s)                         [OK]
  → initramfs UFS + splash/display        [OK-ish]
  → ps4-e2fsck-arch.sh / grow gate        [★★★ ~288s UNKNOWN DETAIL — instrument]
  → mount Arch.img (ext2)                 [OK]
  → minimal heal + switch_root            [~20s]
  → systemd
      ├─ failsafe boot (if !SUCCESS)      [★★ ~80s this boot]
      ├─ heal warnings + journal vacuum   [★★ ~55s]
      ├─ jwmrc-failsafe unit              [★ ~20s duplicate]
      └─ desktop-prep (TimeoutStartSec=600)
           ├─ serial systemctl pile       [★ ~52s]
           ├─ jwmrc restore #1            [★]
           ├─ launch X+jwm                [OK ~30s]  ← USABLE DESKTOP
           ├─ polish / language tray      [★★ ~85s AFTER usable]
           └─ jwmrc #3 + ensure           [★ ~60s AFTER usable]
  → graphical.target waits on prep        [wrong dependency]
```

---

## Inventory of every expensive thing found

### A. Initramfs (before Arch)

| Item | Cost | Notes |
|------|------|-------|
| Gap 24s→312s | **~288s** | Between “Arch boot path start” and loop mount. Almost certainly `ps4-e2fsck-arch.sh` (grow resolve + e2fsck). Boot log lines for this boot were rotated away — **must add kmsg stamps**. |
| Root FS = **ext2** | recovery cost | `findmnt` → `ext2`. No journal → `journal_only` e2fsck cannot help; unclean needs full scan. |
| Grow already DONE 150G | should be &lt;2s | Status stamp proves no grow needed; path must short-circuit. |
| Splash frames on UFS | secondary | 12× ~8MB fbraw; preload helps anim mode, not this logs boot’s 288s hole. |
| Stale `broken-libs` / rc=127 reforce | risk | Historical log forced e2fsck; new policy ignores stale 127 when libs work — keep that. |

### B. Early Arch systemd

| Item | Cost | Notes |
|------|------|-------|
| `ps4-boot-failsafe.sh boot` on `BOOTING` | **~80s** | This boot: previous health=BOOTING → LKG restore. Live unit also restored initramfs (old binary); repo now skips payload restore — keep it that way. |
| `heal-boot-warnings` `journalctl --vacuum` | **~40–60s** | Every boot. Move to weekly timer. |
| `ps4-jwmrc-failsafe.service` + prep×3 | **20–50s** | `.jwmrc` marked BAD then RESTORE repeatedly — something rewrites it mid-boot. |
| Parallel sudo storm @333s | noise | failsafe + watchdog-arch + xorg-log-prep + ensure-ttys all sudo at once. |

### C. `ps4-desktop-pre.sh` (5m04s)

| Span (mono) | Sec | Cause |
|-------------|----:|-------|
| 350→402 | 52 | `sctl()` = `timeout 15 systemctl` × disable/mask/unmask/stop splash |
| 402→409 | 7 | perms + Xorg ELF probe |
| 409→420 | 11 | dock-forbid + jwmrc failsafe #1 |
| ~420→451 | ~31 | startx → **WM SUCCESS** |
| ~451→487 | ~36 | shutdown splash / wiring **after** desktop up |
| 508→593 | **85** | “single-instance language tray” (`runuser` + `--user` systemctl + sed/python on jwmrc) |
| 593→652 | 59 | daemon-reload, ensure enable, **jwmrc failsafe #3** (BAD again) |

Also: prep `WantedBy=multi-user.target` with `TimeoutStartSec=600` → graphical waits on polish.

### D. Duplicates / thrash

- jwmrc failsafe: **unit** + prep before helpers + after helpers + final.
- startx-once entered multiple times (“WM already up”).
- desktop-ensure continuous guard keeps validating jwmrc after boot.
- `ps4-boot-splash` started from failsafe while prep tries to kill/mask it.

### E. Network (not on WM critical path if ordered right)

- wpa_supplicant ~50s, NM ~11s, wait-online ~7s — fine in parallel; never `Before=` desktop.

---

## 10× plan (ordered cuts)

Stack **1–7** to clear ≥10× to usable desktop. **8** is resilience. **9–10** are hygiene.

| # | Cut | Save | Effort | Status (2026-12-18) |
|---|-----|------|--------|---------------------|
| 1 | Exit prep when WM is up | 180–220s | S | **DONE** — `ps4-desktop-polish.sh` + unit; prep exits on WM |
| 2 | Kill 288s initramfs gap | 200–280s | S–M | **PARTIAL** — skip-if-clean + kmsg policy; need next Boot proof |
| 3 | Failsafe only on real failure | 60–80s | S | **PARTIAL** — stamp SUCCESS on deploy; skip initramfs restore in repo |
| 4 | Remove heal journal vacuum | 40–60s | S | **DONE** — vacuum skipped at boot |
| 5 | One jwmrc failsafe | 30–50s | S | **DONE** — after-prep unit disabled; prep runs once before launch |
| 6 | No serial `timeout 15 systemctl` | 30–50s | S | **DONE** — fast `sctl` + file-level mask/unmask |
| 7 | Language tray off boot path | 60–85s | S | **DONE** — polish: no `systemctl --user` |
| 8 | ext2 → ext4+journal | recovery | M | TODO |
| 9 | Defer net/BT | parallel | S | wait-online already file-masked in prep |
| 10 | Instrument boot log | leverage | S | **PARTIAL** — `ps4-linux: e2fsck` kmsg begin/policy |

### Target architecture

1. **Initramfs &lt;30s:** UFS → size SoT no-op → skip e2fsck if clean → mount → minimal heal → switch_root.  
2. **Userspace → WM &lt;25s:** failsafe skip, no vacuum, one jwmrc check, launch X, mark SUCCESS, **exit**.  
3. **Polish async:** tray/icons/kb/ntp/ensure after `graphical.target`.

---

## What “done” looks like (acceptance)

- `systemd-analyze` total **&lt;90s** (stretch &lt;65s).  
- dmesg: mount Arch.img **&lt;30s** after Arch path start on a clean SUCCESS boot.  
- desktop-pre (or successor) marks SUCCESS and exits **within 5s of jwm up**.  
- Failsafe journal: `previous health=SUCCESS` → no RESTORE.  
- No `journalctl --vacuum` in boot heal.  
- `.jwmrc` not BAD→RESTORE more than once per boot.

---

## Open questions (next Boot)

1. Exact work inside 24→312s — need `ps4-linux:` kmsg from `e2fsck_decide` / grow.  
2. Who rewrites `.jwmrc` to “invalid” after restore (tray patch? language sed? ensure?).  
3. Why previous boot left `BOOTING` despite desktop SUCCESS path existing (`ps4-desktop-launch.sh`).

---

## Related code (graph seeds)

| Domain | Paths |
|--------|-------|
| Init gap | `scripts/linux-postinstall/ps4-e2fsck-arch.sh`, `overlays/init-auto-install.snippet` |
| Prep wall | `scripts/linux-postinstall/ps4-desktop-pre.sh`, unit `ps4-desktop-prep.service` |
| Failsafe tax | `scripts/linux-postinstall/ps4-boot-failsafe.sh` |
| Heal vacuum | `scripts/linux-postinstall/heal-boot-warnings-ps4.sh` |
| SUCCESS mark | `ps4-desktop-launch.sh`, `ps4-desktop-mark-success.sh` |

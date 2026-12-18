# PS4 Arch boot speed map

**Rule:** never reboot to gather logs — FTP/SSH only (`ps4-never-reboot-without-allow.mdc`)  
**Canvas:** `ps4-boot-speed-map.canvas.tsx`

## Verdict — snapshots (2026-12-18)

| Metric | Baseline | Boot E | **Boot H (live SSH ~09:27)** |
|--------|----------|--------|------------------------------|
| **`systemd-analyze` total** | **10m 55s** | **3m 29s** | **3m 40s** (kernel 57s + userspace 2m43s) |
| graphical.target (userspace) | ~5m+ | **~2m 1s** | **~2m 14s** |
| WM usable (mono) | ~450s | **~148s** | **~181s** (SUCCESS; delayed by jwmrc unit) |
| Prep begin / done early (mono) | — | ~94 / ~156 | **~160 / ~185** |
| Polish span (async) | — | ~47s | **~33s** (x11vnc --no-block OK; was ~90s) |
| **jwmrc-failsafe.service** | — | ~18–20s | **1m 27s** ← #1 wall (full RESTORE) |
| failsafe | — | ~22–24s | **~31s** (prev health misread as BOOTING) |
| journal-flush | — | ~19–28s | **~20s** (disk 72M) |
| NM-wait-online | ~32s | **masked** | **masked** |
| Health end | — | SUCCESS | **SUCCESS** |

**Headline:** polish hole fixed; **jwmrc RESTORE + failsafe false-BOOTING** dominate. Target: analyze **&lt;2m**, WM mono **&lt;120s** after next Boot with deployed cuts.

---

## Boot C evidence (SSH live)

Sources: `tmp/boot-compare-c/`, `systemd-analyze`, `dmesg`

### `systemd-analyze blame` (top)

| Seconds | Unit | Notes |
|--------:|------|-------|
| 108 | `ps4-desktop-polish.service` | async after WM — still long (RESTORE) |
| 63 | `ps4-desktop-prep.service` | was 304s baseline |
| 34 | `ps4-dual-net.service` | parallel-ish |
| 32 | `NetworkManager-wait-online` | **disabled next boot** (file only) |
| 20 | `ps4-boot-failsafe` | previous=BOOTING |
| 16 | `ps4-jwmrc-failsafe` | |
| 10 | `ps4-heal-boot-warnings` | vacuum skipped; scheduled FORCE (real errors) |

### Init (dmesg)

| t (s) | Event |
|------:|-------|
| 24 | `ps4-linux: Arch boot path start` + `health=SUCCESS` |
| **24→174** | **~150s black hole** — no `e2fsck policy` kmsg (initramfs helper stale?) |
| 174 | mount ext2 “unchecked”; e2fsck recommended |
| 176+ | **real `EXT4-fs error`** (buddy bitmap, deleted inode refs) |
| ~209 | desktop-pre begin |

### Polish regression (Boot C)

Clock overlay patched **main** `.jwmrc` → **BAD** (17113B) while locales stayed OK → failsafe `heal_locale` required main good → fell through to **full RESTORE + jwm reload (~62s)**.

**Fixed live:** heal from **any** good profile; skip clock patch if `PS4-TRAY-CLOCK-BEGIN` present; revert patch if check fails.

---

## What improved (proven)

| Cut | Proof |
|-----|-------|
| Exit prep on WM | Boot A–C: `done early` ~seconds after WM |
| Heal vacuum off | heal ~10s; no vacuum |
| Fast getty/mask | ~2–3s |
| dock-forbid stamp-skip | Boot C: `skip … stamp ok` ~0.1s |
| Locale HEAL (Boot B) | zero RESTORE that boot |
| Overall analyze | **10m55 → 6m19** |

## What had no effect / regressed

| Item | Notes |
|------|-------|
| Init 24→174s | Still ~150s; need instrumented initramfs e2fsck on next PKG/sync |
| previous health=BOOTING | Soft-reboot / race; failsafe ~20s |
| Clock overlay → RESTORE | Boot C regression; **fixed + deployed live** |
| FORCE re-arm | **Legitimate** — EXT4-fs errors in dmesg; **do not clear**; next Boot should full-repair |
| NM-wait-online 32s | Disabled for next boot |
| ext2 root | Unchecked + errors; migrate to ext4+journal eventually |

## Discoveries log

1. Prep was wrong critical-path owner.  
2. Serial `timeout 15 systemctl` ~52s — fixed.  
3. Language `--user` systemctl ~85s; then sed broke uk_UA ~90s.  
4. Locale-only HEAL works when **main** is good (Boot B).  
5. When **main** is bad and locales good, old heal failed → need **any-good** heal (Boot C).  
6. Clock overlay can invalidate main jwmrc — must stamp-skip / revert.  
7. dock-forbid ~30s every boot — stamp-skip proven.  
8. Soft reboot → unclean + **real EXT4 errors** → heal FORCE is correct.  
9. Init gap ~150s with SUCCESS health — e2fsck kmsg missing from this initramfs build.  
10. UFS boot.log is FTP SoT; `/data/.../ps4-boot.log` often missing.  
11. Never reboot without explicit allow.  
12. **Boot D photo (2026-12-18 05:29):** after `switch_root`, HDMI showed raw systemd orange (`world-writable` / `executable` unit files from `umask 000`) + red ordering cycles deleting `ps4-display-stay-on` / `ps4-hdmi-bounce-once` / `ps4-hdmi-bravia-heal`, then raw `audit: type=1130` — logger-only cliff.  
13. `/dev/null` as **644** → every `>/dev/null` Permission denied → hangs that feel like “eternity”; heal + desktop-pre now force `chmod 666`.  
14. Language Dock StatusIcon: `size-changed` must **return True** after square pixbuf (False lets GTK stretch → glitch bar).  
15. **Boot E (2026-12-18):** analyze **3m29s**; init Arch→e2fsck gap collapsed to ~23s on SUCCESS+journal; NM-wait gone; largest remaining pre-WM wall is **desktop-launch getty wait ~34s**; polish still briefly BAD 17113B then HEAL.  
16. **Boot-speed pack (2026-12-18):** getty stop 15→2s; journal SystemMaxUse=64M + live vacuum; dual-net online skips NM/reload; failsafe skips xorg-log-prep after SUCCESS; jwmrc skip re-snapshot when cmp OK. Awaits next Boot measure (no agent reboot).  
17. **Boot F (2026-12-18 ~08:33):** analyze **4m08s**; getty wait **~4s** (was ~34s); dual-net **239ms**; polish still **~2m**; logger cliff **0%** raw; SoT helper unstamped ~30% → jwmrc/launch stamped live; e2fsck/heal stamps need next initramfs pack.
18. **Boot G (2026-12-18 ~09:01):** user saw **&lt;10 unformatted** = **6 heal_bare** (`heal:` / `=== minimal heal done ===`) from packed init without `_he`. Fixed in live initramfs + snippet. Polish still **~90s** after x11vnc (blocking start on that boot). Analyze blame: polish **1m56**, prep **38s**, failsafe **22s**, journal-flush **19s**, jwmrc **18s**, heal-warnings **18s**.
19. **Launch lock hang (2026-12-18):** `ps4-desktop-launch.sh` logged SUCCESS then **wait4()** on background jwm; Xorg/jwm inherited flock fd 9 → lock stuck; ensure inherited lock via kb-tray sudo → "another launch" spam. Fix: CLOEXEC + disown/subshell WM + `lock_release` + no `>>boot.log` for self-logging helpers.

## 10× plan status

| # | Cut | Status |
|---|-----|--------|
| 1 | Exit prep on WM | **PROVEN** |
| 2 | Kill init 150s gap | **OPEN** — need e2fsck kmsg in initramfs |
| 3 | Failsafe only on failure | PARTIAL — still BOOTING at start |
| 4 | No heal vacuum | **PROVEN** |
| 5–7 | jwmrc/language thrash | **PROVEN** B; C regression **fixed live** |
| 8 | ext2→ext4 | TODO (errors argue sooner) |
| 11 | heal FORCE only on real errors | **PROVEN** (errors present) |
| 12 | dock-forbid stamp-skip | **PROVEN** Boot C |
| 13 | heal from any good jwmrc | **DEPLOYED live** |
| 14 | clock overlay stamp-skip | **DEPLOYED live** |
| 15 | disable NM-wait-online | **PROVEN** Boot E (masked, off blame) |
| 16 | journal-flush vacuum / SystemMaxUse | **DEPLOYED** — cap 64M; live vacuum 441→81M |
| 17 | desktop-launch getty wait (~34s) | **DEPLOYED** — stop timeout 15→2 + skip inactive |
| 18 | stop polish writing BAD 17113B main | **PARTIAL** — skip Exit wire sed when already wired |
| 19 | failsafe skip when health=SUCCESS | **DEPLOYED** — skip xorg-log-prep on SUCCESS |
| 20 | dual-net online fast-path | **DEPLOYED** — no NM start/reload when IPv4 up |
| 21 | jwmrc-failsafe skip re-snapshot | **DEPLOYED** — cmp vs SAFE_HOME |
| 22 | x11vnc polish `--no-block` + drop network-online | **DEPLOYED** — awaits next Boot measure |
| 23 | heal `_he` stamps in packed initramfs | **DEPLOYED** live HDD + snippet |
| 24 | launch/ensure flock CLOEXEC + disown WM | **DEPLOYED** — kills wait4 hang + ensure spam |
| 25 | stop `>>boot.log` for jwmrc/launch/ensure/ui-heal | **DEPLOYED** — logger-only SoT |

## Boot H — next cuts (ranked, 2026-12-18 09:32)

| Est. save | Cut | Evidence / status |
|----------:|-----|-------------------|
| **~60–90s** to prep | **jwmrc RESTORE** skip icon/desktop/fm tree when seeded; no tray reapply before X | Boot H blame **1m26s**; **DEPLOYED** |
| **~25–30s** | **failsafe** read `ps4-prev-boot-health` (not live BOOTING) | every Boot repaired; **DEPLOYED** |
| **~15–20s** | Keep journal ≤64M (done); optional defer flush off critical | blame **20s**, disk 72M |
| **~10s** | Defer **hdmi-bounce-once** / shorten **x11vnc** ExecStartPre | blame 10s + 19s |
| **~10s** | Stop `.jwmrc` → **17113B BAD** at boot start (find writer) | forced RESTORE |
| later | kernel 57s / loop0 12s — initramfs + ext2 | analyze kernel half |
| later | ext2→ext4+journal | remount/UFS lock risk |

### Acceptance

- analyze **&lt;90s**; mount Arch **&lt;30s** after Arch path on clean SUCCESS; prep exits **&lt;5s after jwm**; ≤0 full RESTORE/boot when a good profile exists; **WM mono &lt;90s** on clean SUCCESS.

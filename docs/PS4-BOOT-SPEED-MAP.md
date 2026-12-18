# PS4 Arch boot speed map

**Rule:** never reboot to gather logs — FTP/SSH only (`ps4-never-reboot-without-allow.mdc`)  
**Canvas:** `ps4-boot-speed-map.canvas.tsx`

## Verdict — four snapshots (2026-12-18)

| Metric | Baseline | Boot A | Boot B | **Boot C (SSH)** |
|--------|----------|--------|--------|------------------|
| **`systemd-analyze` total** | **10m 55s** | — | — | **6m 19s** (−42%) |
| kernel / userspace | 5m15 + 5m39 | — | — | **2m59 + 3m19** |
| graphical.target (userspace) | ~5m+ | — | — | **~2m 0s** |
| WM usable (mono) | ~450s | ~225s | ~264s | **~261s** |
| Prep exit (mono) | ~652s | ~231s | ~273s | **~271s** |
| Prep begin (init) | ~348s | ~126s | ~209s | **~209s** |
| Polish span | inside prep | ~128s | **~48s** | **~104s** (RESTORE again) |
| dock-forbid on critical path | ~30s | ~30s | ~30s | **~0.1s skip** |
| jwmrc RESTORE+reload | yes | yes | **none** | **yes (~62s)** — main BAD |
| Health end | BOOTING | SUCCESS | SUCCESS | SUCCESS |
| e2fsck-force | stale | cleared | re-armed | **kept — real EXT4-fs errors** |

**Headline:** wall-clock boot **11 min → 6.3 min**. Usable WM still ~4.3 min mono. Biggest remaining walls: **~150s init before mount** (24→174s dmesg), **polish RESTORE**, **ext2 inconsistency**.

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
| 15 | disable NM-wait-online | **next boot** |

### Acceptance

- analyze **&lt;90s**; mount Arch **&lt;30s** after Arch path on clean SUCCESS; prep exits **&lt;5s after jwm**; ≤0 full RESTORE/boot when a good profile exists.

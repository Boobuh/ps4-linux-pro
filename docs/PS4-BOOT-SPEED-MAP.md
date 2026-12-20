# PS4 Arch boot speed map

**Rule:** never reboot to gather logs — FTP/SSH only (`ps4-never-reboot-without-allow.mdc`)  
**Canvas:** `ps4-boot-speed-map.canvas.tsx`

## Verdict — snapshots (2026-12-18)

| Metric | Baseline | Boot H | **Boot I (live SSH ~09:48)** |
|--------|----------|--------|------------------------------|
| **`systemd-analyze` total** | **10m 55s** | **3m 40s** | **EIO** (sick `loop0`; analyze unreadable) |
| **jwmrc-failsafe** | 1m27s | **1m 27s** | **~20s** ← RESTORE skip worked |
| **failsafe** | ~31s | ~31s | **~101s** ← prev MISSING → RESTORE + xorg-log-prep |
| **heal-boot-warnings** | ~18s | — | **~92s** (silent; UFS/`sudo` PAM) |
| **desktop-prep** | — | — | **~106s** (blocked behind failsafe/heal) |
| **polish** | ~90s | **~33s** | **~28s** (x11vnc --no-block OK) |
| **journal-flush** | ~20s | ~20s | **~2s** (64M cap OK; disk 81M) |
| Health end | SUCCESS | SUCCESS | SUCCESS (then EXT4 errors / ensure loop) |

**Headline (Boot I):** jwmrc + polish + journal are good. **#1 wall = failsafe** — `ps4-prev-boot-health` never reached Arch (`/run` not mirrored + no sticky last-good) → full RESTORE + **`sudo` PAM ~77s** before `xorg-log-prep`. Heal similarly bloated. Sick `loop0` EXT4 errors dominate live reliability.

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
20. **Boot J (2026-12-20 21:19, SSH):** analyze **3m58s** (kernel+initramfs 2m07s, userspace 1m51s). kmsg: Arch path 24.6s → `e2fsck-arch begin` **86.8s** (silent 61s) → second `e2fsck-arch begin` **118.7s** → mount 122s → systemd 128s.
    - **61s gap = `ps4_slot_resolve_archive`** (`ps4-linux-slot.sh`): `wc -c "$_p"` on `/ps4hdd/system/boot/arch.tar.xz` (1 843 171 276 B). Measured on device with the packed initramfs busybox: **cold `wc -c` 53.06s vs `stat -c %s` 0.003s**. Runs inside `ps4_slot_load_intent` → init **and** every `ps4-e2fsck-arch.sh` run. Fix: use `ps4_slot_image_bytes` (stat).
    - **Second e2fsck every boot:** init greps the never-truncated SoT for `e2fsck_(splash|probe_fs): not found` — 669 historic hits → retry always fires. Fix: grep only this run's output (`/run/ps4-e2fsck-run.out`).
    - Arch.img is ext2 **without** `has_journal`: `e2fsck -p -E journal_only` (policy `unclean-shutdown`) has nothing to replay; fs stays `not clean` → "mounting unchecked fs" every boot. Real fix is ext2→ext4 (plan #8).
    - Repo `ps4-e2fsck-arch.sh` had bash arrays (`_cmd=( "$@" )`) — syntax error under busybox ash if packed. Made POSIX (also cleared `lint-all --quick` dash -n failure).
    - **Desktop restart (~20s + X died once):** prep exit released a queued `getty@tty1` start (prep is `Before=getty@tty1`) → agetty on vt1 under live X → "Switching VT failed… Server terminated" → polish relaunched X. Fixed live + repo: `stop_getty` does `systemctl stop --no-block` for inactive units (cancels queued start job).
    - **Docker** failed ~17× during boot (no `ip_tables`/`bridge` in kernel). Fixed: `daemon.json` iptables/ip6tables false + bridge none; after-desktop timer 5s→90s.
    - Prep slow steps still open: ps4-perms ~10s, language tray prerender ~10s, jwmrc validated ~8×/boot; `ps4-desktop-ensure.timer` re-validates jwmrc every ~50s forever.

## 10× plan status

| # | Cut | Status |
|---|-----|--------|
| 1 | Exit prep on WM | **PROVEN** |
| 2 | Kill init 150s gap | **ROOT CAUSE FOUND 2026-12-20** — busybox `wc -c` on 1.8 GB `arch.tar.xz` (53s cold) + stale-grep second e2fsck; **fixed in source, needs initramfs pack** |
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

## Boot I — next cuts (ranked, 2026-12-18 09:57)

| Est. save | Cut | Evidence / status |
|----------:|-----|-------------------|
| **~70–100s** | **Sticky `ps4-last-good-health` + mirror prev into `/newroot/run`**; drop failsafe/heal **`sudo`** | Boot I: prev MISSING → repair; sudo PAM 09:49:07→09:50:24; **DEPLOYED** |
| **~60–90s** | **heal** skip UFS-heavy work when `loop0`/UFS EIO; no sudo | heal 92s silent |
| **~already** | jwmrc RESTORE skip / polish --no-block / journal 64M | **PROVEN** Boot I (20s / 28s / 2s) |
| **reliability** | Offline **e2fsck FORCE** (EXT4 errors in dmesg; analyze EIO) | do not clear FORCE; next Boot from Orbis |
| later | ext2→ext4+journal; pack initramfs for prev mirror | sick root blocks measure |

### Acceptance

- analyze **&lt;90s**; mount Arch **&lt;30s** after Arch path on clean SUCCESS; prep exits **&lt;5s after jwm**; ≤0 full RESTORE/boot when a good profile exists; **WM mono &lt;90s** on clean SUCCESS.

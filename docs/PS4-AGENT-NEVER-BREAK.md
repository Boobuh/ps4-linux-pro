# PS4 Baikal Pro — agent never-break guidelines

**Read this before changing boot/HDMI/desktop.** Violating these caused the 2026-12-15 no-signal / freeze loop.

**Live WORKS/BREAKS scoreboard:** [`docs/PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md) (update when hardware proves a new fact).

## Authority

1. Boot order: `downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER` only. Do not invent parallel phase lists.
2. HDMI cmdline: `assertBaikalHdmiBootargs` + launcher `BuildBootargs` + dual-slot FTP writer. One canonical line per mode (logs/anim).

## FORBIDDEN (will blank HDMI or freeze)

| Never | Why |
|-------|-----|
| `acpi=off` / `pci=noacpi` | No-signal on neocine |
| `pci=biosirq` | Useless; not the fix |
| Looped userspace CQ reads via `/dev/icc` (IRQ page `0x10f0–ff`, CEC `0x806x`, ~120 regs / 2 s) | Hung the PS4 in ~15 s, no kernel error (2026-12-22) — `docs/PS4-HDMI-INPUT-SWITCH.md` |
| `drm.edid_firmware=…` on cmdline | Forced EDID blanked HDMI (picture worked when load failed) |
| Early HDMI console / `loglevel=6` during **animation** mode | Steals HDMI from boot video; anim stays quiet+defer. **logs** mode intentionally shows console from t=0 |
| FTP dual-slot stomping logs bootargs with `quiet`/`fbcon=defer` | Cuts off early HDMI log; sync `canonicalLogs` must match `BootDisplayMode.cpp` (2026-12-17) |
| Leaving logs console at stty 80×25 | Mid-word wrap mix + early lines scroll away; use `ps4-boot-log.sh geom` + dmesg replay |
| Forcing `printk 0` after enabling logs (Nazky used `printk 8`) | HDMI text only after ~11s amdgpu bind; stock Nazky kept console loud from start (2026-12-17) |
| Sync rewriting Nazky `echo 8 > printk` → always `printf 0` | First visible line = late probe (`snd_hda_intel` can't find irq) |
| Splash paint / hush in **logs** before P5 (`ps4_splash_logs_forbid` missing cmdline) | Re-mutes after loud enable; same ~11s cutoff |
| `boot-display` resolve with **anim last** over logs | Logs cmdline → apply-anim → splash hush |
| Demoting logs to `printk 6` / `dmesg -n 6` in xorg-log-prep / desktop-pre | Looks quiet/frozen vs Nazky 8 |
| Packing `overlays/bin` while SoT lives in `scripts/linux-postinstall` | Stale stub e2fsck / hush in initramfs; sync must prefer scripts |
| P2 `apply_logs` calling sync `start-logs` or writing `/ps4hdd` before UFS | 2026-12-19 no-signal Boot: logger wrote zero lines, health leftover SUCCESS. Use `start-logs-bg`; persist HDD stamps only after UFS. |
| Init-snippet HUSH heredoc (`printk→logs`) | Reintroduced mid-anim vtcon rebind + printk 6 after heal |

**Boot logs how-to (Nazky vs ours):** [`docs/PS4-BOOT-LOGS.md`](PS4-BOOT-LOGS.md)
| Revealing logs **without** reclaiming vtcon after splash | Black console after deferred fbcon |
| `systemd.unified_cgroup_hierarchy=0` / legacy cgroup cmdline | 2026-12-16 no-signal + hard freeze after switch_root |
| Enabling `ps4-startx.service` (`Conflicts=getty@tty1`) from heal/desktop-pre | HDMI blank + hard freeze |
| Bare `exec startx` in `.bash_profile` | getty clean-exit restart loop → start-limit-hit → black HDMI (2026-12-16) |
| Binding **dummy** vtcon / leaving amdgpu fbcon unbound | Black HDMI while Arch+SSH still up |
| `runuser`/user `startx` without root X on `vt1` | DRM `Unable to retrieve master` — X dies, black screen |
| Full `ps4-hush-console.sh` (no `printk`) in logs / before paint | Unbinds vtcon → blank |
| Unconditional `printk=0` after e2fsck in logs | Same |
| `dmesg -n 1` / `printk=0` in heal or xorg-log-prep during **logs** | Console stops; looks frozen while Arch still runs |
| Homemade EDID blobs | Checksum OK ≠ TV-safe |
| Touching `/init` ash with multi-line if/fi injects near emount | Missing `fi` → panic |
| `halt` / `poweroff` / busybox `reboot -f` for Orbis return | “System halted” strand |
| bash loop var `_` / `$_` in desktop-start | Wait loop corruption |
| Marking SUCCESS when only Xorg is up (no WM) | “Frozen” black HDMI |
| Embed a second `ps4-desktop-start` heredoc in init snippet | Drift from SoT; lost `rescue_wm` → freeze |
| `openvt -s` in **logs** boot mode | VT yank mid-console looked frozen |
| `startx -- -logfile …` (extra X args) | Xorg.wrap: “-logfile with elevated privileges” → no real X |
| `exec /usr/bin/X` / Xorg.wrap in `.xserverrc` | Same elevated-privileges trap; use `/usr/lib/Xorg` |
| Trust Mac `/data` SUCCESS while `/user` is BOOTING | Dual-slot lie; heal/failsafe use `/user` |
| Leaving recovery `getty@tty2`/`tty3` active under desktop | Steals seat0 → USB KB/mouse dead in X (2026-12-16) |
| `systemctl enable --now getty@tty2` from heal while X is up | Same seat steal |
| Treating an **inactive** getty as harmless in `stop_getty` | A **queued** `getty@tty1` start (prep `Before=getty@tty1`) fires when prep exits → agetty on vt1 under live X → "Switching VT failed" → X dies (2026-12-20). Use `systemctl stop --no-block` to cancel the job |
| `wc -c FILE` for sizes in initramfs (busybox) | Reads every byte: 53s on 1.8 GB arch.tar.xz each boot (2026-12-20). Use `stat -c %s` / `ps4_slot_image_bytes` |
| Grepping the never-truncated SoT `ps4-boot.log` for current-boot errors | Matches history forever (second e2fsck every boot, 2026-12-20). Grep the current run output file |
| `systemctl mask getty@tty1`/`tty2`/`tty3` | Persists across reboot; if desktop-launch fails → kernel logs only, no X, no login (2026-12-16) |
| `runuser -u psxita` for jwm **without** `XDG_RUNTIME_DIR=/run/user/1000` + session dbus | Black desktop (no pcmanfm icons/wallpaper); blueman/nm-applet die on `/run/user/0` (2026-12-16) |
| Leaving `pcmanfm --desktop` **UnMapped** (process up, window not viewable) | No desktop icons + RMB hits X root (2026-12-16) — use `ps4-desktop-icons-failsafe.sh` |
| Blocking desktop SUCCESS on `icons-failsafe` / `gio` / `bluetoothctl` | Launch hangs; ensure stuck; TV left on console Boot logs (2026-12-18) |
| Treating `pgrep Xorg`+jwm as desktop OK without `timeout 2 xset q` | GPU hang (Wow/DXVK `amdgpu_job_timedout`) leaves KB/mouse dead while ensure skips (2026-12-18) |
| `pkill -f Wow` / broad wine kill patterns | Matches SSH recovery shells; can kill the agent mid-heal |

## REQUIRED

| Always | Why |
|--------|-----|
| `acpi=noirq` + `clocksource=tsc` + `amdgpu.dpm=0` | Pro HDMI + less MTX spam |
| `libata.force=noncq` | Prevents SATA NCQ `WRITE FPDMA QUEUED` timeouts dropping `sda` offline under heavy writes (2026-12-16) |
| `video=HDMI-A-1:1920x1080@60` | Mode hint without forced EDID |
| Dual-slot **identical** bootargs (`/data` ≡ `/user`) | LIVE is `/data`; `/user` stomps confuse heal |
| Logs: keep vtcon bound until WM is up | Console owns HDMI |
| `rescue_wm` if Xorg∧¬WM | openvt/startx often leaves Xorg alone |
| Desktop launch: **root** `/usr/lib/Xorg :0 vt1` then `jwm` as `psxita` (`ps4-desktop-launch.sh`) | Only proven DRM-master path (2026-12-16) |
| Do **not** auto-prefer `mate-session` just because it is installed | Mate dies → “Xorg up but no WM”; opt-in via `ps4-want-mate` only (2026-12-16) |
| Stop recovery getty@tty2/tty3 before X; reclaim seat0 | KB/mouse reach libinput (2026-12-16) |
| Only **stop** gettys while X runs — never **mask** them | Mask + failed launch = tty1 log console forever |
| `ps4-desktop-ensure.service` + timer after prep | Relaunch desktop if prep/I/O missed X+jwm |
| Ensure timer: `OnUnitInactiveSec=45s` forever (not OnBootSec-only) | Mid-session X death must self-heal (2026-12-17) |
| Soft-hold getty@tty1/2/3 while desktop up; getty `Restart=no` + `TTYVTDisallocate=no` | Never mask; stop VT thrash that killed X |
| `desktop_up` requires responsive X (`timeout 2 xset q`); enable `ps4-x-input-watchdog` | GPU hang must not leave KB/mouse dead (2026-12-18) |
| Kill Wine by exact `comm` (`Wow.exe`/`wineserver`), never `pkill -f` | Avoid killing SSH recovery shells |
| Always enable `ps4-desktop-prep` + ensure timer; default WM = **jwm** | Boot must reach desktop without manual SSH |
| Launch jwm/helpers with user runtime + `pcmanfm --desktop` + `ps4-blueman-backend.sh` | Wallpaper, Desktop icons, BT tray (2026-12-16) |
| Declare SUCCESS as soon as X+jwm up; session helpers **background + timeout** | Prevents hung launch / console-log VT (2026-12-18) |
| `desktop-ensure`: `timeout 90` around launch; clear stuck helpers; X-reset cooldown | No infinite ensure hang / HDMI reset storms |
| Bind only `frame buffer device` vtcon; never dummy | Keeps HDMI text until X takes over |
| Skip `openvt -s` in logs mode | VT yank looked frozen |
| Truncate desktop-start.log each boot | Stale logs look like “current” freeze |
| Desktop SoT = `scripts/linux-postinstall/ps4-desktop-start.sh` → `overlays/bin` → `/bin` heal | Never a parallel heredoc |
| Boot priv: `Xwrapper` anybody + `needs_root_rights=yes` + sudo NOPASSWD ALL + real Xorg binary | No wrap/sudo/device denials mid-boot |
| Ignore HID `Consumer Control`/`System Control` only (yesterday known-good) | Extra pointers → jumpy mouse |
| Do **not** deploy broken libinput `AttrEventCode=` quirks / clean-mouse filter without proving idle noise | Invalid quirks abort ALL libinput quirks; filter made a working mouse worse (2026-12-16) |
| Lint before sync (`lint-all --quick`) | Catches regressions |

## Change discipline

1. **One failure mode per change.** Do not “also improve” EDID/ACPI/splash/desktop in the same push.
2. **Prove on logs before inventing.** Pull FTP dmesg + initramfs-console + desktop-start; cite lines.
3. **Prefer remove bad cmdline over add new firmware.** feeRnt: edid_firmware “may not be needed.”
4. **After sync, verify** `/data` and `/user` `bootargs.txt` are byte-identical and have no `drm.edid_firmware`.
5. **PKG stomps FTP.** App Boot uses installed eboot `BuildBootargs`. FTP-only fixes are incomplete until PKG install matches.
6. **Do not rewrite working unlock/P1–P3 injects** unless ash lint fails — order bugs are worse than noise lines.
7. **Mutex / IRQ / DP link_train / ahci -22 / USB OC** on Baikal are usually non-fatal noise. Do not “fix” them with forbidden cmdline.

## Desktop freeze checklist

If initramfs reaches `switch_root` and HDMI dies after:

1. Is cmdline logs and **without** `drm.edid_firmware`? (dmesg `Command line:`)
2. Did Arch run **new** `ps4-desktop-start` (log must show `rescue_wm` or fresh `===` after truncate)?
3. `Xorg=y jwm=n` → rescue_wm / fix .xinitrc — not more ACPI flags.
4. Dual bootargs diverged? Re-sync; install matching PKG.

## Mac agent connectivity (2026-12-19)

**GoldHEN FTP** works on **Orbis only** (sync, read `ps4-boot.log`, health stamps under `/data/linux/boot/`). It does **not** answer during **Arch boot** or while the Linux session is running — empty FTP during Boot is expected, not a failed boot.

**Arch SSH** works on **Linux only** (`psxita@10.0.1.11` Wi‑Fi / `10.0.1.7` LAN when `eth0` is up). There is no SSH on Orbis; deploy via FTP before Boot, diagnose a live desktop via SSH after the network is up.

Rule: **`.cursor/rules/ps4-agent-connectivity.mdc`**.

**Size SoT (2026-12-19):** this console Arch partition is **160 GB** (`ps4-arch-size-gb` / launcher `arch_gb`). Mac sync default **100** must never overwrite that. A Boot must never wipe `Arch.img` or rebuild at 100G.

## Boot animation session snapshot (2026-12-19)

What works / breaks / how anim init works (mount I/O, status timer, e2fsck, polish grace): **`docs/PS4-BOOT-ANIM-SNAPSHOT-2026-12-19.md`**. Graphify memory: **`graphify-out/memory/boot-anim-2026-12-19.md`**.  
Later 2026-12-19 FTP works/breaks/results (zeros root, rev 14 on console, rev 15 repo-only): **`docs/PS4-SESSION-STATUS-2026-12-19.md`**. Graphify memory: **`graphify-out/memory/session-status-2026-12-19.md`**.

## Agent live SSH (2026-12-19)

Stacked SSH heals, `pkill` jwm/X/pcmanfm, and screenshot grabs under high load **wedged the console** (SSH dead, load ~30). That was **agent recklessness**.

Rule: **`.cursor/rules/ps4-agent-live-heal-discipline.mdc`** — default observe / file-only; aggressive live desktop heal **only if the user explicitly allows that turn**.

## Lint gates (must stay green)

- `check-boot-order.sh`
- `check-baikal-screenshot-never-again.sh` (forbids edid_firmware on cmdline; requires rescue_wm)
- `check-baikal-acpi-off.sh`
- `check-pkg-single.sh`
- `assertBaikalHdmiBootargs` at prepare/sync

- **Never** trigger `/sys/kernel/debug/dri/0/amdgpu_gpu_recover` (or any manual amdgpu reset) on the PS4 Pro:
  after a `ring gfx timeout` it hard-locks the kernel (no ping/SSH) — proven 2026-12-20. A GPU hang = reboot.

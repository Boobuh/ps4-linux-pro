# Session status — 2026-12-19 (works / breaks / results)

Checked from the Mac at **~05:00 UTC+2** while the console was on **GoldHEN**.  
FTP `10.0.1.7:2121` answered. Arch SSH `10.0.1.11` timed out (normal on Orbis).  
No reboot was done for this check. No new TV Boot was done after the last initramfs upload.

Canonical scoreboard: [`PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md).  
Earlier anim arc: [`PS4-BOOT-ANIM-SNAPSHOT-2026-12-19.md`](PS4-BOOT-ANIM-SNAPSHOT-2026-12-19.md).  
Graphify memory: `graphify-out/memory/session-status-2026-12-19.md`.

---

## Console right now

| Item | Result |
|------|--------|
| Where | **Orbis / GoldHEN**. FTP up. SSH down. |
| Display product | `ps4-boot-display.txt` = **`logs`** on both slots. `bootargs.txt` has `ps4_bootdisp=logs`, `acpi=noirq`, no `drm.edid_firmware`. |
| Bootargs slots | Same cmdline except `ps4_orbis_utc` (`/user` `1797648461`, `/data` `1797648566`). |
| Health | `/user` and `/data` `ps4-boot-health` = **`BOOTING`** (left over from the failed Boot; Linux is not running). |
| `Arch.img` | `/user/home/Arch.img` **107374182400** bytes (100 GiB). mtime **2026-12-19 00:43:04 GMT**. Byte at offset 1080 is **`00 00`**, not ext magic `53 EF`. |
| Size SoT | `ps4-arch-size-gb` and both `ps4-install-gb.txt` = **160**. Meta `/data/linux/boot/ps4-linux-installed.meta`: `arch_gb=160`, `install_complete=1` — meta still claims a finished install. |
| Rootfs archive | `/user/system/boot/arch.tar.xz` **1843171276** bytes. Present and large enough to extract. |
| Packed boot image | `/data/linux/boot/initramfs.cpio.gz` **6627116** bytes, mtime **02:47:37 GMT**, SHA-256 `d6ad75d2b7961df9…`. Matches the local file built **04:46:47 UTC+2**. Packed `install-HDD` rev **14**. |
| HDD script copies | `/data` and `/user` `install-HDD.sh` are still **rev 11**. Boot runs the packed `/bin` copy, not these HDD files. |
| PKG | Exactly one Linux PKG: `PS4-Linux-v0.7.219-b282-APP02213.pkg`. `XeMoLink.pkg` is present. OrbisNet and ElysiumNet PKGs are not on `/data/pkg/`. |
| Boot log SoT | Readable log is `/user/system/boot/ps4-boot.log`. `/data/linux/boot/ps4-boot.log` returns FTP 550. |

---

## What clearly works

| Item | Evidence |
|------|----------|
| GoldHEN FTP on Orbis | This check listed `/data/linux/boot/` and read health, logs, `Arch.img` size, and the packed initramfs. |
| FTP stays off during Arch | SSH timed out and FTP was the live path. Matches the 2026-12-19 connectivity rule. |
| Ctrl+Alt+Del back to Orbis | User did this after the no-signal Boot; FTP came back. |
| Earlier desktop stack | Still the last **proven** desktop: 2026-12-18 Lightshot, tray, SSH, LAN. Not re-proven tonight. |
| Size stamps now say 160 | Console `ps4-arch-size-gb` and install-gb are 160. The 00:43 wipe still allocated **100**. |
| `arch.tar.xz` on UFS | 1.84 GiB archive is on `/user/system/boot/`. A later installer resume has a source tree. |
| Single Linux PKG | `/data/pkg/` has one `PS4-Linux-v*.pkg`. |
| Mac shell gate | `bash scripts/lint-all.sh --quick` **PASSED**: ShellCheck 0.10.0 `-S error` on 296 files, shfmt 3.10.0 parse, bats 1.14.0 (10 tests) plus `scripts/test-*.sh`. |
| Image size helper | Repo and packed rev 14 `ps4-linux-slot.sh` size `Arch.img` with `stat -c %s`. bats: 64 KiB file → `65536`; zeros → `none`; ext magic → `ext`. |
| Logger / ash / never-again checks | Same `--quick` run: ash syntax, logger-only, boot-health write, unfinished-root guard, PKG single. |

---

## What does not work (or is not proven)

| Item | What happened | Proof |
|------|----------------|-------|
| **Boot to desktop tonight** | Not reached. Console is on Orbis. | SSH timeout; health still `BOOTING`; user reported **no HDMI signal** on the last Boot, then Ctrl+Alt+Del. |
| **`Arch.img` as a Linux root** | File is 100 GiB of zeros. Mounting it previously failed. | Offset 1080 = `00 00`. Earlier SoT: `mount /dev/loop0` **Input/output error** after Welcomes at 00:56, 01:08, 01:17. |
| **Boot must never install** | Broken on the last Boot. | `install-status.txt` 02:38:49 UTC: `install-HDD: script rev 13`, `mode=replace intent=boot`, then `starting install netdebug`. No later install-status line. Image mtime stayed 00:43:04, so that Boot did **not** wipe again. |
| **HDMI during that Boot** | User saw **no signal**. | Not re-checked on TV this turn. Log Welcome line for that attempt is missing from `/user` `ps4-boot.log` (last Welcome there is **02:05:05**). |
| **Rev 14 STOP on unfinished root** | Packed and uploaded, **not booted**. | Unpacked console cpio: init logs `Boot does not install` and install-HDD rev 14 refuses installer on Boot. No Welcome after 02:47 GMT. |
| **Repo rev 15 resume installer** | Current working tree, **not packed, not on the console**. | Overlay `install-HDD.sh` mtime 04:54:59, after the 04:46 initramfs. Rev 15 lets Boot resume mkfs+extract only when magic is confirmed missing and `arch.tar.xz` is present. Repo also has `ps4-boot-handler.sh`; that file is **absent** from the uploaded cpio. Mac tests cover the repo strings only. |
| **Meta `install_complete=1`** | Lies while the image is zeros. | Meta file vs magic probe. |
| **HDD `install-HDD.sh` rev 11** | Stale copies on both slots. | FTP grep. Harmless only while Boot uses packed `/bin`. |
| **`/data` boot log** | FTP 550. | Use `/user/system/boot/ps4-boot.log`. |
| **Desktop after a successful mount** | 01:21–01:29 log still shows ensure/watchdog `xset` rc=124 loops. Polish grace was deployed earlier; not re-proven after a good root. | `/user` boot log tail from that session. |
| **OrbisNet / ElysiumNet PKG** | Not downloaded onto GoldHEN. | `/data/pkg/` listing. XeMoLink is there. |
| **CEC TX / DualShock BT mic** | Still open. | Scoreboard. |

---

## Results of the last Boots

1. **00:43 UTC** — `intent=boot`, install-HDD **rev 10** treated the slot as unfinished, **removed** `Arch.img`, allocated **100 GB**. Allocation logs ran through ~00:49. Image never got an ext superblock.
2. **Later Welcomes** — init reached Linux, then `mount loop0` I/O error → STOPPED. User returned with Ctrl+Alt+Del.
3. **02:38 UTC** — `intent=boot`, install-HDD **rev 13** entered the installer and stopped writing `install-status.txt` after netdebug start. User: no HDMI signal. `Arch.img` was not rewritten.
4. **02:47 GMT** — fixed initramfs uploaded (rev **14**, Boot STOPs on unfinished zeros, size via `stat`). **No Boot since that upload.**
5. **Repo after that** — rev **15** changes the unfinished-zero Boot path to **resume installer** (keep the file, do not wipe). That source is not in the uploaded cpio.

Expected next Boot **with the image currently on the console**:

- Packed **rev 14** (what FTP has now): init should STOP with `Boot does not install`. Desktop will not come up until a real root exists.
- Repo **rev 15** only after a new `prepare` + FTP upload: Boot may start mkfs+extract from `arch.tar.xz` at the 160 GB size SoT. That path is **unproven on hardware**.

Do not treat a STOPPED screen, or FTP silence during Boot, as a finished desktop.

---

## Mac lint / test result (this session)

```text
bash scripts/lint-all.sh --quick
→ PASSED
shellcheck -S error (296 files) → OK
shfmt parse (296 files) → OK
bats test/shell → 10/10
scripts/test-boot-paths-ensure.sh → OK
scripts/test-failsafe-need-repair.sh → OK
scripts/test-no-bare-sysrq.sh → OK
```

These tests read the **repo**. They do not prove the TV, and they currently match rev 15 resume-installer strings, while the console cpio is still rev 14 STOP.

Tools: ShellCheck, shfmt, bats. Install: `bash scripts/macos-install-shell-linters.sh`. Tests alone: `bash scripts/run-shell-tests.sh`.

---

## What to do next (when you want it)

1. Leave the console on Orbis until you choose Boot or Install.
2. If the next action is Boot on the **uploaded rev 14** image: expect STOP, not desktop, because `Arch.img` is still zeros.
3. If the goal is a usable desktop: pack and upload **rev 15** (or run Install), then Boot. Confirm on HDMI, then one SSH probe. Do not poll FTP during Boot.
4. After a real ext root exists, re-check desktop ensure/watchdog. The 01:21 dogpile is still unproven fixed.

*Recorded 2026-12-19 from FTP + Mac lint. Not a TV proof of rev 14 or rev 15.*

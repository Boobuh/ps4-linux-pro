# Session status memory (2026-12-19 ~05:00 UTC+2)

Canonical prose: `docs/PS4-SESSION-STATUS-2026-12-19.md`. Scoreboard: `docs/PS4-BOOT-STATE.md`.

## Works (FTP / Mac)

- Console on Orbis: FTP `10.0.1.7:2121` up; SSH `10.0.1.11` timeout.
- Display `logs`; bootargs have `acpi=noirq`, no `drm.edid_firmware`.
- Size stamps `ps4-arch-size-gb` / install-gb = 160.
- `arch.tar.xz` on `/user/system/boot/` is 1843171276 bytes.
- One Linux PKG: `PS4-Linux-v0.7.219-b282-APP02213.pkg`.
- Mac `lint-all.sh --quick` PASSED (ShellCheck, shfmt, bats).
- Slot size helper uses `stat -c %s` (repo + packed rev 14).

## Breaks / not proven

- `Arch.img` 100 GiB zeros; offset 1080 = `00 00`; mtime 00:43:04 GMT.
- Last Boot 02:38 UTC entered install-HDD rev 13; user saw no HDMI signal.
- Uploaded initramfs is rev 14 (Boot STOP). Not booted after upload.
- Repo is rev 15 (Boot resume installer). Not packed.
- Health leftover `BOOTING`. Meta `install_complete=1` is stale.
- HDD `install-HDD.sh` copies still rev 11.
- Desktop not reached tonight. 2026-12-18 desktop proof still stands.

## Code anchors (graphify seeds)

| Topic | Symbols / files |
|-------|------------------|
| Root magic / size | `ps4_slot_image_bytes`, `ps4_slot_image_magic_state`, `ps4-linux-slot.sh` |
| Boot vs installer | `init-auto-install.snippet`, `install-HDD.sh`, `INSTALL_HDD_SCRIPT_REV`, `ps4-boot-handler.sh` |
| Unfinished-root gate | `check-root-image-unfinished.sh`, `test/shell/boot-intent.bats` |
| Shell lint gate | `lint-all.sh`, `run-shell-tests.sh`, `macos-install-shell-linters.sh` |
| Health stamp | `ps4-boot-health`, `ps4-boot-paths.sh` |

## Next boot

- Current console cpio rev 14 should STOP while `Arch.img` is zeros.
- Rev 15 resume needs a new pack + FTP upload, then HDMI proof.
- Do not poll FTP mid-Boot. Do not reboot unless the user allows it.

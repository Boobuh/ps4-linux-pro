# Baikal internal Linux — assets and payloads

**Goal:** Install and run Linux on **Baikal (Pro/Slim)** from the **internal HDD** without a USB stick during boot.

## Mac one-time / refresh

```bash
cd /Users/Shared/dev/ps4-linux-pro
swift tools/ps4-linux-sync.swift sync --install-gb 100
```

**Install netdebug (HTTP log during HDD install):** GoldHEN FTP is **off** after kexec. Enable BusyBox `httpd` on **:8765** serving `install-status.txt`:

```bash
swift tools/ps4-linux-sync.swift sync --host 10.0.1.7 --netdebug   # or PS4LINUX_INSTALL_NETDEBUG=1
# During install (Library → Install on HDD):
swift tools/ps4-linux-console-cycle.swift install-watch --host 10.0.1.7
```

**Network:** Before kexec the app writes **`/user/system/boot/ps4-net-inherit.conf`** (and `/data/linux/boot/`) with Orbis **Wi‑Fi or LAN IP, mask, gw, iface**. Install initramfs applies that for netdebug HTTP — no manual `10.0.1.7` file. Enable: `etc/ps4-linux-install-netdebug` in initramfs + `ps4-install-netdebug.enable` on HDD (`sync --netdebug`).

**Install log timestamps:** kexec has no RTC (lines show **1970** without a fix). The app writes **`ps4-linux-orbis-utc.txt`** before launch; install initramfs sets the clock from that (else **`T+123s`** uptime prefixes).

**Fail-safe:** `sync` / `prepare` / `upload` run **`ps4-linux-install-guard`** — refuses to ship an initramfs whose `install-HDD.sh` uses the broken `switch_root /newroot /newroot/sbin/init` pattern, skips tar-without-checks, or lacks revision stamp **`etc/ps4-linux-install-hdd.rev` (rev 3)**. On-console pivot uses **`fail_safe_switch_root`** → **`/sbin/init`** only.

If only loader files were wrong (ELF disguised as `.bin`):

```bash
swift tools/ps4-linux-sync.swift payloads
```

See **`downloads/ps4-linux-baikal/README.md`** for file layout.  
Initramfs internals (pack, HDMI, logger): **`docs/PS4-INITRAMFS.md`**.

## Console paths (after sync)

| Path | Purpose |
|------|---------|
| `/data/linux/boot/bzImage` | Kernel |
| `/data/linux/boot/initramfs.cpio.gz` | Nazky + `install-HDD.sh` |
| `/data/linux/boot/vram.txt` | `1024` for first boot |
| `/user/system/boot/arch.tar.xz` | Distro archive (internal install) |
| `/user/system/boot/ps4-install-gb.txt` | Fallback install size from sync (app default **100 GB**, min **50**) |
| `/data/payloads/linux-1024mb.bin` | **Kexec loader** for GoldHEN socket (329088 B) |
| `/data/payloads/linux-1024mb.elf` | PayLoader LaunchPad alternative |

## PS4 Linux app (Library)

1. Install latest **`PS4-Linux-v*.pkg`** from `/data/pkg/`.
2. **Install detect** — reads **`/user/home/Arch.img`**, **`install-status.txt`**, and **`ps4-linux-installed.meta`** (under `/user/system/boot/` or `/data/linux/boot/`). When ready, primary action is **Boot installed Linux** and writes **`ps4-linux-launch-intent.txt`** = `boot` before kexec (initramfs mounts existing Arch.img; no reinstall). **Rebooting the PS4 to XMB does not remove Linux**; only **Setup new install** in the app or Mac **`sync --wipe-arch`** deletes **`Arch.img`**.
3. **Install partition size** — presets **50–200 GB** or **Custom** (USB keyboard digits / Backspace, or Left/Right ±10 GB). Default **100 GB**, minimum **50 GB**, max **512 GB**. Saved to `ps4-install-gb.txt` before kexec.
4. **Linux RAM (VRAM)** — **512 / 1024 / 2048 / 4096 MB** (Baikal Pro usually **1024**).
5. **Setup new install** — confirms wipe of **Arch.img** then kexec (full reinstall).
6. **Input:** TV **Up/Down** navigate; **Right** = Cross/OK, **Left** = Circle/Back (Bravia Sync). **Options**/Triangle **`0x1000`** ignored. DualShock **Cross**/Circle unchanged. Hold Down ~1s still works as confirm fallback. **USB keyboard:** Arrows / **WASD** move, **Enter** / **Space** OK, **Esc** / Backspace Back, **R** / **F5** refresh (Square); held arrows auto-repeat. On **Custom install size**, digits / numpad type GB and Backspace deletes (Esc still cancels). No `scePadReadStateExt` (CE-34878-0).
7. **Download / pick bzImage** — **Kernel (bzImage)** menu merges: built-in feeRnt catalog (`KernelCatalog.cpp`, filtered by southbridge), optional **`ps4-kernel-catalog.txt`**, and local **`bzImage*`** under `/data/linux/boot/` + `/user/system/boot/`. Rows with a URL **Download:** via HTTPS into a named cache (`bzImage-<id>`), then activate as **`bzImage`** on both boot slots (+ `ps4-kernel-id.txt`). On-disk rows activate without re-download. After activate/download the app opens the **Initramfs** picker.
8. **Initramfs pick / download** — **Initramfs** menu merges: built-in catalog (`InitramfsSelect.cpp`), optional **`/data/linux/boot/ps4-initramfs-catalog.txt`** (HTTPS URLs), and every local **`initramfs*.cpio.gz`** under `/data/linux/boot/` and `/user/system/boot/`. Confirm activates the chosen file as **`initramfs.cpio.gz`** (both boot slots + LKG) and records **`ps4-initramfs-id.txt`** plus a per-kernel map in **`ps4-initramfs-by-kernel.txt`**. Rows with a URL download via HTTPS then activate. Mac **`ps4-linux-sync`** uploads the live image, **`initramfs-baikal-multislot.cpio.gz`**, id/map, and the catalog file from `downloads/ps4-linux-baikal/` when present.
9. **Distro / install mode** — **Distro** = `psxitarch` (`Arch.img`) or **Ubuntu** (`Ubuntu.img` + `ubuntu.tar.xz`). **Install mode** = **Replace** (wipe target slot only) or **Allocate new slot** (second sparse image; sibling kept). Active boot slot: `ps4-linux-active-slot.txt`. See `docs/PS4-LINUX-UBUNTU-BAIKAL.md`.
10. **Disk size cache** — one file **`ps4-linux-disk-cache.txt`** under `/data/linux/boot/` holds free space + per-slot sizes; **Refresh** (Square) forces a re-scan.
11. **Boot stack check** — before kexec, app verifies **`bzImage`** (≥ 8 MB, ≤ ~22 MB / catalog range) and **`initramfs.cpio.gz`** (≥ 3 MB) under **`/data/linux/boot/`**. Mac: **`swift tools/ps4-linux-console-cycle.swift status`** prints the same sizes over FTP.

The app sends the loader via **GoldHEN port 9090/9021**, not in-process ELF (avoids CE-34878 when opening the system menu).

## Verify payloads

Kexec `.bin` must **not** begin with ELF magic. From Mac:

```bash
curl -s ftp://10.0.1.7:2121/data/payloads/linux-1024mb.bin | xxd -l 4
# Expect e9… or similar — NOT 7f45 4c46
```

## Related

- **`docs/PS4-LINUX-PAYLOAD-LAUNCH.md`** — PayLoader, VRAM, GoldHEN version
- **`docs/PS4-LINUX-LOADER-PKG.md`** — PKG install and updates

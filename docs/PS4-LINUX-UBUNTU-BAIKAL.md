# Ubuntu for Baikal (multi-slot)

Real **Ubuntu 24.04 LTS + XFCE** rootfs alongside (or replacing) psxitarch on the internal HDD.

## Disk model

Linux lives in **sparse image files** on Orbis UFS (not GPT partitions):

| Slot | Image | Archive |
|------|-------|---------|
| `psxitarch` | `/user/home/Arch.img` | `arch.tar.xz` (system/boot, else home/data) |
| `ubuntu` | `/user/home/Ubuntu.img` | `ubuntu.tar.xz` (system/boot, else `/user/home` or `/data/linux/boot`) |

If GoldHEN refuses `STOR` to `/user/system/boot`, sync mirrors `ubuntu.tar.xz` to `/user/home/` and `/data/linux/boot/`; `ps4_slot_resolve_archive` picks the first usable copy.

Active boot slot: `ps4-linux-active-slot.txt` (`psxitarch` \| `ubuntu`) under `/data/linux/boot/` and `/user/system/boot/`.

### Disk cache (Orbis app)

One file: **`/data/linux/boot/ps4-linux-disk-cache.txt`**

Stores HDD free/total (`statvfs` on `/user`) plus precise `Arch.img` / `Ubuntu.img` **logical** and **on-disk** byte sizes. Menu **Refresh** / Square force-reprobes and rewrites the cache; normal open uses the cache when present.

## Install modes (PS4 Linux app)

1. **Replace existing** — wipe the **target** slot image only; sibling slot kept.
2. **Allocate new slot** — create `Ubuntu.img` at chosen GB size; leave `Arch.img` intact.

Markers written before kexec:

- `ps4-linux-distro.txt` = `ubuntu` \| `psxitarch`
- `ps4-linux-install-mode.txt` = `replace` \| `new_slot`
- `ps4-linux-launch-intent.txt` = `install` \| `reinstall` \| `boot`
- `ps4-install-gb.txt` = size for the **target** image

## Build the archive (Mac)

```bash
bash scripts/build-ubuntu-baikal-rootfs.sh
# → downloads/ps4-linux-baikal/ubuntu.tar.xz
```

**Fast path (Mac, recommended):** noble cloud rootfs + file customize (no Rosetta apt). Lean XFCE installs on first boot via `ubuntu-baikal-firstboot-ps4.sh`:

```bash
# Produced by scripts/build-ubuntu-baikal-rootfs.sh (cloud) or the fast packer
# → downloads/ps4-linux-baikal/ubuntu.tar.xz (~215 MB)
ls -lh downloads/ps4-linux-baikal/ubuntu.tar.xz
```

**Native on console** (optional full apt customize + new_slot in one shot):

```bash
bash scripts/build-ubuntu-baikal-on-ps4.sh psxita@10.0.1.11 50
```

**HW validate new slot** (preserves `Arch.img`):

```bash
bash scripts/linux-postinstall/hw-validate-ubuntu-new-slot.sh psxita@10.0.1.11 50
```

Docker full customize (`PS4_UBUNTU_ROOTFS_METHOD=cloud`) is slow under Rosetta; debootstrap often fails with `tar failed` on Apple Silicon.

Default user: **`ps4linux` / `ps4linux`** (change after first boot).

## Sync / upload

```bash
swift tools/ps4-linux-sync.swift prepare
swift tools/ps4-linux-sync.swift upload   # needs GoldHEN FTP (Orbis)
```

`upload` always ships `arch.tar.xz`; ships `ubuntu.tar.xz` when present.

## Kernel / Mesa notes

Baikal currently boots **feeRnt 5.4.247 neocine** (+ MTS LAN work). Ubuntu userspace may need a newer Baikal kernel for full Mesa/amdgpu; networking and XFCE should still come up for bring-up. Prefer **new_slot** until Ubuntu is confirmed.

## First-boot postinstall

On Ubuntu, `scripts/linux-postinstall/ubuntu-baikal-firstboot-ps4.sh` runs when `/etc/ps4-linux/first-boot` is `pending` (NM, SSH, locale). Gate: `/etc/os-release` `ID=ubuntu`.

## Hardware staging (2026-12-16)

Validated on console without wiping psxitarch:

- `Arch.img` still **100 GiB** (`107374182400`) — untouched
- `Ubuntu.img` **absent** — ready for app **Allocate new slot**
- `ubuntu.tar.xz` staged at `/user/home/ubuntu.tar.xz` and `/data/linux/boot/` (214 MB cloud-fast)
- initramfs **rev 10** on `/data/linux/boot` + `/user/system/boot` (multi-slot + archive resolve)
- Markers on `/data/linux/boot`: `distro=ubuntu`, `install-mode=new_slot`, `gb=50`, `intent=boot`

Next on TV: PS4 Linux app → Distro **Ubuntu** → **Allocate new slot** (50 GB) → Install → confirm `Arch.img` remains → Boot Ubuntu → Boot back to psxitarch.

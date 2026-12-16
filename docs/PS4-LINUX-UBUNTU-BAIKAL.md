# Ubuntu for Baikal (multi-slot)

Real **Ubuntu 24.04 LTS + XFCE** rootfs alongside (or replacing) psxitarch on the internal HDD.

## Disk model

Linux lives in **sparse image files** on Orbis UFS (not GPT partitions):

| Slot | Image | Archive |
|------|-------|---------|
| `psxitarch` | `/user/home/Arch.img` | `arch.tar.xz` |
| `ubuntu` | `/user/home/Ubuntu.img` | `ubuntu.tar.xz` |

Active boot slot: `ps4-linux-active-slot.txt` (`psxitarch` \| `ubuntu`) under `/data/linux/boot/` and `/user/system/boot/`.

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

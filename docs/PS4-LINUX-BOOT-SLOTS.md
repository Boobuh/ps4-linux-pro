# PS4 Linux boot slots (never split again)

## Canonical paths

| Role | Path |
|------|------|
| **LIVE** (kexec) | `/data/linux/boot/initramfs.cpio.gz` + `bzImage` |
| **HDD mirror** (GoldHEN FTP / heal) | `/user/system/boot/initramfs.cpio.gz` (+ same heal scripts) |
| **LKG** | `…/initramfs.cpio.gz.known-good` on **both** slots |
| Health / loop | `ps4-boot-health`, `ps4-boot-loop-count` on **both** |

After every Mac `sync` / `upload`, all four initramfs destinations and both `bzImage` copies must be the **same size**. `swift tools/ps4-linux-sync.swift verify-slots` enforces this.

## Bug that caused “boot error then animation continued”

1. `warn` mode painted the **FAILED** banner then returned → splash restarted.
2. Failsafe compared LKG to the **HDD mirror** while LIVE was already newer.
3. Mac left `health=BOOTING` or only one slot updated → next boot hit failsafe.

## Never-again rules

- `warn` = status line only (see `check-failsafe-warn-never-fail-banner.sh`).
- Failsafe cmps **LIVE only**; newer LIVE is kept and promoted to LKG/HDD.
- Sync **always** mirrors LIVE+HDD+LKG and sets `SUCCESS` / loop `0` (never leave `BOOTING` from Mac).
- Do **not** manually set `ps4-boot-health=BOOTING` from the Mac except mid-debug with an immediate re-sync after.

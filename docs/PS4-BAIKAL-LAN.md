# PS4 Pro Baikal — built-in Ethernet (LAN SSH)

## Current status

| Item | State |
|------|--------|
| Live kernel | **`5.4.247-neocine-1.1-mts`** — `ps4_gbe` bound, **`eth0` UP** (proven 2026-12-17, e.g. `10.0.1.7`) |
| Wi‑Fi SSH | Works when `mlan0` up (e.g. `10.0.1.11`); may stay down while cable owns the route |
| Userspace | NM `ps4-ethernet`, `ps4-dual-net.service`, LAN tray |
| Built / activated | Mac `downloads/ps4-linux-baikal/bzImage-neocine-1.1-mts` (~8.8 MB) on both boot slots; activate helpers: `scripts/ftp-activate-neocine-mts.sh`, `scripts/activate-neocine-mts-bzimage.sh` |

Probe anytime:

```bash
/usr/local/sbin/ps4-baikal-lan-status.sh
```

## Why userspace cannot “fix” it

Baikal GBE is **MTS** silicon (Orbis `if_mts`), **not** Marvell Yukon.

- Linux **`sky2`** (built-in on neocine) is the Yukon driver → wrong chip; it never claims `90d8`.
- Forcing Synopsys/`stmmac` on this BAR is known to **oops** (BAR too small).
- Almost all `CONFIG_NET_VENDOR_*` / USB ethernet options are off → no USB-dongle fallback on this bzImage either.

Until an **MTS / `ps4_gbe`** driver is in the running kernel, there is no interface to assign an IP → **LAN SSH is impossible**.

## Real fix (kernel)

Vendored driver (Slim-proven; Pro not claimed tested by upstream):

- `vendor/ps4-mts-linux-driver/` — [Gcsman110/ps4-mts-linux-driver](https://github.com/Gcsman110/ps4-mts-linux-driver)
- Targets **5.4.247 `ps4-linux` lineage** (same family as neocine)
- Needs tree patches: `bpcie` glue + SATA PHY (see that repo’s `patches/`)
- Enable `CONFIG_PS4_GBE` / build `ps4_gbe` into `bzImage` (or as a module with matching headers)

After a kernel with `eth0`:

1. Plug Ethernet to the router  
2. Boot — `ps4-dual-net` / NM `ps4-ethernet` should DHCP  
3. SSH to the Ethernet IP (Wi‑Fi can stay up; dual-net is fail-safe)

## Do not

- Bind `sky2` / `stmmac` to `104d:90d8` on a live console  
- `nmcli networking off` / flush Wi‑Fi while debugging over SSH  
- Expect Arch packages alone to create `eth0`

## Related

- `docs/PS4-BOOT-STATE.md` — “Expect built-in LAN on neocine” never-again  
- `docs/PS4-HDMI-CEC.md` — same kernel pipeline for Bravia Sync (`ps4_cec` scaffold)  
- `scripts/linux-postinstall/enable-dual-net-ps4.sh`  
- Tray: `ps4-lan-tray-applet.py` (shows off until a real eth device exists)

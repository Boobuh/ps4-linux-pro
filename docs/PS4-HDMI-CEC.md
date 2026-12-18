# PS4 Pro Baikal — HDMI CEC (Bravia Sync under Linux)

## Analogy to LAN (`ps4_gbe`)

| | Built-in Ethernet | HDMI CEC / Bravia Sync |
|--|-------------------|------------------------|
| Problem | No `eth0` on stock neocine | No `/dev/cec*` → TV never sees “Device Link” |
| Wrong fix | Bind `sky2` / Arch packages | `cec-utils` alone / HPD `force` loops |
| Real fix | Kernel driver on MTS silicon | Kernel **CEC adapter** on MN864729 |
| How we ship | `neocine-1.1-mts` + `CONFIG_PS4_GBE` | Same tree → `neocine-1.1-mts-cec` (planned) + `CONFIG_PS4_CEC` |
| Proven | **2026-12-17** `eth0` UP | **2026-12-18** `/dev/cec0` on `-mts-cec` (adapter); TV Sync TX open |

LAN succeeded because [Gcsman110/ps4-mts-linux-driver](https://github.com/Gcsman110/ps4-mts-linux-driver) already existed. CEC has **no** equivalent upstream driver — but neocine already talks to the same Panasonic bridge.

## Hardware path (why this is doable)

```
Gladius DP ──► MN864729 (DP→HDMI) ──► HDMI plug (+ CEC wire)
                      ▲
                      │ ICC major 0x10 (I2C command queue)
                 Baikal / Belize EMC
```

- Video modeset: in-tree `drivers/gpu/drm/amd/amdgpu/ps4_bridge.c` (already on `neocine-1.1-mts`).
- Generic ICC SMBus: `drivers/ps4/icc/i2c.c` → Linux adapter name **`icc`** (slave addr + reg).
- Orbis / EMC CEC: fail0verflow [PS4 Aux Hax 4: Belize via CEC](https://fail0verflow.com/blog/2018/ps4-cec/) — MN864729 CEC FIFO over I2C (Aeolia firmware used slave **`0x7A`**, regs `0x61`–`0x63` RX; IRQ page on `0x10`). Linux must drive those regs (or an ICC “enable Device Link” service) itself; EMC’s Orbis CEC task is **not** running under Linux.

`CONFIG_DRM_DP_CEC` (amdgpu DP AUX tunneling) is **off** and would not help here — there is no DP-to-HDMI dongle; the bridge is on-board.

## Current status

| Item | State |
|------|--------|
| Live kernel | **`5.4.247-neocine-1.1-mts-cec`** (2026-12-18) — picture OK |
| `/dev/cec0` | **Yes** after `insmod cec` + `ps4-cec` (modules under `/lib/modules/…/extra/`) |
| Probe | `scripts/linux-postinstall/ps4-hdmi-cec-probe.sh` → `CEC_USERSPACE=yes` |
| ICC bus | **`i2c-0` = `icc`**. Driver binds **0x3d**; dmesg `MN864729 CEC` RX idle zeros |
| TV Sync | **Not proven** — `cec-ctl` TX/`--playback` **wedged console** 2026-12-18 (power-hold). Driver default `tx_hw=0` (soft-NACK). Helper: `ps4-cec-tv-switch.sh` (hard timeouts, no `--playback`) |
| Recovery today | `ps4-hdmi-mode-bounce.sh` (720p↔1080p) — never ask to unplug |
| Driver | `vendor/ps4-mn864729-cec/` — RX poll (f0f 0x61–63) + TX via writable 0x50 window (module params) |
| Build gates | `check-ps4-cec-prebuild.sh` → Docker `build-neocine-mts-cec.sh` → `CLEAN_ps4_cec=1` / `CLEAN_ps4_tree=1` / `NOUNUSED_OK` |
| Orbis app | PKG **0.7.213** — catalog-first size check so 7.8 MiB CEC bzImage is not “bad size” |

## Implementation ladder (same discipline as LAN)

1. **Probe on Arch** — confirm `i2c` adapter `icc` exists; scan/read `0x7A` / `0x3D` (7-bit) CEC regs; dump ELD. Safe.
2. **Enable CEC core** in bzImage — `CONFIG_MEDIA_CEC_SUPPORT`, `CONFIG_CEC_CORE`, char device (still empty until step 3).
3. **`ps4_cec` adapter** — `cec_allocate_adapter` + adap ops that `i2c_smbus_*` (or bridge `cq_*`) TX/RX; create `/dev/cec0`.
4. **Userspace** — `cec-ctl --playback -S`, then `--active-source` / `--image-view-on` after modeset / bounce.
5. **Product** — optional heal: on ELD/`monitor_name` change or after bounce, claim Active Source (still keep bounce as hard recovery).

## Do not

- Expect Arch `libcec` / Pulse-Eight dongle path to replace on-board Sync (different hardware).
- Re-enable continuous HDMI `force` / HPD spam (`ps4-never-freeze-linux.mdc`).
- Flash an unproven CEC bzImage over the only LAN/SSH path without a Wi‑Fi fallback plan.
- Claim Sync works without Lightshot / TV Bravia list proof.

## Related

- `docs/PS4-BOOT-STATE.md` — Orbis vs Linux HDMI
- `docs/PS4-BAIKAL-LAN.md` — MTS/`ps4_gbe` precedent
- `scripts/build-neocine-mts-gbe.sh`, `scripts/activate-neocine-mts-bzimage.sh`

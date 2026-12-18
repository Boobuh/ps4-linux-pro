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

## How Orbis handles CEC (this is the SoT)

Orbis does **not** bit-bang CEC from the Gladius APU. Device Link / Bravia Sync is an **EMC firmware job**:

1. User enables **Settings → System → HDMI Device Link** (Bravia Sync).
2. EMC runs `cec_task` (see fail0verflow [PS4 Aux Hax 4](https://fail0verflow.com/blog/2018/ps4-cec/)).
3. EMC I2C-reads/writes the Panasonic bridge at slave **`0x7A`** (7-bit **`0x3D`**):
   - **RX:** `0x61` FIFO, `0x62` total remaining, `0x63` msg len, `0x69` err
   - **IRQ page `0x10`:** status/mask (`0xf2` / `0xf4` / `0xf7` / …) — `HDMI_INTRID_CECRX`
4. EMC UART debug also exposes `cec`, `hdmir`, `hdmiw`, `hdmis`, `hdmistate` ([psdevwiki Southbridge](https://www.psdevwiki.com/ps4/Southbridge)) — useful for reverse-engineering, not used under Linux.
5. APU only talks to EMC over **ICC**; EMC owns the MN864729 bus while Orbis is up.

**TX register map for MN864729 is still unpublished.** f0f’s emulator only implemented RX + IRQ clear. Any “kick at `0x8f`” under Linux is a **heuristic** — proven to wedge ICC (2026-12-18).

## Hardware path under Linux

```
Gladius DP ──► MN864729 (DP→HDMI) ──► HDMI plug (+ CEC wire)
                      ▲
                      │ ICC major 0x10 (I2C command queue, shared mutex, ~15s timeout)
                 Baikal / Belize EMC
```

- Video modeset: in-tree `drivers/gpu/drm/amd/amdgpu/ps4_bridge.c` (already on `neocine-1.1-mts`).
- Generic ICC SMBus: `drivers/ps4/icc/i2c.c` → Linux adapter name **`icc`**.
- Under Linux, EMC’s Orbis `cec_task` is **not** running — we drive the same I2C map ourselves via ICC. A bad write that stalls EMC’s I2C engine blocks the ICC mutex → D-state pile (`cec-ctl`, `ps4_cec`, anything else on ICC).

`CONFIG_DRM_DP_CEC` (amdgpu DP AUX tunneling) is **off** and would not help here — there is no DP-to-HDMI dongle; the bridge is on-board.

## Current status

| Item | State |
|------|--------|
| Live kernel | **`5.4.247-neocine-1.1-mts-cec`** (2026-12-18) — picture OK |
| `/dev/cec0` | **Yes** after `insmod cec` + `ps4-cec` (modules under `/lib/modules/…/extra/`) |
| Probe | `scripts/linux-postinstall/ps4-hdmi-cec-probe.sh` → `CEC_USERSPACE=yes` |
| ICC bus | **`i2c-0` = `icc`**. Driver binds **0x3d**; dmesg `MN864729 CEC` RX idle zeros |
| RO dump (2026-12-18) | RX `0x61–69` idle `0`; window `0x50–0x5f` / `0x80` / `0x8d` / `0x8f=0x01` non-zero — map not decoded |
| TV Sync | **Not proven on wire.** 2026-12-18: **`tx_mode=1` fill-only** ran Image View On / Active Source **without D-state** (LA still “Not Allocated”). Any **`tx_mode=2` / kick** (incl. candidates `0x58`/`0x80`/…) still **wedges ICC** → SSH dies until power-hold. Default **`tx_mode=0`**. |
| Helpers | `ps4-cec-tv-switch.sh`, `ps4-cec-tx-fill-probe.sh` (fill-only; never kick) |
| Recovery today | `ps4-hdmi-mode-bounce.sh` (720p↔1080p) — never ask to unplug |
| Driver | `vendor/ps4-mn864729-cec/` — RX poll (f0f) + **async** TX workqueue; `tx_mode` 0/1/2 |
| Build gates | `check-ps4-cec-prebuild.sh` → Docker `build-neocine-mts-cec.sh` → `CLEAN_ps4_cec=1` / `CLEAN_ps4_tree=1` / `NOUNUSED_OK` |
| Orbis app | PKG **0.7.213** — catalog-first size check so 7.8 MiB CEC bzImage is not “bad size” |

### `tx_mode` (replaces bare `tx_hw`)

| Value | Behavior |
|------:|----------|
| **0** (default) | Soft-NACK — no MN864729 TX writes |
| **1** | Fill heuristic data+len regs only (**no kick**) — discovery |
| **2** | Fill + kick (`tx_kick_reg`, default `0x8f` **UNPROVEN**) — do not use live until map proven |

Legacy `tx_hw=1` still forces mode 2 for old scripts; prefer `tx_mode=`.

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

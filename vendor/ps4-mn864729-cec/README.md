# ps4-mn864729-cec (scaffold)

Kernel CEC adapter for the Panasonic **MN864729** on PS4 Baikal/Belize, aimed at `feeRnt` / neocine **5.4.247** (same lineage as `ps4_gbe`).

## Goal

Expose `/dev/cec0` so userspace (`cec-ctl`) can do Bravia Sync / Active Source — parallel to how `vendor/ps4-mts-linux-driver` gave us `eth0`.

## Status

**Adapter live** on `-mts-cec` (`/dev/cec0`). RX uses f0f regs; TX defaults to **soft-NACK** (`tx_mode=0`). Orbis owns CEC in **EMC firmware** — see `docs/PS4-HDMI-CEC.md`. Heuristic kick (`tx_mode=2` / `0x8f`) wedges ICC; do not use until the TX map is proven.

## Layout

| Path | Role |
|------|------|
| `driver/ps4_cec.c` | CEC adapter stub (i2c client on ICC bus) |
| `driver/Kconfig` / `Makefile` | `CONFIG_PS4_CEC` |
| `docs` → see repo `docs/PS4-HDMI-CEC.md` | Architecture + ladder |

## Build

```bash
bash scripts/build-neocine-mts-cec.sh
# → build/neocine-mts/out/bzImage  (LOCALVERSION=-neocine-1.1-mts-cec)
```

Copies `ps4_cec.c` → `drivers/ps4/ps4-cec.o` (next to ICC), enables `CONFIG_PS4_CEC` + CEC core. **Do not activate/flash** until Arch probe confirms ICC I2C map and you keep Wi‑Fi SSH as fallback.

## References

- In-tree: `ps4_bridge.c`, `drivers/ps4/icc/i2c.c` (`apcie_icc_cmd` / `bpcie_icc_cmd` major `0x10`)
- f0f: <https://fail0verflow.com/blog/2018/ps4-cec/> (CEC I2C regs on MN864729)

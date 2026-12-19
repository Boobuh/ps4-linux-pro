# MN864729 CEC TX — guess map (no UART)

**Console:** Baikal Pro. **Bus:** ICC SMBus `@0x3d` (Orbis `I2c*(…, 0x7A, reg)`).  
**Rule:** guess offline / RO / `tx_mode=1` only. **Never** `tx_mode=2` until a row is proven.  
Baikal EMC FW is encrypted (no public keys) — this map is all we can invent without UART/I2C sniff.

## Mental model

```text
CEC message bytes ──► [TX DATA window] ──► [LEN] ──► [KICK / START] ──► wire
                         ↑ known-ish          ↑ guess      ↑ UNKNOWN (wedges if wrong)
RX path (f0f, proven):  FIFO 0x61  TOTAL 0x62  LEN 0x63  ERR 0x69
IRQ page (CQ 0x10):     status/mask 0xf2/f4/f7/ff — CECRX bit 0x10; TX-done bit unknown
```

Same pattern as ADV7511 / DW-HDMI (different chips): **fill → length → start bit**. Orbis uses that class of sequencer; we do not know MN864729’s start reg.

## Register zones @ SMBus `0x3d` (from live RO + write-restore)

| Zone | Offsets | Access | Best guess |
|------|---------|--------|------------|
| TX data | `0x50`–`0x58` | W | Message payload (driver `tx_data_base=0x50`) |
| TX len / ctl nibble | `0x59`–`0x5b` | W | **Len @ `0x59`** (driver default); `0x5a/0x5b` may be flags/retry |
| ASCII-looking | `0x5c`–`0x5f` | W | Was `Qinu`/`…` — likely **not** CEC payload (OSD/name leftovers?) — avoid as kick |
| RX (f0f) | `0x61`–`0x63`, `0x69` | R | Do not write |
| Mid gap | `0x60`, `0x64`–`0x6f` | mostly R | Leave alone |
| Misc | `0x80` | W | Value `0x74` — unknown; **not** CQ page `0x80` |
| Sticky | `0x8c` | R | `0x53` |
| Ctrl-ish | `0x8d` | W | `0x03` — possible mode/enable nibble |
| Sticky | `0x8f` | W | `0x01` — **default kick guess; PROVEN WEDGE** |

CQ page `0x80` ≠ this SMBus map. IRQ useful only as **observer** (`CQ 0x10f7` for CECRX); do not CQ-WRITE.

## Hypotheses ranked (what to guess next)

| ID | Hypothesis | Evidence | Safe test | Risk if kicked |
|----|------------|----------|-----------|----------------|
| H0 | Soft path only | Default | `tx_mode=0` | None |
| H1 | Data=`0x50+`, len=`0x59`, **no kick** | Fill-only OK 2026-12-18 | `tx_mode=1` | None (no wire) |
| H2 | Kick = **set bit0 @ `0x8f`** | Heuristic + ADV-like “start bit” | **Banned** — wedged ICC | Power-hold |
| H3 | Kick = **toggle `0x8f`** (clear then set, or pulse) | `0x8f` writable; idle `0x01` | Banned until Orbis sniff | High |
| H4 | Kick = bit in **`0x8d`** (e.g. bit0/1) not `0x8f` | Nearby writable ctrl | Ban live kick; RO watch only | High |
| H5 | Kick = write **len last** with bit7 set (`0x59 = len\|0x80`) | Some bridges encode “go” in len | **Driver:** `tx_mode=1 tx_fill_variant=1` (no kick reg) | Medium if bit triggers HW |
| H6 | Kick = write **`0x5a` or `0x5b`** after len | Extra W bytes next to len | **Driver:** `tx_mode=1 tx_fill_variant=2` (`tx_aux_reg=0x5a tx_aux_val=1`) | Medium |
| H7 | Need **LA / logical addr reg** before TX | LA stayed unallocated | Soft: find LA map via RO diff under Orbis… needs sniff | — |
| H8 | Need **IRQ unmask** on page `0x10` before TX | f0f RX uses IRQ; TX may too | CQ **READ** only for now | CQ WRITE = unknown |
| H9 | TX is **EMC-only** (`hdmiw` / `cec_task`); Linux SMBus can fill but never start | Orbis owns sequencer | Explains fill OK + all kicks wedge | Accept until UART |
| H10 | Wrong **slave** for TX (e.g. alt 7-bit) | Probe on `0x40` mostly empty | RO scan other ACK addrs — careful | Bus noise |

## Guess workflow without UART

```mermaid
flowchart TD
  A[tx_mode=0 soft] --> B[CQ RO IRQ 0x10 idle]
  B --> C[tx_mode=1 fill 0x50+ / len 0x59]
  C --> D{TV switched?}
  D -->|yes| E[Impossible without kick — log miracle]
  D -->|no| F[Diff SMBus 0x50-0x8f after fill]
  F --> G[Propose ONE new fill-only variant H5/H6]
  G --> H{Still no Sync}
  H --> I[Stop live guesses]
  I --> J[H9: wait Orbis UART or I2C sniff]
  J --> K[Diff Orbis TX writes → proven kick]
  K --> L[tx_mode=2 with THAT reg only]
```

### Driver module params (`ps4_cec.ko`)

| Param | Default | Meaning |
|-------|---------|---------|
| `tx_mode` | 0 | 0=soft, 1=fill, **2=kick (banned live)** |
| `tx_fill_variant` | 0 | 0=plain len@`0x59`; **1=H5** `len\|0x80`; **2=H6** aux after len |
| `tx_aux_reg` / `tx_aux_val` | `0x5a` / `1` | Used only when `tx_fill_variant=2` and `tx_mode=1` |

Live ladder: `scripts/linux-postinstall/ps4-cec-instigate-safe.sh` (CQ RO → SMBus RO window → fill baseline → H5/H6 → back to `tx_mode=0`). Gate: `scripts/check-ps4-cec-fill-variant.sh`.

### Allowed without UART

1. **RO dumps** (SMBus via driver unbound carefully, or CQ READ limited windows).
2. **`tx_mode=1` fill-only** variants that only touch `0x50`–`0x5b` (one change at a time).
3. **Compare** fill-before/after register windows; watch `CQ 0x10f7` for any IRQ edge (READ).
4. **Document** candidates into this table; do not arm kick.

### Forbidden without UART proof

- Any `tx_mode=2` / `tx_hw=1`
- Kick candidates already tried: `0x8f`, and prior bit-poke lists that wedged
- CQ WRITE / MASK / WAIT_* / full page-scan
- Retarget TX to CQ `0x80xx`
- Pacman/`nmcli`/HDMI force while “testing CEC”

## Best current guess (honest)

| Piece | Guess | Confidence |
|-------|-------|------------|
| Data base | `0x50` | Medium-high |
| Length | `0x59` | Medium |
| Kick | **unknown** — not `0x8f` as used | Low; H9 plausible |
| Why kicks wedge | Wrong reg → EMC I2C engine WAIT / mutex ~15s | High |

**Working theory:** Linux can stage the TX FIFO; **start is either a different ctrl bit or an EMC-side action** Orbis never exposes on the same SMBus poke we tried. Without UART/sniff, stop escalating kicks; only refine **fill-only** (H5/H6) if you must poke live.

## Params to try later (fill-only)

```text
# baseline (already safe)
tx_mode=1 tx_data_base=0x50 tx_len_reg=0x59

# H5 — only if explicitly testing fill variants (still tx_mode=1, no kick path):
#   after push, write len|0x80 to 0x59  → needs tiny driver tweak or one-shot i2c tool
# H6 — write 0x5a=0x01 after len (one-shot), then soft restore
```

Wire any new fill variant behind a **new** mode or script flag — never reuse `tx_mode=2`.

## Related

- `docs/PS4-HDMI-CEC.md` — experiment log + offline hunt
- `scripts/linux-postinstall/ps4-cec-orbis-tx-capture-notes.md` — UART playbook (Baikal)
- `.cursor/rules/ps4-cec-experiment-log.mdc`

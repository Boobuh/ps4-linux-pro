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

### Two ICC views of the same chip (2026-12-18 CQ RO)

| Path | Addressing | Used by | CEC relevance |
|------|------------|---------|---------------|
| **SMBus** (`drivers/ps4/icc/i2c.c` → `i2c-0`/`icc`) | 7-bit slave **`0x3d`** + **8-bit** reg | Orbis `I2cRead(…, 0x7A, reg)`; `ps4_cec` | RX `0x61–69`; writable TX window `0x50–0x5f`; `0x8f` kick **unproven** |
| **CQ** (`ps4_bridge.c` cmdqueue) | **16-bit** `page:offset` via ICC maj `0x10` | amdgpu modeset | Video/HDCP/`0x70xx`; **IRQ page `0x10`** |

f0f’s FPGA emulator labeled banks `0x10` (IRQ) and `0x80` (“cec buffers”). Live CQ RO (`ps4-cec-cq-ro-probe.py`) **proved**:

- Userspace CQ via **`/dev/icc`** (chrdev major **73** / `'I'`; `mknod` — no udev node) works: `0x7008` HPD, `0x7005` TSYSCTRL=`0x80`.
- **IRQ page `0x10`** matches f0f: `0x10fa=0x0f`, `0x10fc=0x50`, `0x10ff=0xd0`; `0x10f7` idle `0` (no `HDMI_INTRID_CECRX`).
- **CQ page `0x80` ≠ SMBus `@0x3d` flat map** (SMBus `0x50=0xed` vs CQ `0x8050=0x00`). Do **not** retarget `ps4_cec` TX to CQ `0x80xx` from that alone.
- **NEVER-AGAIN:** full CQ page-scans (256×N reads) pile ICC waiters into **D-state**. Keep RO probes to anchors + `0x10f0–0x10ff` + a small `0x80` window — **one shot only**: looping those reads every 2 s hung the PS4 (2026-12-22, `PS4-HDMI-INPUT-SWITCH.md`).

EMC blobs in `tmp/ps4-ic-fw` are encrypted — no plaintext `hdmiw`/TX map offline.

## Hardware path under Linux

```
Gladius DP ──► MN864729 (DP→HDMI) ──► HDMI plug (+ CEC wire)
                      ▲
                      │ ICC major 0x10 (SMBus 8-bit @0x3d  +  CQ 16-bit page:off)
                      │ shared mutex, ~15s timeout
                 Baikal / Belize EMC
```

- Video modeset: in-tree `drivers/gpu/drm/amd/amdgpu/ps4_bridge.c` (already on `neocine-1.1-mts`).
- Generic ICC SMBus: `drivers/ps4/icc/i2c.c` → Linux adapter name **`icc`**.
- Under Linux, EMC’s Orbis `cec_task` is **not** running — we drive the SMBus CEC map via ICC. A bad write that stalls EMC’s I2C engine blocks the ICC mutex → D-state pile (`cec-ctl`, `ps4_cec`, anything else on ICC).

`CONFIG_DRM_DP_CEC` (amdgpu DP AUX tunneling) is **off** and would not help here — there is no DP-to-HDMI dongle; the bridge is on-board.

## Current status

| Item | State |
|------|--------|
| Live kernel | **`5.4.247-neocine-1.1-mts-cec`** (2026-12-18) — picture OK |
| `/dev/cec0` | **Yes** after `insmod cec` + `ps4-cec` (modules under `/lib/modules/…/extra/`) |
| Probe | `scripts/linux-postinstall/ps4-hdmi-cec-probe.sh` → `CEC_USERSPACE=yes` |
| ICC bus | **`i2c-0` = `icc`**. Driver binds **0x3d**; dmesg `MN864729 CEC` RX idle zeros |
| CQ RO (2026-12-18) | `/dev/icc` CQ path **proven** (dirty session + **clean Boot reconfirm**); IRQ `0x10` matches f0f; CQ `0x80` ≠ SMBus CEC — dumps `tmp/ps4-cec-cq-ro-probe.txt`, `tmp/ps4-cec-cq-ro-probe-cleanboot.txt` |
| SMBus RO dump | RX `0x61–69` idle `0`; window `0x50–0x5f` / `0x80` / `0x8d` / `0x8f=0x01` — **TX start still unknown** |
| TV Sync | **Not proven on wire.** **`tx_mode=1` fill-only** OK (no wedge). Any **`tx_mode=2` / kick** wedges ICC → power-hold. Default **`tx_mode=0`**. |
| Clean Boot soft session | 2026-12-18 ~09:52: `insmod` cec+ps4_cec `tx_mode=0` → `/dev/cec0`; CQ RO OK; phys `1.0.0.0`; **D=0**; Lightshot desktop OK — see **Experiment log** below |
| Helpers | `ps4-cec-instigate-safe.sh` (ladder); `ps4-cec-smbus-ro-window.sh`; `ps4-cec-tx-fill-probe.sh` (fill-only); **`ps4-cec-cq-ro-probe.sh`** (CQ READ only); `ps4-cec-tv-switch.sh` |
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

## Experiment log (2026-12-18) — keep / do not re-run banned paths

Chronology of live discovery on Baikal Pro (`.7` / `.11`). Goal: Bravia Sync TV input switch via MN864729 CEC.

| Step | What we did | Result |
|------|-------------|--------|
| Adapter | `-mts-cec` + `cec.ko` + `ps4-cec.ko` → `/dev/cec0` @ ICC `0x3d` | **Works** |
| Soft TX | `tx_mode=0` (default) | Safe; soft-NACK |
| Fill-only | `tx_mode=1` + Image View On / Active Source (no kick) | **Non-wedging**; LA still unallocated; **no TV Sync** |
| Kick | `tx_mode=2` / `tx_hw=1` / kick `@0x8f` and other candidates | **Wedges ICC** → D-state → SSH death → **power-hold** |
| SMBus RO/WR probe | Writable `0x50–0x5f`, `0x8d`, `0x8f`; RX `0x61–69` RO idle | Map heuristic only; kick still unknown |
| CQ RO via `/dev/icc` | `mknod` maj 73; READ anchors `0x7008`/`0x7005`; IRQ `0x10f0–0x10ff` | **Proven**; f0f IRQ constants match (`0xfa=0x0f`, `0xfc=0x50`, `0xff=0xd0`) |
| CQ vs SMBus | Compare page `0x80` to SMBus `@0x3d` | **Not the same space** — do not retarget TX to CQ `0x80xx` |
| CQ page-scan | Full 256-page fingerprint scan | **NEVER-AGAIN** — piles D-state |
| EMC FW offline | `tmp/ps4-ic-fw` blobs | Encrypted; no plaintext `hdmiw`/TX map |
| Sick rootfs reboot | `/usr/local/sbin/ps4-orbis-reboot.sh` EIO on dying `loop0` | **scp helper → `/tmp` + sysrq `b`** → Orbis (user-confirmed) |
| HDD check | Post-reboot e2fsck on Arch.img | Long; SSH returns after |
| Clean Boot soft | 09:52 load `tx_mode=0`; CQ RO reconfirm; phys `1.0.0.0`; Lightshot | Desktop OK; **D=0**; Sync still open |
| Instigate (repo) | `tx_fill_variant` H5/H6 in driver; `ps4-cec-instigate-safe.sh`; SMBus RO `0x50–0x8f` | **Offline + next live SSH** — no kick; run instigate when session stable |

**Still open:** proven TX start (kick) register/sequence — see **Offline TX map hunt** below.

Artifacts: `tmp/ps4-cec-cq-ro-probe.txt`, `tmp/ps4-cec-cq-ro-probe-cleanboot.txt`, `tmp/ps4-cec-rodump.txt`, `tmp/ps4-cec-i2c-txprobe.txt`.

## Guess map without UART

See **`docs/PS4-CEC-TX-GUESS-MAP.md`** — ranked hypotheses (H0–H10), safe fill-only variants, banned kicks, and the “EMC-only start” theory for Baikal.

## Offline TX map hunt (2026-12-18) — Orbis/EMC side

Goal: find MN864729 **TX start** (the write that actually puts CEC on the wire) without live `tx_mode=2`.

### Sources checked (no kick published)

| Source | What it gives | TX kick? |
|--------|---------------|----------|
| f0f [Aux Hax 4](https://fail0verflow.com/blog/2018/ps4-cec/) | `I2cRead(0x7A, 0x61/62/63/69)`; IRQ page `0x10` (`0xf2/f4/f7/ff`); FPGA emu page `0x80` = RX only | **No** — emulator `Write()` only clears IRQ; no TX regs |
| f0f [Aux Hax 1](https://fail0verflow.com/blog/2018/ps4-aeolia/) | EMC ucmd table: `cec`, `hdmir`, `hdmiw`, `hdmis`, `hdmistate` (`hdmiw` = A_AUTH) | Command names only — **no** register payloads |
| [psdevwiki Southbridge](https://www.psdevwiki.com/ps4/Southbridge) | Same ucmd list; God-Mode patch notes | No TX map |
| [psdevwiki MN864729](https://www.psdevwiki.com/ps4/MN864729) | Chip ID / package; WLOD notes | **No datasheet** |
| Panasonic public pages | Marketing “CEC / VIERA Link” for related MN8647xx | **No** register map |
| `tmp/ps4-ic-fw` EMC `.2bls` | Encrypted Baikal/Belize blobs | **No** plaintext `I2cWrite` / `[CEC] T:` |
| GitHub / public RE | No leaked `cec_task` TX decompile with `I2cWrite(0x7A, …)` kick | Empty |
| Analog ADV7511 guide (different silicon) | Pattern: fill TX data → set **transmit enable** bit | Analogy only — **not** MN864729 |

### What Orbis actually does (inferred, still incomplete)

1. Settings → **Enable HDMI Device Link** → APU tells EMC over ICC.
2. EMC `cec_task` owns CEC; talks MN864729 at **8-bit** `I2cRead/Write(iface, 0x7A, reg, …)` (same SMBus view as Linux `ps4_cec`).
3. UART `hdmiw` can poke HDMI encoder regs (needs **EMC UART + A_AUTH**) — that is the Orbis-side microscope for TX, not Linux `tx_mode=2`.

### Blocked without hardware / keys (this console = **Baikal**)

- **Decrypt Baikal EMC** — **no public Baikal EMC IPL/AES keys** (psdevwiki / PUPPRE: Aeolia ladder published; Belize incomplete; Baikal blank). `tmp/ps4-ic-fw/emc/*` stays ciphertext. Decrypting Aeolia/Belize (if keys appear) is only a **reference** for MN864729 TX patterns — not a drop-in for Baikal FW on this Pro.
- **EMC UART capture while Orbis TX** — needs soldered/probed southbridge UART, `uareq*` auth, `cec` log / `hdmiw` while Device Link sends Active Source (**best path on Baikal**).
- **I2C bus sniff** between EMC and MN864729 during Orbis Sync — logic analyzer on the bridge bus (hardware; revision-agnostic).

### Playbook when UART or sniff is available (still no Linux kick)

1. Orbis up, Device Link **ON**, TV on another input.
2. Auth EMC UART → enable CEC log if present (`cec` / chipcomm log).
3. Trigger TV input switch from Orbis; capture `[CEC] T:` lines and/or `hdmiw`/`hdmir` traffic.
4. Diff SMBus window `0x50–0x8f` (and IRQ `0x10`) before/after TX — map **fill + kick** from Orbis’s own writes.
5. Only then encode that sequence into `ps4_cec` and test with Soft→Fill→**proven** kick.

Until that capture exists: keep **`tx_mode=0`**, fill-only for buffer experiments, **never** re-run kick candidates.

## TO-DO (user 2026-12-23): Bravia Sync — auto-switch the TV to the PS4 like Orbis

User: "further investigate bravia sync and control over HDMI, it should autodetect when we switch to our
PS4 just like Orbis does." Goal: when Linux boots/wakes (or the user presses PS on a pad), the Bravia
switches its input to the PS4 (Image View On + Active Source), and TV remote / standby follow Sync.
Open threads, in safe order (respect **Do not** below — no `tx_mode=2`, no CQ writes, no page scans):
1. Re-read the 2026-12-18 experiment log and the Orbis/EMC map hunt; list what is still unknown (TX start
   register / CQ command for "send CEC frame").
2. Passive first: with Orbis running, capture what Orbis sends on input switch (CEC sniff on the HDMI pin
   or a Pulse-Eight adapter on another HDMI input of the Bravia) — gives the exact frames/timing.
3. Look for an EMC/ICC command that asks the EMC to send Active Source itself (Orbis does it via EMC, see
   "How Orbis handles CEC"), instead of driving MN864729 TX from Linux.
4. Only with a proven map: wire `cec-ctl --image-view-on/--active-source` into the HDMI wake bounce and the
   pad-PS-press path. Proof = the TV switching input on its own (TV or Lightshot), not register reads.

## Do not

- Expect Arch `libcec` / Pulse-Eight dongle path to replace on-board Sync (different hardware).
- Re-enable continuous HDMI `force` / HPD spam (`ps4-never-freeze-linux.mdc`).
- Flash an unproven CEC bzImage over the only LAN/SSH path without a Wi‑Fi fallback plan.
- Claim Sync works without Lightshot / TV Bravia list proof.
- Run **`tx_mode=2`**, heuristic kick writes, CQ **WRITE/MASK/WAIT_***, or **full CQ page-scans**.
- Retarget TX to CQ page `0x80` without a proven SMBus↔CQ match.
- Re-do the kick / page-scan experiments above “to see if it works now” without a new map proof.

## Related

- `docs/PS4-BOOT-STATE.md` — Orbis vs Linux HDMI
- `docs/PS4-BAIKAL-LAN.md` — MTS/`ps4_gbe` precedent
- `.cursor/rules/ps4-orbis-reboot-sick-rootfs.mdc` — `/tmp` Orbis reboot when rootfs EIO
- `scripts/build-neocine-mts-gbe.sh`, `scripts/activate-neocine-mts-bzimage.sh`

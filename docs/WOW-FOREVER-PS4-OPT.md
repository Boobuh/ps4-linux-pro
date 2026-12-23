# WoW Forever → playable 30+ FPS on PS4 Arch (Baikal Pro)

**Goal:** World of Warcraft: Forever at a steady **≥30 FPS** on this console.  
**Hardware (live):** Gladius `1002:9924`, Baikal southbridge, **~3.9 GiB RAM**, 1 GiB swap, Wine Staging **11.23** + GE-Proton **8-26** under `~/Games/`.  
**Install path:** `~/Games/battlenet/.../World of Warcraft/_forever_/` (download in progress as of 2026-12-17).  
**Honest ceiling:** Older retail/Classic on PS4 Linux was reported **~30–50 FPS** with drops in cities ([dionkill game-testing](https://dionkill.github.io/ps4-linux-tutorial/game-testing.html)). Forever adds heavy **GI / Secondary Lighting / Compute Effects** — expect **potato settings + 720p (or lower) + DX11/DXVK** as the only realistic path. CPU single-thread (Jaguar) often caps combat ~25–30 FPS even when GPU is free ([rtyker/ps4-linux-baikal](https://github.com/rtyker/ps4-linux-baikal)).

### Console probe (2026-12-17)

| Check | Result |
|-------|--------|
| Kernel | `5.4.247-neocine-1.1-mts` |
| GPU | Gladius (PCI display) |
| Vulkan ICDs | `radeon_icd.x86_64.json` + `radeon_icd.i686.json` present (**RADV available**); also `lvp_icd` (llvmpipe — do **not** use for Wow.exe) |
| VRAM total (sysfs) | **4294967296** (4 GiB) |
| VRAM used (idle sample) | ~86 MiB |

This note gathers **web + Blizzard forum + PS4Linux** guidance. It is **not** a claim that 30 FPS is already proven on Forever here.

**System-wide safe perf (RAM services, zram, bans):** [`PS4-ARCH-PERF-SAFE.md`](PS4-ARCH-PERF-SAFE.md).  
**Full optimize hub (forums + tiers after download):** [`PS4-ARCH-OPTIMIZE-PLAYBOOK.md`](PS4-ARCH-OPTIMIZE-PLAYBOOK.md).

---

## Reality check (this box)

| Constraint | Impact |
|------------|--------|
| **~4 GiB system RAM** | ForeverDB recommends **8 GiB** comfortable / **16 GiB** ideal with Battle.net closed. We are under that — **swap thrash will kill FPS** before GPU does. |
| **Shared VRAM (often ~2 GiB usable on Pro Linux)** | Texture Resolution / shadows must stay Fair/Low; pre-seed Config.wtf before first world entry. |
| **Jaguar 8c weak IPC** | City / multiplayer density is a **CPU** cliff (Blizzard forums: entity count, not just pixels). |
| **Battle.net CEF** | Launcher already forced soft-GL (`llvmpipe`). **Game must NOT inherit that** — RADV/Vulkan only for `Wow*.exe`. |
| **Rootfs EIO risk** | Agent writing to loop rootfs previously corrupted `/` — keep install/cache on **HDD prefix**, quit Agent when playing. |

---

## Ranked levers (do in this order)

### 1. Memory headroom (non-negotiable)

- Quit **Steam**, browsers, Cursor-on-console, etc. before Play.
- Battle.net setting: **When I launch a game → Exit Battle.net completely** ([ForeverDB Linux guide](https://foreverdb.net/guide/wow-forever-on-linux)).
- Pause/stop Agent downloads while in-world.
- Prefer **larger swap on HDD** (e.g. 4–8 GiB file) over fighting 1 GiB swap — only after download finishes; avoid writing swap on sick rootfs.
- Target: **≥1.5 GiB MemAvailable** before launching WoW.

### 2. Graphics API / Wine stack

Community consensus for Forever on Linux:

| Prefer | Avoid / fallback |
|--------|------------------|
| **D3D11 + DXVK** (`SET gxApi "D3D11"`) | Default **D3D12 + VKD3D** (bigger hitches; VKD3D penalty noted on UMU — [r/linux_gaming](https://www.reddit.com/r/linux_gaming/comments/1wpp5r8/wow_forever_notes_and_tips/)) |
| **GE-Proton** (newer than 8-26 when possible) or current Wine Staging + winetricks `dxvk` | WineD3D/OpenGL (much slower) |
| **RADV** (`amdgpu`) real Gladius ICD | `GALLIUM_DRIVER=llvmpipe` / `LIBGL_ALWAYS_SOFTWARE=1` on the **game** env |
| GameMode (`gamemoderun`) | Leaving CPU in powersave |

Env sketch for a dedicated `wow-forever` launcher (game only — not the BN CEF path):

```bash
unset LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER MESA_GL_VERSION_OVERRIDE
export DXVK_HUD=fps          # temporary; or mangohud
export DXVK_ASYNC=1          # if build supports; reduces hitch, not magic FPS
export WINEESYNC=1           # or WINEFSYNC=1 if kernel supports
# do NOT export winevulkan=d override for the game
```

PS4Linux history: many Baikal Wine freezes were **Mesa/Vulkan** — Zerobou **Mesa 22.2** / custom Pro Mesa packages often required ([ps4linux.com Vulkan fix](https://ps4linux.com/ps4-pro-fix-vulkan-fix-crash/), [forum thread](https://ps4linux.com/forums/d/109-protonwine-games-doesnt-work-on-ps4-pro-7216b-baikal)). Verify `vulkaninfo --summary` shows **Gladius**, not llvmpipe, apiVersion ≥ 1.2/1.3.

### 3. In-game / Config.wtf “potato Forever” (biggest FPS wins)

Sources: [Conquest Capped Forever graphics](https://conquestcapped.com/guides/wow-forever/wow-forever-graphics/), [Blizzard: Performance Issues and Fixes](https://us.forums.blizzard.com/en/wow/t/performance-issues-and-fixes/2357539), [Increase FPS advice](https://us.forums.blizzard.com/en/wow/t/increase-fps-without-changing-visual-quality-in-major-way-advice-inside/2359416), Linux hang workarounds (`giQuality`).

**Lower first (order matters):**

1. **Secondary Lighting / GI** → **Fair or Disabled** (`giQuality` / `RAIDgiQuality` **0–1**). Highest cost; also triggers Linux GPU hangs when too high ([forum](https://us.forums.blizzard.com/en/wow/t/forever-beta-160169913linuxdx12-secondary-lighting-good-causes-gpu-hang-loading-stormwind-fair-works/2353821), [Proton#10157](https://github.com/ValveSoftware/Proton/issues/10157)).
2. **Compute Effects** → **Good** (not Ultra/High).
3. **Render scale** → **70–85%** (biggest pixel lever; no DLSS on Forever).
4. **Resolution** → **1280×720** (or 960×540 internal) even if HDMI stays 1080p.
5. **Shadows** → Fair/Low; **SSAO** Off; AA → CMAA2 or Off.
6. **View Distance / Environment Detail** → **5–7** (cities).
7. **Low Latency Mode** → **Disabled** (forum reports weird pacing on Auto).
8. Cap **Max Foreground FPS = 30** (steady 30 feels better than 12–45 oscillate).

Example pre-seed (paths under `_forever_/WTF/Config.wtf` — create before first Play; values are starting guesses):

```text
SET gxApi "D3D11"
SET gxWindow "1"
SET gxResolution "1280x720"
SET graphicsQuality "1"
SET giQuality "0"
SET RAIDgiQuality "0"
SET graphicsComputeEffects "1"
SET graphicsShadowQuality "1"
SET SSAO "0"
SET ResampleQuality "0"
SET RenderScale "0.75"
SET maxFPS "30"
SET maxFPSBk "10"
SET gxApi "D3D11"
```

Tune after first successful world entry with **Ctrl+R** FPS (or MangoHud / `DXVK_HUD=fps`).

### 4. Runtime hygiene

- Play **away from capitals** while validating 30 FPS (Ironforge/SW are CPU traps).
- First minutes **will hitch** (DXVK shader compile) — not the final FPS.
- Keep install on **ext4/UFS HDD prefix**, not NTFS, not rootfs loop.
- One Wine prefix job at a time: **no** concurrent BN update + game.

### 5. Optional later experiments (higher risk / effort)

| Experiment | Why | Risk |
|------------|-----|------|
| Newer **GE-Proton 10/11** in prefix | Forever Linux players standardize on this | Disk + time; may need winetricks refresh |
| Sidecar **patched Mesa** (`/opt/mesa-ps4-patched`, Vulkan-only ICD) | Gladius RADV correctness ([rtyker graphics notes](https://deepwiki.com/rtyker/ps4-linux-baikal/6-graphics-stack-mesa-patching-for-gladiusliverpool-gpu)); launcher already prefers sidecar when present | Wrong Mesa can blank HDMI — next-boot only, never thrash live DRM. **Never** sidecar GL/EGL on `LD_LIBRARY_PATH` (breaks winex11). **No TV proof** yet that sidecar paints the black Forever client. |
| `DXVK_FRAME_RATE=30`, `mesa_glthread`, ACO vs LLVM | Frame pace / compile | Measure with HUD |
| Reduce Wine virtual desktop / exclusive fullscreen | Less compositor cost | JWM mapping quirks (BN needed virtual desktop) |
| Addons: **none** until FPS proven | Lua cost on Jaguar | — |

**Do not** for FPS: raise Secondary Lighting, enable RT/Custom lighting, run at 1080p 100% scale, leave BN+Steam+download open, force soft-GL on the game.

---

## Suggested validation plan (when download finishes)

1. Confirm Vulkan: `vulkaninfo --summary` → Gladius, not llvmpipe.  
2. Install DXVK into battlenet prefix (or launch via GE-Proton).  
3. Pre-seed Config.wtf potato + D3D11 + 720p + FPS cap 30.  
4. Launch with dedicated env (no soft-GL); MangoHud/DXVK HUD.  
5. Lightshot + HUD in a **quiet outdoor zone**, then a **city** — record min/avg FPS.  
6. Only then tune one axis (render scale vs GI vs resolution).

Success criterion: **outdoor open world ≥30 FPS average**, city best-effort ≥20–25 without hang/ERROR #109.

---

## Key external references

- [ForeverDB — Playing WoW Forever on Linux](https://foreverdb.net/guide/wow-forever-on-linux)  
- [Conquest Capped — Forever graphics / low-end preset](https://conquestcapped.com/guides/wow-forever/wow-forever-graphics/)  
- [r/linux_gaming — Forever notes (DXVK vs VKD3D, Proton)](https://www.reddit.com/r/linux_gaming/comments/1wpp5r8/wow_forever_notes_and_tips/)  
- [Blizzard — Performance Issues and Fixes](https://us.forums.blizzard.com/en/wow/t/performance-issues-and-fixes/2357539)  
- [Blizzard — Linux/AMD hitching / ERROR #109](https://us.forums.blizzard.com/en/wow/t/linuxamd-forever-beta-severe-fps-fluctuations-hitching-3-min-loads-error-109-thread-freeze/2353506)  
- [Proton issue #10157 — Forever](https://github.com/ValveSoftware/Proton/issues/10157)  
- [PS4 Linux game testing (WoW ~30–50 FPS class)](https://dionkill.github.io/ps4-linux-tutorial/game-testing.html)  
- [PS4Linux — Pro Vulkan / Mesa](https://ps4linux.com/ps4-pro-fix-vulkan-fix-crash/)  

---

## Repo follow-ups (todo)

1. [x] Download complete (2026-12-18): **48 GiB** `…/World of Warcraft/Data` + `_forever_/Wow.exe`; BN shows **Play** (Data size stable 20 s)
2. [x] `wow-forever-launch-ps4.sh` + `enable-wow-forever-ps4.sh` — RADV/DXVK env; **never** BN soft-GL (`LIBGL_ALWAYS_SOFTWARE`)
3. [x] `wow-forever-potato-config.sh` — Config.wtf seeded (D3D11, 720p, `giQuality=0`, FPS 30)
4. [~] DXVK: `d3d11.dll` present in battlenet prefix; ICD `radeon_icd.x86_64.json` on disk (`vulkaninfo` pkg not installed)
5. [ ] **Before Play:** quit Battle.net completely (MemAvailable was ~0.5 GiB with BN open) — then Desktop → **WoW Forever**
6. [ ] After first playable session: Lightshot + HUD → update `docs/PS4-BOOT-STATE.md` if ≥30 FPS proven

~~**NEVER-AGAIN:** Battle.net **Play** on this box forces soft-GL → *"Your graphics card is not supported"*.~~ **Superseded 2026-12-21:** that came from Wow inheriting BN's `winevulkan=d` env. Desktop **WoW Forever** now starts BN *with* the GPU env and Play is the only working login — see “Login via Battle.net Play” below.

---

## Black client → hard freeze (2026-12-18, proven)

**Closest achieved (keep this wording):** proper Forever **window**, **WoW / in-game cursor**, **black screen in the window**, then freeze. That is farther than “no window”, and still not playable.

**Symptom (classic):** Forever window opens, cursor becomes in-game, **client area stays black**, then **whole session freezes** (SSH dies / `xset` hangs / KB-mouse dead).

**Symptom (hardened-launcher try, worse UI):** Wine **virtual desktop** (`explorer /desktop=WoWForever,960x540`) — JWM taskbar shows **wine**/explorer instead of Wow, cursor stays desktop, then same freeze. **Do not use vdesk for Forever** (BN still needs it).

**Kernel (dmesg):**
```text
[drm:amdgpu_job_timedout] *ERROR* ring gfx timeout …
Process information: process Wow.exe … thread dxvk-submit …
```
Wow can stick in `DN` (unkillable). On Gladius, GPU reset often **does not** recover → soft reboot / power-hold. Soft kill of wine leaves X wedged; SSH often **refused** until power-hold.

### Root cause (deep)

| Layer | What happened |
|-------|----------------|
| Game | Forever Retail x86_64 creates D3D11 device OK (`Dx11 Device Create Successful`) |
| DXVK 1.10.3 | Maps to Vulkan on `AMD RADV LIVERPOOL`; builds swapchain 960×540; first presents often **IMMEDIATE** then FIFO |
| RADV / Mesa ~21.1 git | CS packets hit Liverpool **gfx ring**; driver times out (`amdgpu_job_timedout`) |
| Kernel amdgpu | GPU hang → X `xset` hangs → input dead → often sshd unreachable though ping works |
| Not fixed by | Potato 960×540, `RADV_DEBUG=…llvm…` (LLVM **did** engage 2026-12-18 — still timed out), `MESA_VK_WSI_PRESENT_MODE=fifo` alone |

**Why mitigations “failed” on the controlled try:**
1. **`DXVK_CONFIG=dxvk.numCompilerThreads = 1` was ignored** — log still `Using 5 compiler threads`. Fix: write `$FOREVER/dxvk.conf` + `DXVK_CONFIG_FILE`.
2. **`explorer /desktop=…` made UX worse** without stopping the hang — taskbar “wine”, no in-game cursor.
3. **LLVM ≠ playable** on this Mesa — hang is in the Gladius gfx path under real D3D11/DXVK submits, not only ACO.

**Mitigations in `wow-forever-launch-ps4.sh`:**
1. Potato Config: D3D11, `giQuality=0`, compute off, ≤960×540, vsync, FPS 30  
2. `RADV_DEBUG=nodcc,nohiz,nongg,llvm,zerovram`  
3. **`dxvk.conf` in Forever cwd** (`numCompilerThreads=1`, `maxFrameRate=30`, `dxgi.syncInterval=1`) — not env-only  
4. **No Wine virtual desktop by default** (`PS4_WOW_VDESK=1` only if needed)  
5. **Patched Mesa sidecar** `/opt/mesa-ps4-patched` (Gladius IDs + F-C1 compute-IB off + ACO GFX7 **MUBUF-addr64** instead of FLAT) — build off-box with `scripts/linux-postinstall/build-mesa-ps4-sidecar.sh` / Docker; next-boot extract via `ps4-mesa-sidecar-install.sh`. **Do not** put sidecar in `/etc/environment` (Xorg/HDMI) and **do not** compile Mesa on a sick rootfs. Launcher uses the sidecar **Vulkan-only** (no sidecar GL/EGL on `LD_LIBRARY_PATH`). When the sidecar ICD is active the launcher defaults to ACO (`PS4_WOW_LLVM=1` restores LLVM). Neo Mesa 26 patches need kernel 7.0; this is the Mesa 21.1 backport for neocine 5.4. **Closest proven UI remains window + WoW cursor + black client** — sidecar has not yet been shown on TV to paint Forever.

**Do not** keep relaunching Forever while SSH is refused after a black client — GPU is already wedged.

---

## "Your 3D accelerator card is not supported" from the WoW Forever icon (2026-12-20)

`_forever_/Logs/gx.log`: `Adapter 0: "ATI Radeon HD 5600 Series" … vendor:0x1002 device:0x68d8 dx11:false` →
`No suitable gpu found`. That adapter is **wined3d's fake card** — DXVK was **not** loaded.
`drive_c/windows/system32/{d3d11,dxgi}.dll` were Wine builtins (`grep -a dxvk` = 0); a prefix update
had replaced them (no `Wow_d3d11.log` = proof DXVK never ran).

Fix: DXVK 1.10.3 DLLs stashed at `~/Games/dxvk-1.10.3/{x64,x32}`; `wow-forever-launch-ps4.sh` now
`cmp`s and re-copies them into system32/syswow64 on **every** launch and sets `DXVK_LOG_PATH` to the
Forever dir. Expect `Wow_d3d11.log` / `Wow_dxgi.log` next to Wow.exe after a launch.

### Sidecar never loaded until 2026-12-20 → first real sidecar run also hangs

Second error after the DXVK fix: `Wow_dxgi.log` → `Required Vulkan extension VK_KHR_surface not supported`
→ `DxvkInstance: Failed to create instance`. The sidecar `libvulkan_radeon.so` NEEDs `libLLVM-11.so.1`
(Ubuntu SONAME); psxitarch only has `llvm-libs-git` `libLLVM-11.so` → ICD dlopen failed silently, the
loader exposed only debug extensions. **So every earlier "sidecar" test actually ran without the sidecar.**
Fix: `ps4-llvm11-shim.c` (5 missing C++ symbols, DT_NEEDED system libLLVM-11) built into
`/opt/mesa-ps4-patched/lib64/libLLVM-11.so.1`; `ps4-mesa-sidecar-install.sh` rebuilds it after extract.
Verified: `AMD RADV LIVERPOOL (ACO)` 1002:9924, Vulkan 1.2, xlib/xcb surface.

First launch with the working sidecar (20:33): `Dx11 Device Create Successful`, `Choosing gpu … RADV
LIVERPOOL (ACO)`, swapchain 960×540 **`VK_PRESENT_MODE_IMMEDIATE_KHR`** (MESA_VK_WSI_PRESENT_MODE=fifo
not honoured), WoW window visible on TV, then ~25 s later:
`amdgpu_job_timedout: ring gfx timeout … process Wow.exe … thread dxvk-submit` / `GPU recovery disabled`.
Same hang class as 12-18, now with ACO + MUBUF sidecar. Next lever: force FIFO in the sidecar WSI
(IMMEDIATE is the common factor in both hangs), then compute-queue / CS-submit limits.

**NEVER-AGAIN (2026-12-20 20:38):** after the Wow gfx timeout, `wineserver -k` left `Wow.exe` zombie
(threads in D) and Xorg went `D` (fence wait). Forcing a reset with
`cat /sys/kernel/debug/dri/0/amdgpu_gpu_recover` (gpu_recovery=-1 on this kernel) **hard-locked the
whole console** — ping + SSH dead within seconds → power-hold. Do **not** use debugfs gpu_recover on
Gladius/Liverpool. Once `ring gfx timeout` appears, the only recovery is a reboot; save work first.

### Safe-flag run + ring dump (2026-12-20 21:13)

`RADV_DEBUG=nodcc,nohiz,nongg,zerovram,nocompute,noibs,nofastclears,syncshaders` (sidecar, ACO; verified
in `/proc/<Wow>/environ`; `nocompute` confirmed removes queue family 1). Result: Dx11 create 21:13:33,
FIFO swapchain, **ring gfx timeout ~10 s later** (seq 1643/1645) — window black, main thread 100 % spinning.
So present mode, compute/transfer queue, IB chaining, fast clears and shader sync are **not** the cause.

`debugfs amdgpu_ring_gfx` decode (saved `/ps4hdd/data/linux/wow-hang-1220-2115/`): fence `0x66b` signaled,
next is `IB 0x5a000 VMID 6 size 0xa68 dw` (a Wow/DXVK command buffer) whose EOP `0x66c` never lands →
**one specific DXVK command buffer hangs the CP/shader engines**. Reading the ring is safe (read-only).

Next: `touch ~/.config/ps4-wow-hangdump` → launcher adds `RADV_DEBUG=…,hang`; RADV writes
`~/radv_dumps_<pid>_*` (trace id of the last draw/dispatch, IB, shaders) → targeted sidecar patch.

### Root cause from RADV hang dump: SET_PREDICATION wedges the CP (2026-12-20 21:49)

Run with `RADV_DEBUG=nodcc,nohiz,nongg,zerovram,hang`. gx.log: Dx11 create OK + "UAV format support … true",
then `ring gfx timeout` (seq 1985/1987). RADV dump (`/ps4hdd/data/linux/wow-hang-1220-2148-dump/`):

- `trace.log`: trace points 1–33 reached, **34+ never**. Between 33 and 34 the very first packet is
  `SET_PREDICATION` (BOOL64, wait) opening a **predicated fast-clear-eliminate** pass
  (`CB_COLOR_CONTROL.MODE = CB_ELIMINATE_FAST_CLEAR`, RGBA16F target with CMASK `FAST_CLEAR=1`),
  followed by `COPY_DATA(predicate)` / `PFP_SYNC_ME(predicate)` / `DRAW_INDEX_AUTO(predicate)`.
  Earlier unpredicated `COPY_DATA` mem→reg packets in the same IB executed fine.
- `registers.log`: `GRBM_STATUS` CP_BUSY=1, GUI_ACTIVE=1, SRBM_RQ_PENDING=1, every gfx block idle, CB_CLEAN=0.
- `gpu_info`: ME/PFP/CE firmware **v16 feature 21** (Sony Liverpool microcode). radeonsi (desktop GL)
  never predicates FCE, which is why GL apps don't hit this.
- Why `nofastclears` (21:13 run) did not help: RADV still emits the FCE pass on layout transitions —
  it is merely *predicated off* — so the bad packet is sent anyway.

**Fix (sidecar patch `patch_radv_no_predication` in `patch-mesa-ps4-sidecar.py`):** never predicate color
decompress/FCE, hide `VK_EXT_conditional_rendering` (DXVK D3D11 predicates also emit SET_PREDICATION),
and drop single-sample CMASK so no FCE pass exists. Opt back in with `RADV_PS4_PREDICATION=1` /
`RADV_PS4_CMASK=1`. Built incrementally from Docker image `mesa-ps4-sidecar:21.1.8-mubuf` → saved as
`mesa-ps4-sidecar:21.1.8-nopred`; new `mesa-ps4-patched.tar.gz` on HDD (sha256 `b3cf626d…`), boot
re-extracts it (cksum stamp). Previous tarball kept on the Mac: `tmp/mesa-sidecar-build/out/mesa-ps4-patched-mubuf.tar.gz`.

### Login via Battle.net Play (2026-12-21, proven on TV)

| Try | Result |
|-----|--------|
| Direct `Wow.exe -d3d11`, password typed in game | `BLZ51914400` — Connection.log `SRP endpoint response … (14400)` (network fine, SRP rejected) |
| Direct `Wow.exe -launcherlogin -uid wowf` with BN running | `usedToken="true"`, then SSO external challenge → `WOW51900308`. BN log: *"Pre-existing game session detected without a pending launch"* — BN only answers for a game it launched |
| BN **Play**, BN started by `wow-forever-launch-ps4.sh` with GPU env | **Logged in** → "Choose Your Experience Preset", 29.9 FPS, BN exits itself |

How the launcher does it (`PS4_WOW_BNET=1` default; opt out `touch ~/.config/ps4-wow-no-bnet`):
- Full GPU env (sidecar RADV ICD, vk-only `LD_LIBRARY_PATH`, `RADV_DEBUG`, dxvk.conf, DXVK self-heal) is exported, then **Battle.net** is exec'd in `explorer /desktop=BattleNet,1280x800` under `ps4-run-heavy 3200M`. BN/Agent/Wow inherit it (`PS4_WOW_GPU_ENV=1` marker in `/proc/<pid>/environ`).
- d3d/vulkan DLL overrides are **per-exe registry** (`HKCU\Software\Wine\AppDefaults\Wow.exe\DllOverrides` = DXVK native + winevulkan builtin; `AppDefaults\Battle.net.exe` winevulkan disabled). Env `WINEDLLOVERRIDES` must NOT name them (env beats AppDefaults). Marker `HKCU\Software\Wine\PS4 ps4-wow-appdefaults=2`.
- BN CEF stays software: `LIBGL_ALWAYS_SOFTWARE` & co. (GL only; DXVK is Vulkan) + `HardwareAcceleration=false`.
- BN setting **When I launch a game → Exit Battle.net completely** frees ~1.4 GiB CEF RAM (MemAvailable 240 MiB → 1.9 GiB with Wow at login).
- If a BN without the marker is running (old `battlenet` icon), the icon refuses and asks to quit it.
- ~~Wow runs inside the BN Wine virtual desktop (blue frame).~~ 2026-12-22: BN starts **without** a virtual desktop.
  The launcher maps BN's hidden main window once (helper, ≤120 s), so there is no blue frame and Wow is a normal JWM window.
  `PS4_BNET_VDESK=1` brings the old vdesk back.
- `wineserver -k` does **not** kill old `ps4-run-heavy`/`start.exe` wrappers — they respawn old-env BN/Wow on the next wineserver. Kill those pids too.

### NEVER-AGAIN: `PS4_WOW_LLVM=1` crashes Wow at device create (2026-12-21, build 71542) — cause: shim LLVM, see 2026-12-22 below

A/B test for the green/red "shard" artifacts put `PS4_WOW_LLVM=1` in `~/.config/ps4-wow-env` →
`RADV_DEBUG=…,llvm,…`. Every Play after that died before the first frame: `Errors/*_Crash_*.txt`
`unknown exception: 0x80000100` in `dxgi.dll`, **"No GX Device Created"** (also looked like
"WoW broke after the Battle.net update" — it did not; 1.60.1.71542 runs at 30 FPS on ACO).
Trap: **Battle.net keeps the env it was started with and Wow inherits it**, so removing the
override is not enough — quit Battle.net (menu → Exit) and start it again from the **WoW Forever**
icon. Check: `tr '\0' '\n' </proc/$(pgrep -f 'Battle\.net\.exe --from' | head -1)/environ | grep RADV_DEBUG`.
Deeper trap (19:16, proven): even "Exit" + icon kept `llvm` — Wine starts new processes inside the
**running wineserver session**, which keeps the env of whoever started it first (here 15:10). The
launcher now stamps each session with `PS4_WOW_ENV_SIG` (cksum of the active `ps4-wow-env` lines) and
ends a session with another stamp via `wineboot --end-session --shutdown` before starting BN
(19:34: stale session ended, BN came back **still logged in**, `RADV_DEBUG` without `llvm`).

**NEVER-AGAIN: Wine session without a UTF-8 locale (2026-12-21 19:36, proven).** BN started from ssh
(`LANG` unset → C locale) showed **Update** instead of Play. Agent log: `Build marked non-playable for
wowf: Permissions check failure (2123)`, then `fix_permissions path=".../WTF/Account/<id>/93/PQP1P0-PP>P3"
failed` → `Unable to fix permissions (2113)` — the Cyrillic character folder decoded as garbage. The
launcher now forces a UTF-8 `LANG` (from `/etc/locale.conf`, else `en_US.UTF-8`) and puts it in
`PS4_WOW_ENV_SIG`, so a C-locale session is restarted. 19:40: `LANG=uk_UA.UTF-8` → "WoW: Forever Now Playable".

## Auto re-apply after updates (2026-12-21, proven on HW)

Battle.net/WoW/Wine updates undo our fixes (Wine builtin `d3d11`/`dxgi` over DXVK, Config.wtf
presets, BN settings). All fixes now live in ONE idempotent script,
`scripts/linux-postinstall/wow-forever-fixup.sh` (DXVK dlls, `dxvk.conf`, AppDefaults registry,
BN `HardwareAcceleration=false`, potato `--perf-only`). It runs:

- on every **WoW Forever** launch (the launcher calls it), and
- **event-driven** via `wow-forever-fixup.path` (system unit; PID 1 inotify, no polling, no
  resident process). Watched: WoW `.build.info`, `_forever_/Wow.exe`, prefix
  `system32/d3d11.dll` + `dxgi.dll`. The oneshot service waits until the install dir is quiet for
  30 s (max 10 min), applies, exits. Log: `~/.cache/ps4-wow-fixup.log`.

System unit on purpose: `systemctl --user` does not reach the user manager on psxitarch (the
desktop runs a standalone `dbus-daemon`, the manager's private socket drops the connection).
Proof 2026-12-21 18:46: wine builtin copied over `syswow64/d3d9.dll`, touched `Wow.exe` → log
`dxvk: restored syswow64/d3d9.dll`, service back to `inactive`. DLLs are replaced via temp +
rename (never in place under a running Wine process). Install: `enable-wow-forever-ps4.sh`.

### Battle.net auto-close is event-driven too (2026-12-22, proven)

The old launcher watcher lived 1 h from BN start; Play pressed 7 h later → BN stayed open, Wow + BN
= 108 MiB available, load 16, 1.6 GiB swap, sign-in took ~10 min. Now `wow-forever-bnet-autoclose.path`
(PID 1 inotify, `PathModified` on `_forever_/Logs/gx.log`, which Wow writes at every start) runs
`wow-forever-bnet-autoclose.sh` only from Wow start to sign-in (`:3724` ESTAB → `pkill Battle.net.exe`,
max 15 min) and exits; with BN closed it exits at once. Proof 03:17:58: "Wow signed in → Battle.net
closed", available 108 MiB → 1.5 GiB, character select at 30 FPS. Opt out: `~/.config/ps4-wow-keep-bnet`.

## CPU-bound, not GPU-bound (2026-12-22, measured)

Booty Bay 10–16 FPS: `top -H` → Wow main + render thread ~100 % each; lowering GPU settings further
won't help. `/proc/cpuinfo` says 1594 MHz (base PS4 clock; can't tell from Linux whether the Pro's
2.13 GHz is active — not touched). Levers applied:
- **Priority:** Wow ran at **nice 10 + `ionice -c3` (idle I/O)** via `ps4-run-heavy`'s fallback. Wrapper
  now honours `PS4_HEAVY_NICE` / `PS4_HEAVY_IOCLASS`; the WoW launcher passes 0 / 2 (best-effort).
- **Draw less per frame** (potato `--perf-only`, every launch): `farclip` 3000→400, `graphicsViewDistance` 0,
  `terrainLodDist`/`wmoLodDist` 150, `doodadLodScale` 25, `lodObjectCullSize` 60, `groundEffectDist` 0,
  `weatherDensity` 0.
- Not measured cleanly yet (camera moved between shots) — compare at a fixed spot next session.

**NEVER-AGAIN:** typing `/console …` into WoW with xdotool while the user plays — the chat box keeps
the last chat type (a whisper) and the X layout may be `ua` → Cyrillic garbage. Put CVars in the
potato config (applied at next launch) instead.

### Green shards A/B + vsync (2026-12-22, Booty Bay, same camera)

| Change | Result |
|--------|--------|
| `particleDensity 0`, `particleMTDensity 0`, spell density 0, glow/AA/SSAO/outline/projected/liquid all off | Shards **unchanged** → not particles/effects |
| `RADV_PS4_CMASK=1` (fresh launch) | Device create OK, **no hang**, shards **unchanged** → back OFF in `~/.config/ps4-wow-env` |
| `vsync 0` + `maxFPS 60` (potato config) | Char select **59.8 FPS** (was locked 30); in-world 12–17 FPS (was 8.7–11.4) |

| `RADV_DEBUG+=syncshaders` (wait idle after every draw) | Shards **unchanged** → not a GPU race |
| DXVK `d3d11.enableRtOutputNanFixup = True` | Shards **unchanged** → not NaN render-target output; removed |

Shards are surface-bound green texels on wood/barrels: a RADV/Liverpool rendering bug, not a CVar. Remaining suspect:
texture layout/tiling of small mip levels in the Liverpool addrlib/ac_gpu_info sidecar patches, or an
ACO (MUBUF-addr64) miscompile — needs a driver rebuild + shader/image dump, not a runtime switch.

### LLVM crash root cause found; LLVM still not usable on 4 GB (2026-12-22)

The 2026-12-21 "`PS4_WOW_LLVM=1` crashes at device create" was **not** an LLVM/RADV bug: the sidecar's
`lib64/libLLVM-11.so.1` is the 16 KB `ps4-llvm11-shim.c` stub that forwards to Arch `llvm-libs-git
11.0.0_r355126` (a pre-release snapshot, different C++ ABI). ACO barely touches LLVM, so only the
LLVM backend broke. Fix (opt-in): the real Ubuntu `libLLVM-11.so.1` (83 MB) + `libedit.so.2`,
`libtinfo.so.6`, `libbsd.so.0`, `libffi.so.7` in `/opt/mesa-ps4-patched/llvm11-real/` (from
`tmp/mesa-sidecar-build/out/vkdeps`). The launcher links them into the vk-only dir **only** when
`PS4_WOW_LLVM=1` (and puts the shim back otherwise); `ps4-mesa-sidecar-install.sh` keeps the folder
across tarball re-extracts. Proof: `Wow_dxgi.log` "AMD RADV LIVERPOOL (LLVM 11.0.0)", `Dx11 Device Create
Successful`, `/proc/PID/maps` shows only `llvm11-real/libLLVM-11.so.1`.

But: LLVM shader compiles on Jaguar push Wow to **2.2 GB RSS**, 1.6 GB swap, 47 % iowait → WoW watchdog
`ERROR #109 Soft Lock (thread frozen 60 s)` at "Logging in to game server". So the green-shard A/B under
LLVM never reached the world. **Keep `PS4_WOW_LLVM` off** unless RAM is freed (e.g. bigger swap on SSD /
zram) — then retry to tell whether the shards are an ACO bug.

**RAM headroom for the LLVM retry (2026-12-22):** zram raised 1024 → **1536 MB** (documented cap; never more,
see `PS4-SWAP-PANIC-2026-12-15.md`), `vm.swappiness 100`, `vm.page-cluster 0` (harden script + console unit).
The size applies at next boot; retry `PS4_WOW_LLVM=1` after that.

### TRAP: boot copies the launcher from the HDD (2026-12-22, proven)

`ps4-desktop-pre.sh` (boot) copies **`/ps4hdd/system/boot/wow-forever-launch-ps4.sh`** and
**`ps4-mesa-sidecar-install.sh`** over `/usr/local/sbin` on **every boot**. The HDD copies were from
2026-12-20, so each reboot silently rolled the launcher back (no env file, no stale-session/locale fix,
no fixup call, 30 FPS cap). **Whenever you deploy either file, also copy it to `/ps4hdd/system/boot/`**
(or run `enable-wow-forever-ps4.sh`, which does both). Check: `md5sum /usr/local/sbin/wow-forever-launch-ps4.sh /ps4hdd/system/boot/wow-forever-launch-ps4.sh`.

### RESULT: green shards are an ACO bug — gone under LLVM (2026-12-22 06:35, after reboot)

After the reboot (zram 1536M active, launcher synced to HDD) `PS4_WOW_LLVM=1` reached the world:
`Wow_dxgi.log` RADV LIVERPOOL (LLVM 11.0.0), same Booty Bay water view as the ACO shot → **no green
shards, no black streaks on the water** (ACO: dozens of both). Char select 59 FPS, in-world 27 FPS.
Memory: login peak swap 1.3 GB while Battle.net is still up (BN ~1.6 GB); after BN auto-closes Wow settles
at **~2.5 GB RSS, ~790 MB available, swap ~460 MB** — tight but stable. LLVM compiles are slower (first-visit
stutter). Now the default in `~/.config/ps4-wow-env` (`PS4_WOW_LLVM=1`); comment it out to return to ACO.
Watch for `ERROR #109 Soft Lock` in busy zones; if it returns, go back to ACO.

## TO-DO (user 2026-12-22): square shadow under the character

User: "strange shadow square under my character — turn shadows off completely, not make them look like a
square". Our Config.wtf already has `shadowMode 0`, `graphicsShadowQuality 0`, `projectedTextures 0`
(`wow-forever-potato-config.sh`). In current clients mode 0 = "Low", which still draws a **blob shadow**
under characters; on this driver stack it renders as a square. Next: find the cvar that removes the blob
(test in-game with `/console <cvar> 0` while WoW runs, then add it to the potato SETS — WoW rewrites
Config.wtf at exit, the launcher re-applies `--perf-only` keys each start). Verify with a screenshot.

Tested 2026-12-22 in-game with screenshots (Booty Bay): `graphicsShadowQuality 1` (Fair, the fix from the
Blizzard "Shadow rectangle bug" thread) — square stays, FPS 14.3 → 12.9; `graphicsTextureResolution 1` —
square stays. Both reverted to 0. No cvar removes the blob in current clients (`shadowLOD` is gone).
Next test: WoW closed, `_forever_/Cache` + `_forever_/Wow.dxvk-cache` deleted (both rebuild), relaunch.
Sources: warcraft.wiki.gg/wiki/CVar_shadowMode, us.forums.blizzard.com/en/wow/t/shadow-rectangle-bug/1511167.

## Freeze 2026-12-22 23:26 — root cause: our stability guard killed earlyoom (2026-12-23, journal)

The freeze after clearing the shader cache (LLVM recompiling everything, Battle.net still open) was not
just "too little RAM": `ps4-stability-guard.sh` (timer, every 20 s) ran `pkill -9 -f '…|Discord|chromium|…'`
below 250 MiB available. `-f` matches whole command lines, and earlyoom's own command line contains
`--prefer "(…|Discord|discord|chromium|…)"` → the guard SIGKILLed earlyoom (6× that boot, last at 23:25:58),
nothing stopped the slide, journal ends 23:26:58. The hard power-off then left the ext2 root image
"not clean with errors" (2 block-bitmap errors; writes into one block group fail with EUCLEAN
"Structure needs cleaning") — the boot e2fsck runs a full check on the next boot (`FS_KIND=errors`).

Fix: guard is now a repo file (`scripts/linux-postinstall/ps4-stability-guard.sh`, installed by the harden
script, boot-heal guarded) that checks every match against a protected list (earlyoom, systemd, sshd, jwm,
Xorg, NetworkManager, …) — tested on the PS4: dummy killed, earlyoom (same pattern) survived. Battle.net
(`Battle.net.exe`) is now killed first at critical memory and is first in earlyoom's `--prefer`.

**Before clearing the shader cache again:** fs repaired (reboot), Battle.net/Discord closed or expect the
guard to close Battle.net; LLVM recompiles everything on the first launch.

CPU-side CVars added to the potato config (applied every launch): `Sound_NumChannels 24`, reverb/DSP/low-pass
off, `physicsLevel 0`, `nameplateMaxDistance 30`, `worldPreloadNonCritical 0` — not measured yet.

## Square shadow: settings and cache ruled out (2026-12-23, screenshots after a clean relaunch)

After the fs repair: DXVK cache + `_forever_/Cache` deleted, LLVM recompiled everything, world entered
(Cape of Stranglethorn). The blob shadow is still a **uniform, sharp-edged square** with every lever tried:
`graphicsShadowQuality 1`, `graphicsTextureResolution 1`, `graphicsProjectedTextures 1` + `projectedTextures 1`
(`/console` proven working: `renderScale 1` ↔ `0.6` visibly changes the frame), fresh shader cache. So it
is not a CVar and not a stale cache. A soft round blob turning into a flat square = the blob texture is
sampled as a constant (smallest mip / border) → same class as the green shards: a RADV/Liverpool texture
bug (small-mip layout / addrlib) or DXVK 1.10 path, not fixable from Config.wtf. Next (driver work, not a
setting): dump the blob texture + sampler via `DXVK_HUD`/apitrace on a short capture, compare ACO vs LLVM,
check the Liverpool addrlib mip-tail patch in the sidecar Mesa.

Launch with the fixed guard + earlyoom (same heavy case that froze before): Battle.net update 224 MB, Play,
low point **250 MB available / 1.6 GB swap** while Battle.net + Wow loaded, autoclose closed Battle.net at
sign-in (02:19:58) → 1.5 GB available, char select 59.5 FPS, world 35–60 FPS (open area, shaders still
compiling). No freeze.

NEVER-AGAIN: `/run …` from xdotool pops WoW's "Allow custom scripts?" dialog (answered **No** — that is the
user's security choice); WoW: Forever prints nothing for `/run print()`. Verify `/console` with a visible
CVar (`renderScale`) instead. A bare Escape with no chat focus opens the Game Menu.

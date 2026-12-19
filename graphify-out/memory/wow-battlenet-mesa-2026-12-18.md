# WoW Forever / Battle.net / Mesa — closest progress (2026-12-18)

Keep this wording. Do not treat later sidecar prep as a painted Forever window.

## Battle.net

WORKS: Wine + `explorer /desktop=BattleNet` + llvmpipe, Lightshot 2026-12-17 full UI (WoW Forever / Play / friends). BN **Play** must not launch the game (soft-GL → "graphics card not supported"). Use Desktop **WoW Forever** / `wow-forever-launch-ps4.sh`.

## Closest Forever UI

2026-12-18 hardware: **proper window**, **WoW / in-game cursor**, **black screen in the window**, then `amdgpu_job_timedout` (`Wow.exe` `dxvk-submit`). Whole session froze. ACO and LLVM both hung after Dx11 create+present.

Wine vdesk for Forever was worse: taskbar `wine`, no in-game cursor. Do not use vdesk for Forever (Battle.net still needs it).

## Mesa

Sidecar `/opt/mesa-ps4-patched` is prepared (Vulkan-only). Never sidecar GL/EGL on `LD_LIBRARY_PATH`. Never compile Mesa on sick rootfs. **No TV proof** sidecar paints Forever.

Canonical: `docs/WOW-FOREVER-PS4-OPT.md`, scoreboard `docs/PS4-BOOT-STATE.md`.

#!/usr/bin/env bash
# Launch WoW Forever with REAL Gladius/RADV — NEVER inherit Battle.net soft-GL.
# Usage: wow-forever-launch-ps4.sh [extra wine args…]
set -euo pipefail
U="${PS4_WOW_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" ]] || H=/home/psxita

WINEPREFIX="${WINEPREFIX:-$H/Games/battlenet}"
WINEBIN="${WINEBIN:-$H/Games/runners/wine-11.23-staging-amd64}"
FOREVER="${WOW_FOREVER:-$WINEPREFIX/drive_c/Program Files (x86)/World of Warcraft/_forever_}"
WOW_EXE="$FOREVER/Wow.exe"

[[ -x "$WINEBIN/bin/wine" || -x "$WINEBIN/bin/wine64" ]] || {
  echo "FAIL: wine missing at $WINEBIN" >&2
  exit 1
}
[[ -f "$WOW_EXE" ]] || { echo "FAIL: missing $WOW_EXE" >&2; exit 1; }

# Login via Battle.net Play (2026-12-21). Proven on HW:
#  - direct Wow.exe + typed password → SRP step fails "BLZ51914400" (Connection.log `(14400)`).
#  - direct Wow.exe `-launcherlogin -uid wowf` with BN running → token used, then SSO external
#    challenge → "WOW51900308"; BN log: "Pre-existing game session detected without a pending
#    launch" — BN only answers the challenge for a game IT launched.
# So BN must press Play. Old NEVER-AGAIN ("BN Play → card not supported") came from Wow inheriting
# BN's WINEDLLOVERRIDES winevulkan=d → no DXVK → wined3d. Fix: start BN from HERE with the full GPU
# env, keep the d3d/vulkan overrides OUT of the env and put them per-exe in the registry
# (AppDefaults\Wow.exe → DXVK native + winevulkan; AppDefaults\Battle.net.exe → winevulkan off).
# Wow inherits the env when BN spawns it. Set BN → Settings → "When I launch a game: Exit
# Battle.net completely" so CEF (~1.4 GiB) frees RAM once the token is handed over.
# Opt out (old direct launch + in-game password): PS4_WOW_BNET=0 or `touch ~/.config/ps4-wow-no-bnet`.
USE_BNET=1
[[ "${PS4_WOW_BNET:-1}" == "0" || -e "$H/.config/ps4-wow-no-bnet" ]] && USE_BNET=0
BNET_EXE="$WINEPREFIX/drive_c/Program Files (x86)/Battle.net/Battle.net Launcher.exe"
[[ -f "$BNET_EXE" ]] || { ((USE_BNET)) && echo "WARN: Battle.net missing — direct launch" >&2; USE_BNET=0; }
_notify() {
  echo "$1"
  command -v notify-send >/dev/null 2>&1 && notify-send -t 15000 "WoW Forever" "$1" || true
}
if ((USE_BNET)); then
  _bn_pid=$(pgrep -f -i 'Battle\.net\.exe' | head -1 || true)
  if [[ -n "$_bn_pid" ]]; then
    if tr '\0' '\n' <"/proc/$_bn_pid/environ" 2>/dev/null | grep -qx 'PS4_WOW_GPU_ENV=1'; then
      _notify "Battle.net is already running with the WoW GPU env — press Play there."
    else
      _notify "Battle.net was started without the WoW GPU env. Quit it (Battle.net menu → Exit), then click WoW Forever again."
    fi
    exit 0
  fi
fi

# Memory gate (advisory)
avail_kb=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
if (( avail_kb < 1200000 )); then
  echo "WARN: MemAvailable $((avail_kb/1024))MiB < 1.2GiB — close browsers (and minimize Battle.net)" >&2
fi

export PATH="$WINEBIN/bin:$PATH"
# wine unix libs + system libvulkan for winevulkan.so
export LD_LIBRARY_PATH="$WINEBIN/lib:$WINEBIN/lib/wine/x86_64-unix:/usr/lib:${LD_LIBRARY_PATH:-}"
export WINEPREFIX WINEARCH=win64
export WINEDEBUG="${WINEDEBUG:--all}"
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u "$U" 2>/dev/null || id -u)}"

# CRITICAL: strip BN soft-GL / disable-vulkan overrides
unset LIBGL_ALWAYS_SOFTWARE GALLIUM_DRIVER MESA_GL_VERSION_OVERRIDE MESA_GLSL_VERSION_OVERRIDE
# Prefer sidecar patched Mesa (hang mitigations) when present — never for Xorg.
MESA_PS4="${MESA_PS4_PREFIX:-/opt/mesa-ps4-patched}"
# Ubuntu-prefix builds land in lib64; Arch native uses lib.
_mesa_lib=
[[ -f "$MESA_PS4/lib64/libvulkan_radeon.so" ]] && _mesa_lib=$MESA_PS4/lib64
[[ -f "$MESA_PS4/lib/libvulkan_radeon.so" ]] && _mesa_lib=$MESA_PS4/lib
if [[ -n "$_mesa_lib" ]]; then
  # Vulkan-only sidecar path. Putting full Ubuntu lib64 (libGL/libEGL + dri) on
  # LD_LIBRARY_PATH breaks winex11 EGL (DRI2 auth / eglChooseConfig → no window,
  # SEH assert spin). Keep system GL/EGL for wine; only RADV + its deps for DXVK.
  _vk_only="${XDG_RUNTIME_DIR:-/tmp}/mesa-ps4-vk-only"
  mkdir -p "$_vk_only"
  # Absolute ICD already points at $_mesa_lib/libvulkan_radeon.so — still stage
  # LLVM/drm/edit next to a short path so loader finds them without GL/EGL.
  for _base in libvulkan_radeon.so libLLVM-11.so libLLVM-11.so.1 \
      libdrm.so.2 libdrm_amdgpu.so.1 libedit.so.2; do
    [[ -e "$_mesa_lib/$_base" ]] && ln -sfn "$_mesa_lib/$_base" "$_vk_only/$_base"
  done
  # Also symlink any mesa-ps4 deps named by ldd (still under sidecar only).
  while read -r _dep; do
    [[ -n "$_dep" && -f "$_dep" ]] || continue
    case "$_dep" in
      "$_mesa_lib"/*) ln -sfn "$_dep" "$_vk_only/$(basename "$_dep")" ;;
    esac
  done < <(ldd "$_mesa_lib/libvulkan_radeon.so" 2>/dev/null | awk '/=> \// {print $3}')
  export LD_LIBRARY_PATH="${_vk_only}:${LD_LIBRARY_PATH:-}"
  unset LIBGL_DRIVERS_PATH MESA_LOADER_DRIVER_OVERRIDE
  if [[ -f "$MESA_PS4/share/vulkan/icd.d/radeon_icd.x86_64.json" ]]; then
    export VK_ICD_FILENAMES="$MESA_PS4/share/vulkan/icd.d/radeon_icd.x86_64.json"
  fi
  echo "mesa-sidecar=$MESA_PS4 vk-only=$_vk_only (no sidecar GL/EGL)"
  unset _mesa_lib _vk_only _base _dep
fi
# Prefer RADV ICD over llvmpipe
export VK_ICD_FILENAMES="${VK_ICD_FILENAMES:-/usr/share/vulkan/icd.d/radeon_icd.x86_64.json}"
export DXVK_HUD="${DXVK_HUD:-fps}"
# Cap present rate — Gladius IMMEDIATE + first present → black client + gfx hang (2026-12-18)
export DXVK_FRAME_RATE="${DXVK_FRAME_RATE:-30}"
export MESA_VK_WSI_PRESENT_MODE="${MESA_VK_WSI_PRESENT_MODE:-fifo}"
# DXVK 1.10.x: DXVK_CONFIG env is unreliable / often ignored → always write dxvk.conf in cwd.
# Proven 2026-12-18: env said numCompilerThreads=1 but log still "Using 5 compiler threads".
DXVK_CONF="$FOREVER/dxvk.conf"
if [[ "${PS4_WOW_WRITE_DXVK_CONF:-1}" == "1" ]]; then
  cat >"$DXVK_CONF" <<'EOF'
# PS4 Gladius / Liverpool — keep CS submits calm (see docs/WOW-FOREVER-PS4-OPT.md)
dxvk.numCompilerThreads = 1
dxvk.maxFrameRate = 30
dxgi.syncInterval = 1
dxgi.numBackBuffers = 2
EOF
fi
export DXVK_CONFIG_FILE="${DXVK_CONFIG_FILE:-$DXVK_CONF}"
# Backup syntax (no spaces) if a newer DXVK honors the env
export DXVK_CONFIG="${DXVK_CONFIG:-dxvk.numCompilerThreads=1;dxvk.maxFrameRate=30;dxgi.syncInterval=1}"
# Liverpool/Gladius Mesa ~21: HiZ/DCC hung Wow (amdgpu_job_timedout). Keep those off.
# Sidecar ACO uses MUBUF-addr64 on GFX7 (FLAT hangs Gladius). Default ACO when the
# patched sidecar is present; LLVM remains opt-in via PS4_WOW_LLVM=1 or RADV_DEBUG.
# 2026-12-20: first REAL sidecar run still hit `ring gfx timeout` ~25 s after FIFO present.
# PS4_WOW_SAFE=1 (default) adds every GFX7 hang lever this RADV has, to get one stable run:
#   nocompute     – hide compute queues → DXVK stops using family 1 (compute ring) as "Transfer"
#   noibs         – no chained IBs (Liverpool CP IB-chaining is a known GFX7 hang source)
#   nofastclears  – no CMASK/fast-clear eliminate passes
#   syncshaders   – wait for idle after each draw/dispatch (slow; bisect it away once stable)
# RESULT 21:13: safe flags did NOT help — hung ~10 s after Dx11 create (ring dump: gfx IB VMID 6,
# 2664 dw, never reached its EOP). Kept as opt-in (PS4_WOW_SAFE=1) only.
# Hang report: touch ~/.config/ps4-wow-hangdump (desktop icon has no env) → RADV_DEBUG+=hang:
# RADV waits idle after every submit and writes ~/radv_dumps_<pid>_*/ (trace id, IB, shaders).
SAFE_FLAGS=""
[[ "${PS4_WOW_SAFE:-0}" == "1" ]] && SAFE_FLAGS=",nocompute,noibs,nofastclears,syncshaders"
if [[ "${PS4_WOW_HANGDUMP:-0}" == "1" || -e "$H/.config/ps4-wow-hangdump" ]]; then
  SAFE_FLAGS="$SAFE_FLAGS,hang"
fi
if [[ -z "${RADV_DEBUG:-}" ]]; then
  if [[ -n "${VK_ICD_FILENAMES:-}" && "${VK_ICD_FILENAMES}" == *mesa-ps4-patched* && "${PS4_WOW_LLVM:-0}" != "1" ]]; then
    export RADV_DEBUG="nodcc,nohiz,nongg,zerovram$SAFE_FLAGS"
  else
    export RADV_DEBUG="nodcc,nohiz,nongg,llvm,zerovram$SAFE_FLAGS"
  fi
fi
echo "RADV_DEBUG=$RADV_DEBUG"
# PS4 RADV (mesa ~21) is Vulkan 1.2 — DXVK 2.1+ needs 1.3. Use DXVK ≤1.10.3 in the prefix.
unset DXVK_ASYNC
# esync can amplify submit storms on this kernel — default off for Forever on Gladius
export WINEESYNC="${WINEESYNC:-0}"
# Enable DXVK d3d11; force winevulkan (BN soft-GL sets winevulkan=disable + vulkan-1=native)
export WINEDLLOVERRIDES="mscoree,mshtml,locationapi=d;vulkan-1,winevulkan=b;d3d11,dxgi,d3d10,d3d10_1,d3d10core,d3d9=n,b"

# Seed potato config if empty / missing
if [[ ! -s "$FOREVER/WTF/Config.wtf" ]]; then
  if [[ -x /usr/local/sbin/wow-forever-potato-config.sh ]]; then
    /usr/local/sbin/wow-forever-potato-config.sh "$U" || true
  elif [[ -f "$(dirname "$0")/wow-forever-potato-config.sh" ]]; then
    bash "$(dirname "$0")/wow-forever-potato-config.sh" "$U" || true
  fi
fi

# DXVK self-heal (2026-12-20): Battle.net / wineboot prefix updates silently put Wine's
# builtin d3d11/dxgi back → WoW sees wined3d "ATI Radeon HD 5600, dx11:false" → "Your 3D
# accelerator card is not supported". Re-copy DXVK 1.10.3 (last Vulkan-1.2 build) every launch.
DXVK_DIR="${PS4_DXVK_DIR:-$H/Games/dxvk-1.10.3}"
if [[ -d "$DXVK_DIR/x64" ]]; then
  for _d in d3d11 dxgi d3d10core d3d10 d3d10_1 d3d9; do
    for _pair in "x64:system32" "x32:syswow64"; do
      _src="$DXVK_DIR/${_pair%%:*}/$_d.dll" _dst="$WINEPREFIX/drive_c/windows/${_pair##*:}/$_d.dll"
      if [[ -f "$_src" ]] && ! cmp -s "$_src" "$_dst"; then
        cp -f "$_src" "$_dst" && echo "dxvk: restored ${_pair##*:}/$_d.dll"
      fi
    done
  done
  unset _d _pair _src _dst
else
  echo "WARN: DXVK missing at $DXVK_DIR — WoW will fall back to wined3d and refuse the GPU" >&2
fi
# DXVK writes Wow_d3d11.log / Wow_dxgi.log here — proof that DXVK (not wined3d) loaded.
export DXVK_LOG_PATH="${DXVK_LOG_PATH:-$FOREVER}"

cd "$FOREVER"
# Prefer THIS runner's wine only — never /usr/bin/wine64 (often ancient).
if [[ -x "$WINEBIN/bin/wine64" ]]; then
  WINE="$WINEBIN/bin/wine64"
elif [[ -x "$WINEBIN/bin/wine" ]]; then
  WINE="$WINEBIN/bin/wine"
else
  echo "FAIL: no wine/wine64 under $WINEBIN/bin" >&2
  exit 1
fi

# OpenGL mode (2026-12-20): every RADV/DXVK run hangs the Gladius gfx ring on Wow's first
# command buffers, while radeonsi GL (Xorg glamor, HL2) is stable: "AMD LIVERPOOL … OpenGL 4.5
# core, direct rendering". wined3d (D3D11→GL) on real radeonsi may reach the login screen.
# The earlier "ATI Radeon HD 5600 dx11:false" was wined3d's unknown-GPU fallback card, which
# Forever rejects → spoof a GCN2 card (R7 260X Bonaire 1002:6658, same generation as Liverpool).
# Enable: PS4_WOW_GL=1 or `touch ~/.config/ps4-wow-gl` (desktop icon has no env).
if [[ "${PS4_WOW_GL:-0}" == "1" || -e "$H/.config/ps4-wow-gl" ]]; then
  echo "=== OpenGL mode: wined3d on radeonsi (no DXVK/RADV) ==="
  export WINEDLLOVERRIDES="mscoree,mshtml,locationapi=d;d3d11,dxgi,d3d10,d3d10_1,d3d10core,d3d9,wined3d=b"
  unset VK_ICD_FILENAMES DXVK_HUD DXVK_CONFIG DXVK_CONFIG_FILE RADV_DEBUG
  # Each `wine reg add` boots the prefix (~40 s here) — only write when user.reg lacks the spoof.
  if ! grep -q '"VideoPciDeviceID"=dword:00006658' "$WINEPREFIX/user.reg" 2>/dev/null; then
    _k='HKCU\Software\Wine\Direct3D'
    "$WINE" reg add "$_k" /v renderer /t REG_SZ /d gl /f >/dev/null 2>&1 || true
    "$WINE" reg add "$_k" /v csmt /t REG_DWORD /d 1 /f >/dev/null 2>&1 || true
    "$WINE" reg add "$_k" /v VideoPciVendorID /t REG_DWORD /d 0x1002 /f >/dev/null 2>&1 || true
    "$WINE" reg add "$_k" /v VideoPciDeviceID /t REG_DWORD /d 0x6658 /f >/dev/null 2>&1 || true
    "$WINE" reg add "$_k" /v VideoMemorySize /t REG_SZ /d 2048 /f >/dev/null 2>&1 || true
    unset _k
  fi
  # Why does wined3d report < FL 11_0 (Wow gx.log "dx11:false")? `touch ~/.config/ps4-wow-debug`.
  if [[ -e "$H/.config/ps4-wow-debug" ]]; then
    export WINEDEBUG="+d3d11,+dxgi,+d3d_caps,warn+d3d,err+all"
    echo "WINEDEBUG=$WINEDEBUG (output in this log)"
  fi
fi

echo "=== wow-forever launch ($([[ -n "${VK_ICD_FILENAMES:-}" ]] && echo RADV/DXVK || echo wined3d/GL)) ==="
echo "prefix=$WINEPREFIX"
echo "wine=$WINE ($("$WINE" --version 2>/dev/null || true))"
echo "exe=$WOW_EXE"
echo "VK_ICD_FILENAMES=${VK_ICD_FILENAMES:-<unset: OpenGL mode>}"

# Default to D3D11 (DXVK); callers may pass extra args after.
EXTRA=("$@")
if ((${#EXTRA[@]} == 0)); then
  EXTRA=(-d3d11)
fi

if ((USE_BNET)); then
  # Per-exe DLL overrides (env WINEDLLOVERRIDES would hit BN CEF too). regedit boots the prefix
  # (~40 s here) → only when the marker value is missing.
  if ! grep -q '"ps4-wow-appdefaults"="2"' "$WINEPREFIX/user.reg" 2>/dev/null; then
    _reg="${XDG_RUNTIME_DIR:-/tmp}/ps4-wow-appdefaults.reg"
    cat >"$_reg" <<'EOF'
REGEDIT4

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\Wow.exe\DllOverrides]
"d3d11"="native,builtin"
"dxgi"="native,builtin"
"d3d10core"="native,builtin"
"d3d10"="native,builtin"
"d3d10_1"="native,builtin"
"d3d9"="native,builtin"
"winevulkan"="builtin"
"vulkan-1"="builtin"

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\Battle.net.exe\DllOverrides]
"winevulkan"=""

[HKEY_CURRENT_USER\Software\Wine\PS4]
"ps4-wow-appdefaults"="2"
EOF
    "$WINE" regedit /S "$_reg" >/dev/null 2>&1 || echo "WARN: regedit AppDefaults failed" >&2
    unset _reg
  fi
  # BN CEF stays software: GL-only knobs (DXVK/RADV use Vulkan, unaffected) + HW accel off.
  export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_GL_VERSION_OVERRIDE=3.3 \
    MESA_GLSL_VERSION_OVERRIDE=330 SDL_VIDEODRIVER=x11
  export WINEDLLOVERRIDES="mscoree,mshtml,locationapi=d"
  export PS4_WOW_GPU_ENV=1
  _cfg="$WINEPREFIX/drive_c/users/$U/AppData/Roaming/Battle.net/Battle.net.config"
  if [[ -f "$_cfg" ]] && command -v python3 >/dev/null; then
    python3 - "$_cfg" <<'PY' 2>/dev/null || true
import json, sys
p = sys.argv[1]
cfg = json.load(open(p))
cfg.setdefault("Client", {})["HardwareAcceleration"] = "false"
json.dump(cfg, open(p, "w"), indent=4)
open(p, "a").write("\n")
PY
  fi
  unset _cfg
  # Stale Agent from a soft-GL BN session would hand its env to the game — stop it.
  pkill -f 'Agent\.exe --session' 2>/dev/null || true
  echo "login: Battle.net Play (BN started with GPU env; Wow gets -launcherlogin from BN)"
  _notify "Battle.net starting — press Play on WoW: Forever."
  # JWM leaves battle.net.exe UnMapped without a virtual desktop. Cap covers BN + Wow (child).
  CMD=("$WINE" explorer "/desktop=BattleNet,1280x800" "$BNET_EXE")
  if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
    exec /usr/local/bin/ps4-run-heavy 3200M -- "${CMD[@]}"
  fi
  exec "${CMD[@]}"
fi

# Virtual desktop is GOOD for Battle.net CEF; BAD for Forever on JWM:
# taskbar shows "wine"/explorer, cursor never becomes in-game, looks worse (2026-12-18).
# Opt-in only: PS4_WOW_VDESK=1
USE_VDESK=0
[[ "${PS4_WOW_VDESK:-0}" == "1" ]] && USE_VDESK=1
for a in "${EXTRA[@]}"; do
  [[ "$a" == *"/desktop="* ]] && USE_VDESK=0
done

if ((USE_VDESK)); then
  CMD=("$WINE" explorer "/desktop=WoWForever,960x540" "$WOW_EXE" "${EXTRA[@]}")
else
  CMD=("$WINE" "$WOW_EXE" "${EXTRA[@]}")
fi
# gamemoderun optional — skip by default on Gladius (extra scheduling noise during hang)
if [[ "${PS4_WOW_GAMEMODE:-0}" == "1" ]] && command -v gamemoderun >/dev/null 2>&1; then
  CMD=(gamemoderun "${CMD[@]}")
fi
# Leave headroom for X — heavy games that hang DRM take the whole session with them.
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 2400M -- "${CMD[@]}"
fi
exec "${CMD[@]}"

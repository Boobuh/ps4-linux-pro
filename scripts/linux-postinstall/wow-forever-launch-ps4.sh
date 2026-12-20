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

# Memory gate (advisory)
avail_kb=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
if (( avail_kb < 1200000 )); then
  echo "WARN: MemAvailable $((avail_kb/1024))MiB < 1.2GiB — quit Battle.net / browsers first" >&2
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
if [[ -z "${RADV_DEBUG:-}" ]]; then
  if [[ -n "${VK_ICD_FILENAMES:-}" && "${VK_ICD_FILENAMES}" == *mesa-ps4-patched* && "${PS4_WOW_LLVM:-0}" != "1" ]]; then
    export RADV_DEBUG="nodcc,nohiz,nongg,zerovram"
  else
    export RADV_DEBUG="nodcc,nohiz,nongg,llvm,zerovram"
  fi
fi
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

echo "=== wow-forever launch (RADV/DXVK) ==="
echo "prefix=$WINEPREFIX"
echo "wine=$WINE ($("$WINE" --version 2>/dev/null || true))"
echo "exe=$WOW_EXE"
echo "VK_ICD_FILENAMES=$VK_ICD_FILENAMES"

# Default to D3D11 (DXVK); callers may pass extra args after.
EXTRA=("$@")
if ((${#EXTRA[@]} == 0)); then
  EXTRA=(-d3d11)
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

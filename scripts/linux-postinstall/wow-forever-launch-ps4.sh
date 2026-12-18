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
# Prefer RADV ICD over llvmpipe
export VK_ICD_FILENAMES="${VK_ICD_FILENAMES:-/usr/share/vulkan/icd.d/radeon_icd.x86_64.json}"
export DXVK_HUD="${DXVK_HUD:-fps}"
# Cap present rate — reduces Gladius IMMEDIATE thrash that wedged X (2026-12-18)
export DXVK_FRAME_RATE="${DXVK_FRAME_RATE:-30}"
export MESA_VK_WSI_PRESENT_MODE="${MESA_VK_WSI_PRESENT_MODE:-fifo}"
# Liverpool/Gladius: disable risky compression paths (common RADV hang mitigations)
export RADV_DEBUG="${RADV_DEBUG:-nodcc,nohiz}"
# PS4 RADV (mesa ~21) is Vulkan 1.2 — DXVK 2.1+ needs 1.3. Use DXVK ≤1.10.3 in the prefix.
unset DXVK_ASYNC
export WINEESYNC="${WINEESYNC:-1}"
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

CMD=("$WINE" "$WOW_EXE" "${EXTRA[@]}")
if command -v gamemoderun >/dev/null 2>&1; then
  CMD=(gamemoderun "${CMD[@]}")
fi
# Leave ~700MiB+ for X/desktop — 3200M left too little headroom last hang.
if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
  exec /usr/local/bin/ps4-run-heavy 2800M -- "${CMD[@]}"
fi
exec "${CMD[@]}"

#!/usr/bin/env bash
# Launch WoW Forever with REAL Gladius/RADV — NEVER inherit Battle.net soft-GL.
# Usage: wow-forever-launch-ps4.sh [extra wine args…]
set -euo pipefail
U="${PS4_WOW_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" ]] || H=/home/psxita

# Per-user env overrides for A/B tests without editing this script (desktop icon has no env):
# ~/.config/ps4-wow-env holds KEY=VALUE lines, e.g. PS4_WOW_LLVM=1 or RADV_PS4_CMASK=1.
if [[ -f "$H/.config/ps4-wow-env" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "$H/.config/ps4-wow-env"
  set +a
  echo "env overrides: $(grep -vE '^\s*(#|$)' "$H/.config/ps4-wow-env" | tr '\n' ' ')"
fi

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
# Stale Wine session trap (2026-12-21, proven): Wine creates new processes inside the RUNNING
# wineserver session, which keeps the env it was first started with. After a test override
# (PS4_WOW_LLVM=1) was removed, "Exit Battle.net" + icon still gave BN (and Wow) the old
# RADV_DEBUG=…llvm… → Wow crashed at device create. So every session is stamped with a signature
# of the env overrides; a session with another stamp is ended cleanly (wineboot end-session,
# keeps the BN login) and started fresh. Never while Wow.exe runs.
# Locale trap (2026-12-21 19:36, proven): a session started without LANG (ssh, cron) runs Wine in the
# C locale → UTF-8 Linux filenames (Cyrillic character dir under WTF/Account) decode to garbage →
# Agent "Permissions check failure (2123)" → Play turns into Update → "Unable to fix permissions
# (2113)". Always run Wine with a UTF-8 locale (system /etc/locale.conf, else en_US.UTF-8).
if [[ -z "${LC_ALL:-}" && ( -z "${LANG:-}" || "$LANG" == C || "$LANG" == POSIX || "$LANG" != *[Uu][Tt][Ff]* ) ]]; then
  LANG=$(sed -n 's/^LANG=//p' /etc/locale.conf 2>/dev/null | tr -d '"' | head -1)
  [[ "$LANG" == *[Uu][Tt][Ff]* ]] || LANG=en_US.UTF-8
  export LANG
fi
PS4_WOW_ENV_SIG=$( { echo "v2 LANG=$LANG LC_ALL=${LC_ALL:-}"; grep -vE '^\s*(#|$)' "$H/.config/ps4-wow-env" 2>/dev/null || true; } | cksum | cut -d' ' -f1)
export PS4_WOW_ENV_SIG
_session_env() { # $1 = KEY → value of KEY in the running wineserver's env (empty if none)
  local _p
  for _p in $(pgrep -u "$(id -u)" -x wineserver 2>/dev/null); do
    tr '\0' '\n' <"/proc/$_p/environ" 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX" || continue
    echo "running"
    tr '\0' '\n' <"/proc/$_p/environ" 2>/dev/null | sed -n "s/^$1=//p"
    return 0
  done
}
_end_wine_session() {
  _notify "Restarting Battle.net with the current WoW settings…"
  WINEPREFIX="$WINEPREFIX" WINEDEBUG=-all timeout 90 "$WINEBIN/bin/wine" wineboot --end-session --shutdown \
    >/dev/null 2>&1 || true
  WINEPREFIX="$WINEPREFIX" timeout 30 "$WINEBIN/bin/wineserver" -w 2>/dev/null ||
    WINEPREFIX="$WINEPREFIX" "$WINEBIN/bin/wineserver" -k 2>/dev/null || true
  # Wrappers of the old session (ps4-run-heavy → start.exe) exit with their wineserver.
  sleep 2
}
if ((USE_BNET)); then
  _sess=$(_session_env PS4_WOW_ENV_SIG)
  if [[ -n "$_sess" && "$(sed -n 2p <<<"$_sess")" != "$PS4_WOW_ENV_SIG" ]]; then
    if pgrep -f '_forever_.Wow\.exe' >/dev/null 2>&1; then
      _notify "WoW is running with old settings — quit WoW, then click WoW Forever again."
      exit 0
    fi
    echo "stale wine session (env sig '$(sed -n 2p <<<"$_sess")' != '$PS4_WOW_ENV_SIG') → ending it"
    _end_wine_session
  fi
  _bn_pid=$(pgrep -f -i '^[A-Za-z]:.*Battle\.net\.exe' | head -1 || true)
  if [[ -n "$_bn_pid" ]]; then
    _notify "Battle.net is already running with the current WoW settings — press Play there."
    exit 0
  fi
  unset _sess _bn_pid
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
  # LLVM backend needs the REAL Ubuntu LLVM 11 the sidecar was built against: the default
  # libLLVM-11.so.1 is a 5-symbol shim over llvm-libs-git r355126 (pre-release snapshot,
  # different ABI) — fine for ACO, crashes RADV_DEBUG=llvm at device create (2026-12-21).
  # Opt-in only: real lib + its deps live in $MESA_PS4/llvm11-real (ps4-mesa-sidecar-install.sh).
  _real="$MESA_PS4/llvm11-real"
  for _base in libLLVM-11.so.1 libedit.so.2 libtinfo.so.6 libbsd.so.0 libffi.so.7; do
    if [[ "${PS4_WOW_LLVM:-0}" == "1" && -f "$_real/$_base" ]]; then
      ln -sfn "$_real/$_base" "$_vk_only/$_base"
    elif [[ "$(readlink "$_vk_only/$_base" 2>/dev/null)" == "$_real/"* ]]; then
      rm -f "$_vk_only/$_base"
      [[ -e "$_mesa_lib/$_base" ]] && ln -sfn "$_mesa_lib/$_base" "$_vk_only/$_base"
    fi
  done
  [[ "${PS4_WOW_LLVM:-0}" == "1" ]] && echo "llvm: real LLVM 11 from $_real"
  unset _real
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
export DXVK_FRAME_RATE="${DXVK_FRAME_RATE:-60}"  # 60 target (2026-12-22); fifo below keeps it vsync-paced
export MESA_VK_WSI_PRESENT_MODE="${MESA_VK_WSI_PRESENT_MODE:-fifo}"
# DXVK 1.10.x: DXVK_CONFIG env is unreliable / often ignored → always write dxvk.conf in cwd.
# Proven 2026-12-18: env said numCompilerThreads=1 but log still "Using 5 compiler threads".
DXVK_CONF="$FOREVER/dxvk.conf"  # written by wow-forever-fixup.sh
export DXVK_CONFIG_FILE="${DXVK_CONFIG_FILE:-$DXVK_CONF}"
# Backup syntax (no spaces) if a newer DXVK honors the env
export DXVK_CONFIG="${DXVK_CONFIG:-dxvk.numCompilerThreads=1;dxvk.maxFrameRate=60;dxgi.syncInterval=1}"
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

# Update-proof fixes (DXVK dlls, dxvk.conf, AppDefaults registry, BN HW accel off, potato
# Config.wtf) live in ONE idempotent script, also run by the wow-forever-fixup.path unit after
# every Battle.net/WoW/Wine update (inotify, no polling).
_fixup=/usr/local/sbin/wow-forever-fixup.sh
[[ -x "$_fixup" ]] || _fixup="$(dirname "$0")/wow-forever-fixup.sh"
if [[ -f "$_fixup" ]]; then
  PS4_WOW_USER="$U" bash "$_fixup" || true
else
  echo "WARN: wow-forever-fixup.sh missing — DXVK/registry/config fixes not applied" >&2
fi
unset _fixup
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
  # Per-exe DLL overrides (AppDefaults) were applied by wow-forever-fixup.sh above.
  # BN CEF stays software: GL-only knobs (DXVK/RADV use Vulkan, unaffected) + HW accel off.
  export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe MESA_GL_VERSION_OVERRIDE=3.3 \
    MESA_GLSL_VERSION_OVERRIDE=330 SDL_VIDEODRIVER=x11
  export WINEDLLOVERRIDES="mscoree,mshtml,locationapi=d"
  export PS4_WOW_GPU_ENV=1
  # Stale Agent from a soft-GL BN session would hand its env to the game — stop it.
  pkill -f 'Agent\.exe --session' 2>/dev/null || true
  # BN auto-close after sign-in: wow-forever-bnet-autoclose.path (event-driven, starts with Wow).
  echo "login: Battle.net Play (BN started with GPU env; Wow gets -launcherlogin from BN)"
  _notify "Battle.net starting — press Play on WoW: Forever."
  # No Wine virtual desktop (2026-12-22): it showed as a blue full-screen frame behind BN and Wow.
  # Without it, battle.net.exe creates its main Qt window ("Battle.net", 640x480) but under JWM
  # nothing maps it, so BN looked like it never opened. Mapping that one window once is enough:
  # the login window, then the maximized client, appear by themselves (proven on the TV).
  # The helper below polls only during BN startup (<= 120 s) and exits after the map.
  # PS4_BNET_VDESK=1 restores the old virtual desktop. Cap covers BN + Wow (child).
  if [[ "${PS4_BNET_VDESK:-0}" == "1" ]]; then
    CMD=("$WINE" explorer "/desktop=BattleNet,1280x800" "$BNET_EXE")
  else
    CMD=("$WINE" "$BNET_EXE")
    if command -v xdotool >/dev/null 2>&1; then
      (
        for _ in $(seq 1 120); do
          sleep 1
          for w in $(xdotool search --classname '^battle\.net\.exe$' 2>/dev/null); do
            [[ "$(xdotool getwindowname "$w" 2>/dev/null)" == "Battle.net" ]] || continue
            st=$(xwininfo -id "$w" 2>/dev/null | awk '/Map State:/{print $3}')
            [[ "$st" == IsViewable ]] && exit 0
            if [[ "$st" == IsUnMapped ]]; then
              xdotool windowmap "$w" 2>/dev/null && echo "bnet-map: mapped Battle.net window $w"
              exit 0
            fi
          done
        done
      ) </dev/null &
      disown || true
    fi
  fi
  if [[ -x /usr/local/bin/ps4-run-heavy ]]; then
    PS4_HEAVY_NICE="${PS4_HEAVY_NICE:-0}" PS4_HEAVY_IOCLASS="${PS4_HEAVY_IOCLASS:-2}" exec /usr/local/bin/ps4-run-heavy 3200M -- "${CMD[@]}"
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
  PS4_HEAVY_NICE="${PS4_HEAVY_NICE:-0}" PS4_HEAVY_IOCLASS="${PS4_HEAVY_IOCLASS:-2}" exec /usr/local/bin/ps4-run-heavy 2400M -- "${CMD[@]}"
fi
exec "${CMD[@]}"

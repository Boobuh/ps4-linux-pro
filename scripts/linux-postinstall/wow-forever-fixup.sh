#!/usr/bin/env bash
# Re-apply the PS4 WoW Forever fixes that Battle.net / WoW / Wine updates undo. Idempotent: when
# everything is already right it writes nothing (so it cannot re-trigger its own path unit).
# Callers: wow-forever-launch-ps4.sh (every launch) and wow-forever-fixup.path (systemd --user,
# inotify, event-driven: zero processes until a watched file changes). See
# docs/WOW-FOREVER-PS4-OPT.md "Auto re-apply after updates".
# Usage: wow-forever-fixup.sh [--event]   (--event: debounce, then log to ~/.cache/ps4-wow-fixup.log)
set -uo pipefail
U="${PS4_WOW_USER:-$(id -un)}"
[[ "$U" == root ]] && U=psxita
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" ]] || H=/home/psxita
WINEPREFIX="${WINEPREFIX:-$H/Games/battlenet}"
WINEBIN="${WINEBIN:-$H/Games/runners/wine-11.23-staging-amd64}"
WOWDIR="$WINEPREFIX/drive_c/Program Files (x86)/World of Warcraft"
FOREVER="${WOW_FOREVER:-$WOWDIR/_forever_}"
export WINEPREFIX

if [[ "${1:-}" == "--event" ]]; then
  # An update writes many files; wait until the Agent has been quiet for 30 s (max 10 min).
  _log="$H/.cache/ps4-wow-fixup.log"
  mkdir -p "${_log%/*}"
  exec >>"$_log" 2>&1
  echo "=== $(date '+%F %T') fixup (event) ==="
  _deadline=$((SECONDS + 600))
  while ((SECONDS < _deadline)); do
    _newest=$(find "$WOWDIR" -maxdepth 2 -newermt '30 seconds ago' -print -quit 2>/dev/null)
    [[ -z "$_newest" ]] && break
    sleep 10
  done
fi

changed=0
_wow_running() { pgrep -f '_forever_.Wow\.exe' >/dev/null 2>&1; }

# 1. DXVK 1.10.3 (last Vulkan-1.2 build). wineboot / prefix updates put Wine's builtin d3d11/dxgi
#    back → wined3d "ATI Radeon HD 5600, dx11:false" → "3D accelerator card is not supported".
DXVK_DIR="${PS4_DXVK_DIR:-$H/Games/dxvk-1.10.3}"
if [[ -d "$DXVK_DIR/x64" ]]; then
  for _d in d3d11 dxgi d3d10core d3d10 d3d10_1 d3d9; do
    for _pair in "x64:system32" "x32:syswow64"; do
      _src="$DXVK_DIR/${_pair%%:*}/$_d.dll" _dst="$WINEPREFIX/drive_c/windows/${_pair##*:}/$_d.dll"
      if [[ -f "$_src" ]] && ! cmp -s "$_src" "$_dst"; then
        # temp + rename: never rewrite a DLL in place under a running Wine process (mmap → SIGBUS)
        cp -f "$_src" "$_dst.ps4tmp" && mv -f "$_dst.ps4tmp" "$_dst" &&
          echo "dxvk: restored ${_pair##*:}/$_d.dll" && changed=1
      fi
    done
  done
else
  echo "WARN: DXVK missing at $DXVK_DIR — WoW will fall back to wined3d and refuse the GPU" >&2
fi

# 2. dxvk.conf in Wow's cwd (DXVK 1.10 ignores the DXVK_CONFIG env; proven 2026-12-18).
if [[ -d "$FOREVER" && "${PS4_WOW_WRITE_DXVK_CONF:-1}" == "1" ]]; then
  _want='# PS4 Gladius / Liverpool — keep CS submits calm (see docs/WOW-FOREVER-PS4-OPT.md)
dxvk.numCompilerThreads = 1
dxvk.maxFrameRate = 60
dxgi.syncInterval = 1
dxgi.numBackBuffers = 2'
  if [[ "$(cat "$FOREVER/dxvk.conf" 2>/dev/null)" != "$_want" ]]; then
    printf '%s\n' "$_want" >"$FOREVER/dxvk.conf" && echo "dxvk.conf: rewritten" && changed=1
  fi
fi

# 3. Per-exe DLL overrides for the Battle.net Play path (Wow → DXVK + winevulkan; BN CEF → no
#    Vulkan). regedit boots the prefix (~40 s cold) → only when the marker is missing.
if ! grep -q '"ps4-wow-appdefaults"="2"' "$WINEPREFIX/user.reg" 2>/dev/null; then
  _wine="$WINEBIN/bin/wine"
  [[ -x "$_wine" ]] || _wine="$WINEBIN/bin/wine64"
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
  if [[ -x "$_wine" ]] && WINEDEBUG=-all "$_wine" regedit /S "$_reg" >/dev/null 2>&1; then
    echo "registry: AppDefaults (Wow.exe / Battle.net.exe) re-applied"; changed=1
  else
    echo "WARN: regedit AppDefaults failed" >&2
  fi
  rm -f "$_reg"
fi

# 4. Battle.net CEF hardware acceleration off (GPU CEF on Gladius = slow/black UI).
_cfg="$WINEPREFIX/drive_c/users/$U/AppData/Roaming/Battle.net/Battle.net.config"
if [[ -f "$_cfg" ]] && command -v python3 >/dev/null; then
  python3 - "$_cfg" <<'PY' && changed=1 || true
import json, sys
p = sys.argv[1]
cfg = json.load(open(p))
c = cfg.setdefault("Client", {})
if c.get("HardwareAcceleration") == "false":
    sys.exit(1)
c["HardwareAcceleration"] = "false"
json.dump(cfg, open(p, "w"), indent=4)
open(p, "a").write("\n")
print("Battle.net.config: HardwareAcceleration=false")
PY
fi

# 5. Potato Config.wtf (a new build / the in-game preset re-enables heavy settings). Never while
#    Wow runs (it rewrites Config.wtf at exit). Keep own settings: ~/.config/ps4-wow-keep-settings.
_potato=/usr/local/sbin/wow-forever-potato-config.sh
[[ -x "$_potato" ]] || _potato="$(dirname "$0")/wow-forever-potato-config.sh"
if [[ -f "$_potato" && -d "$FOREVER" ]] && ! _wow_running; then
  if [[ ! -s "$FOREVER/WTF/Config.wtf" ]]; then
    bash "$_potato" "$U" && changed=1
  elif [[ ! -e "$H/.config/ps4-wow-keep-settings" ]]; then
    bash "$_potato" "$U" --perf-only || true
  fi
fi

((changed)) && echo "fixup: done (changes applied)" || echo "fixup: done (already OK)"
exit 0

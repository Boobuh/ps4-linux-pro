#!/usr/bin/env bash
# Seed WoW Forever WTF/Config.wtf for PS4 Arch (potato + D3D11 + 720p + FPS 30).
# Safe to re-run: merges keys; does not wipe unknown settings.
set -euo pipefail
U="${1:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" ]] || H=/home/psxita
FOREVER="${WOW_FOREVER:-$H/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_}"
WTF="$FOREVER/WTF"
CFG="$WTF/Config.wtf"

[[ -d "$FOREVER" ]] || { echo "FAIL: missing $FOREVER" >&2; exit 1; }
install -d -o "$U" -g "$U" "$WTF" 2>/dev/null || install -d "$WTF"

# Potato SoT (docs/WOW-FOREVER-PS4-OPT.md) — Gladius-safe defaults after 2026-12-18 hang
declare -A SETS=(
  [gxApi]='"D3D11"'
  [gxWindow]='"1"'
  [gxMaximize]='"0"'
  [gxResolution]='"960x540"'
  [gxWindowedResolution]='"960x540"'
  [graphicsQuality]='"1"'
  [giQuality]='"0"'
  [RAIDgiQuality]='"0"'
  [graphicsComputeEffects]='"0"'
  [graphicsShadowQuality]='"0"'
  [SSAO]='"0"'
  [ResampleQuality]='"0"'
  [RenderScale]='"0.60"'
  [maxFPS]='"30"'
  [maxFPSBk]='"8"'
  [vsync]='"1"'
  [horizonClip]='"300"'
  [entityLod]='"1"'
  [groundEffectDensity]='"8"'
  [groundEffectDist]='"40"'
  [projectedTextures]='"0"'
  [rippleDetail]='"0"'
  [reflectionMode]='"0"'
  [waterDetail]='"0"'
  [sunShafts]='"0"'
  [particleDensity]='"5"'
  [spellClutter]='"0"'
)

tmp=$(mktemp)
[[ -f "$CFG" ]] && cp -f "$CFG" "$tmp" || : >"$tmp"

# Upsert SET keys
upsert() {
  local key=$1 val=$2
  if grep -qE "^SET ${key} " "$tmp" 2>/dev/null; then
    sed -i -E "s|^SET ${key} .*|SET ${key} ${val}|" "$tmp"
  else
    printf 'SET %s %s\n' "$key" "$val" >>"$tmp"
  fi
}

for k in "${!SETS[@]}"; do
  upsert "$k" "${SETS[$k]}"
done

install -m644 -o "$U" -g "$U" "$tmp" "$CFG" 2>/dev/null || install -m644 "$tmp" "$CFG"
rm -f "$tmp"
chown "$U:$U" "$CFG" 2>/dev/null || true
echo "OK potato Config.wtf → $CFG"
grep -E 'gxApi|giQuality|gxResolution|maxFPS|RenderScale' "$CFG" | head -20

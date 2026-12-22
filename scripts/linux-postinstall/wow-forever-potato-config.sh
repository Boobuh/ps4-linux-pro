#!/usr/bin/env bash
# Seed WoW Forever WTF/Config.wtf for PS4 Arch (potato + D3D11 + 720p + FPS cap 60).
# Safe to re-run: merges keys; does not wipe unknown settings.
# Usage: wow-forever-potato-config.sh [user] [--perf-only]
#   --perf-only: skip window-size keys (launcher re-applies perf keys every launch, because
#   the in-game "Experience Preset" / graphics menu rewrites Config.wtf at exit — 2026-12-21
#   it had re-enabled compute effects, 3-cascade shadows, projected textures → 18 FPS + red glow).
set -euo pipefail
U="${1:-psxita}"
PERF_ONLY=0
[[ "${2:-}" == "--perf-only" ]] && PERF_ONLY=1
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" ]] || H=/home/psxita
FOREVER="${WOW_FOREVER:-$H/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_}"
WTF="$FOREVER/WTF"
CFG="$WTF/Config.wtf"

[[ -d "$FOREVER" ]] || { echo "FAIL: missing $FOREVER" >&2; exit 1; }
install -d -o "$U" -g "$U" "$WTF" 2>/dev/null || install -d "$WTF"

# Potato SoT (docs/WOW-FOREVER-PS4-OPT.md) — Gladius-safe defaults after 2026-12-18 hang
declare -A SEED_ONLY=(
  [gxWindow]='"1"'
  [gxMaximize]='"0"'
  [gxResolution]='"960x540"'
  [gxWindowedResolution]='"960x540"'
)
declare -A SETS=(
  [gxApi]='"D3D11"'
  [graphicsQuality]='"1"'
  [giQuality]='"0"'
  [RAIDgiQuality]='"0"'
  [graphicsComputeEffects]='"0"'
  [graphicsShadowQuality]='"0"'
  [raidGraphicsShadowQuality]='"0"'
  [raidGraphicsComputeEffects]='"0"'
  # Shadows OFF (user request 2026-12-21): no dynamic shadow maps at all
  [shadowMode]='"0"'
  [RAIDshadowMode]='"0"'
  [shadowNumCascades]='"1"'
  [RAIDshadowNumCascades]='"1"'
  [shadowBlendCascades]='"0"'
  [RAIDshadowBlendCascades]='"0"'
  [shadowTextureSize]='"512"'
  [volumeFogLevel]='"0"'
  [RAIDVolumeFogLevel]='"0"'
  [raidGraphicsProjectedTextures]='"0"'
  [RAIDprojectedTextures]='"0"'
  [SSAO]='"0"'
  [ResampleQuality]='"0"'
  [renderScale]='"0.60"'
  [maxFPS]='"60"'   # target 60 (user, 2026-12-22); fifo present stays, so no IMMEDIATE-mode hang
  [maxFPSBk]='"8"'
  [vsync]='"1"'
  [horizonClip]='"300"'
  [entityLod]='"1"'
  [groundEffectDensity]='"8"'
  [groundEffectDist]='"0"'
  # CPU-bound on Jaguar (2026-12-22: main + render thread ~100% each, 10–16 FPS in Booty Bay):
  # draw less per frame. farclip was still 3000 under horizonClip 300.
  [farclip]='"400"'
  [graphicsViewDistance]='"0"'
  [terrainLodDist]='"150"'
  [wmoLodDist]='"150"'
  [doodadLodScale]='"25"'
  [lodObjectCullSize]='"60"'
  [weatherDensity]='"0"'
  [projectedTextures]='"0"'
  [rippleDetail]='"0"'
  [reflectionMode]='"0"'
  [waterDetail]='"0"'
  [sunShafts]='"0"'
  [particleDensity]='"0"'
  [spellClutter]='"0"'
  [particleMTDensity]='"0"'
  [spellVisualDensityFilterSetting]='"0"'
  [ffxGlow]='"0"'
  [ffxAntiAliasingMode]='"0"'
  # CPU side (2026-12-23): the box is CPU-bound (Wow main + render thread ~100 % each). Less audio
  # mixing, no ragdoll physics, shorter nameplate range, no non-critical world preload. Unknown CVars
  # are ignored by the client, so a name this build lacks is harmless.
  [Sound_NumChannels]='"24"'
  [Sound_EnableReverb]='"0"'
  [Sound_EnableDSPEffects]='"0"'
  [Sound_EnablePositionalLowPassFilter]='"0"'
  [physicsLevel]='"0"'
  [nameplateMaxDistance]='"30"'
  [worldPreloadNonCritical]='"0"'
  # vsync on + <60 FPS = DXVK quantises to 30/20; off lets it float up to the 60 cap.
  [vsync]='"0"'
)

tmp=$(mktemp)
[[ -f "$CFG" ]] && cp -f "$CFG" "$tmp" || : >"$tmp"

# Upsert SET keys
upsert() {
  local key=$1 val=$2
  # WoW cvars are case-insensitive (client writes renderScale, older seed wrote RenderScale)
  if grep -qiE "^SET ${key} " "$tmp" 2>/dev/null; then
    sed -i -E "s|^SET ${key} .*|SET ${key} ${val}|I" "$tmp"
  else
    printf 'SET %s %s\n' "$key" "$val" >>"$tmp"
  fi
}

for k in "${!SETS[@]}"; do
  upsert "$k" "${SETS[$k]}"
done
if ((!PERF_ONLY)); then
  for k in "${!SEED_ONLY[@]}"; do
    upsert "$k" "${SEED_ONLY[$k]}"
  done
fi

install -m644 -o "$U" -g "$U" "$tmp" "$CFG" 2>/dev/null || install -m644 "$tmp" "$CFG"
rm -f "$tmp"
chown "$U:$U" "$CFG" 2>/dev/null || true
echo "OK potato Config.wtf → $CFG"
grep -iE '^SET (gxApi|shadowMode|graphicsComputeEffects|renderScale|maxFPS) ' "$CFG" | head -20

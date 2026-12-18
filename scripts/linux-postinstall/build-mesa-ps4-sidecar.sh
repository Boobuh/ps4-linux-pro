#!/usr/bin/env bash
# Build PS4 Gladius/Liverpool hang mitigations into a *sidecar* Mesa under
# /opt/mesa-ps4-patched — never overwrite system Mesa (keeps Xorg/HDMI stable).
#
# Context (2026-12-18): stock mesa-git 21.1 already IDs CHIP_GLADIUS, but Forever
# still hits amdgpu ring gfx timeout on dxvk-submit. rtyker's Neo hang patches
# target Mesa 26 + kernel 7.0; we backport the critical compute-IB + HiZ/CMASK
# disables onto the installed mesa-git ABI (glibc 2.33 / llvm 11).
#
# Usage (on Arch console, as root or sudo):
#   bash build-mesa-ps4-sidecar.sh
# Optional: MESA_SRC_URL=… MESA_JOBS=2 PREFIX=/opt/mesa-ps4-patched
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec sudo -n bash "$0" "$@"

PREFIX="${PREFIX:-/opt/mesa-ps4-patched}"
BUILD_ROOT="${BUILD_ROOT:-/home/psxita/mesa-build}"
JOBS="${MESA_JOBS:-2}"
# Match neocine mesa-git tip when possible; fallback tag.
MESA_REF="${MESA_REF:-mesa-21.1.8}"
LOG="$BUILD_ROOT/build.log"

mkdir -p "$BUILD_ROOT"
exec > >(tee -a "$LOG") 2>&1
echo "=== $(date -Is) mesa sidecar build prefix=$PREFIX ref=$MESA_REF jobs=$JOBS ==="

need() { command -v "$1" >/dev/null || { echo "MISSING $1"; exit 1; }; }
need meson
need ninja
need gcc
need python3
# git optional — tarball fallback below when git/clone I/O fails

# Build deps (no -Syu). Soft-fail if already present / unavailable.
pacman -S --needed --noconfirm \
  bison flex pkgconf expat libxml2 zlib libelf ncurses \
  libx11 libxext libxdamage libxfixes libxshmfence libxxf86vm libxrandr \
  2>/dev/null || true

# LLVM headers for -Dllvm=enabled (Mesa 21 RADV requires it; ACO still used at runtime).
# Prefer llvm11 on PS4 (matches llvm-libs-git 11); fall back to llvm / llvm-git.
if ! command -v llvm-config >/dev/null 2>&1; then
  echo "WARN: no llvm-config — trying llvm11 / llvm / llvm-git"
  pacman -S --needed --noconfirm --overwrite '*' llvm11 2>/dev/null \
    || pacman -S --needed --noconfirm llvm 2>/dev/null \
    || pacman -S --needed --noconfirm llvm-git 2>/dev/null \
    || true
fi
LLVM_OPT="-Dllvm=enabled"
command -v llvm-config >/dev/null 2>&1 || LLVM_OPT="-Dllvm=disabled"
# Console libdrm-git is often 2.4.104; Mesa 21.1.8 asks for 2.4.105 — relax after fetch.

SRC="$BUILD_ROOT/mesa"
if [[ ! -d "$SRC/.git" && ! -f "$SRC/VERSION" && ! -f "$SRC/meson.build" ]]; then
  echo "=== fetching Mesa $MESA_REF ==="
  rm -rf "$SRC"
  fetched=0
  if command -v git >/dev/null 2>&1; then
    git clone --depth 1 --branch "$MESA_REF" https://gitlab.freedesktop.org/mesa/mesa.git "$SRC" \
      && fetched=1 || true
  fi
  if [[ "$fetched" -ne 1 ]]; then
    # archive.mesa3d.org 404s for 21.x; GitLab archive is durable
    tar_bz="$BUILD_ROOT/${MESA_REF}.tar.bz2"
    url="https://gitlab.freedesktop.org/mesa/mesa/-/archive/${MESA_REF}/mesa-${MESA_REF}.tar.bz2"
    echo "=== tarball $url ==="
    if command -v curl >/dev/null 2>&1; then
      curl -fsSL -o "$tar_bz" "$url"
    elif command -v wget >/dev/null 2>&1; then
      wget -O "$tar_bz" "$url"
    else
      python3 - "$url" "$tar_bz" <<'PY'
import sys, urllib.request
urllib.request.urlretrieve(sys.argv[1], sys.argv[2])
PY
    fi
    mkdir -p "$SRC"
    tar -xjf "$tar_bz" -C "$BUILD_ROOT"
    # GitLab names the dir mesa-mesa-21.1.8 or mesa-mesa-21.1.8-…
    extracted="$(find "$BUILD_ROOT" -maxdepth 1 -type d -name "mesa-${MESA_REF}*" | head -1)"
    [[ -n "$extracted" ]] || extracted="$(find "$BUILD_ROOT" -maxdepth 1 -type d -name "mesa-mesa-*" | head -1)"
    [[ -n "$extracted" && "$extracted" != "$SRC" ]] && mv "$extracted" "$SRC"
  fi
fi
cd "$SRC"

# --- Apply programmatic hang mitigations (Mesa 21 layout) -----------------
python3 - <<'PY'
from pathlib import Path
cs = Path("src/amd/vulkan/winsys/amdgpu/radv_amdgpu_cs.c")
text = cs.read_text()
marker = "/* PS4_LINUX_PRO: no compute IB chain */"
if marker in text:
    print("radv_amdgpu_cs.c already patched")
else:
    # Per-CS flag so grow/finalize match create (do not mutate shared winsys).
    if "bool use_ib_bos;" not in text:
        text = text.replace(
            "   bool is_chained;\n",
            "   bool is_chained;\n   bool use_ib_bos; /* PS4: may differ from ws for compute */\n",
            1,
        )
    old = "   cs->ws = radv_amdgpu_winsys(ws);\n   radv_amdgpu_init_cs(cs, ring_type);\n\n   if (cs->ws->use_ib_bos) {"
    new = f"""   cs->ws = radv_amdgpu_winsys(ws);
   radv_amdgpu_init_cs(cs, ring_type);

   {marker}
   cs->use_ib_bos = cs->ws->use_ib_bos;
   {{
      const uint32_t pci = cs->ws->info.pci_id;
      if (pci >= 0x9920u && pci <= 0x9924u && cs->hw_ip == AMDGPU_HW_IP_COMPUTE)
         cs->use_ib_bos = false; /* MEC hangs on chained compute IBs (rtyker F-C1) */
   }}
   if (cs->use_ib_bos) {{"""
    if old not in text:
        raise SystemExit("create() pattern missing — wrong Mesa version")
    text = text.replace(old, new, 1)
    # Prefer per-CS flag everywhere in this file
    text = text.replace("cs->ws->use_ib_bos", "cs->use_ib_bos")
    # fix the assignment line we just wrote (would have become cs->use_ib_bos = cs->use_ib_bos)
    text = text.replace(
        "   cs->use_ib_bos = cs->use_ib_bos;",
        "   cs->use_ib_bos = cs->ws->use_ib_bos;",
        1,
    )
    cs.write_text(text)
    print("patched radv_amdgpu_cs.c (per-CS use_ib_bos, PS4 compute off)")
print("HiZ/CMASK: wow launcher keeps RADV_DEBUG=nohiz,nodcc,nongg")
# Console libdrm-git ~2.4.104 lacks amdgpu_query_video_caps_info (Mesa 21.1.8).
import re
from pathlib import Path as _P
gpu = _P("src/amd/common/ac_gpu_info.c")
gt = gpu.read_text()
if "PS4_LINUX_PRO: video caps skipped" not in gt:
    gt2, n = re.subn(
        r"   if \(info->drm_minor >= 41\) \{\n.*?   \}\n\n   /\* Add some margin of error",
        "   /* PS4_LINUX_PRO: video caps skipped — old libdrm */\n\n   /* Add some margin of error",
        gt,
        count=1,
        flags=re.S,
    )
    if n != 1:
        raise SystemExit("ac_gpu_info video-caps block missing")
    gpu.write_text(gt2)
    print("patched ac_gpu_info.c (skip video caps)")
# Mesa 21.1.8 asks libdrm >= 2.4.105; PS4 often has 2.4.104.
mb = _P("meson.build")
mt = mb.read_text()
if ">=2.4.105" in mt:
    mb.write_text(mt.replace(">=2.4.105", ">=2.4.104"))
    print("relaxed meson libdrm floor to 2.4.104")
PY

BUILD_DIR="$BUILD_ROOT/build"
rm -rf "$BUILD_DIR"
# Mesa 21 RADV/radeonsi require LLVM at configure time (ACO still used at runtime).
echo "=== meson setup (llvm=$LLVM_OPT) ==="
meson setup "$BUILD_DIR" \
  --prefix="$PREFIX" \
  -Dgallium-drivers=radeonsi \
  -Dvulkan-drivers=amd \
  -Dplatforms=x11 \
  -Dgles1=disabled \
  -Dgles2=enabled \
  -Dglx=dri \
  -Degl=enabled \
  -Dgbm=enabled \
  $LLVM_OPT \
  -Dshared-llvm=enabled \
  -Dvalgrind=disabled \
  -Dbuildtype=release \
  -Db_ndebug=true

echo "=== ninja -j$JOBS (long) ==="
ninja -C "$BUILD_DIR" -j"$JOBS"

echo "=== install to $PREFIX ==="
rm -rf "$PREFIX"
meson install -C "$BUILD_DIR"

# ICD path for sidecar
ICD_DIR="$PREFIX/share/vulkan/icd.d"
mkdir -p "$ICD_DIR"
if [[ -f "$PREFIX/lib/libvulkan_radeon.so" ]]; then
  cat >"$ICD_DIR/radeon_icd.x86_64.json" <<EOF
{
    "file_format_version": "1.0.0",
    "ICD": {
        "library_path": "$PREFIX/lib/libvulkan_radeon.so",
        "api_version": "1.2.0"
    }
}
EOF
fi

echo "=== done ==="
ls -la "$PREFIX/lib/libvulkan_radeon.so" "$PREFIX/lib/dri/radeonsi_dri.so" 2>/dev/null || \
  find "$PREFIX" -name 'libvulkan_radeon.so' -o -name 'radeonsi_dri.so' | head
echo "Wire game: LD_LIBRARY_PATH=$PREFIX/lib VK_ICD_FILENAMES=$ICD_DIR/radeon_icd.x86_64.json"
echo "Do NOT put this in /etc/environment for Xorg — Wow launcher only."

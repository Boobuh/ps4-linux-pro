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
need git
need python3

# Build deps (no -Syu). Soft-fail if already present / unavailable.
pacman -S --needed --noconfirm \
  bison flex pkgconf expat libxml2 zlib libelf ncurses \
  libx11 libxext libxdamage libxfixes libxshmfence libxxf86vm libxrandr \
  2>/dev/null || true

# LLVM headers for -Dllvm=enabled (ACO still links llvm-libs at runtime).
if ! pacman -Q llvm-git >/dev/null 2>&1 && ! pacman -Q llvm >/dev/null 2>&1; then
  echo "WARN: no llvm package — trying llvm-git; else llvm=disabled"
  pacman -S --needed --noconfirm llvm-git 2>/dev/null || true
fi
LLVM_OPT="-Dllvm=enabled"
pacman -Q llvm-git >/dev/null 2>&1 || pacman -Q llvm >/dev/null 2>&1 || LLVM_OPT="-Dllvm=disabled"

SRC="$BUILD_ROOT/mesa"
if [[ ! -d "$SRC/.git" ]]; then
  echo "=== cloning Mesa $MESA_REF ==="
  rm -rf "$SRC"
  git clone --depth 1 --branch "$MESA_REF" https://gitlab.freedesktop.org/mesa/mesa.git "$SRC" \
    || git clone --depth 1 --branch "$MESA_REF" https://github.com/mesa3d/mesa.git "$SRC"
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
    old = "   if (cs->ws->use_ib_bos) {\n      cs->ib_buffer ="
    new = f"""   {marker}
   bool use_ib_bos = cs->ws->use_ib_bos;
   {{
      const uint32_t pci = cs->ws->info.pci_id;
      if (pci >= 0x9920u && pci <= 0x9924u && cs->hw_ip == AMDGPU_HW_IP_COMPUTE)
         use_ib_bos = false; /* MEC hangs on chained compute IBs (rtyker F-C1) */
   }}
   if (use_ib_bos) {{
      cs->ib_buffer ="""
    if old not in text:
        raise SystemExit("create() use_ib_bos pattern missing — wrong Mesa version")
    text = text.replace(old, new, 1)
    # Grow path: never emit CHAIN on PS4 compute
    chain = "   radeon_emit(&cs->base, S_3F2_CHAIN(1) | S_3F2_VALID(1));"
    chain_new = """   /* PS4_LINUX_PRO: skip chain on compute */
   {
      const uint32_t pci = cs->ws->info.pci_id;
      if (pci >= 0x9920u && pci <= 0x9924u && cs->hw_ip == AMDGPU_HW_IP_COMPUTE)
         radeon_emit(&cs->base, S_3F2_VALID(1));
      else
         radeon_emit(&cs->base, S_3F2_CHAIN(1) | S_3F2_VALID(1));
   }"""
    if chain not in text:
        print("WARN: S_3F2_CHAIN site missing")
    else:
        text = text.replace(chain, chain_new, 1)
    cs.write_text(text)
    print("patched radv_amdgpu_cs.c")
print("HiZ/CMASK: wow launcher keeps RADV_DEBUG=nohiz,nodcc,nongg")
PY

BUILD_DIR="$BUILD_ROOT/build"
rm -rf "$BUILD_DIR"
echo "=== meson setup ($LLVM_OPT) ==="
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
  -Dllvm=disabled \
  -Dshared-llvm=disabled \
  -Dvalgrind=disabled \
  -Dbuildtype=release \
  -Db_ndebug=true \
  $LLVM_OPT 2>/dev/null || \
meson setup "$BUILD_DIR" \
  --prefix="$PREFIX" \
  -Dgallium-drivers=radeonsi \
  -Dvulkan-drivers=amd \
  -Dplatforms=x11 \
  -Dglx=dri \
  -Degl=enabled \
  -Dgbm=enabled \
  -Dllvm=disabled \
  -Dvalgrind=disabled \
  -Dbuildtype=release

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

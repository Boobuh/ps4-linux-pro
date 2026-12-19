#!/usr/bin/env bash
# Build PS4 Gladius/Liverpool hang mitigations into a *sidecar* Mesa under
# /opt/mesa-ps4-patched — never overwrite system Mesa (keeps Xorg/HDMI stable).
#
# Context (2026-12-18): stock mesa-git 21.1 already IDs CHIP_GLADIUS, but Forever
# still hits amdgpu ring gfx timeout on dxvk-submit. rtyker's Neo hang patches
# target Mesa 26 + kernel 7.0; we backport compute-IB off, Gladius IDs, and
# ACO GFX7 MUBUF-addr64 (FLAT hangs the gfx ring) onto Mesa 21.1 ABI.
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
PATCHER=
for c in \
  "$(cd "$(dirname "$0")" && pwd)/patch-mesa-ps4-sidecar.py" \
  /usr/local/sbin/patch-mesa-ps4-sidecar.py \
  /ps4hdd/system/boot/patch-mesa-ps4-sidecar.py \
  /data/linux/boot/patch-mesa-ps4-sidecar.py
 do
  [[ -f "$c" ]] && PATCHER=$c && break
done
[[ -n "$PATCHER" ]] || { echo "MISSING patch-mesa-ps4-sidecar.py"; exit 1; }
python3 "$PATCHER" "$SRC"
echo "HiZ/CMASK: wow launcher keeps RADV_DEBUG=nohiz,nodcc,nongg"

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

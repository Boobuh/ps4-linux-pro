#!/usr/bin/env bash
# Build/install libllvm_oldctor.so so mesa-git dri can dlopen after llvm11-libs ABI break.
# Xorg must LD_PRELOAD this (see ps4-desktop-launch.sh) then restart for GLX.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/llvm-oldctor-shim"
OUT="${1:-/usr/local/lib/libllvm_oldctor.so}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
gcc -shared -fPIC -O2 -o "$TMP/libllvm_oldctor.so" "$SRC/old_ctor.c" \
  -Wl,--version-script="$SRC/vers.map" \
  -Wl,-defsym,_ZN4llvm17AtomicCmpXchgInstC1EPNS_5ValueES2_S2_NS_14AtomicOrderingES3_hPNS_11InstructionE=llvm_old_atomic_cmpxchg_c1 \
  -Wl,-defsym,_ZN4llvm13AtomicRMWInstC1ENS0_5BinOpEPNS_5ValueES3_NS_14AtomicOrderingEhPNS_11InstructionE=llvm_old_atomic_rmw_c1 \
  -ldl
install -d "$(dirname "$OUT")"
install -m 755 "$TMP/libllvm_oldctor.so" "$OUT"
echo "installed $OUT"
# smoke: dri must load with shim
python3 - <<PY
import ctypes
ctypes.CDLL("/usr/lib/libLLVM-11.so", mode=ctypes.RTLD_GLOBAL)
ctypes.CDLL("$OUT", mode=ctypes.RTLD_GLOBAL)
ctypes.CDLL("/usr/lib/dri/swrast_dri.so", mode=ctypes.RTLD_GLOBAL)
print("OK swrast dlopen with shim")
PY

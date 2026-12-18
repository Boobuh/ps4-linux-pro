#!/usr/bin/env bash
# Build feeRnt 5.4.247-neocine-1.1-mts + ps4_gbe + PS4_CEC (Docker linux/amd64).
# Output: build/neocine-mts/out/bzImage with LOCALVERSION=-neocine-1.1-mts-cec
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${ROOT}/build/neocine-mts/kernel"
MTS="${ROOT}/vendor/ps4-mts-linux-driver"
CEC="${ROOT}/vendor/ps4-mn864729-cec"
OUT="${ROOT}/build/neocine-mts/out"
INNER="${ROOT}/scripts/build-neocine-mts-cec-inner.sh"
IMG="ubuntu:24.04"

[[ -d "$KSRC" ]] || { echo "missing kernel tree $KSRC"; exit 1; }
[[ -f "$MTS/driver/ps4_gbe.c" ]] || { echo "missing $MTS/driver/ps4_gbe.c"; exit 1; }
[[ -f "$CEC/driver/ps4_cec.c" ]] || { echo "missing $CEC/driver/ps4_cec.c"; exit 1; }
[[ -f "$INNER" ]] || { echo "missing $INNER"; exit 1; }
[[ -f "${ROOT}/tmp/ps4-running-config" ]] || { echo "missing tmp/ps4-running-config"; exit 1; }

# Mandatory pre-build gate (sources / contract / no void stubs) BEFORE Docker.
bash "${ROOT}/scripts/check-ps4-cec-prebuild.sh"

mkdir -p "$OUT"
chmod +x "$INNER"

FW="${ROOT}/tmp/ps4-extra-firmware"
[[ -d "$FW/mrvl" ]] || FW="${ROOT}/downloads/ps4-linux-baikal/initramfs-work/lib/firmware"
[[ -d "$FW" ]] || { echo "missing firmware dir"; exit 1; }
echo "FIRMWARE_MOUNT=$FW"

# One build at a time — shared kernel tree cannot be built by two containers.
docker rm -f ps4-neocine-mts-cec-build >/dev/null 2>&1 || true
docker volume create ps4-neocine-kbuild-cec >/dev/null
# Kernel bind is read-only; compile on named volume (virtiofs-safe).
docker run --rm --name ps4-neocine-mts-cec-build --platform=linux/amd64 \
  --memory=6g --memory-swap=8g --cpus=4 \
  -v "$KSRC:/work/kernel:ro" \
  -v "$MTS:/work/mts:ro" \
  -v "$CEC:/work/cec:ro" \
  -v "${ROOT}/tmp/ps4-running-config:/work/running.config:ro" \
  -v "$OUT:/work/out:rw" \
  -v "$INNER:/work/build-inner.sh:ro" \
  -v "$FW:/work/firmware:ro" \
  -v ps4-neocine-kbuild-cec:/work/kbuild \
  -e DEBIAN_FRONTEND=noninteractive \
  -e "PS4_MAKE_JOBS=${PS4_MAKE_JOBS:-4}" \
  -e "PS4_CEC_FAST=${PS4_CEC_FAST:-0}" \
  "$IMG" bash /work/build-inner.sh

echo "OK → $OUT/bzImage (not activated — use activate helpers after you choose to flash)"
ls -la "$OUT/bzImage" "$OUT/config" "$OUT/cec-mod" 2>/dev/null || true
# Host-side gate: ps4-cec must exist; log must show CLEAN marker
[[ -f "$OUT/cec-mod/ps4-cec.ko" ]] || { echo "missing ps4-cec.ko"; exit 1; }
[[ -f "$OUT/cec-mod/cec.ko" ]] || { echo "missing cec.ko"; exit 1; }

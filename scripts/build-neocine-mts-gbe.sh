#!/usr/bin/env bash
# Build feeRnt 5.4.247-neocine-1.1 + Baikal MTS/ps4_gbe Ethernet (Docker linux/amd64).
# Output: build/neocine-mts/out/bzImage (+ .config, Module.symvers)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${ROOT}/build/neocine-mts/kernel"
MTS="${ROOT}/vendor/ps4-mts-linux-driver"
OUT="${ROOT}/build/neocine-mts/out"
IMG="ubuntu:24.04"

[[ -d "$KSRC" ]] || { echo "missing kernel tree $KSRC — clone feeRnt v5.4.247__neocine-1.1 first"; exit 1; }
[[ -f "$MTS/driver/ps4_gbe.c" ]] || { echo "missing $MTS/driver/ps4_gbe.c"; exit 1; }
[[ -f "${ROOT}/tmp/ps4-running-config" ]] || { echo "missing tmp/ps4-running-config (from /proc/config.gz)"; exit 1; }

mkdir -p "$OUT"

docker run --rm --platform=linux/amd64 \
  -v "$KSRC:/work/kernel:rw" \
  -v "$MTS:/work/mts:ro" \
  -v "${ROOT}/tmp/ps4-running-config:/work/running.config:ro" \
  -v "$OUT:/work/out:rw" \
  -e DEBIAN_FRONTEND=noninteractive \
  "$IMG" bash -c '
set -euo pipefail
export PATH=/usr/lib/ccache:$PATH
apt-get update -qq
apt-get install -y -qq build-essential bc bison flex libssl-dev libelf-dev \
  gcc-11 g++-11 ccache xz-utils rsync python3 >/tmp/apt.log 2>&1 || { tail -40 /tmp/apt.log; exit 1; }
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110
update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-11 110
update-alternatives --install /usr/bin/cc cc /usr/bin/gcc-11 110

cd /work/kernel
# Clean Mac casefold dirt / prior builds
make mrproper >/dev/null 2>&1 || true
cp /work/running.config .config

# --- apply bpcie glue + (optional) SATA phy patches ---
for P in \
  /work/mts/patches/5.4.247-bpcie-glue-read32-and-gbe-wiring.patch \
  /work/mts/patches/5.4.247-baikal-sata-phy-trace-length.patch
do
  echo "APPLY $(basename "$P")"
  if patch -p1 --forward --dry-run <"$P" >/tmp/patch-dry.log 2>&1; then
    patch -p1 --forward <"$P" >/tmp/patch-apply.log 2>&1 || { cat /tmp/patch-apply.log; exit 1; }
  else
    echo "  (skip — already applied or not applicable)"
    cat /tmp/patch-dry.log | tail -15
  fi
done

# --- install sony ethernet driver ---
mkdir -p drivers/net/ethernet/sony
cp -f /work/mts/driver/ps4_gbe.c /work/mts/driver/Kconfig /work/mts/driver/Makefile \
  drivers/net/ethernet/sony/
# Ensure Kconfig/Makefile wire-up (patch may have done this)
if ! grep -q "ethernet/sony/Kconfig" drivers/net/ethernet/Kconfig; then
  sed -i "/source \"drivers\/net\/ethernet\/smsc\/Kconfig\"/a\\source \"drivers/net/ethernet/sony/Kconfig\"" \
    drivers/net/ethernet/Kconfig
fi
if ! grep -q "CONFIG_NET_VENDOR_SONY" drivers/net/ethernet/Makefile; then
  sed -i "/obj-\$(CONFIG_NET_VENDOR_SMSC)/a\\obj-\$(CONFIG_NET_VENDOR_SONY) += sony/" \
    drivers/net/ethernet/Makefile
fi

# --- enable PS4_GBE builtin; keep LOCALVERSION recognizable ---
./scripts/config --enable CONFIG_NET_VENDOR_SONY
./scripts/config --enable CONFIG_PS4_GBE
./scripts/config --set-str CONFIG_LOCALVERSION "-neocine-1.1-mts"
./scripts/config --disable CONFIG_LOCALVERSION_AUTO
# USB ethernet helpers as bonus (dongle fallback)
./scripts/config --enable CONFIG_USB_USBNET
./scripts/config --enable CONFIG_USB_NET_CDCETHER
./scripts/config --enable CONFIG_USB_NET_CDC_NCM
./scripts/config --module CONFIG_USB_RTL8152 || true
./scripts/config --enable CONFIG_USB_RTL8152 || true

make olddefconfig
grep -E "CONFIG_PS4_GBE|CONFIG_NET_VENDOR_SONY|CONFIG_LOCALVERSION=|CONFIG_USB_USBNET|CONFIG_USB_RTL8152" .config

echo "=== building bzImage (gcc $(gcc -dumpversion)) ==="
make -j"$(nproc)" bzImage
make -j"$(nproc)" modules
# Install modules into staging for optional copy
rm -rf /work/out/modules
make INSTALL_MOD_PATH=/work/out/modules modules_install

cp -f arch/x86/boot/bzImage /work/out/bzImage
cp -f .config /work/out/config
cp -f Module.symvers /work/out/Module.symvers 2>/dev/null || true
cp -f System.map /work/out/System.map 2>/dev/null || true
echo "BUILT $(stat -c%s /work/out/bzImage) bytes"
ls -la /work/out/bzImage
'

echo "OK → $OUT/bzImage"
ls -la "$OUT/bzImage" "$OUT/config"

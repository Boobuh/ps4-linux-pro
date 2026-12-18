#!/usr/bin/env bash
# Runs inside Docker (linux/amd64). Invoked by build-neocine-mts-cec.sh.
# Builds from a local copy of the kernel tree — Docker Desktop virtiofs drops
# .o files under parallel make when compiling on a bind-mounted Mac path.
set -euo pipefail
export PATH=/usr/lib/ccache:$PATH
apt-get update -qq
apt-get install -y -qq build-essential bc bison flex libssl-dev libelf-dev \
  gcc-11 g++-11 ccache xz-utils rsync python3 kmod >/tmp/apt.log 2>&1 || { tail -40 /tmp/apt.log; exit 1; }
update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 110
update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-11 110
update-alternatives --install /usr/bin/cc cc /usr/bin/gcc-11 110

echo "=== rsync kernel → /work/kbuild (docker volume / local ext4) ==="
mkdir -p /work/kbuild
# Incremental sync into persistent volume when present; still copies updates.
rsync -a --delete --info=stats1 \
  --exclude '.git/' \
  --exclude 'tools/testing/' \
  /work/kernel/ /work/kbuild/

cd /work/kbuild
if [[ "${PS4_CEC_FAST:-0}" == "1" && -f .config ]]; then
  echo "FAST: skip mrproper (incremental)"
else
  make mrproper >/dev/null 2>&1 || true
  cp /work/running.config .config
fi
# Always refresh .config from running when not present
[[ -f .config ]] || cp /work/running.config .config

for P in \
    /work/mts/patches/5.4.247-bpcie-glue-read32-and-gbe-wiring.patch \
    /work/mts/patches/5.4.247-baikal-sata-phy-trace-length.patch
do
  echo "APPLY $(basename "$P")"
  if patch -p1 --forward --dry-run <"$P" >/tmp/patch-dry.log 2>&1; then
    patch -p1 --forward <"$P" >/tmp/patch-apply.log 2>&1 || { cat /tmp/patch-apply.log; exit 1; }
  else
    echo "  (skip — already applied or not applicable)"
  fi
done

mkdir -p drivers/net/ethernet/sony
cp -f /work/mts/driver/ps4_gbe.c /work/mts/driver/Kconfig /work/mts/driver/Makefile \
  drivers/net/ethernet/sony/
if ! grep -q "ethernet/sony/Kconfig" drivers/net/ethernet/Kconfig; then
  sed -i "/source \"drivers\/net\/ethernet\/smsc\/Kconfig\"/a\\source \"drivers/net/ethernet/sony/Kconfig\"" \
    drivers/net/ethernet/Kconfig
fi
if ! grep -q "CONFIG_NET_VENDOR_SONY" drivers/net/ethernet/Makefile; then
  sed -i "/obj-\$(CONFIG_NET_VENDOR_SMSC)/a\\obj-\$(CONFIG_NET_VENDOR_SONY) += sony/" \
    drivers/net/ethernet/Makefile
fi

cp -f /work/cec/driver/ps4_cec.c drivers/ps4/ps4-cec.c
if ! grep -q "PS4_CEC" drivers/ps4/Makefile; then
  printf '\nobj-$(CONFIG_PS4_CEC) += ps4-cec.o\n' >> drivers/ps4/Makefile
fi
# Hard-fail on unused *variables* / local warnings in our file.
# Do NOT add -Wunused-parameter: it false-fails on kernel header static inlines.
# Force the flag even on FAST rebuilds (volume Makefile may have an older line).
sed -i '/CFLAGS_ps4-cec\.o/d' drivers/ps4/Makefile
printf '\n# ps4-cec: zero unused-variable / warning gate\nCFLAGS_ps4-cec.o += -Werror -Wunused -Wno-unused-parameter\n' >> drivers/ps4/Makefile
if ! grep -q "config PS4_CEC" drivers/media/Kconfig; then
  cat >> drivers/media/Kconfig <<'EOF'

config PS4_CEC
	tristate "Sony PS4 MN864729 HDMI CEC (Baikal/Belize)"
	depends on MEDIA_CEC_SUPPORT && I2C && X86
	select CEC_CORE
	help
	  HDMI-CEC adapter for MN864729 via ICC I2C (neocine).
EOF
fi

./scripts/config --enable CONFIG_NET_VENDOR_SONY
./scripts/config --enable CONFIG_PS4_GBE
./scripts/config --enable CONFIG_MEDIA_SUPPORT
./scripts/config --enable CONFIG_MEDIA_CEC_SUPPORT
./scripts/config --enable CONFIG_CEC_CORE
./scripts/config --module CONFIG_PS4_CEC || ./scripts/config --enable CONFIG_PS4_CEC
./scripts/config --set-str CONFIG_LOCALVERSION "-neocine-1.1-mts-cec"
./scripts/config --disable CONFIG_LOCALVERSION_AUTO

if [[ -d /work/firmware ]]; then
  ./scripts/config --set-str CONFIG_EXTRA_FIRMWARE_DIR "/work/firmware"
  cur=$(grep '^CONFIG_EXTRA_FIRMWARE=' .config | sed 's/^CONFIG_EXTRA_FIRMWARE="//;s/"$//')
  keep=""
  for f in $cur; do
    if [[ -f "/work/firmware/$f" ]]; then
      keep="${keep}${keep:+ }$f"
    else
      echo "  drop missing firmware: $f"
    fi
  done
  ./scripts/config --set-str CONFIG_EXTRA_FIRMWARE "$keep"
else
  echo "WARN: no /work/firmware — clearing EXTRA_FIRMWARE"
  ./scripts/config --set-str CONFIG_EXTRA_FIRMWARE ""
  ./scripts/config --set-str CONFIG_EXTRA_FIRMWARE_DIR ""
fi

make olddefconfig
grep -E "CONFIG_PS4_GBE|CONFIG_PS4_CEC|CONFIG_CEC_CORE|CONFIG_MEDIA_CEC|CONFIG_LOCALVERSION=|CONFIG_EXTRA_FIRMWARE_DIR" .config || true

JOBS="${PS4_MAKE_JOBS:-4}"
echo "firmware mrvl files: $(ls /work/firmware/mrvl 2>/dev/null | wc -l)"
echo "=== building bzImage (gcc $(gcc -dumpversion), -j${JOBS}) ==="
# Capture compile output for the CEC / drivers/ps4 gate
make -j"${JOBS}" bzImage 2>&1 | tee /tmp/make-bzImage.log
make -j"${JOBS}" modules 2>&1 | tee /tmp/make-modules.log
cat /tmp/make-bzImage.log /tmp/make-modules.log > /tmp/make-all.log

# Hard fail: any compiler warning/error in our PS4 / CEC / GBE paths.
if grep -E '(^|/| )(drivers/ps4/|drivers/net/ethernet/sony/|ps4-cec\.)[^ ]*\.(c|h|o).*warning:|warning:.*(drivers/ps4/|ps4-cec|ps4_gbe)' /tmp/make-all.log; then
  echo "FAIL: warnings in drivers/ps4 / ps4-cec / sony GBE"
  exit 1
fi
if grep -E '(^|/| )(drivers/ps4/|drivers/net/ethernet/sony/|ps4-cec\.)[^ ]*\.(c|h|o).*error:|error:.*(drivers/ps4/|ps4-cec|ps4_gbe)' /tmp/make-all.log; then
  echo "FAIL: errors in drivers/ps4 / ps4-cec / sony GBE"
  exit 1
fi
# Unused-variable anywhere under drivers/ps4 (even if path formatting differs)
if grep -E 'unused variable|set but not used|defined but not used' /tmp/make-all.log | grep -E 'drivers/ps4|ps4-cec|ps4_gbe'; then
  echo "FAIL: unused variables in PS4/CEC/GBE"
  exit 1
fi

# Force a clean one-file rebuild so -Werror on ps4-cec always runs this turn.
rm -f drivers/ps4/ps4-cec.o drivers/ps4/ps4-cec.mod.o drivers/ps4/ps4-cec.ko
make drivers/ps4/ps4-cec.o 2>&1 | tee /tmp/make-ps4-cec.log
if grep -E 'warning:|error:' /tmp/make-ps4-cec.log; then
  echo "FAIL: ps4-cec rebuild unclean"
  exit 1
fi
make -j"${JOBS}" modules 2>&1 | tee -a /tmp/make-modules.log
echo "NOUNUSED_OK CLEAN_ps4_tree=1"

rm -rf /work/out/modules /work/out/cec-mod
make INSTALL_MOD_PATH=/work/out/modules modules_install
depmod -b /work/out/modules -a 5.4.247-neocine-1.1-mts-cec 2>/dev/null || \
  depmod -b /work/out/modules -a 2>/dev/null || true

cp -f arch/x86/boot/bzImage /work/out/bzImage
cp -f .config /work/out/config
cp -f Module.symvers /work/out/Module.symvers 2>/dev/null || true
cp -f System.map /work/out/System.map 2>/dev/null || true
mkdir -p /work/out/cec-mod
find /work/out/modules -name 'ps4-cec.ko' -exec cp -f {} /work/out/cec-mod/ \;
find /work/out/modules -name 'cec.ko' -exec cp -f {} /work/out/cec-mod/ \;
ls -la /work/out/bzImage /work/out/cec-mod/
# Final gate
test -f /work/out/cec-mod/ps4-cec.ko
test -f /work/out/cec-mod/cec.ko
test -s /work/out/bzImage
echo "BUILT $(stat -c%s /work/out/bzImage) bytes LOCALVERSION=-neocine-1.1-mts-cec CLEAN_ps4_cec=1 CLEAN_ps4_tree=1 NOUNUSED_OK"

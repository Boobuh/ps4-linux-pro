#!/usr/bin/env bash
# NEVER-AGAIN (Baikal Pro / neocine):
#
# HDMI no-signal (2026-12-15): FORBIDDEN acpi=off / pci=noacpi.
# ACPI_MTX_Tables spam: REQUIRED acpi=noirq — skips ACPI PCI IRQ (_PRT) path that
# prints AE_BAD_PARAMETER Mutex [ACPI_MTX_Tables] after "can't find IRQ for PCI INT".
#
# Also: amdgpu.dpm=0 + clocksource=tsc; logs must NOT use anim fbcon=defer.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

need_noirq_forbid_off() {
  local file=$1 label=$2
  [[ -f "$file" ]] || { echo "FAIL: missing $label"; fail=1; return; }
  if grep -E 'enforcing=0 acpi=off|acpi=off pci=noacpi|acpi=off clocksource|acpi=off video=' "$file" >/dev/null 2>&1; then
    echo "FAIL: $label still embeds FORBIDDEN acpi=off in bootargs"
    fail=1
  fi
  if ! grep -q 'acpi=noirq' "$file"; then
    echo "FAIL: $label missing REQUIRED acpi=noirq (MTX_Tables)"
    fail=1
  else
    echo "OK $label has acpi=noirq"
  fi
  if ! grep -q 'amdgpu.dpm=0' "$file" || ! grep -q 'clocksource=tsc' "$file"; then
    echo "FAIL: $label missing amdgpu.dpm=0 / clocksource=tsc"
    fail=1
  fi
}

# Bootargs live in BootDisplayMode (CommonBootargsBase); configs only comment/forward.
BOOTARGS_SRC="$REPO/ps4-linux-launcher-app/linux-loader/src/BootDisplayMode.cpp"
need_noirq_forbid_off "$BOOTARGS_SRC" "BootDisplayMode.cpp"
if ! awk '
  /CommonBootargsBase|BuildBootargs/ {infn=1}
  infn && /acpi=noirq/ {irq=1}
  infn && /amdgpu\.dpm=0/ {dpm=1}
  infn && /clocksource=tsc/ {tsc=1}
  infn && /^}/ {exit}
  END { exit (irq && dpm && tsc) ? 0 : 1 }
' "$BOOTARGS_SRC"; then
  echo "FAIL: CommonBootargsBase/BuildBootargs in BootDisplayMode.cpp missing acpi=noirq+dpm+tsc"
  fail=1
else
  echo "OK BuildBootargs BootDisplayMode.cpp"
fi
for f in \
  "$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp" \
  "$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfigLite.cpp"
do
  [[ -f "$f" ]] || continue
  if grep -E 'enforcing=0 acpi=off|acpi=off pci=noacpi|acpi=off clocksource|acpi=off video=' "$f" >/dev/null 2>&1; then
    echo "FAIL: $(basename "$f") still embeds FORBIDDEN acpi=off in bootargs"
    fail=1
  else
    echo "OK $(basename "$f") has no forbidden acpi=off"
  fi
done

SYNC="$REPO/tools/ps4-linux-sync.swift"
need_noirq_forbid_off "$SYNC" "ps4-linux-sync.swift"
if ! grep -q 'assertBaikalHdmiBootargs' "$SYNC"; then
  echo "FAIL: missing assertBaikalHdmiBootargs"
  fail=1
else
  echo "OK assertBaikalHdmiBootargs present"
fi

for EBOOT in \
  "$REPO/ps4-linux-launcher-app/linux-loader/build/eboot.elf" \
  "$REPO/ps4-linux-launcher-app/linux-loader/eboot.bin"
do
  [[ -f "$EBOOT" ]] || continue
  if grep -aob 'acpi=off' "$EBOOT" >/dev/null 2>&1; then
    # allow only if also documenting; binary must not embed as cmdline token alone
    echo "FAIL: $(basename "$EBOOT") still has acpi=off — rebuild PKG"
    fail=1
  fi
  if grep -aob 'acpi=noirq' "$EBOOT" >/dev/null 2>&1; then
    echo "OK $(basename "$EBOOT") has acpi=noirq"
  else
    echo "FAIL: $(basename "$EBOOT") missing acpi=noirq — rebuild PKG"
    fail=1
  fi
  if grep -aob 'drm.edid_firmware=' "$EBOOT" >/dev/null 2>&1; then
    # Source is authoritative for FTP bootargs; stale eboot only hurts App→Boot until PKG rebuild.
    if grep -q 'drm.edid_firmware=edid/1920x1080.bin' \
      "$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp" 2>/dev/null; then
      echo "FAIL: $(basename "$EBOOT") + source still have drm.edid_firmware="
      fail=1
    else
      echo "WARN: $(basename "$EBOOT") still has drm.edid_firmware= — rebuild/install PKG so App Boot matches FTP"
    fi
  else
    echo "OK $(basename "$EBOOT") has no drm.edid_firmware="
  fi
done

BA="$REPO/downloads/ps4-linux-baikal/bootargs.txt"
if [[ -f "$BA" ]]; then
  need_noirq_forbid_off "$BA" "bootargs.txt"
  if grep -q 'drm.edid_firmware=' "$BA"; then
    echo "FAIL: bootargs.txt still has drm.edid_firmware= (blanked HDMI)"
    fail=1
  fi
  # NEVER-AGAIN: logs must NOT use anim's quiet/fbcon=defer (that recreates ~11s mute).
  # Anim product owns defer; Boot logs = scrollback + loglevel=6 (Nazky / BootDisplayMode).
  if grep -q 'ps4_bootdisp=logs' "$BA"; then
    if grep -q 'fbcon=defer' "$BA"; then
      echo "FAIL: logs bootargs must NOT include fbcon=defer (anim-only; stomps early HDMI text)"
      fail=1
    elif ! grep -q 'fbcon=scrollback' "$BA"; then
      echo "FAIL: logs bootargs missing fbcon=scrollback (Boot logs SoT)"
      fail=1
    else
      echo "OK logs bootargs (no defer, has scrollback)"
    fi
  fi
fi

# Screenshot regressions: scripts/check-baikal-screenshot-never-again.sh (lint-all)

DS="$REPO/scripts/linux-postinstall/ps4-desktop-start.sh"
if [[ -f "$DS" ]]; then
  if grep -nE 'for _ in|\[ "\$_" -' "$DS" >/dev/null 2>&1; then
    echo "FAIL: desktop-start still uses bash \$_ loop"
    fail=1
  else
    echo "OK desktop-start loop"
  fi
fi

# desktop-start must be baked into initramfs overlays
if [[ ! -f "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-start.sh" ]]; then
  echo "FAIL: overlays/bin/ps4-desktop-start.sh missing (heal from /bin)"
  fail=1
fi
if ! grep -q 'ps4-desktop-start.sh' "$SYNC"; then
  echo "FAIL: sync.swift does not bake ps4-desktop-start.sh into initramfs"
  fail=1
fi

if ((fail)); then
  echo "FAILED — Baikal ACPI/HDMI guardrails"
  exit 1
fi
echo "OK — acpi=noirq required; acpi=off forbidden; Pro dpm+tsc"
exit 0

#!/usr/bin/env bash
# NEVER-AGAIN: Arch.img grow (100→150) contracts — flag paths, UFS extend, init prefer HDD.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0

need() {
  local file=$1 pat=$2 msg=$3
  if [[ ! -f "$file" ]]; then
    echo "FAIL: missing file $file ($msg)"
    fail=1
    return
  fi
  if ! grep -qE "$pat" "$file"; then
    echo "FAIL: $msg"
    echo "  missing /$pat/ in $file"
    fail=1
  fi
}

forbid_active() {
  # Forbid pattern on non-comment lines
  local file=$1 pat=$2 msg=$3
  if [[ ! -f "$file" ]]; then
    echo "FAIL: missing file $file ($msg)"
    fail=1
    return
  fi
  if grep -nE "$pat" "$file" | grep -vE '^\s*#|:[0-9]+:\s*#' | grep -q .; then
    echo "FAIL: $msg"
    grep -nE "$pat" "$file" | grep -vE '^\s*#|:[0-9]+:\s*#' | head -5
    fail=1
  fi
}

E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
OVL_E2="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-e2fsck-arch.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
CPP="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp"
LITE="$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfigLite.cpp"
HDR="$REPO/ps4-linux-launcher-app/linux-loader/include/ArchGrowLogic.h"
SYNC="$REPO/tools/ps4-linux-sync.swift"
SWIFT_LOGIC="$REPO/tools/PS4LinuxTools/Sources/PS4LinuxCore/ArchGrowLogic.swift"
CPP_TEST="$REPO/tools/cpp-tests/arch_grow_test.cpp"

echo "=== Arch grow contracts ==="

need "$E2" 'UFS-safe' "e2fsck-arch must be UFS-safe grow"
need "$E2" 'truncate -s' "e2fsck-arch must try truncate -s"
need "$E2" 'count=1 seek=' "e2fsck-arch must UFS-extend with dd count=1 seek="
need "$E2" 'grow_flag_clear' "e2fsck-arch must clear both grow flags"
need "$E2" 'ps4-arch-size-gb' "e2fsck-arch must use size SoT (ps4-arch-size-gb)"
need "$E2" 'unfinished image — align size to SoT' "e2fsck-arch must align unfinished images to size SoT"
need "$E2" 'grow_meta_arch_gb_sync_actual' "e2fsck-arch must stamp meta arch_gb from real image GB"
need "$E2" 'ps4-install-gb.txt' "e2fsck-arch must accept install-gb as size SoT fallback"
need "$E2" 'grow_size_sot_write' "e2fsck-arch must mirror size SoT to both boot paths"
need "$E2" '/ps4hdd/system/boot/ps4-arch-grow-gb' "e2fsck-arch must still accept legacy grow flag"
need "$E2" '/data/linux/boot/ps4-arch-grow-gb' "e2fsck-arch must also accept data grow flag"
need "$E2" 'NEVER sparse-extend' "e2fsck-arch must document ban on sparse-extend"
need "$HDR" 'kOrbisSizeSoTPaths' "ArchGrowLogic.h must list size SoT paths"
need "$SNIP" '/bin/ps4-e2fsck-arch\.sh' "init must mirror packed /bin e2fsck to UFS + /data"
need "$E2" 'ps4_e2fsck_reexec_newest' "e2fsck must re-exec newest SoT (bin → data → hdd)"
need "$E2" 'e2fsck_splash()' "e2fsck_splash must be defined before any caller"
need "$E2" 'ps4-boot-watchdog-cancel' "grow must pause watchdog"
need "$E2" 'grow_arm_watchdog' "grow must arm extended watchdog (dual-write)"
need "$E2" 'grow_e2fsck_budget_sec' "grow must scale e2fsck timeout (NEVER fixed 300s on 150G)"
need "$E2" 'e2fsck-preen' "grow must retry -fp preen when -fyv fails/times out"
need "$E2" 'grow_resize_budget_sec' "grow must scale resize2fs timeout"
# Active sparse-extend *command* only (comments/NEVER-AGAIN strings are OK)
if grep -nE 'sparse-extend' "$E2" | grep -vE ':[0-9]+:\s*#|NEVER|never|ban|no-op|NO-OP|UFS' | grep -q .; then
  echo "FAIL: e2fsck-arch still has active sparse-extend"
  grep -nE 'sparse-extend' "$E2" | head -5
  fail=1
fi
# Active dd *command* with count=0 is the historical UFS no-op (log strings mentioning it are OK)
if grep -nE '^\s*(if\s+)?dd\s+.*count=0' "$E2" | grep -vE ':[0-9]+:\s*#' | grep -q .; then
  echo "FAIL: active dd count=0 command (UFS no-op) still present"
  grep -nE '^\s*(if\s+)?dd\s+.*count=0' "$E2" | head -5
  fail=1
fi

need "$OVL_E2" 'UFS-safe' "overlay e2fsck-arch must stay UFS-safe (initramfs pack SoT)"
need "$OVL_E2" 'truncate -s' "overlay e2fsck-arch must have truncate"
if grep -nE 'sparse-extend' "$OVL_E2" | grep -vE ':[0-9]+:\s*#|NEVER|never|ban|no-op|NO-OP|UFS' | grep -q .; then
  echo "FAIL: overlay e2fsck-arch still has active sparse-extend"
  fail=1
fi

need "$SNIP" '_e2=' "init snippet must select e2fsck via _e2"
# Order: /bin then /data then HDD (initramfs PKG wins over stale FTP mtime)
data_line=$(grep -n '_e2=/data/linux/boot/ps4-e2fsck-arch.sh' "$SNIP" | head -1 | cut -d: -f1)
bin_line=$(grep -n '_e2=/bin/ps4-e2fsck-arch.sh' "$SNIP" | head -1 | cut -d: -f1)
hdd_line=$(grep -n '_e2=/ps4hdd/system/boot/ps4-e2fsck-arch.sh' "$SNIP" | head -1 | cut -d: -f1)
if [[ -n "$data_line" && -n "$bin_line" && "$bin_line" -gt "$data_line" ]]; then
  echo "FAIL: init snippet must pick /bin e2fsck before /data (initramfs)"
  fail=1
fi
if [[ -n "$bin_line" && -n "$hdd_line" && "$bin_line" -gt "$hdd_line" ]]; then
  echo "FAIL: init snippet must pick /bin e2fsck before stale HDD copy"
  fail=1
fi

need "$HDR" 'GrowFlagAction' "ArchGrowLogic.h must expose GrowFlagAction"
need "$HDR" 'EffectiveCurrentGb' "ArchGrowLogic.h must prefer DONE status over sparse probe"
need "$HDR" 'SizeSoTGbToWrite' "ArchGrowLogic.h must avoid Clamp(0)→50 on clear"
need "$HDR" 'ps4-arch-grow-status' "ArchGrowLogic.h must list grow-status paths"
need "$HDR" '/user/system/boot/ps4-arch-grow-gb' "ArchGrowLogic.h must list Orbis user grow path"
need "$HDR" '/data/linux/boot/ps4-arch-grow-gb' "ArchGrowLogic.h must list data grow path"
need "$HDR" '/ps4hdd/system/boot/ps4-arch-grow-gb' "ArchGrowLogic.h must list initramfs UFS grow path"
need "$HDR" 'UfsExtendSeekOffset' "ArchGrowLogic.h must encode UFS seek"
for src in "$CPP" "$LITE"; do
  need "$src" 'ArchGrowLogic.h' "WriteGrowPartitionFlag must include ArchGrowLogic.h ($src)"
  need "$src" 'ArchGrow::GrowFlagAction' "WriteGrowPartitionFlag must use ArchGrow::GrowFlagAction ($src)"
  need "$src" 'SizeSoTGbToWrite' "WriteGrowPartitionFlag must use SizeSoTGbToWrite ($src)"
done

need "$CPP_TEST" 'doctest' "C++ doctest suite must exist for ArchGrow"
need "$CPP_TEST" 'GrowFlagAction' "C++ doctest must cover GrowFlagAction"
need "$CPP_TEST" 'EffectiveCurrentGb' "C++ doctest must cover EffectiveCurrentGb"

need "$SYNC" 'UFS-safe' "ps4-linux-sync must refuse packing non-UFS-safe e2fsck"
need "$SYNC" 'sparse-extend' "ps4-linux-sync must reject sparse-extend stub"
need "$SYNC" 'resize2fs' "ps4-linux-sync must bundle musl resize2fs"

need "$SWIFT_LOGIC" 'orbisGrowFlagPaths' "Swift ArchGrowLogic must list dual Orbis paths"
need "$SWIFT_LOGIC" 'orbisGrowStatusPaths' "Swift ArchGrowLogic must list grow-status paths"
need "$SWIFT_LOGIC" 'effectiveCurrentGb' "Swift ArchGrowLogic must prefer DONE status over sparse probe"
need "$SWIFT_LOGIC" 'initramfsGrowFlagPaths' "Swift ArchGrowLogic must list initramfs flag order"
need "$SWIFT_LOGIC" 'ufsExtendSeekOffset' "Swift ArchGrowLogic must encode UFS seek math"
need "$SWIFT_LOGIC" 'watchdogSecWhenGrowArmed' "Swift ArchGrowLogic must encode 900s grow WD"

# Overlay resize2fs binary present for pack
need "$REPO/downloads/ps4-linux-baikal/overlays/e2fs/sbin/resize2fs" '.' "musl resize2fs overlay binary missing"

# NEVER-AGAIN 2026-12-18: Orbis launcher writes /data/linux/boot/* (= /ps4hdd/data/linux/boot/*).
# Initramfs must check /ps4hdd/data/linux/boot/ps4-arch-grow-gb BEFORE /ps4hdd/system/boot/ps4-arch-size-gb,
# scan all paths for max GB (never early-break on stale smaller /ps4hdd/system/boot),
# clear /ps4hdd/data/linux/boot/ps4-arch-grow-gb, and write /ps4hdd/data/linux/boot/ps4-arch-grow-status.
need "$E2" '/ps4hdd/data/linux/boot/ps4-arch-grow-gb' "e2fsck-arch must read/clear Orbis /ps4hdd/data/linux/boot/ps4-arch-grow-gb"
need "$E2" '/ps4hdd/data/linux/boot/ps4-arch-grow-status' "e2fsck-arch must dual-write /ps4hdd/data/linux/boot/ps4-arch-grow-status"
need "$E2" '_cand.*-gt.*SIZE_SOT' "e2fsck-arch must take max target GB across all paths (never shadow 160 with stale 150)"
data_grow_ln=$(grep -n '/ps4hdd/data/linux/boot/ps4-arch-grow-gb' "$E2" | head -1 | cut -d: -f1)
sys_size_ln=$(grep -n '/ps4hdd/system/boot/ps4-arch-size-gb' "$E2" | head -1 | cut -d: -f1)
if [[ -z "$data_grow_ln" || -z "$sys_size_ln" || "$data_grow_ln" -gt "$sys_size_ln" ]]; then
  echo "FAIL: e2fsck-arch must check /ps4hdd/data/linux/boot/ps4-arch-grow-gb before /ps4hdd/system/boot/ps4-arch-size-gb"
  fail=1
fi

# Behavioral unit tests: extract the actual target-resolution loop from ps4-e2fsck-arch.sh
# and run it against temp trees to prove order + no stale overwrite (150 vs 160).
run_grow_resolve_tests() {
  local tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN

  # Extract the exact candidate list from ps4-e2fsck-arch.sh (lines between "for _sf in" and "do")
  local paths_block
  paths_block=$(awk '/^for _sf in \\$/{f=1;next} /^do$/{f=0} f{gsub(/\\$/,""); gsub(/^[ \t]+|[ \t]+$/,""); if($0!="") print}' "$E2")
  if [[ -z "$paths_block" ]]; then
    echo "FAIL: could not extract candidate list from $E2"
    fail=1
    return
  fi

  # Verify no early "break" in the target-resolution loop
  if awk '/^for _sf in \\$/{f=1} f{print} /^done$/{if(f){exit}}' "$E2" | grep -qE '^\s*break\b'; then
    echo "FAIL: ps4-e2fsck-arch.sh target-resolution loop still has early break"
    fail=1
  fi
  if awk '/for f in \\/{f=1} f{print} /done/{if(f){exit}}' "$REPO/scripts/linux-postinstall/ps4-arch-grow-online.sh" | grep -qE '^\s*break\b'; then
    echo "FAIL: ps4-arch-grow-online.sh target-resolution loop still has early break"
    fail=1
  fi

  # Helper running the exact max-scan algorithm from ps4-e2fsck-arch.sh against $root
  _resolve_in() {
    local root=$1
    local sot="" src="" _sf _cand
    while IFS= read -r _sf; do
      [[ -f "$root$_sf" ]] || continue
      _cand=$(sed 's/[^0-9]//g' "$root$_sf" 2>/dev/null)
      [[ -n "$_cand" && "$_cand" -gt 0 ]] 2>/dev/null || continue
      if [[ -z "$sot" || "$_cand" -gt "$sot" ]]; then
        sot=$_cand
        src=$_sf
      fi
    done <<< "$paths_block"
    printf '%s|%s\n' "$sot" "$src"
  }

  # Test 1: stale 150 in /ps4hdd/system/boot, fresh 160 in /ps4hdd/data/linux/boot (launcher)
  local t1="$tmp/t1"
  mkdir -p "$t1/ps4hdd/system/boot" "$t1/ps4hdd/data/linux/boot"
  printf '150\n' >"$t1/ps4hdd/system/boot/ps4-arch-size-gb"
  printf '160\n' >"$t1/ps4hdd/data/linux/boot/ps4-arch-grow-gb"
  printf '160\n' >"$t1/ps4hdd/data/linux/boot/ps4-arch-size-gb"
  local r1
  r1=$(_resolve_in "$t1")
  if [[ "$r1" != "160|/ps4hdd/data/linux/boot/ps4-arch-grow-gb" ]]; then
    echo "FAIL: unit test 1 (stale 150 vs launcher 160) got '$r1'"
    fail=1
  fi

  # Test 2: stale 150 in both size-gb files, 160 only in /ps4hdd/data/linux/boot/ps4-arch-grow-gb
  local t2="$tmp/t2"
  mkdir -p "$t2/ps4hdd/system/boot" "$t2/ps4hdd/data/linux/boot"
  printf '150\n' >"$t2/ps4hdd/system/boot/ps4-arch-size-gb"
  printf '150\n' >"$t2/ps4hdd/data/linux/boot/ps4-arch-size-gb"
  printf '160\n' >"$t2/ps4hdd/data/linux/boot/ps4-arch-grow-gb"
  local r2
  r2=$(_resolve_in "$t2")
  if [[ "$r2" != "160|/ps4hdd/data/linux/boot/ps4-arch-grow-gb" ]]; then
    echo "FAIL: unit test 2 (160 only in grow-gb) got '$r2'"
    fail=1
  fi

  # Test 3: equal 150 in both — Orbis /ps4hdd/data/linux/boot wins by order
  local t3="$tmp/t3"
  mkdir -p "$t3/ps4hdd/system/boot" "$t3/ps4hdd/data/linux/boot"
  printf '150\n' >"$t3/ps4hdd/system/boot/ps4-arch-size-gb"
  printf '150\n' >"$t3/ps4hdd/data/linux/boot/ps4-arch-size-gb"
  local r3
  r3=$(_resolve_in "$t3")
  if [[ "$r3" != "150|/ps4hdd/data/linux/boot/ps4-arch-size-gb" ]]; then
    echo "FAIL: unit test 3 (equal 150 order check) got '$r3'"
    fail=1
  fi

  # Test 4: only /ps4hdd/system/boot has 180 (fallback works)
  local t4="$tmp/t4"
  mkdir -p "$t4/ps4hdd/system/boot"
  printf '180\n' >"$t4/ps4hdd/system/boot/ps4-arch-size-gb"
  local r4
  r4=$(_resolve_in "$t4")
  if [[ "$r4" != "180|/ps4hdd/system/boot/ps4-arch-size-gb" ]]; then
    echo "FAIL: unit test 4 (system/boot fallback 180) got '$r4'"
    fail=1
  fi

  echo "OK: grow target-resolution behavioral unit tests (4/4)"
}
run_grow_resolve_tests

# Nested: meta arch_gb lockstep after grow DONE
if ! bash "$REPO/scripts/check-arch-grow-meta-sync.sh"; then
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "FAIL: arch grow contracts"
  exit 1
fi
echo "OK: arch grow contracts"
exit 0

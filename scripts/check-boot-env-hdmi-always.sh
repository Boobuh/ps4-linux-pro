#!/usr/bin/env bash
# Boot env must load (newest SoT scripts) and HDMI must show output during anim/e2fsck.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"

grep -q 'ps4_e2fsck_reexec_newest' "$E2" || bad "e2fsck missing newest-script re-exec"
grep -q '^e2fsck_splash()' "$E2" || bad "e2fsck_splash must be defined in SoT script"
awk '
  /^e2fsck_splash\(\)/ { def=1; next }
  /[^a-zA-Z_]e2fsck_splash / && !/^#/ { if (!def) { print NR": call before define"; exit 1 } }
  END { if (!def) exit 1 }
' "$E2" || bad "e2fsck_splash called before function body exists"

grep -q '^e2fsck_probe_fs()' "$E2" || bad "e2fsck_probe_fs must be defined in SoT script"
awk '
  /^e2fsck_probe_fs\(\)/ { def=NR; next }
  /e2fsck_probe_fs/ && !/^#/ && !/^e2fsck_probe_fs\(\)/ {
    if (!call) call=NR
  }
  END {
    if (!def) exit 1
    if (call && call < def) exit 1
  }
' "$E2" || bad "e2fsck_probe_fs must be defined before grow path calls it (busybox ash)"

grep -q '/bin/ps4-e2fsck-arch.sh' "$SNIP" || bad "init must use packed /bin e2fsck"
grep -qF 'e2fsck_(splash|probe_fs): not found' "$SNIP" || bad "init must retry /bin e2fsck on stale HDD script"
grep -q 'ps4-anim-hdmi-guard.sh' "$SNIP" || bad "init must call anim hdmi guard after e2fsck"
_snip_pick=$(grep -n '_e2=/bin/\|_e2=/data/linux/boot\|_e2=/ps4hdd' "$SNIP" | head -3 | cut -d: -f1 | tr '\n' ' ')
case "$_snip_pick" in
  *"$(grep -n '_e2=/bin/' "$SNIP" | head -1 | cut -d: -f1)"*"$(grep -n '_e2=/data/linux/boot' "$SNIP" | head -1 | cut -d: -f1)"*"$(grep -n '_e2=/ps4hdd' "$SNIP" | head -1 | cut -d: -f1)"*) ;;
  *) bad "init e2fsck pick order must be bin → data → ps4hdd (initramfs)" ;;
esac
unset _snip_pick

grep -q '/data/linux/boot/ps4-boot-paths.sh' "$PRE" || bad "desktop-pre must load boot-paths from /data first"
grep -q 'ps4_boot_splash_t0_ensure' "$REPO/scripts/linux-postinstall/ps4-boot-paths.sh" \
	|| bad "boot-paths missing ps4_boot_splash_t0_ensure (anim counter)"
FB="$REPO/scripts/linux-postinstall/ps4-fbstatus.sh"
grep -q 'BASE_KEY=\$MSG' "$FB" || bad "fbstatus must separate BASE_KEY from elapsed suffix"
grep -q 'EL_BUCKET=\$ELAPSED' "$FB" || bad "fbstatus must refresh elapsed every second (not /30 buckets)"
grep -q 'ELAPSED / 30' "$FB" && bad "fbstatus must not use 30s elapsed buckets on anim strip"

if [[ "$fail" -ne 0 ]]; then
  echo "check-boot-env-hdmi-always: FAILED"
  exit 1
fi
echo "OK check-boot-env-hdmi-always"
exit 0
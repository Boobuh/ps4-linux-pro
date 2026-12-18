#!/usr/bin/env bash
# Boot-speed skips: unchanged jwmrc / UI heal must not re-validate, and docker
# must not sit on multi-user.target. Sector EIO must not arm a full e2fsck.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

JWM="$REPO/scripts/linux-postinstall/ps4-jwmrc-failsafe.sh"
UI="$REPO/scripts/linux-postinstall/ps4-ui-boot-heal.sh"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
HEAL="$REPO/scripts/linux-postinstall/heal-boot-warnings-ps4.sh"
DOCK="$REPO/scripts/linux-postinstall/install-docker-ps4.sh"
TIMER="$REPO/scripts/linux-postinstall/ps4-docker-after-desktop.timer"
ASSET="$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/bin"

grep -q 'jwmrc_stamp_matches' "$JWM" || bad "jwmrc failsafe missing stamp skip"
grep -q 'Before=ps4-desktop-prep.service' "$JWM" && bad "jwmrc unit still blocks desktop-prep"
grep -q 'WantedBy=multi-user.target' "$JWM" && bad "jwmrc unit still wanted by multi-user"
grep -q 'systemctl disable ps4-jwmrc-failsafe.service' "$JWM" || bad "jwmrc install does not disable the boot unit"
grep -q 'SKIP unchanged (stamp)' "$UI" || bad "ui boot heal missing unchanged skip"
grep -q 'jwmrc not stamped' "$UI" || bad "ui heal still runs a full jwmrc check with no stamp"
grep -q 'disable ps4-jwmrc-failsafe.service' "$PRE" || bad "desktop-pre does not drop the jwmrc boot unit"
grep -q '\-nt' "$PRE" || bad "desktop-pre does not prefer the newer readable helper"
grep -q 'disable docker.service' "$PRE" || bad "desktop-pre does not take docker off multi-user"
grep -q 'enable ps4-docker-after-desktop.timer' "$PRE" || bad "desktop-pre does not enable the docker timer"
grep -q 'systemctl stop docker' "$PRE" && bad "desktop-pre must not stop a running docker"
grep -q 'enable --now docker.service' "$DOCK" && bad "install-docker still enables docker on multi-user"
grep -q 'enable ps4-docker-after-desktop.timer' "$DOCK" || bad "install-docker does not enable the late timer"
grep -q 'WantedBy=graphical.target' "$TIMER" || bad "docker timer is not wanted by graphical.target"
grep -q 'Unit=docker.service' "$TIMER" || bad "docker timer does not start docker.service"
grep -q 'After=graphical.target' "$TIMER" && bad "docker timer After=graphical.target cycles with WantedBy"
grep -q 'EXT4-fs error' "$HEAL" || bad "heal dropped the real EXT4-fs error e2fsck path"
grep -q 'no boot e2fsck' "$HEAL" || bad "heal does not record sector EIO without a boot fsck"
# The FORCE write must stay on the EXT4-fs error branch only.
awk '
  /schedule_e2fsck_if_needed/ {p=1}
  p && /Buffer I\/O error/ {buf=1}
  p && buf && /ps4-arch-e2fsck-force/ {print; bad=1}
  p && /^}/ {exit}
  END { if (bad) exit 1 }
' "$HEAL" || bad "sector EIO branch still writes ps4-arch-e2fsck-force"

cmp -s "$JWM" "$ASSET/ps4-jwmrc-failsafe.sh" || bad "golden jwmrc failsafe drifted from the boot script"
cmp -s "$UI" "$ASSET/ps4-ui-boot-heal.sh" || bad "golden ui boot heal drifted from the boot script"

# Stamp hit skips; a changed mtime misses. Uses the real functions.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home" "$tmp/hdd"
printf 'a\n' >"$tmp/home/.jwmrc"
printf 'b\n' >"$tmp/home/.jwmrc-en_US"
printf 'c\n' >"$tmp/home/.jwmrc-uk_UA"
printf 'height=48\n' >"$tmp/tray.conf"
funcs=$(awk '
  /^jwmrc_fingerprint\(\)/ {p=1}
  /^describe_start_menu\(\)/ {p=0}
  p {print}
' "$JWM")
bash -c '
set -euo pipefail
H=$1
TRAY_CONF_LIVE=$2
HDD=$3
JWM_STAMP=$4
JWM_STAMP_HDD=$5
eval "$6"
jwmrc_stamp_write
jwmrc_stamp_matches
printf "x\n" >> "$H/.jwmrc"
if jwmrc_stamp_matches; then
  echo "stamp matched after mtime change"
  exit 1
fi
' bash "$tmp/home" "$tmp/tray.conf" "$tmp/hdd" "$tmp/stamp" "$tmp/hdd/stamp" "$funcs" \
  || bad "jwmrc stamp did not track mtime"

# desktop-pre fail-open caches & skips (no wasted writes / D-Bus calls on unchanged boot)
grep -q 'ps4_boot_prefetch_bg' "$PRE" || bad "desktop-pre missing background POSIX_FADV_WILLNEED prefetch"
grep -q 'POSIX_FADV_WILLNEED' "$PRE" || bad "desktop-pre prefetch missing POSIX_FADV_WILLNEED"
grep -q 'readlink /etc/systemd/system/NetworkManager-wait-online.service' "$PRE" || bad "desktop-pre still runs unconditional systemctl mask wait-online"
grep -q '_PERMS_STAMP=/var/cache/ps4/perms-ok.stamp' "$PRE" || bad "desktop-pre missing fail-open perms cache stamp"
grep -q 'cmp -s "\$_src" "\$_dst"' "$PRE" || bad "desktop-pre helper sync still copies unchanged files every boot"
grep -q '\[ -f "\$HDD/ps4-desktop-launch.sh" \] && cp -f' "$PRE" && bad "desktop-pre still clobbers newer /data/linux/boot/ps4-desktop-launch.sh"

if ((fail)); then
  echo "FAIL check-boot-speed-skip"
  exit 1
fi
echo "OK check-boot-speed-skip"
exit 0

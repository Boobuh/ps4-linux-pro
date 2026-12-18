#!/usr/bin/env bash
# Grow Arch.img while it is the live loop-mounted root (Linux already up).
# UFS-safe extend (truncate / dd count=1) + losetup -c + resize2fs.
# NEVER sparse dd count=0. NEVER e2fsck -f on the mounted root.
#
# Usage: sudo bash ps4-arch-grow-online.sh [target_gb]
# Default target: ps4-arch-size-gb SoT, else 150.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

IMG=/ps4hdd/home/Arch.img
LOOP=/dev/loop0
LOG=/ps4hdd/system/boot/ps4-boot.log
[ -e /ps4hdd/system/boot ] || mkdir -p /ps4hdd/system/boot 2>/dev/null || true
: >>"$LOG" 2>/dev/null || true
chmod 0666 "$LOG" 2>/dev/null || true
# Keep /data alias as symlink → SoT (never a second body)
if [[ -d /data/linux/boot ]]; then
  if [[ ! -L /data/linux/boot/ps4-boot.log ]]; then
    rm -f /data/linux/boot/ps4-boot.log 2>/dev/null || true
    ln -sfn "$LOG" /data/linux/boot/ps4-boot.log 2>/dev/null || true
  fi
fi

blog() {
  local line="[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo now)] [grow] $*"
  echo "$line" >>"$LOG" 2>/dev/null || echo "$line"
  chmod 0666 "$LOG" 2>/dev/null || true
}

read_gb() {
  local f=$1 raw cand
  [[ -f "$f" ]] || return 1
  raw=$(cat "$f" 2>/dev/null) || return 1
  cand=$(printf '%s' "$raw" | sed 's/[^0-9]//g')
  [[ -n "$cand" && "$cand" -gt 0 ]] || return 1
  printf '%s\n' "$cand"
}

TARGET_GB=${1:-}
if [[ -z "$TARGET_GB" ]]; then
  _src=""
  for f in \
    /ps4hdd/data/linux/boot/ps4-arch-grow-gb \
    /ps4hdd/data/linux/boot/ps4-arch-size-gb \
    /ps4hdd/data/linux/boot/ps4-install-gb.txt \
    /data/linux/boot/ps4-arch-grow-gb \
    /data/linux/boot/ps4-arch-size-gb \
    /data/linux/boot/ps4-install-gb.txt \
    /ps4hdd/system/boot/ps4-arch-grow-gb \
    /ps4hdd/system/boot/ps4-arch-size-gb \
    /ps4hdd/system/boot/ps4-install-gb.txt; do
    if _cand=$(read_gb "$f"); then
      if [[ -z "$TARGET_GB" || "$_cand" -gt "$TARGET_GB" ]]; then
        TARGET_GB=$_cand
        _src=$f
      fi
    fi
  done
  [[ -n "$TARGET_GB" ]] && blog "online grow target from ${_src} = ${TARGET_GB}G"
fi
TARGET_GB=${TARGET_GB:-150}
[[ "$TARGET_GB" -ge 50 && "$TARGET_GB" -le 800 ]] || {
  blog "ERR invalid target_gb=$TARGET_GB"
  exit 2
}

[[ -f "$IMG" ]] || { blog "ERR missing $IMG"; exit 1; }
[[ -b "$LOOP" ]] || { blog "ERR missing $LOOP"; exit 1; }
if ! findmnt -n -S "$LOOP" / >/dev/null 2>&1 && ! findmnt -n / | grep -q "$LOOP"; then
  # Still allow if losetup shows Arch.img on loop0
  if ! losetup -a 2>/dev/null | grep -q "$IMG"; then
    blog "ERR $LOOP does not look like live Arch.img root"
    exit 1
  fi
fi

CUR_BYTES=$(stat -c%s "$IMG")
TARGET_BYTES=$((TARGET_GB * 1024 * 1024 * 1024))
CUR_GB=$((CUR_BYTES / 1073741824))
blog "ONLINE GROW begin: file=${CUR_GB}G (${CUR_BYTES}B) → ${TARGET_GB}G  loop=$LOOP"

if [[ "$CUR_BYTES" -ge "$TARGET_BYTES" ]]; then
  blog "file already >= ${TARGET_GB}G — refreshing loop + resize2fs only"
else
  AVAIL_KB=$(df -k /ps4hdd | awk 'NR==2{print $4}')
  AVAIL_MB=$((AVAIL_KB / 1024))
  NEED_MB=$(( (TARGET_BYTES - CUR_BYTES) / 1048576 + 10240 ))
  blog "/ps4hdd free ${AVAIL_MB}M need~${NEED_MB}M"
  if [[ "$AVAIL_MB" -lt "$NEED_MB" ]]; then
    blog "ERR not enough free space on /ps4hdd"
    exit 3
  fi

  blog "STEP 1/3 — UFS-safe extend file to ${TARGET_GB}G (truncate)"
  if truncate -s "${TARGET_GB}G" "$IMG"; then
    blog "truncate OK"
  else
    SEEK=$((TARGET_BYTES - 1))
    blog "truncate failed — dd bs=1 count=1 seek=$SEEK"
    dd if=/dev/zero of="$IMG" bs=1 count=1 seek="$SEEK" conv=notrunc status=progress
  fi
  sync
  NEW_BYTES=$(stat -c%s "$IMG")
  NEW_GB=$((NEW_BYTES / 1073741824))
  blog "after extend: ${NEW_BYTES}B (~${NEW_GB}G)"
  if [[ "$NEW_BYTES" -lt "$TARGET_BYTES" ]]; then
    blog "ERR file still ${NEW_GB}G after extend"
    exit 4
  fi
fi

blog "STEP 2/3 — losetup --set-capacity $LOOP"
losetup -c "$LOOP"
sync

blog "STEP 3/3 — resize2fs $LOOP (online grow; no e2fsck on mounted root)"
if resize2fs -p "$LOOP"; then
  blog "resize2fs OK"
else
  blog "resize2fs -p failed — retry -f"
  resize2fs -f "$LOOP"
fi
sync

BLK=$(tune2fs -l "$LOOP" 2>/dev/null | awk '/Block count:/{print $3; exit}' || true)
WANT_BLOCKS=$((TARGET_BYTES / 4096))
DF_LINE=$(df -h / | tail -1)
blog "Block count=${BLK:-?} want>=${WANT_BLOCKS}"
blog "df / → $DF_LINE"
FINAL_BYTES=$(stat -c%s "$IMG")
FINAL_GB=$((FINAL_BYTES / 1073741824))

# Persist size SoT
for d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot; do
  [ -e "$d" ] || mkdir -p "$d" 2>/dev/null || true
  printf '%s\n' "$TARGET_GB" >"$d/ps4-arch-size-gb"
  printf '%s\n' "$TARGET_GB" >"$d/ps4-install-gb.txt"
  chmod 0666 "$d/ps4-arch-size-gb" "$d/ps4-install-gb.txt" 2>/dev/null || true
done
rm -f /ps4hdd/data/linux/boot/ps4-arch-grow-gb /ps4hdd/system/boot/ps4-arch-grow-gb /data/linux/boot/ps4-arch-grow-gb 2>/dev/null || true

write_grow_status() {
  local st=$1 reason=$2
  local when verdict body
  when=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo now)
  case "$st" in
    DONE) verdict="VERDICT: DONE img=${FINAL_GB}G target=${TARGET_GB}G — $reason" ;;
    FAILED) verdict="VERDICT: FAILED img=${FINAL_GB}G target=${TARGET_GB}G — $reason" ;;
    *) verdict="VERDICT: $st img=${FINAL_GB}G target=${TARGET_GB}G — $reason" ;;
  esac
  body="STATE=${st}
IMG_GB=${FINAL_GB}
TARGET_GB=${TARGET_GB}
WHEN=${when}
REASON=${reason}
${verdict}
"
  for sf in /ps4hdd/system/boot/ps4-arch-grow-status /ps4hdd/data/linux/boot/ps4-arch-grow-status /data/linux/boot/ps4-arch-grow-status; do
    printf '%s' "$body" >"$sf" 2>/dev/null || true
    chmod 0666 "$sf" 2>/dev/null || true
  done
  # NEVER-AGAIN: keep installed.meta arch_gb = real IMG_GB (Orbis cannot stat Arch.img).
  if [[ "$st" == "DONE" ]]; then
    local meta="distro=psxitarch
arch_gb=${FINAL_GB}
install_complete=1
"
    for d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
      [ -e "$d" ] || mkdir -p "$d" 2>/dev/null || true
      [ -d "$d" ] || continue
      printf '%s' "$meta" >"$d/ps4-linux-installed.meta" 2>/dev/null || true
      printf '%s' "$meta" >"$d/ps4-linux-installed.meta.txt" 2>/dev/null || true
      chmod 0666 "$d/ps4-linux-installed.meta" "$d/ps4-linux-installed.meta.txt" 2>/dev/null || true
    done
    blog "meta arch_gb synced → ${FINAL_GB}G"
  fi
  blog "$verdict"
}

if [[ -n "$BLK" && "$BLK" -ge "$WANT_BLOCKS" ]]; then
  blog "GROW COMPLETE — Arch.img ${FINAL_GB}G FS blocks=$BLK"
  write_grow_status DONE "online grow applied blocks=$BLK"
  exit 0
fi
if df -B1 / | awk 'NR==2{exit !($2 >= '"$TARGET_BYTES"' * 0.95)}'; then
  blog "GROW COMPLETE — root capacity grew (file ${FINAL_GB}G)"
  write_grow_status DONE "online grow applied (df capacity OK)"
  exit 0
fi
blog "WARN grow finished but capacity check inconclusive — see df / and tune2fs"
write_grow_status FAILED "online grow inconclusive — check df / and tune2fs"
df -h /
exit 5

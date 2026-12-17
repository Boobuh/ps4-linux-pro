#!/usr/bin/env bash
# Activate built 5.4.247-neocine-1.1-mts (CONFIG_PS4_GBE) onto both boot slots.
# Prefer overwrite of existing bzImage (UFS new_inode often fails when CG0 is dirty).
# Usage (Linux SSH as root/sudo):
#   bash scripts/activate-neocine-mts-bzimage.sh [/path/to/bzImage]
# Or from Mac via SSH once console is up.
set -euo pipefail

SRC="${1:-}"
if [[ -z "$SRC" ]]; then
  for c in \
    "$HOME/build/neocine-mts-out/bzImage" \
    /home/psxita/build/neocine-mts-out/bzImage \
    ./downloads/ps4-linux-baikal/bzImage-neocine-1.1-mts
  do
    [[ -f "$c" ]] && SRC="$c" && break
  done
fi
[[ -f "$SRC" ]] || { echo "missing mts bzImage (pass path)" >&2; exit 1; }

SZ=$(stat -c%s "$SRC" 2>/dev/null || stat -f%z "$SRC")
echo "activate-neocine-mts: src=$SRC size=$SZ"

if [[ "$(id -u)" -ne 0 ]]; then
  exec sudo -n "$0" "$SRC"
fi

# Full RW before touching boot slots
if [[ -x /usr/local/sbin/ps4-ensure-ps4hdd-rw.sh ]]; then
  /usr/local/sbin/ps4-ensure-ps4hdd-rw.sh || true
elif [[ -x /usr/local/sbin/ensure-ps4hdd-rw.sh ]]; then
  /usr/local/sbin/ensure-ps4hdd-rw.sh || true
else
  mount -o remount,rw,errors=continue / 2>/dev/null || true
  mount -o remount,rw /ps4hdd 2>/dev/null || true
fi

ID=neocine-1.1-mts
SLOTS=(
  /data/linux/boot
  /user/system/boot
  /ps4hdd/system/boot
)

# Dedupe realpaths
declare -A SEEN=()
REAL_SLOTS=()
for d in "${SLOTS[@]}"; do
  [[ -d "$d" ]] || continue
  rp=$(readlink -f "$d" 2>/dev/null || echo "$d")
  [[ -n "${SEEN[$rp]:-}" ]] && continue
  SEEN[$rp]=1
  REAL_SLOTS+=("$d")
done

[[ ${#REAL_SLOTS[@]} -gt 0 ]] || { echo "no boot slots found" >&2; exit 1; }

for d in "${REAL_SLOTS[@]}"; do
  echo "→ $d"
  # Named cache copy (new file — may fail on dirty UFS; ignore)
  cp -f "$SRC" "$d/bzImage-${ID}" 2>/dev/null || true
  # Active name: overwrite in place
  if [[ -f "$d/bzImage" ]]; then
    cp -f "$SRC" "$d/bzImage"
  else
    cp -f "$SRC" "$d/bzImage"
  fi
  printf '%s\n' "$ID" >"$d/ps4-kernel-id.txt"
  # Keep LKG only if already present (do not invent new LKG from unproven kernel)
  if [[ -f "$d/bzImage.known-good" ]]; then
    echo "  (left bzImage.known-good untouched — unproven mts build)"
  fi
  ls -la "$d/bzImage" "$d/ps4-kernel-id.txt"
done

echo "OK — next Boot Linux should load $ID ($SZ bytes). Verify: uname -r ; /usr/local/sbin/ps4-baikal-lan-status.sh"

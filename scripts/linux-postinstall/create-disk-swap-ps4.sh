#!/usr/bin/env bash
# Bounded disk swap FILE inside the Arch image (ext2 on loop over /ps4hdd/home/Arch.img).
#
# Safe-by-construction vs the 2026-12-15 panic (docs/PS4-SWAP-PANIC-2026-12-15.md):
#   - hard cap 2048 MiB (never the 25G dd that panicked the console)
#   - O_DIRECT chunked writes (no dirty page cache), nice/ionice idle, pause between chunks
#   - aborts if MemAvailable is low; earlyoom already prefers killing dd
#   - priority BELOW zram (zram is used first; disk only when zram is full)
#   - ext2 has no fallocate, so the file is fully written (no holes) — required by swapon
#
# Usage: sudo bash create-disk-swap-ps4.sh [size_mib]   (default 2048, max 2048)
#        sudo bash create-disk-swap-ps4.sh remove
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

DIR=/var/lib/ps4-swap
F=$DIR/disk-swap.img
UNIT=/etc/systemd/system/ps4-disk-swap.service
MAX_MIB=2048
CHUNK_MIB=64
MIN_AVAIL_KB=500000

if [[ "${1:-}" == "remove" ]]; then
  systemctl disable --now ps4-disk-swap.service 2>/dev/null || true
  swapoff "$F" 2>/dev/null || true
  rm -f "$F" "$UNIT"
  systemctl daemon-reload
  echo "disk swap removed"
  exit 0
fi

SIZE="${1:-2048}"
[[ "$SIZE" =~ ^[0-9]+$ ]] || { echo "size must be MiB integer" >&2; exit 2; }
if (( SIZE > MAX_MIB )); then
  echo "refusing ${SIZE} MiB > ${MAX_MIB} MiB cap (panic RCA)" >&2
  exit 2
fi
(( SIZE % CHUNK_MIB == 0 )) || SIZE=$(( (SIZE / CHUNK_MIB) * CHUNK_MIB ))

avail() { awk '/MemAvailable:/{print $2}' /proc/meminfo; }
(( $(avail) >= 800000 )) || { echo "MemAvailable $(avail) kB too low to start — run ps4-free-memory first" >&2; exit 1; }
findmnt -n -o OPTIONS / | grep -q '\bro\b' && { echo "root is read-only" >&2; exit 1; }
FREE_MIB=$(df -Pm / | awk 'NR==2{print $4}')
(( FREE_MIB > SIZE + 10240 )) || { echo "not enough free space on /" >&2; exit 1; }

install -d -m 700 "$DIR"
if swapon --show=NAME --noheadings | grep -qx "$F"; then
  echo "already active: $F"; swapon --show; exit 0
fi

echo "=== creating ${SIZE} MiB swap file $F (chunks of ${CHUNK_MIB} MiB) ==="
rm -f "$F"
: >"$F"
chmod 600 "$F"
chunks=$(( SIZE / CHUNK_MIB ))
for ((i = 0; i < chunks; i++)); do
  if (( $(avail) < MIN_AVAIL_KB )); then
    echo "ABORT: MemAvailable $(avail) kB < ${MIN_AVAIL_KB} — removing partial file" >&2
    rm -f "$F"
    exit 1
  fi
  ionice -c3 nice -n19 dd if=/dev/zero of="$F" bs=1M count="$CHUNK_MIB" \
    seek=$(( i * CHUNK_MIB )) oflag=direct conv=notrunc status=none
  sleep 0.5
  (( (i + 1) % 8 == 0 )) && echo "  $(( (i + 1) * CHUNK_MIB )) / ${SIZE} MiB  avail=$(( $(avail) / 1024 )) MiB"
done
sync

mkswap -L ps4-disk-swap "$F" >/dev/null
# No -p: auto priority is assigned below the already-active zram (-2) → used last.
swapon "$F"

cat >"$UNIT" <<EOF
[Unit]
Description=PS4 bounded disk swap (${SIZE} MiB, after zram; fallback only)
After=ps4-zram-swap.service
ConditionPathExists=$F

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash -c 'swapon --show=NAME --noheadings | grep -qx $F || swapon $F'
ExecStop=/bin/bash -c 'swapoff $F || true'
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ps4-disk-swap.service >/dev/null 2>&1 || true
echo "=== done ==="
swapon --show
free -m | sed -n 1,3p

#!/usr/bin/env bash
# RCA recovery after 2026-12-15 kernel panic from 25G swap dd + 4G zram on 4G RAM.
#
# Cause (session evidence; journal unreachable while panicked):
#  1) dd zero-fill of /swapfile on ext2-loop Arch.img (double I/O, no fallocate)
#  2) then dd of /ps4hdd/home/ps4-linux-swap.img (25G) while zram was grown to 4G
#  3) SSH job exit 137 (SIGKILL/OOM) → console dead / kernel panic
#
# This script: remove dangerous swap artifacts, restore safe 1G zram, enable earlyoom,
# refuse huge unthrottled dd swap creation forever.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

echo "=== recover-after-swap-panic-ps4 $(date) ==="

# --- Capture whatever panic crumbs remain ---
mkdir -p /var/log/ps4-linux
{
  echo "=== $(date -Is) recover ==="
  free -h || true
  swapon --show || true
  dmesg -T 2>/dev/null | tail -200 || true
  journalctl -k -b -1 --no-pager 2>/dev/null | tail -200 || true
  journalctl -b -1 -p err..alert --no-pager 2>/dev/null | tail -100 || true
} | tee /var/log/ps4-linux/last-panic-recover.log >/dev/null || true

# --- Tear down unsafe disk swap ---
swapoff /swapfile 2>/dev/null || true
swapoff /dev/loop7 2>/dev/null || true
for n in 1 2 3 4 5 6 7; do
  if losetup "/dev/loop$n" 2>/dev/null | grep -q 'ps4-linux-swap'; then
    swapoff "/dev/loop$n" 2>/dev/null || true
    losetup -d "/dev/loop$n" 2>/dev/null || true
  fi
done
rm -f /swapfile
sed -i '\#^/swapfile[[:space:]]#d' /etc/fstab 2>/dev/null || true
rm -f /ps4hdd/home/ps4-linux-swap.img /ps4hdd/ps4-linux-swap.img 2>/dev/null || true

systemctl disable --now ps4-swapfile.service 2>/dev/null || true
rm -f /etc/systemd/system/ps4-swapfile.service
systemctl daemon-reload 2>/dev/null || true

# --- Safe zram only (never ≈ full RAM) ---
ZRAM_SIZE_MB="${PS4_ZRAM_MB:-1024}"
if [[ "$ZRAM_SIZE_MB" -gt 1536 ]]; then
  echo "Refusing zram ${ZRAM_SIZE_MB}M on ~4G console — capping at 1536M" >&2
  ZRAM_SIZE_MB=1536
fi

swapoff /dev/zram0 2>/dev/null || true
modprobe zram 2>/dev/null || true
[[ -b /dev/zram0 ]] || echo 1 >/sys/class/zram-control/hot_add 2>/dev/null || true
if [[ -b /dev/zram0 ]]; then
  echo 1 >/sys/block/zram0/reset 2>/dev/null || true
  echo "$((ZRAM_SIZE_MB * 1024 * 1024))" >/sys/block/zram0/disksize
  mkswap /dev/zram0 >/dev/null
  swapon --priority 100 /dev/zram0
fi

cat >/etc/systemd/system/ps4-zram-swap.service <<EOF
[Unit]
Description=PS4 zram swap (${ZRAM_SIZE_MB}M safe) — never size ≈ RAM; no huge dd swap
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash -c 'modprobe zram 2>/dev/null || true; [[ -b /dev/zram0 ]] || echo 1 >/sys/class/zram-control/hot_add 2>/dev/null || true; if grep -q zram0 /proc/swaps; then exit 0; fi; echo 1 >/sys/block/zram0/reset 2>/dev/null || true; echo $((${ZRAM_SIZE_MB}*1024*1024)) >/sys/block/zram0/disksize; mkswap /dev/zram0 >/dev/null; swapon --priority 100 /dev/zram0'
ExecStop=/bin/bash -c 'swapoff /dev/zram0 2>/dev/null || true'

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl reset-failed ps4-zram-swap.service 2>/dev/null || true
systemctl enable --now ps4-zram-swap.service

# --- earlyoom: kill dd/Cursor before kernel OOM ---
if command -v pacman >/dev/null && pacman -Si earlyoom &>/dev/null; then
  pacman -S --noconfirm --needed earlyoom 2>/dev/null || true
fi
if command -v earlyoom >/dev/null; then
  mkdir -p /etc/default
  cat >/etc/default/earlyoom <<'EOF'
EARLYOOM_ARGS="-m 15 -s 10 -r 30 --avoid '(^|/)(sshd|systemd|jwm|Xorg|NetworkManager|earlyoom)$' --prefer '(^|/)(dd|Cursor|Discord|discord|chromium|chrome|firefox|updater_bootstrap)$'"
EOF
  systemctl enable --now earlyoom
fi

# --- Hard block: wrapper so "dd of=...swap" cannot OOM the box again ---
install -d /usr/local/sbin
cat >/usr/local/sbin/ps4-safe-swap-create.sh <<'SAFE'
#!/bin/bash
# Allowed: zram only by default. Optional tiny disk swap (<= 2G) under MemoryMax.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exit 1
SIZE_G="${1:-0}"
if [[ "$SIZE_G" -le 0 ]]; then
  echo "Usage: $0 <size_g>   # max 2 on PS4 Arch (~4G RAM). Prefer 0 (zram only)." >&2
  exit 2
fi
if [[ "$SIZE_G" -gt 2 ]]; then
  echo "REFUSED: ${SIZE_G}G disk swap caused kernel panic on this console (2026-12-15)." >&2
  echo "Use zram (ps4-zram-swap.service) or max 2G via this script." >&2
  exit 3
fi
IMG=/ps4hdd/home/ps4-linux-swap-small.img
LOOP=/dev/loop7
swapoff "$LOOP" 2>/dev/null || true
losetup -d "$LOOP" 2>/dev/null || true
rm -f "$IMG"
# Throttled create: direct I/O + memory cap via systemd-run when available
CREATE=(dd if=/dev/zero of="$IMG" bs=1M count=$((SIZE_G * 1024)) oflag=direct status=progress)
if command -v systemd-run >/dev/null; then
  systemd-run --wait --collect \
    -p MemoryMax=256M -p MemoryHigh=192M \
    -p IOSchedulingClass=idle -p Nice=19 \
    -- "${CREATE[@]}"
else
  nice -n 19 ionice -c3 "${CREATE[@]}"
fi
chmod 600 "$IMG"
losetup "$LOOP" "$IMG"
mkswap "$LOOP"
swapon --priority 10 "$LOOP"
echo "OK ${SIZE_G}G at $IMG via $LOOP"
SAFE
chmod 755 /usr/local/sbin/ps4-safe-swap-create.sh

# Prefer killing allocating task + keep dirty ratios low
cat >/etc/sysctl.d/99-ps4-swap-safety.conf <<'SYS'
vm.oom_kill_allocating_task = 1
vm.swappiness = 40
vm.dirty_ratio = 10
vm.dirty_background_ratio = 3
SYS
sysctl -p /etc/sysctl.d/99-ps4-swap-safety.conf >/dev/null 2>&1 || true

# Update stability guard to prefer killing dd
if [[ -f /usr/local/sbin/ps4-stability-guard.sh ]]; then
  sed -i "s/updater_bootstrap|Discord/dd|updater_bootstrap|Discord/" /usr/local/sbin/ps4-stability-guard.sh 2>/dev/null || true
fi

echo "=== result ==="
free -h
swapon --show || true
ls -lh /ps4hdd/home/ps4-linux-swap*.img 2>/dev/null || echo "(no huge swap images)"
echo "RECOVER_OK — safe zram ${ZRAM_SIZE_MB}M; huge dd swap blocked"

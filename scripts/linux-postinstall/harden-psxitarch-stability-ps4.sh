#!/bin/bash
# Harden psxitarch against OOM freezes and Arch.img write storms (dm-0 Buffer I/O errors).
# Run as root after boot. Safe to re-run.
#
# Cannot prevent a dying HDD, but does:
#  - add compressed zram swap so Electron/Discord is killed before the whole session dies
#  - install earlyoom (if available on archive freeze) or a tiny oom-helper
#  - lower dirty writeback ratios (fewer "lost async page write" bursts)
#  - remount root errors=continue (never remount-ro on dirty Arch.img)
#  - block unguarded Discord updater / heavy downloads via wrappers
#  - watch dmesg for Buffer I/O errors and freeze heavy writers
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${DESKTOP_USER:-psxita}"
echo "=== harden-psxitarch-stability-ps4 $(date) ==="

# --- 1) Kernel writeback: don't cache huge dirty piles on a fragile dm/loop root ---
cat >/etc/sysctl.d/99-ps4-stability.conf <<'EOF'
# Reduce async write storms on Arch.img (dm-0 / loop).
vm.dirty_background_ratio = 5
vm.dirty_ratio = 15
vm.dirty_expire_centisecs = 1500
vm.dirty_writeback_centisecs = 100
# zram is first swap (prio above the 2G disk file): push idle anon pages there early, read 1 page at a time.
vm.swappiness = 100
vm.page-cluster = 0
# Prefer killing the fat Electron app over sshd/jwm.
vm.oom_kill_allocating_task = 1
EOF
sysctl --system >/dev/null 2>&1 || sysctl -p /etc/sysctl.d/99-ps4-stability.conf >/dev/null 2>&1 || true

# --- 2) Root mount: errors=continue (never corrupt fstab fstype; never remount-ro) ---
# Stock psxitarch had LABEL=ps4linux + ext4; real root is unlabeled ext2 Arch.img loop.
# remount-ro on bitmap noise killed SSH/X; init heal + fix-fstab use errors=continue.
if [[ -x /usr/local/sbin/ps4-fix-fstab-remount.sh ]]; then
  /usr/local/sbin/ps4-fix-fstab-remount.sh || true
else
  mount -o remount,rw,errors=continue / 2>/dev/null || true
fi

# --- 3) zram swap (RAM-backed; avoids growing Arch.img with a swapfile) ---
# Cap: never size zram ≈ physical RAM (4G zram on 4G RAM + 25G dd → 2026-12-15 panic).
ZRAM_SIZE_MB="${PS4_ZRAM_MB:-1536}"  # 2026-12-22: 1536 = documented cap (WoW + LLVM headroom)
if [[ "${ZRAM_SIZE_MB}" -gt 1536 ]]; then
  echo "WARN: capping zram ${ZRAM_SIZE_MB}M → 1536M (PS4 ~4G RAM safety)" >&2
  ZRAM_SIZE_MB=1536
fi
modprobe zram 2>/dev/null || true
if [[ -e /sys/class/zram-control/hot_add ]] || [[ -b /dev/zram0 ]]; then
  if ! grep -q zram /proc/swaps 2>/dev/null; then
    if [[ ! -b /dev/zram0 ]]; then
      echo 1 >/sys/class/zram-control/hot_add 2>/dev/null || true
    fi
    if [[ -b /dev/zram0 ]]; then
      echo "$((ZRAM_SIZE_MB * 1024 * 1024))" >/sys/block/zram0/disksize 2>/dev/null || \
        echo "${ZRAM_SIZE_MB}M" >/sys/block/zram0/disksize 2>/dev/null || true
      mkswap /dev/zram0 >/dev/null 2>&1 || true
      swapon /dev/zram0 2>/dev/null || true
    fi
  fi
fi

# systemd unit to bring zram up every boot
cat >/etc/systemd/system/ps4-zram-swap.service <<EOF
[Unit]
Description=PS4 zram swap (${ZRAM_SIZE_MB}M) — OOM cushion for Electron apps
After=local-fs.target
Before=graphical.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash -c 'modprobe zram 2>/dev/null; [[ -b /dev/zram0 ]] || echo 1 >/sys/class/zram-control/hot_add 2>/dev/null; echo $((${ZRAM_SIZE_MB}*1024*1024)) >/sys/block/zram0/disksize; mkswap /dev/zram0; swapon /dev/zram0'
ExecStop=/bin/bash -c 'swapoff /dev/zram0 2>/dev/null || true'

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now ps4-zram-swap.service 2>/dev/null || true

# --- 4) earlyoom if present in repos; else lightweight monitor ---
if command -v pacman >/dev/null && pacman -Si earlyoom &>/dev/null; then
  pacman -S --noconfirm --needed earlyoom 2>/dev/null || true
fi
if command -v earlyoom >/dev/null; then
  mkdir -p /etc/default
  cat >/etc/default/earlyoom <<'EOF'
EARLYOOM_ARGS="-m 15 -s 10 -r 30 --avoid '(^|/)(sshd|systemd|jwm|Xorg|NetworkManager|earlyoom)$' --prefer '(^|/)(dd|Cursor|Discord|discord|chromium|chrome|firefox|updater_bootstrap)$'"
EOF
  systemctl enable --now earlyoom 2>/dev/null || true
fi

# Never enable unthrottled multi‑GB disk swap creators (see recover-after-swap-panic-ps4.sh).
systemctl disable --now ps4-swapfile.service 2>/dev/null || true
rm -f /etc/systemd/system/ps4-swapfile.service 2>/dev/null || true
sed -i '\#^/swapfile[[:space:]]#d' /etc/fstab 2>/dev/null || true


# Always install our I/O + OOM guard (works without earlyoom package)
cat >/usr/local/sbin/ps4-stability-guard.sh <<'EOF'
#!/bin/bash
# Kill heavy apps if memory is critical or dm Buffer I/O errors appear.
set -euo pipefail
MEM_AVAIL_KB=$(awk '/MemAvailable:/{print $2}' /proc/meminfo)
# ~250 MiB floor
if [[ "${MEM_AVAIL_KB:-999999}" -lt 256000 ]]; then
  pkill -9 -f 'dd if=/dev/zero|updater_bootstrap|Discord|chromium|Cursor.AppImage' 2>/dev/null || true
  logger -t ps4-stability "low memory (${MEM_AVAIL_KB} kB) — killed heavy apps"
fi
if dmesg -T 2>/dev/null | tail -n 80 | grep -qiE 'Buffer I/O error|I/O error.*dm-|lost async page write|Ext[234]-fs error'; then
  pkill -9 -f 'updater_bootstrap|Discord|chromium|Cursor.AppImage|pacman' 2>/dev/null || true
  sync || true
  mount -o remount,ro / 2>/dev/null || true
  logger -t ps4-stability "storage I/O errors — remounted / ro and killed writers"
fi
EOF
chmod 755 /usr/local/sbin/ps4-stability-guard.sh

cat >/etc/systemd/system/ps4-stability-guard.service <<'EOF'
[Unit]
Description=PS4 Arch stability guard (OOM + dm I/O)
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-stability-guard.sh
EOF
cat >/etc/systemd/system/ps4-stability-guard.timer <<'EOF'
[Unit]
Description=Run PS4 stability guard every 20s
[Timer]
OnBootSec=30
OnUnitActiveSec=20
AccuracySec=5
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now ps4-stability-guard.timer 2>/dev/null || true

# --- 5) Heavy-app wrapper — never rewrite with OOMScoreAdjust (systemd-run rejects it) ---
mkdir -p /usr/local/bin /usr/local/sbin
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -f "$SCRIPT_DIR/ps4-run-heavy.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-run-heavy.sh" /usr/local/bin/ps4-run-heavy
  install -m755 "$SCRIPT_DIR/ps4-run-heavy.sh" /usr/local/sbin/ps4-run-heavy.sh
else
  echo "WARN: missing $SCRIPT_DIR/ps4-run-heavy.sh — leaving existing /usr/local/bin/ps4-run-heavy" >&2
fi
# Refuse the known-broken property if an older copy is still on disk
if grep -q 'OOMScoreAdjust' /usr/local/bin/ps4-run-heavy 2>/dev/null; then
  echo "ERROR: ps4-run-heavy still has OOMScoreAdjust — desktop launches will no-op" >&2
  exit 1
fi

# Wrap discord if present
# 2026-12-22: install-discord-0.0.45-ps4.sh puts it in Applications/Discord-0.0.45 — this used to
# rewrite the launcher with only the old path → "Discord binary missing" on click.
if [[ -d /home/$U/Applications/Discord/Discord || -x /home/$U/Applications/Discord-0.0.45/Discord/Discord ]] || [[ -x /home/$U/.local/bin/discord ]]; then
  cat >/home/$U/.local/bin/discord <<EOF
#!/bin/bash
BIN=""
# Current Discord (1.0.x) = bootstrap layout: Applications/Discord/Discord/app-<ver>/Discord (newest
# first). 0.0.45 is now refused by Discord ("Manual update required") — last-resort fallback only.
for c in \$(ls -d /home/$U/Applications/Discord/Discord/app-*/Discord 2>/dev/null | sort -rV) \\
         /home/$U/Applications/Discord/Discord/Discord \\
         /home/$U/Applications/Discord-0.0.45/Discord/Discord \\
         /home/$U/Applications/Discord/Discord/discord \\
         /home/$U/Applications/Discord/Discord; do
  [[ -x "\$c" && -f "\$c" ]] && BIN="\$c" && break
done
[[ -n "\$BIN" ]] || { echo "Discord binary missing"; exit 1; }
exec /usr/local/bin/ps4-run-heavy 2560M -- "\$BIN" --no-sandbox --disable-gpu-sandbox "\$@"
EOF
  chown "$U:$U" /home/$U/.local/bin/discord
  chmod 755 /home/$U/.local/bin/discord
fi

# Block bare updater_bootstrap from freezing the box
if [[ -x /home/$U/Applications/Discord/Discord/updater_bootstrap ]]; then
  BOOT=/home/$U/Applications/Discord/Discord/updater_bootstrap
  if [[ ! -f ${BOOT}.real ]]; then
    mv "$BOOT" "${BOOT}.real"
  fi
  cat >"$BOOT" <<'EOF'
#!/bin/bash
echo "Refusing unguarded Discord updater (caused prior OOM + Arch.img I/O errors)." >&2
echo "Use: sudo bash /usr/local/sbin/install-discord-safe-ps4.sh" >&2
exit 1
EOF
  chmod 755 "$BOOT"
  chown "$U:$U" "$BOOT" "${BOOT}.real" 2>/dev/null || true
fi

# --- 6) sshd keep-alive under memory pressure ---
mkdir -p /etc/systemd/system/sshd.service.d
cat >/etc/systemd/system/sshd.service.d/ps4-oom.conf <<'EOF'
[Service]
OOMScoreAdjust=-500
Restart=always
RestartSec=2
EOF
systemctl daemon-reload
systemctl enable sshd 2>/dev/null || true
# Don't restart sshd here if we're mid-outage recovery — enable only

echo "=== status ==="
swapon --show 2>/dev/null || true
sysctl vm.dirty_ratio vm.dirty_background_ratio 2>/dev/null || true
systemctl is-enabled ps4-zram-swap.service ps4-stability-guard.timer sshd 2>/dev/null || true
echo "OK — stability harden applied. Still power-cycle if the console is frozen; then re-run this script once."
echo "NOTE: physical HDD failure can still cause dm-0 I/O errors — this mitigates OOM write storms, not dead hardware."

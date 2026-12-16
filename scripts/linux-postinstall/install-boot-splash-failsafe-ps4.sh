#!/usr/bin/env bash
# Install boot splash + Xorg log FULL perms + fail-safe boot on psxitarch.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
SHARE=/usr/share/ps4-linux/boot-splash
SBIN=/usr/local/sbin

echo "=== install-boot-splash-failsafe-ps4 $(date) ==="
umask 000
mkdir -p "$SHARE" "$SBIN" /var/lib/ps4-linux-boot

# Multi-res splash pack (720p / 1080p / 1440p=2K / 2160p=4K) — script picks by fb size
ASSET_DIRS=(
  "$SCRIPT_DIR/../../assets/boot-splash"
  /data/linux/boot
  /ps4hdd/system/boot
  /user/system/boot
)
for tag in 720p 1080p 1440p 2160p; do
  for dir in "${ASSET_DIRS[@]}"; do
    for ext in png jpg; do
      src="$dir/ps4-arch-boot-splash-${tag}.${ext}"
      if [[ -f "$src" ]]; then
        cp -f "$src" "$SHARE/ps4-arch-boot-splash-${tag}.${ext}"
        echo "asset[$tag]: $src"
        break 2
      fi
    done
  done
done
# Default alias = 1080p (PS4 Pro HDMI common)
if [[ -f "$SHARE/ps4-arch-boot-splash-1080p.png" ]]; then
  cp -f "$SHARE/ps4-arch-boot-splash-1080p.png" "$SHARE/ps4-arch-boot-splash.png"
elif [[ -f /data/linux/boot/ps4-arch-boot-splash.png ]]; then
  cp -f /data/linux/boot/ps4-arch-boot-splash.png "$SHARE/ps4-arch-boot-splash.png"
fi

install -m 0755 "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" "$SBIN/fix-xorg-log-perms-ps4.sh"
install -m 0755 "$SCRIPT_DIR/ps4-boot-splash.sh" "$SBIN/ps4-boot-splash.sh"
install -m 0755 "$SCRIPT_DIR/ps4-boot-failsafe.sh" "$SBIN/ps4-boot-failsafe.sh"
# Also keep copies under names used by units
install -m 0755 "$SCRIPT_DIR/ps4-boot-splash.sh" "$SBIN/ps4-boot-splash.sh"
bash "$SBIN/fix-xorg-log-perms-ps4.sh" || true

# Failsafe early boot
cat >/etc/systemd/system/ps4-boot-failsafe.service <<'EOF'
[Unit]
Description=PS4 Linux fail-safe boot (repair known-good if needed)
DefaultDependencies=no
After=local-fs.target
Before=ps4-xorg-log-prep.service ps4-boot-splash.service display-manager.service getty@tty1.service
ConditionPathExists=/usr/local/sbin/ps4-boot-failsafe.sh

[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh boot
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

# Splash
cat >/etc/systemd/system/ps4-boot-splash.service <<'EOF'
[Unit]
Description=PS4 Arch+PS4 Pro boot splash (until desktop)
After=ps4-boot-failsafe.service ps4-xorg-log-prep.service
Before=display-manager.service getty@tty1.service
ConditionPathExists=/usr/local/sbin/ps4-boot-splash.sh

[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-boot-splash.sh start
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

# Success hook — update known-good when graphical session is up
cat >/etc/systemd/system/ps4-boot-success.service <<'EOF'
[Unit]
Description=PS4 Linux record successful boot (update known-good)
After=graphical.target
Wants=graphical.target
ConditionPathExists=/usr/local/sbin/ps4-boot-failsafe.sh

[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh success
RemainAfterExit=yes

[Install]
WantedBy=graphical.target
EOF

systemctl daemon-reload
systemctl enable ps4-boot-failsafe.service ps4-boot-splash.service ps4-boot-success.service ps4-xorg-log-prep.service
# Seed first known-good now if RW
"$SBIN/ps4-boot-failsafe.sh" snapshot || true

echo "OK — splash + failsafe + xorg-log-prep installed"
systemctl is-enabled ps4-boot-failsafe.service ps4-boot-splash.service ps4-xorg-log-prep.service 2>&1 | head -10

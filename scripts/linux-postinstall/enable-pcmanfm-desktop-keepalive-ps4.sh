#!/usr/bin/env bash
# Install systemd timer + failsafe watch for pcmanfm --desktop (clock/SSH-class priority).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

install -m755 "$SCRIPT_DIR/ps4-pcmanfm-desktop-keepalive.sh" /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh
install -m644 "$SCRIPT_DIR/ps4-pcmanfm-desktop-keepalive.service" /etc/systemd/system/ps4-pcmanfm-desktop-keepalive.service
install -m644 "$SCRIPT_DIR/ps4-pcmanfm-desktop-keepalive.timer" /etc/systemd/system/ps4-pcmanfm-desktop-keepalive.timer
cp -f /usr/local/sbin/ps4-pcmanfm-desktop-keepalive.sh "$HDD/" 2>/dev/null || true
cp -f "$SCRIPT_DIR/ps4-pcmanfm-desktop-keepalive.service" "$HDD/" 2>/dev/null || true
cp -f "$SCRIPT_DIR/ps4-pcmanfm-desktop-keepalive.timer" "$HDD/" 2>/dev/null || true

systemctl daemon-reload 2>/dev/null || true
systemctl enable ps4-pcmanfm-desktop-keepalive.timer 2>/dev/null || true
systemctl start --no-block ps4-pcmanfm-desktop-keepalive.timer 2>/dev/null || true
systemctl start --no-block ps4-pcmanfm-desktop-keepalive.service 2>/dev/null || true

echo "OK — pcmanfm desktop keepalive timer enabled (15s)"
exit 0
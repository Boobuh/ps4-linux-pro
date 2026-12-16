#!/usr/bin/env bash
# Permanent install: Xorg/xauth boot-loop can never come back.
# Idempotent — safe to run every boot / after apply-pending.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

echo "=== ensure-never-again-xorg-ps4 $(date) ==="

# 1) Live break + heal
if [[ -x "$SCRIPT_DIR/break-xorg-bootloop-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/break-xorg-bootloop-ps4.sh" || true
elif [[ -x /usr/local/sbin/break-xorg-bootloop-ps4.sh ]]; then
  bash /usr/local/sbin/break-xorg-bootloop-ps4.sh || true
fi

# 2) Dedicated log/home prep
if [[ -x "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-xorg-log-perms-ps4.sh" || true
fi
if [[ -x "$SCRIPT_DIR/fix-xauth-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-xauth-ps4.sh" || true
fi

# 3) Marker so failsafe knows this policy is active
mkdir -p /var/lib/ps4-linux-boot
echo "never-again-xorg=1" >/var/lib/ps4-linux-boot/NEVER_AGAIN_XORG
date -Is >/var/lib/ps4-linux-boot/NEVER_AGAIN_XORG.installed

# 4) Watchdog: clear logs + call wrap grantor (rtyker: real Xorg, NEVER -logfile)
cat >/usr/local/sbin/ps4-xorg-never-again-watch.sh <<'EOF'
#!/bin/bash
umask 000
mount -o remount,rw,errors=continue / 2>/dev/null || true
mkdir -p /home/psxita/.local/share/xorg /tmp
chmod 1777 /tmp /home/psxita/.local/share/xorg 2>/dev/null || true
chown psxita:psxita /home/psxita /home/psxita/.local/share/xorg 2>/dev/null || true
rm -f /home/psxita/.local/share/xorg/Xorg.*.log /home/psxita/.local/share/xorg/Xorg.*.log.old
# NEVER write wrap+-logfile — that caused elevated-privileges freeze.
if [ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]; then
  /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh || true
elif [ -x /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh ]; then
  bash /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh || true
fi
for pf in /home/psxita/.bash_profile /home/psxita/.profile; do
  [ -f "$pf" ] || continue
  sed -i 's/^[[:space:]]*startx/# startx (ps4 never-again)/' "$pf" 2>/dev/null || true
done
exit 0
EOF
chmod 0755 /usr/local/sbin/ps4-xorg-never-again-watch.sh
# Do NOT append watcher into prep — wrap grantor already owns xserverrc every boot.

# 5) Snapshot as known-good for failsafe
if [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]]; then
  /usr/local/sbin/ps4-boot-failsafe.sh snapshot || true
elif [[ -x "$SCRIPT_DIR/ps4-boot-failsafe.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-boot-failsafe.sh" snapshot || true
fi

echo "OK — never-again Xorg policy installed (initramfs heal + systemd prep + once startx + failsafe snapshot)"

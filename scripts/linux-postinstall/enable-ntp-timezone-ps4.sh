#!/usr/bin/env bash
# Fix clock: Europe/Kyiv timezone + systemd-timesyncd only.
# NEVER-AGAIN 2026-12-16 boot opt:
#  - do NOT call ntpdate (blocks boot ~28s; ntpdate.service also disabled)
#  - do NOT edit live ~/.jwmrc (invalidates failsafe → RESTORE thrash)
#  - do NOT kill/restart jwm
# Clock seconds belong in failsafe SoT / desktop-pre stamp path only.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
TZ_NAME="${PS4_TIMEZONE:-Europe/Kyiv}"
umask 022

echo "=== enable-ntp-timezone $(date -Is 2>/dev/null || date) ==="

# --- timezone (Ukraine) ---
if [[ -f "/usr/share/zoneinfo/$TZ_NAME" ]]; then
  timedatectl set-timezone "$TZ_NAME" 2>/dev/null \
    || { ln -sf "/usr/share/zoneinfo/$TZ_NAME" /etc/localtime; }
elif [[ -f /usr/share/zoneinfo/Europe/Kiev ]]; then
  timedatectl set-timezone Europe/Kiev 2>/dev/null \
    || ln -sf /usr/share/zoneinfo/Europe/Kiev /etc/localtime
  TZ_NAME=Europe/Kiev
else
  echo "WARN: zoneinfo $TZ_NAME missing" >&2
fi
timedatectl set-local-rtc 0 2>/dev/null || true

# --- NTP: timesyncd only ---
mkdir -p /etc/systemd/timesyncd.conf.d
cat >/etc/systemd/timesyncd.conf.d/ps4-ntp.conf <<'EOF'
[Time]
NTP=time.cloudflare.com 0.pool.ntp.org 1.pool.ntp.org 2.pool.ntp.org 3.pool.ntp.org
FallbackNTP=time.google.com time.nist.gov
RootDistanceMaxSec=5
PollIntervalMinSec=32
PollIntervalMaxSec=2048
EOF

# Competing NTP — disable for next boots; stop only ntpd (not NM)
systemctl disable --now ntpd.service 2>/dev/null || true
systemctl disable ntpdate.service 2>/dev/null || true
systemctl mask ntpdate.service 2>/dev/null || true

systemctl enable systemd-timesyncd.service 2>/dev/null || true
# enable without killing network; restart timesyncd is fine
systemctl restart systemd-timesyncd.service 2>/dev/null || true
timedatectl set-ntp true 2>/dev/null || true

# Persist helper on HDD
install -m 0755 "$0" /usr/local/sbin/enable-ntp-timezone-ps4.sh 2>/dev/null || true
mkdir -p /ps4hdd/system/boot 2>/dev/null || true
cp -f /usr/local/sbin/enable-ntp-timezone-ps4.sh /ps4hdd/system/boot/ 2>/dev/null || true

echo "=== status ==="
timedatectl status 2>&1 | head -20 || true
date
echo "OK — TZ=$TZ_NAME, timesyncd only (no ntpdate, no jwmrc edit)"
exit 0

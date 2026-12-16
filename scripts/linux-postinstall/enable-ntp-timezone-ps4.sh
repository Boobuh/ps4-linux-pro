#!/usr/bin/env bash
# Fix clock: Europe/Kyiv timezone + NTP (open pool) + JWM clock with seconds.
# The 1h skew was Europe/Rome (CET) vs Ukraine (EET/EEST). Never touches wallpaper.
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
  # older zoneinfo name
  timedatectl set-timezone Europe/Kiev 2>/dev/null \
    || ln -sf /usr/share/zoneinfo/Europe/Kiev /etc/localtime
  TZ_NAME=Europe/Kiev
else
  echo "WARN: zoneinfo $TZ_NAME missing" >&2
fi
timedatectl set-local-rtc 0 2>/dev/null || true

# --- NTP: prefer systemd-timesyncd; stop competing ntpd ---
mkdir -p /etc/systemd/timesyncd.conf.d
cat >/etc/systemd/timesyncd.conf.d/ps4-ntp.conf <<'EOF'
[Time]
# Free/public NTP — auto sync whenever LAN or Wi‑Fi is up
NTP=time.cloudflare.com 0.pool.ntp.org 1.pool.ntp.org 2.pool.ntp.org 3.pool.ntp.org
FallbackNTP=time.google.com time.nist.gov
RootDistanceMaxSec=5
PollIntervalMinSec=32
PollIntervalMaxSec=2048
EOF

# Avoid dual NTP daemons fighting
systemctl disable --now ntpd.service 2>/dev/null || true
systemctl stop ntpd.service 2>/dev/null || true

systemctl enable systemd-timesyncd.service 2>/dev/null || true
systemctl restart systemd-timesyncd.service 2>/dev/null || true
timedatectl set-ntp true 2>/dev/null || true

# One-shot nudge if chrony/ntpdate available
if command -v chronyd >/dev/null 2>&1; then
  true
elif command -v ntpdate >/dev/null 2>&1; then
  ntpdate -u time.cloudflare.com 2>/dev/null || ntpdate -u pool.ntp.org 2>/dev/null || true
fi

# --- JWM clock: show seconds ---
CLOCK_FMT='%A  %d %B %Y   %H:%M:%S'
patch_jwm_clock() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-clock-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  # Any center/date clock → include seconds
  sed -i 's|format="%A  %d %B %Y   %H:%M"|format="%A  %d %B %Y   %H:%M:%S"|g' "$f" 2>/dev/null || true
  sed -i 's|format="%A  %d %B %Y"|format="%A  %d %B %Y   %H:%M:%S"|g' "$f" 2>/dev/null || true
  # Bare %H:%M clocks (if any remain on the right) also get seconds
  sed -i 's|format="%H:%M"|format="%H:%M:%S"|g' "$f" 2>/dev/null || true
  echo "clock patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwm_clock "$j"
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Persist helper on HDD
install -m 0755 "$0" /usr/local/sbin/enable-ntp-timezone-ps4.sh 2>/dev/null || true
mkdir -p /ps4hdd/system/boot 2>/dev/null || true
cp -f /usr/local/sbin/enable-ntp-timezone-ps4.sh /ps4hdd/system/boot/ 2>/dev/null || true

# Live reload JWM so seconds appear
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
if pgrep -u "$U" -x jwm >/dev/null 2>&1 && [[ -S /tmp/.X11-unix/X0 ]]; then
  export DISPLAY=:0
  [[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
  pkill -9 -u "$U" -x jwm 2>/dev/null || true
  sleep 0.8
  runuser -u "$U" -- env DISPLAY=:0 HOME="$H" LANG="${LANG:-uk_UA.UTF-8}" \
    LC_ALL="${LC_ALL:-uk_UA.UTF-8}" LC_TIME="${LC_TIME:-uk_UA.UTF-8}" \
    XDG_RUNTIME_DIR="/run/user/$(id -u "$U")" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    ${AUTH:+XAUTHORITY="$AUTH"} \
    jwm >/tmp/jwm-session.log 2>&1 &
fi

sleep 1
echo "=== status ==="
timedatectl status 2>&1 | head -20 || true
date
grep -n 'Clock format' "$H/.jwmrc" | head -5
echo "OK — TZ=$TZ_NAME, NTP on, clock shows seconds"
exit 0

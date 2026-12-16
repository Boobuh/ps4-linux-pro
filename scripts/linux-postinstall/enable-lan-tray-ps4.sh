#!/usr/bin/env bash
# LAN (wired Ethernet) tray icon — white style, context menu on/off/settings.
# Owned by ps4-tray.conf / ps4-tray-order-lock (do not also start from .jwmrc).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
ICONDIR="$H/.icons/jwm"

echo "=== enable-lan-tray $(date -Is 2>/dev/null || date) ==="

mkdir -p "$HDD" "$ICONDIR" /usr/local/bin /usr/local/share/icons /usr/local/share/ps4 /usr/local/sbin

# Icons
for name in ps4-lan-tray.png ps4-lan-tray-on.png ps4-lan-tray-off.png; do
  for src in \
    "${SCRIPT_DIR}/assets/tray/${name}" \
    /tmp/ps4-lan-tray-deploy/"${name}" \
    /usr/local/share/icons/"${name}" \
    "$HDD/${name}"
  do
    [[ -f "$src" ]] || continue
    dest=/usr/local/share/icons/"${name}"
    if [[ "$src" -ef "$dest" ]]; then
      : # already installed
    else
      install -m644 "$src" "$dest"
    fi
    cp -f "$dest" "$ICONDIR/${name}"
    cp -f "$dest" "$HDD/${name}"
    break
  done
done
# Alias default
if [[ -f /usr/local/share/icons/ps4-lan-tray-on.png && ! -f /usr/local/share/icons/ps4-lan-tray.png ]]; then
  cp -f /usr/local/share/icons/ps4-lan-tray-on.png /usr/local/share/icons/ps4-lan-tray.png
fi
chown -R "$U:$U" "$H/.icons" 2>/dev/null || true

# Applet + wrapper
if [[ -f "${SCRIPT_DIR}/ps4-lan-tray-applet.py" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-lan-tray-applet.py" /usr/local/bin/ps4-lan-tray-applet.py
fi
if [[ -f "${SCRIPT_DIR}/ps4-lan-tray.sh" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-lan-tray.sh" /usr/local/bin/ps4-lan-tray
else
  cat >/usr/local/bin/ps4-lan-tray <<'WRAP'
#!/bin/bash
set -euo pipefail
uid="$(id -u)"
[[ -x /usr/local/bin/ps4-lan-tray-applet.py ]] || exit 0
pgrep -u "$uid" -f 'ps4-lan-tray-applet\.py' >/dev/null 2>&1 && exit 0
lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-lan-tray.lock"
exec 9>"$lock"
flock -n 9 || exit 0
pgrep -u "$uid" -f 'ps4-lan-tray-applet\.py' >/dev/null 2>&1 && exit 0
exec /usr/local/bin/ps4-lan-tray-applet.py "$@"
WRAP
  chmod 755 /usr/local/bin/ps4-lan-tray
fi
cp -f /usr/local/bin/ps4-lan-tray /usr/local/bin/ps4-lan-tray-applet.py "$HDD/" 2>/dev/null || true
if [[ ! "$0" -ef /usr/local/sbin/enable-lan-tray-ps4.sh ]]; then
  install -m755 "$0" /usr/local/sbin/enable-lan-tray-ps4.sh
fi
cp -f /usr/local/sbin/enable-lan-tray-ps4.sh "$HDD/" 2>/dev/null || true

# NEVER create ifname=* ethernet here — unbound Baikal / probe storms froze the console.
# Profile is created lazily by the applet only when a real ethernet DEVICE exists.

# Patch tray SoT: lan immediately before wifi in R→L file (= right after wifi L→R)
CONF=/usr/local/share/ps4/ps4-tray.conf
if [[ -f "${SCRIPT_DIR}/ps4-tray.conf" ]]; then
  install -m644 "${SCRIPT_DIR}/ps4-tray.conf" "$CONF"
elif [[ ! -f "$CONF" ]]; then
  echo "missing ps4-tray.conf" >&2
  exit 1
fi
if ! grep -qE '^lan\|' "$CONF"; then
  # R→L file: insert lan line above wifi so L→R is … wifi | lan …
  if grep -qE '^wifi\|' "$CONF"; then
    sed -i '/^wifi|/i lan|ps4-lan-tray-applet.py|/usr/local/bin/ps4-lan-tray|1' "$CONF"
  else
    echo 'lan|ps4-lan-tray-applet.py|/usr/local/bin/ps4-lan-tray|1' >>"$CONF"
  fi
fi
# Normalize legacy 3-field lan rows to enabled=1
sed -i -E 's/^(lan\|[^|]+\|[^|]+)$/\1|1/' "$CONF" 2>/dev/null || true
cp -f "$CONF" "$HDD/ps4-tray.conf" 2>/dev/null || true

# Re-apply order so icon appears (as user with DISPLAY)
if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
  runuser -u "$U" -- env DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
    XAUTHORITY="$H/.Xauthority" \
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-lan-tray-order.log 2>&1 || true
fi

echo "=== enable-lan-tray done ==="

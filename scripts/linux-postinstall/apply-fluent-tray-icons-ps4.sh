#!/usr/bin/env bash
# Install Fluent UI System Icons (Segoe Fluent design language, MIT) into the
# JWM tray shortcut PNGs. Canonical art: assets/tray/*.png
# Apply: sudo bash apply-fluent-tray-icons-ps4.sh
# Then: /usr/local/sbin/ps4-tray-apply.sh  (or order-lock refresh)
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
REPO_ASSETS=
for c in \
  "$SCRIPT_DIR/../../assets/tray" \
  /ps4hdd/system/boot/tray-icons \
  /usr/local/share/ps4/tray-icons; do
  [[ -d "$c" ]] && REPO_ASSETS=$c && break
done
[[ -n "$REPO_ASSETS" ]] || { echo "FAIL: no tray assets dir" >&2; exit 1; }

DESTS=(
  "$H/.icons/jwm"
  /usr/local/share/icons
  /ps4hdd/system/boot/tray-icons
)
install -d "${DESTS[@]}"

ICONS=(
  ps4-lightshot.png
  ps4-wifi-tray.png ps4-wifi-tray-on.png ps4-wifi-tray-off.png
  ps4-wifi-tray-100.png ps4-wifi-tray-75.png ps4-wifi-tray-50.png ps4-wifi-tray-25.png
  ps4-wifi-tray-source.png
  ps4-lan-tray.png ps4-lan-tray-on.png ps4-lan-tray-off.png ps4-lan-tray-master.png
  bluetooth-tray-white.png
  ps4-sound-tray.png
  ps4-lang-tray.png
  ps4-kb-tray.png ps4-kb-tray-en.png ps4-kb-tray-ua.png
  ps4-kb-tray-v2.png ps4-kb-tray-ua-v2.png
)

n=0
for f in "${ICONS[@]}"; do
  src="$REPO_ASSETS/$f"
  [[ -f "$src" ]] || continue
  for d in "${DESTS[@]}"; do
    dest="$d/$f"
    # Skip when assets dir is also a dest (e.g. /ps4hdd/.../tray-icons)
    if [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" == "$(readlink -f "$dest" 2>/dev/null || echo "$dest")" ]]; then
      continue
    fi
    install -m644 "$src" "$dest"
  done
  n=$((n + 1))
done
chown -R "$U:$U" "$H/.icons/jwm" 2>/dev/null || true

# Normalize uniform 48×48 FILL=0.82
if [[ -x /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py ]]; then
  runuser -u "$U" -- python3 /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py || true
elif [[ -f "$SCRIPT_DIR/ps4-tray-normalize-shortcut-icons.py" ]]; then
  runuser -u "$U" -- python3 "$SCRIPT_DIR/ps4-tray-normalize-shortcut-icons.py" || true
fi

# Geometry / conf (no icon pixmap refresh by itself)
if [[ -x /usr/local/sbin/ps4-tray-apply.sh ]]; then
  /usr/local/sbin/ps4-tray-apply.sh || true
elif [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
  runuser -u "$U" -- env DISPLAY=:0 /usr/local/sbin/ps4-tray-order-lock.sh once || true
fi

# NEVER-AGAIN: jwm -reload keeps cached TrayButton pixmaps. Restart jwm with a
# timeout so a wedged -restart cannot hang the whole apply forever.
if [[ -n "${DISPLAY:-}" ]] || [[ -S /tmp/.X11-unix/X0 ]]; then
  runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-$H/.Xauthority}" \
    HOME="$H" timeout 8 jwm -restart || true
  sleep 1
  if ! pgrep -x jwm >/dev/null; then
    echo "WARN: jwm missing after -restart — attempting start" >&2
    runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-$H/.Xauthority}" \
      HOME="$H" jwm &
    sleep 1
  fi
  # StatusIcon does not survive jwm restart — re-embed language EN/UA.
  pkill -u "$U" -f 'ps4-kb-tray-applet.py' 2>/dev/null || true
  sleep 0.3
  if [[ -x /usr/local/bin/ps4-kb-tray ]]; then
    uid=$(id -u "$U" 2>/dev/null || echo 1000)
    runuser -u "$U" -- env DISPLAY="${DISPLAY:-:0}" XAUTHORITY="${XAUTHORITY:-$H/.Xauthority}" \
      HOME="$H" XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      /usr/local/bin/ps4-kb-tray >/tmp/ps4-kb-tray.log 2>&1 &
  fi
fi

echo "OK — Fluent tray icons installed ($n files) from $REPO_ASSETS"
echo "Source: Microsoft Fluent UI System Icons (MIT) — Segoe Fluent design language"
exit 0

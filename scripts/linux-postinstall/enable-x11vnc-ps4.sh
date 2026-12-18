#!/usr/bin/env bash
# Install + enable x11vnc on every boot (after X :0). Mac: Screen Sharing → PS4_IP:5900
# Password default: ps4linux
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

echo "=== enable-x11vnc-ps4 $(date -Is 2>/dev/null || date) ==="

if ! command -v x11vnc >/dev/null 2>&1; then
  echo "Installing x11vnc…"
  pacman -S --noconfirm --needed x11vnc 2>/dev/null || {
    echo "WARN: pacman install failed — install x11vnc manually" >&2
  }
fi

install -d /usr/local/sbin "$HDD" /etc/systemd/system

DST_SH=/usr/local/sbin/ps4-x11vnc-stream.sh
for src in \
  "${SCRIPT_DIR}/ps4-x11vnc-stream.sh" \
  "$HDD/ps4-x11vnc-stream.sh" \
  "$DST_SH"; do
  [[ -f "$src" ]] || continue
  if [[ "$(realpath "$src" 2>/dev/null || echo "$src")" != "$(realpath "$DST_SH" 2>/dev/null || echo "$DST_SH")" ]]; then
    install -m755 "$src" "$DST_SH"
  else
    chmod 755 "$DST_SH" 2>/dev/null || true
  fi
  cp -f "$DST_SH" "$HDD/" 2>/dev/null || true
  break
done

UNIT_SRC=
for u in "${SCRIPT_DIR}/ps4-x11vnc.service" "$HDD/ps4-x11vnc.service" /etc/systemd/system/ps4-x11vnc.service; do
  [[ -f "$u" ]] && UNIT_SRC=$u && break
done
if [[ -n "$UNIT_SRC" ]]; then
  if [[ "$(realpath "$UNIT_SRC" 2>/dev/null || echo "$UNIT_SRC")" != "$(realpath /etc/systemd/system/ps4-x11vnc.service 2>/dev/null || echo /etc/systemd/system/ps4-x11vnc.service)" ]]; then
    install -m644 "$UNIT_SRC" /etc/systemd/system/ps4-x11vnc.service
  fi
  cp -f /etc/systemd/system/ps4-x11vnc.service "$HDD/" 2>/dev/null || true
else
  echo "WARN: ps4-x11vnc.service missing" >&2
fi

if [[ "$(realpath "$0" 2>/dev/null || echo "$0")" != "$(realpath /usr/local/sbin/enable-x11vnc-ps4.sh 2>/dev/null || echo /usr/local/sbin/enable-x11vnc-ps4.sh)" ]]; then
  install -m755 "$0" /usr/local/sbin/enable-x11vnc-ps4.sh 2>/dev/null || true
fi
cp -f /usr/local/sbin/enable-x11vnc-ps4.sh "$HDD/" 2>/dev/null || true

systemctl daemon-reload
systemctl enable ps4-x11vnc.service
# Start now if X is already up; otherwise unit waits on next boot / Restart
if [[ -S /tmp/.X11-unix/X0 ]]; then
  systemctl restart ps4-x11vnc.service || systemctl start ps4-x11vnc.service || true
else
  systemctl start ps4-x11vnc.service 2>/dev/null || true
fi

sleep 1
systemctl --no-pager -l status ps4-x11vnc.service 2>/dev/null | head -15 || true
/usr/local/sbin/ps4-x11vnc-stream.sh status 2>/dev/null || true

IP=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -1)
echo "OK — enabled on boot. Mac Screen Sharing: vnc://${IP:-10.0.1.7}:5900  password: ps4linux"
exit 0

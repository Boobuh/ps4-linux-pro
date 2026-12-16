#!/usr/bin/env bash
# One-shot: push LAN tray to live PS4 and enable.
set -euo pipefail
HOST="${1:-psxita@10.0.1.11}"
KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
BASE="$(cd "$(dirname "$0")" && pwd)"
SSH=(ssh -o ConnectTimeout=12 -o BatchMode=yes -i "$KEY")
SCP=(scp -o ConnectTimeout=12 -o BatchMode=yes -i "$KEY")

"${SSH[@]}" "$HOST" 'mkdir -p /tmp/ps4-lan-tray-deploy'
"${SCP[@]}" \
  "$BASE/ps4-lan-tray-applet.py" \
  "$BASE/ps4-lan-tray.sh" \
  "$BASE/enable-lan-tray-ps4.sh" \
  "$BASE/ps4-tray.conf" \
  "$BASE/ps4-tray-sot.py" \
  "$BASE/ps4-tray-order-lock.sh" \
  "$BASE/ps4-jwmrc-failsafe.sh" \
  "$BASE/ps4-desktop-pre.sh" \
  "$BASE/assets/tray/ps4-lan-tray.png" \
  "$BASE/assets/tray/ps4-lan-tray-on.png" \
  "$BASE/assets/tray/ps4-lan-tray-off.png" \
  "$HOST:/tmp/ps4-lan-tray-deploy/"

"${SSH[@]}" "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
D=/tmp/ps4-lan-tray-deploy
sudo install -m755 "$D/ps4-lan-tray-applet.py" /usr/local/bin/ps4-lan-tray-applet.py
sudo install -m755 "$D/ps4-lan-tray.sh" /usr/local/bin/ps4-lan-tray
sudo install -m755 "$D/enable-lan-tray-ps4.sh" /usr/local/sbin/enable-lan-tray-ps4.sh
sudo install -m755 "$D/ps4-tray-sot.py" /usr/local/bin/ps4-tray-sot.py
sudo ln -sfn /usr/local/bin/ps4-tray-sot.py /usr/local/bin/ps4-tray-sot
sudo install -m755 "$D/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
sudo install -m755 "$D/ps4-jwmrc-failsafe.sh" /usr/local/sbin/ps4-jwmrc-failsafe.sh
sudo install -m755 "$D/ps4-desktop-pre.sh" /usr/local/sbin/ps4-desktop-pre.sh
sudo install -m644 "$D/ps4-tray.conf" /usr/local/share/ps4/ps4-tray.conf
sudo install -m644 "$D"/ps4-lan-tray*.png /usr/local/share/icons/
sudo cp -f /usr/local/bin/ps4-lan-tray /usr/local/bin/ps4-lan-tray-applet.py \
  /usr/local/bin/ps4-tray-sot.py /usr/local/sbin/enable-lan-tray-ps4.sh \
  /usr/local/sbin/ps4-tray-order-lock.sh \
  /usr/local/share/ps4/ps4-tray.conf /usr/local/share/icons/ps4-lan-tray*.png \
  /ps4hdd/system/boot/ 2>/dev/null || true
sudo /usr/local/sbin/enable-lan-tray-ps4.sh psxita
# Refresh failsafe snapshot with lan in tray SoT
if [[ -x /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh ]]; then
  sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh psxita >/tmp/ps4-lan-snapshot.log 2>&1 || true
elif [[ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]]; then
  sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot >/tmp/ps4-lan-snapshot.log 2>&1 || true
fi
/usr/local/bin/ps4-tray-sot list || true
/usr/local/sbin/ps4-tray-order-lock.sh status || true
echo DEPLOY_OK
REMOTE

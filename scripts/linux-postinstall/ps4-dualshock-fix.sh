#!/bin/bash
# DualShock 4 on psxitarch: fix broken HID bond, alias + icon, pair properly.
# Root. Usage: ps4-dualshock-fix.sh [MAC|auto]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${SUDO_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
AUTH="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
export DISPLAY="${DISPLAY:-:0}"
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"

MAC="${1:-}"
ALIAS="DualShock 4"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

echo "=== ps4-dualshock-fix $(date) ==="

install -d /etc/bluetooth
cat >/etc/bluetooth/input.conf <<'EOF'
[General]
UserspaceHID=false
ClassicBondedOnly=false
IdleTimeout=0
EOF

# DualShock 4 + DualSense dark icons + blueman Alias/Modalias mapping
if [[ -x "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" "$U" || true
elif [[ -x /usr/local/sbin/ps4-playstation-bt-icons.sh ]]; then
  bash /usr/local/sbin/ps4-playstation-bt-icons.sh "$U" || true
fi

# Menu entry
cat >/usr/share/applications/ps4-dualshock-pair.desktop <<'DE'
[Desktop Entry]
Name=Pair DualShock 4
Comment=Hold SHARE+PS then run this to bond the pad
Exec=lxterminal -e bash -lc 'sudo /usr/local/sbin/ps4-dualshock-fix.sh; echo; read -p "Enter to close"'
Icon=dualshock4
Terminal=false
Type=Application
Categories=Settings;HardwareSettings;
DE
install -d "$HOME_DIR/.local/share/applications"
cp -a /usr/share/applications/ps4-dualshock-pair.desktop "$HOME_DIR/.local/share/applications/"
chown "$U:$U" "$HOME_DIR/.local/share/applications/ps4-dualshock-pair.desktop"

apply_alias() {
  local m="$1" path
  [[ -n "$m" ]] || return 0
  path="/org/bluez/hci0/dev_${m//:/_}"
  busctl call org.bluez "$path" org.freedesktop.DBus.Properties Set \
    ssv org.bluez.Device1 Alias s "$ALIAS" 2>/dev/null || true
  bluetoothctl trust "$m" 2>/dev/null || true
  local adp info
  adp="$(ls /var/lib/bluetooth | head -1)"
  info="/var/lib/bluetooth/$adp/$m/info"
  if [[ -f "$info" ]]; then
    if grep -q '^Alias=' "$info"; then
      sed -i "s/^Alias=.*/Alias=$ALIAS/" "$info"
    else
      sed -i "/^\[General\]/a Alias=$ALIAS" "$info"
    fi
    sed -i 's/^Trusted=.*/Trusted=true/' "$info" || true
  fi
}

tv_msg() {
  local msg="$1"
  if [[ -n "${AUTH:-}" ]] && command -v zenity >/dev/null 2>&1; then
    runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
      zenity --info --title="DualShock 4" --width=420 --timeout=15 --text="$msg" 2>/dev/null &
  elif [[ -n "${AUTH:-}" ]] && command -v xmessage >/dev/null 2>&1; then
    runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
      xmessage -center -timeout 15 "$msg" 2>/dev/null &
  fi
  echo "$msg"
}

systemctl restart bluetooth.service
sleep 1
bluetoothctl power on
bluetoothctl pairable on
rfkill unblock bluetooth 2>/dev/null || true

if [[ -z "$MAC" || "$MAC" == auto ]]; then
  MAC="$(bluetoothctl devices | awk '/Wireless Controller|DualShock|DualSense/{print $2; exit}')" || true
fi

if [[ -n "${MAC:-}" ]]; then
  echo "Removing bond $MAC (empty HID SDP / UUIDs → Connect Input/output error)"
  bluetoothctl disconnect "$MAC" 2>/dev/null || true
  bluetoothctl remove "$MAC" 2>/dev/null || true
  adp="$(ls /var/lib/bluetooth | head -1)"
  rm -rf "/var/lib/bluetooth/$adp/$MAC" "/var/lib/bluetooth/$adp/cache/$MAC"
fi

tv_msg "Hold SHARE + PS until the light bar flashes quickly.
Keep it flashing — pairing runs ~90 seconds.
(Works for DualShock 4 and DualSense.)"

bluetoothctl agent on >/dev/null 2>&1 || true
bluetoothctl default-agent >/dev/null 2>&1 || true
bluetoothctl scan on >/dev/null 2>&1 &
SCAN_PID=$!

paired=""
MAC=""
for i in $(seq 1 45); do
  cand="$(bluetoothctl devices | awk '/Wireless Controller|DualShock|DualSense/{print $2; exit}')" || true
  if [[ -z "$cand" ]]; then
    while read -r _ m _; do
      if bluetoothctl info "$m" 2>/dev/null | grep -q 'Icon: input-gaming'; then
        cand="$m"
        break
      fi
    done < <(bluetoothctl devices)
  fi
  if [[ -n "$cand" ]]; then
    MAC="$cand"
    echo "[$i] found $MAC"
    # DS4/DualSense often reject host-initiated pair but accept connect while flashing
    bluetoothctl pair "$MAC" 2>&1 || true
    sleep 1
    bluetoothctl trust "$MAC" 2>&1 || true
    apply_alias "$MAC"
    # Refresh alias from Modalias (DualSense vs DualShock)
    [[ -x /usr/local/sbin/ps4-bt-alias-playstation.sh ]] && \
      /usr/local/sbin/ps4-bt-alias-playstation.sh >/dev/null 2>&1 || true
    bluetoothctl connect "$MAC" 2>&1 || true
    sleep 3
    info="$(bluetoothctl info "$MAC" 2>/dev/null || true)"
    echo "$info" | head -28
    uuids="$(busctl get-property org.bluez "/org/bluez/hci0/dev_${MAC//:/_}" org.bluez.Device1 UUIDs 2>/dev/null || true)"
    echo "UUIDs: $uuids"
    if echo "$info" | grep -q 'Paired: yes' && echo "$uuids" | grep -qv 'as 0'; then
      apply_alias "$MAC"
      paired=1
      if echo "$info" | grep -q 'Connected: yes'; then
        tv_msg "Controller connected (js0). Trusted for reboot; press PS after boot if needed."
      else
        tv_msg "Controller paired. Press PS on the pad to connect."
      fi
      break
    fi
  else
    echo "[$i] waiting for SHARE+PS…"
  fi
  sleep 2
done

bluetoothctl scan off >/dev/null 2>&1 || true
kill "$SCAN_PID" 2>/dev/null || true

[[ -n "${MAC:-}" ]] && apply_alias "$MAC"

pkill -u "$U" -f blueman-manager 2>/dev/null || true
if [[ -x /usr/local/bin/ps4-bluetooth-gui && -n "${AUTH:-}" ]]; then
  uid="$(id -u "$U")"
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
    XDG_RUNTIME_DIR=/run/user/"$uid" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$uid"/bus \
    /usr/local/bin/ps4-bluetooth-gui >/dev/null 2>&1 || true
fi

install -m755 "$0" /usr/local/sbin/ps4-dualshock-fix.sh 2>/dev/null || true

if [[ -n "$paired" ]]; then
  echo "OK — $MAC → DualShock 4"
  bluetoothctl info "$MAC" 2>/dev/null | head -25
  ls /dev/input/js0 2>/dev/null && echo "js0 present"
  exit 0
fi

echo "No DualShock in pairing mode. Hold SHARE+PS (rapid flash) and re-run."
tv_msg "No pad seen. Hold SHARE+PS (rapid flash) and run Pair DualShock again."
exit 1

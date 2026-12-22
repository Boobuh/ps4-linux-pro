#!/bin/bash
# Make "Bluetooth devices" open Blueman and bring the adapter up. Root on psxitarch.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo -i)" >&2; exit 1; }

U="${1:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
[[ -n "$HOME_DIR" && -d "$HOME_DIR" ]] || { echo "no home for $U" >&2; exit 1; }

echo "=== fix-bluetooth-ps4 $(date) ==="

# --- Stack: daemon + rfkill ---
pacman -Qi bluez bluez-utils blueman >/dev/null 2>&1 || \
  pacman -S --noconfirm --needed bluez bluez-utils blueman 2>/dev/null || true

systemctl unmask bluetooth.service 2>/dev/null || true
systemctl enable bluetooth.service 2>/dev/null || true
systemctl restart bluetooth.service 2>/dev/null || systemctl start bluetooth.service 2>/dev/null || true
rfkill unblock bluetooth 2>/dev/null || true
sleep 1

if command -v bluetoothctl >/dev/null 2>&1; then
  bluetoothctl power on 2>/dev/null || true
  bluetoothctl pairable on 2>/dev/null || true
  bluetoothctl discoverable on 2>/dev/null || true
  bluetoothctl show 2>/dev/null | head -20 || true
fi

# --- GUI: applet DBus backend (no Dock tray) + manager wrapper ---
# See docs/PS4-BLUETOOTH-TRAY.md — manager needs applet; StatusIcon tray is broken on JWM.
install -d -m 755 /usr/local/bin /usr/local/sbin
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -f "$SCRIPT_DIR/ps4-bluetooth-gui.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-bluetooth-gui.sh" /usr/local/bin/ps4-bluetooth-gui
else
  install -m755 /usr/local/bin/ps4-bluetooth-gui /usr/local/bin/ps4-bluetooth-gui 2>/dev/null || true
fi
if [[ -f "$SCRIPT_DIR/ps4-blueman-backend.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh
fi
if [[ -f "$SCRIPT_DIR/ps4-blueman-tray-noop.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-blueman-tray-noop.sh" /usr/local/share/ps4/ps4-blueman-tray-noop.sh
fi
if [[ -f "$SCRIPT_DIR/ps4-blueman-divert-tray.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-blueman-divert-tray.sh" /usr/local/sbin/ps4-blueman-divert-tray.sh
  /usr/local/sbin/ps4-blueman-divert-tray.sh "$SCRIPT_DIR/ps4-blueman-tray-noop.sh"
fi
# Ensure wrappers exist even if siblings missing (already deployed on console)
[[ -x /usr/local/bin/ps4-bluetooth-gui ]] || { echo "missing ps4-bluetooth-gui" >&2; exit 1; }
[[ -x /usr/local/sbin/ps4-blueman-backend.sh ]] || install -m755 "$SCRIPT_DIR/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh
# Hard rule: /usr/bin/blueman-tray must be noop (applet launch() uses BIN_DIR)
if [[ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]]; then
  /usr/local/sbin/ps4-blueman-divert-tray.sh
fi

# Desktop entry used by xdgmenumaker / JWM Applications menu
install -d -m 755 -o "$U" -g "$U" "$HOME_DIR/.local/share/applications"
cat >"$HOME_DIR/.local/share/applications/blueman-manager.desktop" <<'EOF'
[Desktop Entry]
Name=Bluetooth devices
Comment=Manage Bluetooth pairings
Exec=/usr/local/bin/ps4-bluetooth-gui
Icon=blueman
Terminal=false
Type=Application
Categories=Settings;HardwareSettings;
StartupNotify=true
EOF
chown "$U:$U" "$HOME_DIR/.local/share/applications/blueman-manager.desktop"

# Also system-wide so menu rebuilds pick it up
install -d /usr/share/applications
cp -a "$HOME_DIR/.local/share/applications/blueman-manager.desktop" \
  /usr/share/applications/ps4-bluetooth-devices.desktop

# --- Policy: applet DBus yes; blueman-tray Dock icon no; white TrayButton yes ---
# docs/PS4-BLUETOOTH-TRAY.md
pkill -9 -u "$U" -f 'blueman-tray|blueman-manager' 2>/dev/null || true
install -d /etc/xdg/autostart "$HOME_DIR/.config/autostart"
cat >/etc/xdg/autostart/blueman.desktop <<'EOF'
[Desktop Entry]
Name=Blueman backend (no Dock tray)
Comment=Starts via ps4-blueman-backend.sh from JWM — do not use stock applet tray
Exec=/usr/local/sbin/ps4-blueman-backend.sh
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
cat >"$HOME_DIR/.config/autostart/blueman.desktop" <<'EOF'
[Desktop Entry]
Name=Blueman
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
chown -R "$U:$U" "$HOME_DIR/.config/autostart"

install -d "$HOME_DIR/.icons/jwm" /usr/share/jwm
if [[ -f /usr/share/icons/Papirus-Dark/24x24/panel/bluetooth-active.svg ]]; then
  cp -f /usr/share/icons/Papirus-Dark/24x24/panel/bluetooth-active.svg \
    "$HOME_DIR/.icons/jwm/bluetooth-tray-white.svg"
  cp -f /usr/share/icons/Papirus-Dark/24x24/panel/bluetooth-active.svg \
    /usr/share/jwm/bluetooth-tray-white.svg
  chown -R "$U:$U" "$HOME_DIR/.icons" 2>/dev/null || true
fi

for jwm in "$HOME_DIR"/.jwmrc "$HOME_DIR"/.jwmrc-*; do
  [[ -f "$jwm" ]] || continue
  sed -i '/blueman-applet/d' "$jwm" 2>/dev/null || true
  if ! grep -q 'ps4-blueman-backend.sh' "$jwm" 2>/dev/null; then
    sed -i '/nm-applet \&/a\       /usr/local/sbin/ps4-blueman-backend.sh \&' "$jwm" 2>/dev/null || true
  fi
  if ! grep -q 'ps4-bluetooth-gui' "$jwm" 2>/dev/null; then
    sed -i '/<Program icon="leafpad.svg" label="Text Editor">leafpad<\/Program>/a\        <Program icon="blueman.svg" label="Bluetooth devices">/usr/local/bin/ps4-bluetooth-gui</Program>' "$jwm" 2>/dev/null || \
    sed -i '/<\/RootMenu>/i\        <Program label="Bluetooth devices">/usr/local/bin/ps4-bluetooth-gui</Program>' "$jwm" 2>/dev/null || true
  fi
  if ! grep -q 'ps4-bluetooth-gui</TrayButton>' "$jwm" 2>/dev/null; then
    sed -i 's|<Clock format="%H:%M">|        <TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices">exec:/usr/local/bin/ps4-bluetooth-gui</TrayButton>\n        <Clock format="%H:%M">|' "$jwm" 2>/dev/null || true
  else
    sed -i 's|TrayButton icon="blueman.svg" popup="Bluetooth devices"|TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices"|' "$jwm" 2>/dev/null || true
  fi
  if ! grep -q 'bluetoothctl power on' "$jwm" 2>/dev/null; then
    sed -i '/nm-applet \&/a\       ( sleep 2; bluetoothctl power on; bluetoothctl pairable on ) \&' "$jwm" 2>/dev/null || true
  fi
done
chown "$U:$U" "$HOME_DIR"/.jwmrc-* 2>/dev/null || true
chown -h "$U:$U" "$HOME_DIR/.jwmrc" 2>/dev/null || true

install -d /etc/polkit-1/rules.d
cat >/etc/polkit-1/rules.d/51-ps4-bluetooth.rules <<EOF
polkit.addRule(function(action, subject) {
  if ((action.id.indexOf("org.bluez") === 0 ||
       action.id.indexOf("org.freedesktop.NetworkManager") === 0) &&
      subject.user == "$U") {
    return polkit.Result.YES;
  }
});
EOF

# --- BlueZ: power on at boot + HID input for DS4/DualSense ---
install -d /etc/bluetooth
if [[ ! -f /etc/bluetooth/main.conf ]]; then
  printf '%s\n' '[General]' 'AutoEnable=true' >/etc/bluetooth/main.conf
elif ! grep -q '^AutoEnable=' /etc/bluetooth/main.conf; then
  if grep -q '^\[General\]' /etc/bluetooth/main.conf; then
    sed -i '/^\[General\]/a AutoEnable=true' /etc/bluetooth/main.conf
  else
    printf '\n[General]\nAutoEnable=true\n' >>/etc/bluetooth/main.conf
  fi
else
  sed -i 's/^AutoEnable=.*/AutoEnable=true/' /etc/bluetooth/main.conf
fi
cat >/etc/bluetooth/input.conf <<'EOF'
[General]
UserspaceHID=false
ClassicBondedOnly=false
IdleTimeout=0
EOF

# Autoreconnect Sony pads once bluetoothd is ready (needs good HID bond)
if [[ -f "$SCRIPT_DIR/ps4-bt-autoreconnect.sh" ]]; then
  install -m755 "$SCRIPT_DIR/ps4-bt-autoreconnect.sh" /usr/local/sbin/ps4-bt-autoreconnect.sh
fi
cat >/etc/systemd/system/ps4-bt-autoreconnect.service <<'UNIT'
[Unit]
# Trigger-only (2026-12-22): started by 99-ps4-bt-heal.rules (device link up) and ps4-bt-heal.sh
# (controller back after boot/card reset). No RemainAfterExit (later starts would be ignored) and no
# WantedBy (bluetoothctl must never block the boot/desktop path — PS4-AGENT-NEVER-BREAK).
Description=PS4 Bluetooth: trust + reconnect every paired device
After=bluetooth.service
Wants=bluetooth.service
StartLimitIntervalSec=300
StartLimitBurst=10

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 3
ExecStart=/usr/local/sbin/ps4-bt-autoreconnect.sh
TimeoutStartSec=3min
UNIT
rm -f /etc/systemd/system/multi-user.target.wants/ps4-bt-autoreconnect.service  # old boot-path install
systemctl daemon-reload
systemctl restart bluetooth.service 2>/dev/null || true
systemctl start ps4-bt-autoreconnect.service 2>/dev/null || true

AUTH="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
if [[ -n "$AUTH" ]] && pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
    XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$(id -u "$U")"/bus \
    /usr/local/sbin/ps4-blueman-backend.sh 2>/dev/null || true
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" jwm -restart 2>/dev/null || true
fi

echo
echo "OK — click white BT by clock (or menu → Bluetooth devices)"
echo "Backend: blueman-applet without blueman-tray Dock icon"
echo "Autoreconnect: ps4-bt-autoreconnect.service (press PS after boot if asleep)"
echo "I/O error on Connect = broken HID bond → sudo ps4-dualshock-fix.sh + SHARE+PS"
echo "Docs: docs/PS4-BLUETOOTH-TRAY.md"
echo "Daemon: systemctl status bluetooth"

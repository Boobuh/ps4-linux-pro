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
install_if_src() {
  local src=$1 dest=$2
  [[ -f "$src" ]] || return 0
  # Same path when script lives in /usr/local/sbin — do not abort under set -e
  [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" = "$(readlink -f "$dest" 2>/dev/null || echo "$dest")" ]] && return 0
  install -m755 "$src" "$dest" 2>/dev/null || cp -f "$src" "$dest"
  chmod 755 "$dest" 2>/dev/null || true
}
if [[ -f "$SCRIPT_DIR/ps4-bluetooth-gui.sh" ]]; then
  install_if_src "$SCRIPT_DIR/ps4-bluetooth-gui.sh" /usr/local/bin/ps4-bluetooth-gui
fi
install_if_src "$SCRIPT_DIR/ps4-bluetooth-tray-menu.py" /usr/local/bin/ps4-bluetooth-tray-menu.py
install_if_src "$SCRIPT_DIR/ps4-bluetooth-tray-jwm-menu" /usr/local/bin/ps4-bluetooth-tray-jwm-menu
install_if_src "$SCRIPT_DIR/ps4-bt-device.sh" /usr/local/bin/ps4-bt-device.sh
install_if_src "$SCRIPT_DIR/ps4-bt-adapter.sh" /usr/local/bin/ps4-bt-adapter.sh
install_if_src "$SCRIPT_DIR/ps4-tray-shortcut.sh" /usr/local/bin/ps4-tray-shortcut.sh
install_if_src "$SCRIPT_DIR/ps4-blueman-backend.sh" /usr/local/sbin/ps4-blueman-backend.sh

# Sony pads reconnect only with ClassicBondedOnly=false — guard input.conf before every bluetoothd start
# (a rebuilt image lost it 2026-12-22: DualSense blinked and went off, "security block" on PSM 17).
# "+" = run outside the unit sandbox: bluetooth.service has ProtectSystem=full (/etc read-only).
install_if_src "$SCRIPT_DIR/ps4-bt-input-conf.sh" /usr/local/sbin/ps4-bt-input-conf.sh
mkdir -p /etc/systemd/system/bluetooth.service.d
printf '[Service]\nExecStartPre=-+/usr/local/sbin/ps4-bt-input-conf.sh\n' \
  >/etc/systemd/system/bluetooth.service.d/ps4-input-conf.conf
/usr/local/sbin/ps4-bt-input-conf.sh 2>/dev/null || true
if [[ -f "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" ]]; then
  install_if_src "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" /usr/local/sbin/ps4-playstation-bt-icons.sh
  bash "$SCRIPT_DIR/ps4-playstation-bt-icons.sh" "$U" || true
fi
# Ensure wrappers exist even if siblings missing (already deployed on console)
[[ -x /usr/local/bin/ps4-bluetooth-gui ]] || { echo "missing ps4-bluetooth-gui" >&2; exit 1; }
[[ -x /usr/local/sbin/ps4-blueman-backend.sh ]] || { echo "missing ps4-blueman-backend.sh" >&2; exit 1; }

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

# --- Boot/runtime resilience (2026-12-22): Wi-Fi FW hang in power-save resets the shared Marvell
# SDIO card and leaves Bluetooth dead. Prevent (power-save off) + event-driven self-heal (udev). ---
# Wi-Fi heal lives here too: Wi-Fi fn1 and Bluetooth fn2 share one card (one reset breaks both).
for n in bt wifi; do
  [[ -f "$SCRIPT_DIR/ps4-$n-heal.sh" ]] && install -m755 "$SCRIPT_DIR/ps4-$n-heal.sh" /usr/local/sbin/
  [[ -f "$SCRIPT_DIR/ps4-$n-heal.service" ]] && install -m644 "$SCRIPT_DIR/ps4-$n-heal.service" /etc/systemd/system/
  [[ -f "$SCRIPT_DIR/99-ps4-$n-heal.rules" ]] && install -m644 "$SCRIPT_DIR/99-ps4-$n-heal.rules" /etc/udev/rules.d/
done
# Controllers usable by the desktop user (no logind seat → uaccess never applies). 2026-12-22.
[[ -f "$SCRIPT_DIR/ps4-bt-autoreconnect.sh" ]] && install -m755 "$SCRIPT_DIR/ps4-bt-autoreconnect.sh" /usr/local/sbin/
[[ -f "$SCRIPT_DIR/ps4-bt-autoreconnect.service" ]] && install -m644 "$SCRIPT_DIR/ps4-bt-autoreconnect.service" /etc/systemd/system/
[[ -f "$SCRIPT_DIR/ps4-bt-trust.service" ]] && install -m644 "$SCRIPT_DIR/ps4-bt-trust.service" /etc/systemd/system/
# Link-up rule → trust-only (never page pads: collides with their own reconnect, 2026-12-23)
[[ -f "$SCRIPT_DIR/99-ps4-bt-heal.rules" ]] && install -m644 "$SCRIPT_DIR/99-ps4-bt-heal.rules" /etc/udev/rules.d/
rm -f /etc/systemd/system/multi-user.target.wants/ps4-bt-autoreconnect.service
[[ -f "$SCRIPT_DIR/71-ps4-playstation-hidraw.rules" ]] && install -m644 "$SCRIPT_DIR/71-ps4-playstation-hidraw.rules" /etc/udev/rules.d/
# D-Bus-activated GUI (blueman-manager from the stock tray icon) runs under systemd --user,
# which had no DISPLAY → "cannot open display", Bluetooth Devices never opened (2026-12-22).
# environment.d is read when the user manager starts; XAUTHORITY deliberately left out
# (an empty ~/.Xauthority after reboot breaks Gtk — see PS4-AGENT-NEVER-BREAK).
install -d -o "$U" -g "$U" "/home/$U/.config/environment.d"
printf '%s\n' '# PS4: X is always :0; D-Bus-activated GUIs (blueman-manager) need it.' 'DISPLAY=:0' \
	>"/home/$U/.config/environment.d/50-ps4-display.conf"
chown "$U:$U" "/home/$U/.config/environment.d/50-ps4-display.conf"
# DualSense touchpad -> mouse (kernel 5.4 has no hid-playstation): left half click = LMB, right = RMB.
if [[ -f "$SCRIPT_DIR/ps4-dualsense-touchpad.py" ]]; then
	install -m755 "$SCRIPT_DIR/ps4-dualsense-touchpad.py" /usr/local/sbin/
	install -m644 "$SCRIPT_DIR/ps4-dualsense-touchpad@.service" /etc/systemd/system/
	install -m644 "$SCRIPT_DIR/72-ps4-dualsense.rules" /etc/udev/rules.d/
fi
# Pad desktop buttons (2026-12-22): D-pad = arrows, L3/R3 = left/right click, DualSense mic button =
# PS5-style mute + LED. Shared module next to its users; DS4 via evdev service (udev, 72 rules).
# sticks: left = cursor, right = focused window (python-xlib); game-focus check (xdotool)
pacman -Q python-xlib xdotool >/dev/null 2>&1 || pacman -S --noconfirm --needed python-xlib xdotool || true
# Games read a filtered uhid DualSense (no mic audio reports); real node is root:ps4pad (72 rules).
getent group ps4pad >/dev/null || groupadd -r ps4pad
for f in ps4_pad_input.py ps4_uhid_proxy.py ps4-pad-desktop-keys.py; do
	[[ -f "$SCRIPT_DIR/$f" ]] && install -m755 "$SCRIPT_DIR/$f" /usr/local/sbin/
done
[[ -f "$SCRIPT_DIR/ps4-pad-desktop-keys@.service" ]] && install -m644 "$SCRIPT_DIR/ps4-pad-desktop-keys@.service" /etc/systemd/system/
# Tray: one icon + battery % per connected BT device (started by ps4-tray-order-lock.sh).
[[ -f "$SCRIPT_DIR/ps4-bt-battery-tray.py" ]] && install -m755 "$SCRIPT_DIR/ps4-bt-battery-tray.py" /usr/local/sbin/
# Tray: DualSense mic on / muted / not connected (started by ps4-tray-order-lock.sh). 2026-12-22.
[[ -f "$SCRIPT_DIR/ps4-mic-tray.py" ]] && install -m755 "$SCRIPT_DIR/ps4-mic-tray.py" /usr/local/sbin/
# DualSense speaker + mic over Bluetooth → PulseAudio (needs libopus). docs/PS4-DUALSENSE-AUDIO.md
if [[ -f "$SCRIPT_DIR/ps4-dualsense-audio.py" ]]; then
	pacman -Q opus >/dev/null 2>&1 || pacman -S --noconfirm --needed opus || true
	install -m755 "$SCRIPT_DIR/ps4-dualsense-audio.py" /usr/local/sbin/
	sed "s/^User=psxita$/User=$U/; s#/run/user/1000#/run/user/$(id -u "$U")#" \
		"$SCRIPT_DIR/ps4-dualsense-audio@.service" >/etc/systemd/system/ps4-dualsense-audio@.service
	systemctl daemon-reload
	udevadm control --reload-rules
	# start for a pad that is already connected
	for h in /sys/class/hidraw/hidraw*; do
		grep -qiE '^HID_ID=0005:0000054C:0000(0CE6|0DF2|05C4|09CC)' "$h/device/uevent" 2>/dev/null &&
			systemctl start "ps4-dualsense-audio@${h##*/}.service" || true
	done
fi
# Pads must be Trusted or BlueZ refuses their reconnect ("Refusing connection … unknown device").
bluetoothctl devices 2>/dev/null | grep -iE "Wireless Controller|DualSense|DualShock" | awk '{print $2}' |
  while read -r mac; do timeout 10 bluetoothctl trust "$mac" >/dev/null 2>&1 || true; done
if [[ -d /etc/NetworkManager/conf.d && -f "$SCRIPT_DIR/ps4-wifi-powersave-off.conf" ]]; then
  install -m644 "$SCRIPT_DIR/ps4-wifi-powersave-off.conf" /etc/NetworkManager/conf.d/  # next NM start
fi
# Inactive Wi-Fi profiles only (never modify an active profile — ps4-never-freeze-linux.mdc).
if command -v nmcli >/dev/null; then
  active=$(nmcli -t -f NAME con show --active 2>/dev/null)
  nmcli -t -f NAME,TYPE con show 2>/dev/null | awk -F: '$2=="802-11-wireless"{print $1}' |
    while IFS= read -r c; do
      grep -qxF "$c" <<<"$active" || nmcli con modify "$c" 802-11-wireless.powersave 2 2>/dev/null || true
    done
fi
systemctl daemon-reload 2>/dev/null || true
udevadm control --reload 2>/dev/null || true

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
  # Stock StartupCommand uses XML &amp; — match both encodings
  sed -i '/blueman-applet/d' "$jwm" 2>/dev/null || true
  if ! grep -q 'ps4-blueman-backend.sh' "$jwm" 2>/dev/null; then
    if grep -q 'nm-applet &amp;' "$jwm" 2>/dev/null; then
      sed -i '/nm-applet &amp;/a\       /usr/local/sbin/ps4-blueman-backend.sh \&amp;' "$jwm" 2>/dev/null || true
    else
      sed -i '/nm-applet \&/a\       /usr/local/sbin/ps4-blueman-backend.sh \&' "$jwm" 2>/dev/null || true
    fi
  fi
  if ! grep -q 'bluetoothctl power on' "$jwm" 2>/dev/null; then
    if grep -q 'nm-applet &amp;' "$jwm" 2>/dev/null; then
      sed -i '/nm-applet &amp;/a\       ( sleep 2; bluetoothctl power on; bluetoothctl pairable on ) \&amp;' "$jwm" 2>/dev/null || true
    else
      sed -i '/nm-applet \&/a\       ( sleep 2; bluetoothctl power on; bluetoothctl pairable on ) \&' "$jwm" 2>/dev/null || true
    fi
  fi
  if ! grep -q 'ps4-bluetooth-gui' "$jwm" 2>/dev/null; then
    sed -i '/<Program icon="leafpad.svg" label="Text Editor">leafpad<\/Program>/a\        <Program icon="blueman.svg" label="Bluetooth devices">/usr/local/bin/ps4-bluetooth-gui</Program>' "$jwm" 2>/dev/null || \
    sed -i '/<\/RootMenu>/i\        <Program label="Bluetooth devices">/usr/local/bin/ps4-bluetooth-gui</Program>' "$jwm" 2>/dev/null || true
  fi
  # Clock may be bare or wrap <Button> — insert TrayButton before either form
  if ! grep -q 'ps4-bluetooth-gui</TrayButton>' "$jwm" 2>/dev/null; then
    if grep -q '<Clock format="%H:%M">' "$jwm" 2>/dev/null; then
      sed -i 's|<Clock format="%H:%M">|        <TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices">exec:/usr/local/bin/ps4-bluetooth-gui</TrayButton>\n        <Clock format="%H:%M">|' "$jwm" 2>/dev/null || true
    fi
  else
    sed -i 's|TrayButton icon="blueman.svg" popup="Bluetooth devices"|TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices"|' "$jwm" 2>/dev/null || true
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

UID_U="$(id -u "$U")"
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 HOME="$HOME_DIR" \
    XDG_RUNTIME_DIR=/run/user/"$UID_U" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$UID_U"/bus \
    /usr/local/sbin/ps4-blueman-backend.sh 2>/dev/null || true
  runuser -u "$U" -- env DISPLAY=:0 HOME="$HOME_DIR" \
    XDG_RUNTIME_DIR=/run/user/"$UID_U" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$UID_U"/bus \
    jwm -restart 2>/dev/null || true
fi

echo
echo "OK — click white BT by clock (or menu → Bluetooth devices)"
echo "Backend: blueman-applet without blueman-tray Dock icon"
echo "Docs: docs/PS4-BLUETOOTH-TRAY.md"
echo "Daemon: systemctl status bluetooth"

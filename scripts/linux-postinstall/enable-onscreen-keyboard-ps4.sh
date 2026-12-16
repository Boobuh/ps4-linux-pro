#!/usr/bin/env bash
# Install Onboard OSK + JWM tray toggle for psxitarch (PS4 / TV).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
U="${SUDO_USER:-psxita}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
HOME_DIR="${HOME_DIR:-/home/$U}"

pacman -Sy --noconfirm --needed onboard at-spi2-core >/dev/null

install -m755 /dev/stdin /usr/local/bin/ps4-onscreen-keyboard <<'WRAP'
#!/bin/bash
export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" && -f "$HOME/.Xauthority" ]]; then
  export XAUTHORITY="$HOME/.Xauthority"
fi
LOG="${XDG_RUNTIME_DIR:-/tmp}/ps4-onscreen-keyboard.log"
{
  echo "$(date -Is) toggle uid=$(id -u)"
  if pgrep -u "$(id -u)" -x onboard >/dev/null 2>&1; then
    if dbus-send --session --type=method_call \
      --dest=org.onboard.Onboard \
      /org/onboard/Onboard/Keyboard \
      org.onboard.Onboard.Keyboard.ToggleVisible 2>/dev/null; then
      echo "dbus ToggleVisible ok"
    else
      pkill -u "$(id -u)" -x onboard || true
      sleep 0.2
      nohup onboard >>"$LOG" 2>&1 &
    fi
  else
    nohup onboard >>"$LOG" 2>&1 &
  fi
} >>"$LOG" 2>&1
WRAP

mkdir -p /usr/local/share/applications /usr/local/share/icons
cat > /usr/local/share/applications/ps4-onscreen-keyboard.desktop <<'DESK'
[Desktop Entry]
Type=Application
Name=On-screen keyboard
Exec=/usr/local/bin/ps4-onscreen-keyboard
Icon=onboard
Terminal=false
Categories=Utility;Accessibility;
DESK

if [[ -f /usr/share/icons/hicolor/32x32/apps/onboard.png ]]; then
  cp -f /usr/share/icons/hicolor/32x32/apps/onboard.png /usr/local/share/icons/onboard-tray.png
fi
if [[ -f /usr/share/icons/hicolor/scalable/apps/onboard.svg ]]; then
  cp -f /usr/share/icons/hicolor/scalable/apps/onboard.svg /usr/local/share/icons/onboard-tray.svg
fi

for jwm in "$HOME_DIR"/.jwmrc "$HOME_DIR"/.jwmrc-*; do
  [[ -f "$jwm" ]] || continue
  if ! grep -q 'ps4-onscreen-keyboard' "$jwm" 2>/dev/null; then
    if grep -q 'label="Keyboard Layout"' "$jwm"; then
      sed -i '/label="Keyboard Layout"/a\        <Program icon="onboard.svg" label="On-screen keyboard">/usr/local/bin/ps4-onscreen-keyboard</Program>' "$jwm"
    else
      sed -i '/<\/RootMenu>/i\        <Program label="On-screen keyboard">/usr/local/bin/ps4-onscreen-keyboard</Program>' "$jwm" || true
    fi
  fi
  if ! grep -q 'ps4-onscreen-keyboard</TrayButton>' "$jwm" 2>/dev/null; then
    if grep -q 'ps4-bluetooth-gui</TrayButton>' "$jwm"; then
      sed -i 's|<TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices">exec:/usr/local/bin/ps4-bluetooth-gui</TrayButton>|        <TrayButton icon="onboard-tray.png" popup="On-screen keyboard">exec:/usr/local/bin/ps4-onscreen-keyboard</TrayButton>\n        <TrayButton icon="bluetooth-tray-white.svg" popup="Bluetooth devices">exec:/usr/local/bin/ps4-bluetooth-gui</TrayButton>|' "$jwm"
    else
      sed -i 's|<Clock format="%H:%M">|        <TrayButton icon="onboard-tray.png" popup="On-screen keyboard">exec:/usr/local/bin/ps4-onscreen-keyboard</TrayButton>\n        <Clock format="%H:%M">|' "$jwm"
    fi
  fi
done
chown -h "$U:$U" "$HOME_DIR"/.jwmrc 2>/dev/null || true
chown "$U:$U" "$HOME_DIR"/.jwmrc-* 2>/dev/null || true

if [[ -n "${DISPLAY:-}" ]] || [[ -S /tmp/.X11-unix/X0 ]]; then
  sudo -u "$U" env DISPLAY=:0 XAUTHORITY="$HOME_DIR/.Xauthority" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    bash -c '
      gsettings set org.onboard.window force-to-top true || true
      gsettings set org.onboard.window docking-enabled true || true
      gsettings set org.onboard.window.window-state-sticky true || true
      gsettings set org.onboard.window.landscape width 1400 || true
      gsettings set org.onboard.window.landscape height 450 || true
      jwm -reload 2>/dev/null || true
    ' || true
fi

echo "On-screen keyboard ready: tray button or /usr/local/bin/ps4-onscreen-keyboard"

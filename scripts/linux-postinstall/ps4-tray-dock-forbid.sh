#!/usr/bin/env bash
# NEVER-AGAIN: JWM tray icons are ONLY ps4-tray.conf TrayButtons (+ language StatusIcon).
# Foreign Dock StatusIcons (blueman-tray, nm-applet, pasystray, lan/wifi/lightshot applets)
# must never appear — even briefly at boot.
#
# Root. Idempotent. Safe to run from desktop-pre / enable / order-lock once.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
HDD=/ps4hdd/system/boot
SHARE=/usr/local/share/ps4
MARKER_FILE="$SHARE/PS4-TRAY-SHORTCUTS-ONLY"
MARKER_TXT="PS4-NO-DOCK-TRAY"
U=psxita
uid=$(id -u "$U" 2>/dev/null || echo 1000)

install -d -m755 "$SHARE" /usr/local/bin /usr/local/sbin /usr/lib/ps4 "$HDD"

# Flag file applets/wrappers honor
printf '%s\n' \
  "# Tray = JWM TrayButton shortcuts from ps4-tray.conf only." \
  "# Allowed Dock StatusIcon: ps4-kb-tray (language) only." \
  "# See docs/PS4-TRAY.md / docs/PS4-BLUETOOTH-TRAY.md" \
  >"$MARKER_FILE"
chmod 644 "$MARKER_FILE"
cp -f "$MARKER_FILE" "$HDD/PS4-TRAY-SHORTCUTS-ONLY" 2>/dev/null || true

install_noop() {
  local dest=$1
  local name=$2
  cat >"$dest" <<EOF
#!/bin/sh
# $MARKER_TXT — $name must not create a JWM Dock StatusIcon.
# Tray slot is a TrayButton (ps4-tray.conf / ps4-tray-shortcut.sh).
# Flag: $MARKER_FILE
exit 0
EOF
  chmod 755 "$dest"
}

# --- Wrappers that used to start Dock applets → hard noop ---
for w in \
  /usr/local/bin/ps4-nm-applet \
  /usr/local/bin/ps4-pasystray \
  /usr/local/bin/ps4-lan-tray \
  /usr/local/bin/ps4-wifi-tray \
  /usr/local/bin/ps4-lightshot-tray \
  /usr/local/bin/ps4-blueman-tray
do
  install_noop "$w" "$(basename "$w")"
  cp -f "$w" "$HDD/$(basename "$w")" 2>/dev/null || true
done

# Legacy .py names some jwmrc/StartupCommand still call
for w in \
  /usr/local/bin/ps4-lan-tray-applet.py \
  /usr/local/bin/ps4-wifi-tray-applet.py \
  /usr/local/bin/ps4-lightshot-tray-applet.py
do
  install_noop "$w" "$(basename "$w")"
done

# --- blueman-tray absolute BIN_DIR divert (StatusIcon unloadable) ---
if [[ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]]; then
  /usr/local/sbin/ps4-blueman-divert-tray.sh >/dev/null 2>&1 || true
elif [[ -f "$SCRIPT_DIR/ps4-blueman-divert-tray.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-blueman-divert-tray.sh" >/dev/null 2>&1 || true
elif [[ -f "$HDD/ps4-blueman-tray-noop.sh" ]]; then
  if [[ -f /usr/bin/blueman-tray ]] && ! grep -q "$MARKER_TXT" /usr/bin/blueman-tray 2>/dev/null; then
    cp -a /usr/bin/blueman-tray /usr/lib/ps4/blueman-tray.real 2>/dev/null || true
  fi
  install -m755 "$HDD/ps4-blueman-tray-noop.sh" /usr/bin/blueman-tray
  install -m755 "$HDD/ps4-blueman-tray-noop.sh" /usr/local/bin/blueman-tray
fi

# --- Hide stock xdg autostart (do not Exec real applets) ---
hide_desktop() {
  local path=$1
  local name=$2
  install -d "$(dirname "$path")"
  cat >"$path" <<EOF
[Desktop Entry]
Name=$name
Comment=Disabled — PS4 tray uses TrayButton shortcuts only ($MARKER_TXT)
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
}

hide_desktop /etc/xdg/autostart/nm-applet.desktop "NetworkManager Applet"
hide_desktop /etc/xdg/autostart/pasystray.desktop "PulseAudio System Tray"
hide_desktop /etc/xdg/autostart/blueman.desktop "Blueman Applet"
install -d -m755 -o "$U" -g "$U" /home/"$U"/.config/autostart 2>/dev/null || install -d /home/"$U"/.config/autostart
hide_desktop /home/"$U"/.config/autostart/nm-applet.desktop "NetworkManager Applet"
hide_desktop /home/"$U"/.config/autostart/pasystray.desktop "pasystray"
hide_desktop /home/"$U"/.config/autostart/blueman.desktop "Blueman"
chown -R "$U:$U" /home/"$U"/.config/autostart 2>/dev/null || true

# --- Strip bare applet lines from all jwmrc profiles (keep kb-tray + order-lock + blueman-backend) ---
for j in /home/"$U"/.jwmrc /home/"$U"/.jwmrc-*; do
  [[ -f "$j" ]] || continue
  # Remove StartupCommand lines that start Dock polluters (not language / backend / lock)
  sed -i -E \
    -e '/[[:space:]](\/usr\/bin\/)?(nm-applet|pasystray|blueman-tray)([[:space:]]|&|$)/d' \
    -e '/ps4-nm-applet/d' \
    -e '/ps4-pasystray/d' \
    -e '/ps4-lan-tray/d' \
    -e '/ps4-wifi-tray/d' \
    -e '/ps4-lightshot-tray/d' \
    -e '/ps4-blueman-tray/d' \
    "$j" 2>/dev/null || true
done
chown -h "$U:$U" /home/"$U"/.jwmrc /home/"$U"/.jwmrc-* 2>/dev/null || true

# --- Live reap (never kill blueman-applet / ps4-kb-tray / NetworkManager) ---
for match in pasystray nm-applet blueman-tray; do
  pkill -u "$uid" -x "$match" 2>/dev/null || true
done
pkill -u "$uid" -f 'ps4-lan-tray-applet\.py' 2>/dev/null || true
pkill -u "$uid" -f 'ps4-wifi-tray-applet\.py' 2>/dev/null || true
pkill -u "$uid" -f 'ps4-lightshot-tray-applet\.py' 2>/dev/null || true
pkill -u "$uid" -f '/usr/bin/blueman-tray' 2>/dev/null || true

# Mirror scripts for next boot
cp -f "$0" "$HDD/ps4-tray-dock-forbid.sh" 2>/dev/null || true
chmod 755 "$HDD/ps4-tray-dock-forbid.sh" 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/ps4-tray-dock-forbid.sh 2>/dev/null || true

echo "OK: dock applets forbidden (shortcuts-only tray; language StatusIcon allowed)"

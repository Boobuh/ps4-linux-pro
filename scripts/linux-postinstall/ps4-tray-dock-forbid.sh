#!/usr/bin/env bash
# 2026-12-22 (user): stock tray applets are BACK — nm-applet (Wi-Fi/LAN), blueman tray
# (Bluetooth), pasystray (sound) dock into JWM <Dock/> next to the language StatusIcon.
# This file keeps its old name because boot (ps4-desktop-pre.sh) and order-lock call it;
# it now UNDOES the old "shortcuts-only / forbid Dock applets" policy. Root. Idempotent.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

HDD=/ps4hdd/system/boot
SHARE=/usr/local/share/ps4
MARKER_TXT="PS4-NO-DOCK-TRAY"
U=psxita

rm -f "$SHARE/PS4-TRAY-SHORTCUTS-ONLY" "$HDD/PS4-TRAY-SHORTCUTS-ONLY" 2>/dev/null || true

# Real blueman-tray back (applet launches it when the adapter is up)
if [[ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]]; then
  /usr/local/sbin/ps4-blueman-divert-tray.sh >/dev/null 2>&1 || true
fi

# Drop our "Hidden=true" user autostart overrides (JWM ignores xdg autostart anyway)
for f in /home/"$U"/.config/autostart/{nm-applet,pasystray,blueman}.desktop; do
  [[ -f "$f" ]] && grep -q "$MARKER_TXT" "$f" && rm -f "$f"
done

# Mirror for next boot
cp -f "$0" "$HDD/ps4-tray-dock-forbid.sh" 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/ps4-tray-dock-forbid.sh 2>/dev/null || true
echo "OK: stock Dock applets allowed (nm-applet, blueman-tray, pasystray + language)"

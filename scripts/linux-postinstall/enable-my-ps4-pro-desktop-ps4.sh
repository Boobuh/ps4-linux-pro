#!/usr/bin/env bash
# Desktop shortcut "My PS4 Pro" — like Windows "This PC" / macOS Finder.
# Opens PCManFM (file explorer) on Computer / home.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
DESK="$H/Desktop"
ICON_NAME=my-ps4-pro.png

echo "=== enable-my-ps4-pro-desktop $(date -Is 2>/dev/null || date) ==="

install -d "$DESK" \
  "$H/.local/share/icons/hicolor/256x256/apps" \
  /usr/local/share/icons \
  "$HDD" /usr/local/sbin

# Icon — prefer shipped asset
ICON_SRC=
for c in \
  "${SCRIPT_DIR}/assets/desktop/${ICON_NAME}" \
  "$HDD/${ICON_NAME}" \
  /usr/local/share/icons/"${ICON_NAME}"; do
  [[ -f "$c" ]] && ICON_SRC=$c && break
done
if [[ -z "$ICON_SRC" ]]; then
  echo "WARN: ${ICON_NAME} missing — using computer icon name" >&2
  ICON_PATH=computer
else
  install -m644 "$ICON_SRC" /usr/local/share/icons/"${ICON_NAME}"
  install -m644 "$ICON_SRC" "$H/.local/share/icons/hicolor/256x256/apps/${ICON_NAME}"
  cp -f /usr/local/share/icons/"${ICON_NAME}" "$HDD/" 2>/dev/null || true
  ICON_PATH="/usr/local/share/icons/${ICON_NAME}"
fi

# Wrapper: Computer places (This PC). Never kills pcmanfm --desktop.
cat >/usr/local/bin/ps4-my-ps4-pro <<'WRAP'
#!/bin/bash
export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
pcmanfm -n computer:/// &
exit 0
WRAP
chmod 755 /usr/local/bin/ps4-my-ps4-pro

cat >"$DESK/My PS4 Pro.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=My PS4 Pro
GenericName=Computer
Comment=Browse this PS4 Pro — files, drives, and places
Exec=/usr/local/bin/ps4-my-ps4-pro
Icon=${ICON_PATH}
Terminal=false
Categories=System;Utility;Core;FileManager;
StartupNotify=true
Keywords=computer;files;explorer;finder;home;ps4;
EOF

chmod a+x "$DESK/My PS4 Pro.desktop"
chown "$U:$U" "$DESK/My PS4 Pro.desktop" \
  "$H/.local/share/icons/hicolor/256x256/apps/${ICON_NAME}" 2>/dev/null || true

# Trust for pcmanfm desktop (else shows as untrusted launcher)
if [[ -S /run/user/$(id -u "$U")/bus ]]; then
  runuser -u "$U" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    gio set -t string "$DESK/My PS4 Pro.desktop" metadata::trusted true \
    >/dev/null 2>&1 || true
fi

# Menu entry too (Applications / system)
install -d /usr/local/share/applications "$H/.local/share/applications"
cp -f "$DESK/My PS4 Pro.desktop" /usr/local/share/applications/ps4-my-ps4-pro.desktop
cp -f "$DESK/My PS4 Pro.desktop" "$H/.local/share/applications/ps4-my-ps4-pro.desktop"
chown "$U:$U" "$H/.local/share/applications/ps4-my-ps4-pro.desktop" 2>/dev/null || true

install -m755 "$0" /usr/local/sbin/enable-my-ps4-pro-desktop-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/enable-my-ps4-pro-desktop-ps4.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/bin/ps4-my-ps4-pro "$HDD/" 2>/dev/null || true

echo "OK — Desktop shortcut: $DESK/My PS4 Pro.desktop"
exit 0

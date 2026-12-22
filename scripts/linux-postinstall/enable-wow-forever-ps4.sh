#!/usr/bin/env bash
# Install Forever potato config + RADV launcher + desktop shortcut (not BN soft-GL).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
DESK="$H/Desktop"

echo "=== enable-wow-forever-ps4 $(date -Is 2>/dev/null || date) ==="

install -d /usr/local/sbin "$H/.local/bin" "$DESK" "$HDD" \
  "$H/.local/share/applications" /usr/local/share/applications

for f in wow-forever-potato-config.sh wow-forever-launch-ps4.sh wow-forever-fixup.sh wow-forever-bnet-autoclose.sh \
  ps4-mesa-sidecar-install.sh build-mesa-ps4-sidecar.sh patch-mesa-ps4-sidecar.py; do
  src=
  for c in "$SCRIPT_DIR/$f" "$HDD/$f" /usr/local/sbin/"$f"; do
    [[ -f "$c" ]] && src=$c && break
  done
  [[ -n "$src" ]] || { echo "WARN: missing $f" >&2; continue; }
  if [[ "$(realpath "$src" 2>/dev/null || echo "$src")" != "$(realpath /usr/local/sbin/$f 2>/dev/null || echo /usr/local/sbin/$f)" ]]; then
    install -m755 "$src" /usr/local/sbin/"$f"
  fi
  cp -f /usr/local/sbin/"$f" "$HDD/" 2>/dev/null || true
done

# Wrapper on PATH for user
# Desktop icons discard stdout/stderr — always keep a launch log (2026-12-20: silent no-launch).
cat >"$H/.local/bin/wow-forever" <<'EOF'
#!/bin/bash
LOG=/tmp/wow-launch.log
{ echo "=== $(date '+%F %T') wow-forever $* ==="; } >>"$LOG" 2>/dev/null
exec /usr/local/sbin/wow-forever-launch-ps4.sh "$@" >>"$LOG" 2>&1
EOF
chmod 755 "$H/.local/bin/wow-forever"
chown "$U:$U" "$H/.local/bin/wow-forever"

# Sidecar extract only (no Mesa compile, no Xorg env).
if [[ -x /usr/local/sbin/ps4-mesa-sidecar-install.sh ]]; then
  /usr/local/sbin/ps4-mesa-sidecar-install.sh || true
elif [[ -x "$HDD/ps4-mesa-sidecar-install.sh" ]]; then
  bash "$HDD/ps4-mesa-sidecar-install.sh" || true
fi

# Potato Config
/usr/local/sbin/wow-forever-potato-config.sh "$U"

# Event-driven re-apply after Battle.net/WoW/Wine updates: system .path unit (PID 1 inotify, no
# polling). Not systemd --user: that manager does not answer on psxitarch (standalone dbus-daemon).
for u in wow-forever-fixup.path wow-forever-fixup.service \
  wow-forever-bnet-autoclose.path wow-forever-bnet-autoclose.service; do
  src=
  for c in "$SCRIPT_DIR/$u" "$HDD/$u"; do
    [[ -f "$c" ]] && src=$c && break
  done
  [[ -n "$src" ]] || { echo "WARN: missing $u" >&2; continue; }
  sed -e "s|@HOME@|$H|g" -e "s|@USER@|$U|g" "$src" >/etc/systemd/system/"$u"
  chmod 644 /etc/systemd/system/"$u"
  cp -f "$src" "$HDD/" 2>/dev/null || true
done
systemctl daemon-reload
systemctl enable --now wow-forever-fixup.path wow-forever-bnet-autoclose.path ||
  echo "WARN: could not enable the wow-forever .path units" >&2

# Input must survive GPU hangs (Wow/DXVK → amdgpu timeout)
if [[ -x "$SCRIPT_DIR/enable-x-input-watchdog-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/enable-x-input-watchdog-ps4.sh" || true
elif [[ -x /usr/local/sbin/enable-x-input-watchdog-ps4.sh ]]; then
  bash /usr/local/sbin/enable-x-input-watchdog-ps4.sh || true
fi

# Desktop shortcut — Mac Forever WoW.app icon (wow.icns), not Battle.net
ICON_DST="$H/.local/share/icons/hicolor/512x512/apps/wow-forever.png"
install -d "$H/.local/share/icons/hicolor/256x256/apps" \
  "$H/.local/share/icons/hicolor/512x512/apps" \
  /usr/local/share/icons/hicolor/256x256/apps \
  /usr/local/share/icons/hicolor/512x512/apps
ICON_SRC=
for c in \
  "$SCRIPT_DIR/../../assets/desktop-icons/wow-forever.png" \
  /ps4hdd/system/boot/icons/wow-forever.png \
  /usr/local/share/icons/hicolor/512x512/apps/wow-forever.png \
  "$ICON_DST"; do
  [[ -f "$c" ]] && ICON_SRC=$c && break
done
if [[ -n "$ICON_SRC" ]]; then
  install -m644 "$ICON_SRC" "$ICON_DST"
  install -m644 "$ICON_SRC" /usr/local/share/icons/hicolor/512x512/apps/wow-forever.png 2>/dev/null || true
  # 256 variant if present beside source
  src256=$(dirname "$ICON_SRC")/wow-forever-256.png
  [[ -f "$src256" ]] || src256=$ICON_SRC
  install -m644 "$src256" "$H/.local/share/icons/hicolor/256x256/apps/wow-forever.png"
  install -m644 "$src256" /usr/local/share/icons/hicolor/256x256/apps/wow-forever.png 2>/dev/null || true
  cp -f "$ICON_SRC" /ps4hdd/system/boot/icons/wow-forever.png 2>/dev/null || true
fi
ICON=$ICON_DST
[[ -f "$ICON" ]] || ICON=applications-games

cat >"$DESK/WoW Forever.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=WoW Forever
Comment=World of Warcraft: Forever (RADV/DXVK — not Battle.net soft-GL)
Exec=$H/.local/bin/wow-forever
Icon=$ICON
Terminal=false
Categories=Game;
StartupNotify=true
EOF
chmod a+x "$DESK/WoW Forever.desktop"
chown "$U:$U" "$DESK/WoW Forever.desktop"
cp -f "$DESK/WoW Forever.desktop" "$H/.local/share/applications/wow-forever.desktop"
cp -f "$DESK/WoW Forever.desktop" /usr/local/share/applications/wow-forever.desktop
chown "$U:$U" "$H/.local/share/applications/wow-forever.desktop" 2>/dev/null || true
if [[ -S /run/user/$(id -u "$U")/bus ]]; then
  runuser -u "$U" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$U")/bus" \
    gio set -t string "$DESK/WoW Forever.desktop" metadata::trusted true >/dev/null 2>&1 || true
fi

install -m755 "$0" /usr/local/sbin/enable-wow-forever-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/enable-wow-forever-ps4.sh "$HDD/" 2>/dev/null || true

echo "OK — launch: wow-forever   or Desktop → WoW Forever"
echo "NOTE: log in via the WoW Forever icon (starts Battle.net with the GPU env) → press Play."
exit 0

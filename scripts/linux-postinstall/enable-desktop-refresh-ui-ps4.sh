#!/usr/bin/env bash
# Enable "Refresh UI" on desktop empty-space right-click (Windows Refresh).
# DES-EMA action inside pcmanfm RMB — NEVER show_wm_menu=1.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
SRC="${SCRIPT_DIR}/ps4-desktop-refresh-ui.sh"
DEST=/usr/local/sbin/ps4-desktop-refresh-ui.sh
HDD=/ps4hdd/system/boot
ACTIONS_SRC="${SCRIPT_DIR}/assets/file-manager-actions"
[[ -d "$ACTIONS_SRC" ]] || ACTIONS_SRC=/usr/local/share/ps4-linux-pro/file-manager-actions

echo "=== enable-desktop-refresh-ui $(date -Is 2>/dev/null || date) ==="

if [[ -f "$SRC" ]]; then
  install -m 0755 "$SRC" "$DEST"
elif [[ -f "$DEST" ]]; then
  chmod 755 "$DEST"
else
  echo "missing $SRC and $DEST" >&2
  exit 1
fi
install -m 0755 "$0" /usr/local/sbin/enable-desktop-refresh-ui-ps4.sh 2>/dev/null || true
mkdir -p "$HDD" 2>/dev/null || true
cp -f "$DEST" "$HDD/ps4-desktop-refresh-ui.sh" 2>/dev/null || true
cp -f /usr/local/sbin/enable-desktop-refresh-ui-ps4.sh "$HDD/" 2>/dev/null || true

install_action() {
  local dest=$1
  [[ -f "$ACTIONS_SRC/ps4-refresh-ui.desktop" ]] || {
    echo "WARN: no ps4-refresh-ui.desktop at $ACTIONS_SRC" >&2
    return 1
  }
  mkdir -p "$dest"
  install -m 0644 "$ACTIONS_SRC/ps4-refresh-ui.desktop" "$dest/ps4-refresh-ui.desktop"
  # pcmanfm DES-EMA often launches without XAUTHORITY — breaks Xlib mapped checks.
  if ! grep -q 'XAUTHORITY=' "$dest/ps4-refresh-ui.desktop"; then
    sed -i 's|^Exec=.*|Exec=env DISPLAY=:0 XAUTHORITY='"$H"'/.Xauthority /usr/local/sbin/ps4-desktop-refresh-ui.sh|' \
      "$dest/ps4-refresh-ui.desktop"
  fi
  local desk_pat="$H/Desktop*"
  if grep -q '^Folders=' "$dest/ps4-refresh-ui.desktop"; then
    sed -i "s|^Folders=.*|Folders=$desk_pat;|" "$dest/ps4-refresh-ui.desktop"
  else
    sed -i "/^TargetLocation=/a Folders=$desk_pat;" "$dest/ps4-refresh-ui.desktop"
  fi
  mkdir -p /usr/local/share/ps4-linux-pro/file-manager-actions
  cp -f "$ACTIONS_SRC/ps4-refresh-ui.desktop" \
    /usr/local/share/ps4-linux-pro/file-manager-actions/ 2>/dev/null || true
  mkdir -p "$HDD/file-manager-actions" 2>/dev/null || true
  cp -f "$ACTIONS_SRC/ps4-refresh-ui.desktop" "$HDD/file-manager-actions/" 2>/dev/null || true
  echo "installed Refresh UI action → $dest"
}

install_action "$H/.local/share/file-manager/actions"
install_action /usr/local/share/file-manager/actions 2>/dev/null || true
chown -R "$U:$U" "$H/.local/share/file-manager" 2>/dev/null || true

# Keep pcmanfm owning desktop RMB (Create New / Paste).
for d in "$H/.config/pcmanfm/default" "$H/.config/pcmanfm/LXDE"; do
  mkdir -p "$d"
  for cfg in "$d/pcmanfm.conf" "$d/desktop-items-0.conf"; do
    [[ -f "$cfg" ]] || continue
    grep -q '^show_wm_menu=' "$cfg" 2>/dev/null \
      && sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$cfg" || true
  done
done

echo "OK — Refresh UI on desktop RMB (Windows-like view refresh)"
exit 0

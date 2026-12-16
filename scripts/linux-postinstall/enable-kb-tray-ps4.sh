#!/usr/bin/env bash
# Tray language switcher left of Dock: EN/UA text icons only (no keyboard glyph).
# Only English US + Ukrainian. Never touches wallpaper.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
SRC="${SCRIPT_DIR}/ps4-kb-layout.sh"
DEST=/usr/local/bin/ps4-kb-layout.sh
HDD=/ps4hdd/system/boot
ICONDIR="$H/.icons/jwm"

echo "=== enable-kb-tray $(date -Is 2>/dev/null || date) ==="

if [[ -f "$SRC" ]]; then
  SRC_R=$(readlink -f "$SRC" 2>/dev/null || echo "$SRC")
  DEST_R=$(readlink -f "$DEST" 2>/dev/null || echo "$DEST")
  if [[ "$SRC_R" != "$DEST_R" ]]; then
    install -m 0755 "$SRC" "$DEST"
  else
    chmod 755 "$DEST"
  fi
elif [[ -f "$DEST" ]]; then
  chmod 755 "$DEST"
else
  echo "missing $SRC" >&2
  exit 1
fi
install -m 0755 "$0" /usr/local/sbin/enable-kb-tray-ps4.sh 2>/dev/null || true
mkdir -p "$HDD" "$ICONDIR" 2>/dev/null || true
cp -f "$DEST" "$HDD/ps4-kb-layout.sh" 2>/dev/null || true
cp -f /usr/local/sbin/enable-kb-tray-ps4.sh "$HDD/" 2>/dev/null || true

# Ship EN/UA text icons — never preferences-desktop-keyboard.
# Must be 48×48 PNGs with bold white EN/UA filling the cell (same as Dock).
for lab in en ua; do
  for src in \
    "${SCRIPT_DIR}/assets/tray/ps4-kb-tray-${lab}.png" \
    /usr/local/share/icons/ps4-kb-tray-${lab}.png \
    "$HDD/ps4-kb-tray-${lab}.png"
  do
    [[ -f "$src" ]] || continue
    cp -f "$src" "$ICONDIR/ps4-kb-tray-${lab}.png"
    cp -f "$src" /usr/local/share/icons/ps4-kb-tray-${lab}.png
    cp -f "$src" "$HDD/ps4-kb-tray-${lab}.png" 2>/dev/null || true
    break
  done
done
rm -f "$ICONDIR/ps4-kb-tray.svg" /usr/local/share/icons/ps4-kb-tray.svg 2>/dev/null || true
if [[ -f "$ICONDIR/ps4-kb-tray-en.png" ]]; then
  cp -f "$ICONDIR/ps4-kb-tray-en.png" "$ICONDIR/ps4-kb-tray.png"
  cp -f "$ICONDIR/ps4-kb-tray-en.png" /usr/local/share/icons/ps4-kb-tray.png 2>/dev/null || true
fi
chown -R "$U:$U" "$H/.icons" 2>/dev/null || true

KB_TRAY='<!-- PS4-KB-BEGIN --><TrayButton icon="ps4-kb-tray.png" popup="Language">root:9</TrayButton><!-- PS4-KB-END -->'

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-kb-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true

  # Remove prior install (incl. old label="EN" / keyboard SVG menu)
  sed -i '/<!-- PS4-KB-BEGIN -->/,/<!-- PS4-KB-END -->/d' "$f" 2>/dev/null || true
  sed -i '/<!-- PS4-KB-MENU-BEGIN -->/,/<!-- PS4-KB-MENU-END -->/d' "$f" 2>/dev/null || true
  # Strip any leftover labeled EN button without markers
  sed -i '/TrayButton label="EN"/d' "$f" 2>/dev/null || true
  sed -i '/TrayButton label="UA"/d' "$f" 2>/dev/null || true

  # Icon-only EN/UA text — never label= (JWM pads labeled buttons) / never keyboard SVG
  if grep -q '<Dock' "$f"; then
    sed -i "/<Dock/i\\
\\
        ${KB_TRAY}
" "$f"
  elif grep -q 'ps4-bluetooth-gui' "$f"; then
    sed -i "/ps4-bluetooth-gui/i\\
        ${KB_TRAY}
" "$f"
  else
    sed -i "/<\\/Tray>/i\\
        ${KB_TRAY}
" "$f"
  fi

  # RootMenu 9 — language labels only (use EN/UA text icons, not keyboard glyph)
  if ! grep -q 'PS4-KB-MENU-BEGIN' "$f"; then
    sed -i '/<\/JWM>/i\
\
    <!-- PS4-KB-MENU-BEGIN -->\
    <RootMenu onroot="9" height="24">\
        <Program icon="ps4-kb-tray-en.png" label="English (US)">/usr/local/bin/ps4-kb-layout.sh us</Program>\
        <Program icon="ps4-kb-tray-ua.png" label="Ukrainian">/usr/local/bin/ps4-kb-layout.sh ua</Program>\
    </RootMenu>\
    <!-- PS4-KB-MENU-END -->
' "$f"
  fi

  # Startup: default US; keep Alt+Shift us,ua toggle in StartupCommand if present
  if grep -q 'setxkbmap' "$f"; then
    sed -i 's|setxkbmap[^<]*|setxkbmap -layout us,ua -option grp:alt_shift_toggle,grp_led:scroll \&amp;|' "$f" 2>/dev/null || true
  fi
  if ! grep -q 'ps4-kb-layout.sh apply-default' "$f"; then
    if grep -q 'setxkbmap' "$f"; then
      sed -i '/setxkbmap/a\       /usr/local/bin/ps4-kb-layout.sh apply-default \&amp;' "$f" 2>/dev/null || true
    elif grep -q '<StartupCommand>' "$f"; then
      sed -i '/<StartupCommand>/a\       /usr/local/bin/ps4-kb-layout.sh apply-default \&amp;' "$f"
    fi
  fi

  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwmrc "$j"
done

chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Live: apply US default + reload JWM
export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
/usr/local/bin/ps4-kb-layout.sh apply-default >/dev/null 2>&1 || true
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} jwm -restart \
    >/tmp/ps4-jwm-kb-restart.log 2>&1 || pkill -u "$U" -USR1 jwm 2>/dev/null || true
fi

echo "OK — tray language EN/UA text only (no keyboard icon); menu: English (US) / Ukrainian"
exit 0

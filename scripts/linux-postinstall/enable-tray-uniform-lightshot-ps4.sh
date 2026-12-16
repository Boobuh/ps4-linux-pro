#!/usr/bin/env bash
# Uniform JWM tray icon size + Lightshot tray button (left of Dock).
# Never touches wallpaper / pcmanfm.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
# 1080p TV: default JWM (no height) was ~taller than 32. Never shrink below 48.
TRAY_H="${PS4_TRAY_HEIGHT:-48}"

echo "=== enable-tray-uniform-lightshot $(date -Is 2>/dev/null || date) ==="

# Install Lightshot helper
SRC_LS="${SCRIPT_DIR}/ps4-tray-lightshot.sh"
if [[ -f "$SRC_LS" ]]; then
  install -m755 "$SRC_LS" /usr/local/bin/ps4-tray-lightshot.sh
elif [[ ! -x /usr/local/bin/ps4-tray-lightshot.sh ]]; then
  echo "missing ps4-tray-lightshot.sh" >&2
  exit 1
fi
mkdir -p "$HDD" /usr/local/share/icons /usr/local/sbin 2>/dev/null || true
cp -f /usr/local/bin/ps4-tray-lightshot.sh "$HDD/" 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/enable-tray-uniform-lightshot-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/enable-tray-uniform-lightshot-ps4.sh "$HDD/" 2>/dev/null || true

# Same-size tray icons: official white Lightshot feather PNG + Papirus KB (Tray height=48)
mkdir -p "$H/.icons/jwm" /usr/local/share/icons "$HDD"
FEATHER48=
for src in \
  "${SCRIPT_DIR}/assets/tray/lightshot-feather-white-48.png" \
  /usr/local/share/icons/lightshot-feather-white-48.png \
  "$HDD/lightshot-feather-white-48.png" \
  /ps4hdd/system/boot/lightshot-feather-white-48.png
do
  [[ -f "$src" ]] || continue
  FEATHER48=$src
  break
done
FEATHER_SRC=
for src in \
  "${SCRIPT_DIR}/assets/tray/lightshot-feather-official-white.png" \
  /usr/local/share/icons/lightshot-feather-official-white.png \
  "$HDD/lightshot-feather-official-white.png"
do
  [[ -f "$src" ]] || continue
  FEATHER_SRC=$src
  break
done
if [[ -n "$FEATHER48" ]]; then
  cp -f "$FEATHER48" /usr/local/share/icons/lightshot-feather-white-48.png
  cp -f "$FEATHER48" /usr/local/share/icons/ps4-lightshot.png
  cp -f "$FEATHER48" "$H/.icons/jwm/ps4-lightshot.png"
  cp -f "$FEATHER48" "$HDD/lightshot-feather-white-48.png" 2>/dev/null || true
fi
if [[ -n "$FEATHER_SRC" ]]; then
  cp -f "$FEATHER_SRC" /usr/local/share/icons/lightshot-feather-official-white.png
  cp -f "$FEATHER_SRC" "$HDD/lightshot-feather-official-white.png" 2>/dev/null || true
fi
# Raster 48×48 PNGs — fill the tray cell (same as Dock ~46–48); no label padding
if command -v convert >/dev/null 2>&1; then
  mk48() {
    local src=$1 dest=$2
    [[ -f "$src" ]] || return 0
    # Near-full cell: 46px glyph in 48px canvas (matches Dock 46x46)
    convert -background none "$src" -trim +repage -resize 46x46 \
      -gravity center -background none -extent 48x48 "$dest" 2>/dev/null || true
  }
  # Prefer shipped official white 48 PNG; else rebuild from full white source
  if [[ -n "$FEATHER48" ]]; then
    cp -f "$FEATHER48" "$H/.icons/jwm/ps4-lightshot.png"
  elif [[ -n "$FEATHER_SRC" ]]; then
    mk48 "$FEATHER_SRC" "$H/.icons/jwm/ps4-lightshot.png"
  fi
  # Language switcher: EN/UA text only — never keyboard glyph / SVG
  for lab in en ua; do
    for src in \
      "${SCRIPT_DIR}/assets/tray/ps4-kb-tray-${lab}.png" \
      /usr/local/share/icons/ps4-kb-tray-${lab}.png \
      "$HDD/ps4-kb-tray-${lab}.png"
    do
      [[ -f "$src" ]] || continue
      cp -f "$src" "$H/.icons/jwm/ps4-kb-tray-${lab}.png"
      cp -f "$src" /usr/local/share/icons/ps4-kb-tray-${lab}.png
      cp -f "$src" "$HDD/ps4-kb-tray-${lab}.png" 2>/dev/null || true
      break
    done
  done
  rm -f "$H/.icons/jwm/ps4-kb-tray.svg" /usr/local/share/icons/ps4-kb-tray.svg \
    "$H/.icons/jwm/preferences-desktop-keyboard.svg" 2>/dev/null || true
  if [[ -f "$H/.icons/jwm/ps4-kb-tray-en.png" ]]; then
    cp -f "$H/.icons/jwm/ps4-kb-tray-en.png" "$H/.icons/jwm/ps4-kb-tray.png"
  fi
  mk48 "$H/.icons/jwm/bluetooth-tray-white.svg" "$H/.icons/jwm/bluetooth-tray-white.png"
  mk48 "$H/.icons/jwm/psxita.svg" "$H/.icons/jwm/psxita-tray.png"
  cp -f "$H/.icons/jwm/ps4-"*.png "$H/.icons/jwm/bluetooth-tray-white.png" "$H/.icons/jwm/psxita-tray.png" \
    /usr/local/share/icons/ 2>/dev/null || true
fi
chown -R "$U:$U" "$H/.icons" 2>/dev/null || true

# GTK StatusNotifier (pasystray/nm-applet) panel icon size = tray height
install -d -o "$U" -g "$U" "$H/.config/gtk-3.0"
cat >"$H/.config/gtk-3.0/settings.ini" <<'EOF'
[Settings]
gtk-icon-theme-name=Papirus
gtk-theme-name=Adwaita-dark
gtk-application-prefer-dark-theme=true
gtk-icon-sizes=panel-menu=48,48:panel=48,48:gtk-menu=32,32:gtk-button=48,48:gtk-small-toolbar=48,48:gtk-large-toolbar=48,48
EOF
cat >"$H/.gtkrc-2.0" <<'EOF'
gtk-icon-theme-name = "Papirus"
gtk-icon-sizes = "panel-menu=48,48:panel=48,48:gtk-button=48,48:gtk-small-toolbar=48,48:gtk-large-toolbar=48,48"
EOF
chown "$U:$U" "$H/.config/gtk-3.0/settings.ini" "$H/.gtkrc-2.0" 2>/dev/null || true

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-tray-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true

  # Uniform tray height → Dock StatusNotifier icons scale to match TrayButtons.
  # IMPORTANT: never match <TrayButton — only the <Tray ...> open tag.
  if grep -qE '<Tray[[:space:]]' "$f"; then
    sed -i -E "s/<Tray[[:space:]][^>]*>/<Tray height=\"${TRAY_H}\" x=\"0\" y=\"0\" autohide=\"off\">/" "$f"
  fi

  # Prefer 48×48 app icons so TrayButtons match Dock scale (same as tray height)
  if ! grep -q 'Papirus/48x48/apps' "$f"; then
    sed -i '/<IconPath>/i\
    <IconPath>\
        /usr/share/icons/Papirus/48x48/apps\
    </IconPath>\
    <IconPath>\
        /usr/share/icons/ePapirus/48x48/apps\
    </IconPath>\
    <IconPath>\
        /usr/share/icons/Papirus/32x32/apps\
    </IconPath>\
    <IconPath>\
        /usr/local/share/icons\
    </IconPath>
' "$f" 2>/dev/null || true
  fi

  # EN button: single 48×48 PNG (EN baked in) — same cell size as Lightshot/BT/Dock
  if grep -q 'PS4-KB-BEGIN' "$f"; then
    sed -i 's|<!-- PS4-KB-BEGIN -->.*<!-- PS4-KB-END -->|<!-- PS4-KB-BEGIN --><TrayButton icon="ps4-kb-tray.png" popup="Language">root:9</TrayButton><!-- PS4-KB-END -->|' "$f" 2>/dev/null || true
  fi
  # Start + BT buttons: fixed 48px PNG
  sed -i 's/icon="psxita.svg"/icon="psxita-tray.png"/g' "$f" 2>/dev/null || true
  sed -i 's/icon="bluetooth-tray-white.svg"/icon="bluetooth-tray-white.png"/g' "$f" 2>/dev/null || true

  # Lightshot tray button — left of Dock; bash wrapper so JWM click always fires
  sed -i '/<!-- PS4-LIGHTSHOT-BEGIN -->/,/<!-- PS4-LIGHTSHOT-END -->/d' "$f" 2>/dev/null || true
  if grep -q '<Dock' "$f"; then
    sed -i '/<Dock/i\
        <!-- PS4-LIGHTSHOT-BEGIN --><TrayButton icon="ps4-lightshot.png" popup="Lightshot">exec: /bin/bash /usr/local/bin/ps4-tray-lightshot.sh</TrayButton><!-- PS4-LIGHTSHOT-END -->
' "$f"
  else
    sed -i '/<\/Tray>/i\
        <!-- PS4-LIGHTSHOT-BEGIN --><TrayButton icon="ps4-lightshot.png" popup="Lightshot">exec: /bin/bash /usr/local/bin/ps4-tray-lightshot.sh</TrayButton><!-- PS4-LIGHTSHOT-END -->
' "$f"
  fi

  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwmrc "$j"
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Soft JWM reload (keeps wallpaper / pcmanfm)
export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} jwm -restart \
    >/tmp/ps4-jwm-tray-restart.log 2>&1 || pkill -u "$U" -USR1 jwm 2>/dev/null || true
fi

echo "OK — tray height=${TRAY_H}px (uniform Dock+buttons); Lightshot left of Dock"
exit 0

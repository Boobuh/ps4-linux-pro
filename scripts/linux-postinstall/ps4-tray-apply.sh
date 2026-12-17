#!/usr/bin/env bash
# Apply ps4-tray.conf (geometry, icon scale, GTK panel sizes, order).
# Source of truth: /usr/local/share/ps4/ps4-tray.conf
set -euo pipefail

[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
uid=$(id -u "$U" 2>/dev/null || echo 1000)

CONF=
for c in \
  /usr/local/share/ps4/ps4-tray.conf \
  /ps4hdd/system/boot/ps4-tray.conf \
  "$(cd "$(dirname "$0")" 2>/dev/null && pwd)/ps4-tray.conf"; do
  [[ -f $c ]] && CONF=$c && break
done
if [[ -z "$CONF" ]]; then
  echo "ps4-tray.conf not found" >&2
  exit 1
fi

# Defaults (overridden by conf key=value lines)
height=48
icon_size=48
x=0
y=0
autohide=off
gtk_icon_theme=Papirus
gtk_theme=Adwaita-dark
gtk_dark=true

while IFS= read -r line || [[ -n "$line" ]]; do
  line=${line%%#*}
  line=${line#"${line%%[![:space:]]*}"}
  line=${line%"${line##*[![:space:]]}"}
  [[ -z "$line" ]] && continue
  [[ "$line" == *"="* ]] || continue
  [[ "$line" == *"|"* ]] && continue
  key=${line%%=*}
  val=${line#*=}
  key=${key%"${key##*[![:space:]]}"}
  case "$key" in
    height|icon_size|x|y|autohide|gtk_icon_theme|gtk_theme|gtk_dark)
      printf -v "$key" '%s' "$val"
      ;;
  esac
done <"$CONF"

# Keep icon_size aligned with height unless explicitly different
if [[ "$icon_size" != "$height" ]] && grep -qE '^[[:space:]]*icon_size=' "$CONF"; then
  :
else
  icon_size=$height
fi

echo "=== ps4-tray-apply conf=$CONF height=${height} icon_size=${icon_size} ==="

# --- GTK panel / StatusNotifier scale ---
install -d -o "$U" -g "$U" "$H/.config/gtk-3.0"
SZ="$icon_size"
cat >"$H/.config/gtk-3.0/settings.ini" <<EOF
[Settings]
gtk-icon-theme-name=${gtk_icon_theme}
gtk-theme-name=${gtk_theme}
gtk-application-prefer-dark-theme=${gtk_dark}
gtk-icon-sizes=panel-menu=${SZ},${SZ}:panel=${SZ},${SZ}:gtk-menu=32,32:gtk-button=${SZ},${SZ}:gtk-small-toolbar=${SZ},${SZ}:gtk-large-toolbar=${SZ},${SZ}
EOF
cat >"$H/.gtkrc-2.0" <<EOF
gtk-icon-theme-name = "${gtk_icon_theme}"
gtk-icon-sizes = "panel-menu=${SZ},${SZ}:panel=${SZ},${SZ}:gtk-button=${SZ},${SZ}:gtk-small-toolbar=${SZ},${SZ}:gtk-large-toolbar=${SZ},${SZ}"
EOF
chown "$U:$U" "$H/.config/gtk-3.0/settings.ini" "$H/.gtkrc-2.0" 2>/dev/null || true

# Runtime hint for applets (language glyph render size, etc.)
install -d "/run/user/$uid" 2>/dev/null || true
printf '%s\n' "$icon_size" >"/run/user/$uid/ps4-tray-icon-size"
chown "$U:$U" "/run/user/$uid/ps4-tray-icon-size" 2>/dev/null || true

# Zoom wifi (nm-applet) + sound (pasystray) Papirus glyphs to match LAN/EN fill
SCALE_PY=
for s in \
  "$(cd "$(dirname "$0")" 2>/dev/null && pwd)/ps4-tray-scale-panel-icons.py" \
  /usr/local/sbin/ps4-tray-scale-panel-icons.py \
  /ps4hdd/system/boot/ps4-tray-scale-panel-icons.py; do
  [[ -f $s ]] && SCALE_PY=$s && break
done
if [[ -n "$SCALE_PY" ]]; then
  if [[ "$SCALE_PY" != /usr/local/sbin/ps4-tray-scale-panel-icons.py ]]; then
    install -m755 "$SCALE_PY" /usr/local/sbin/ps4-tray-scale-panel-icons.py
  fi
  cp -f /usr/local/sbin/ps4-tray-scale-panel-icons.py /ps4hdd/system/boot/ 2>/dev/null || true
  python3 /usr/local/sbin/ps4-tray-scale-panel-icons.py \
    >/tmp/ps4-tray-scale-panel-icons.log 2>&1 || true
fi

# Shortcut TrayButton PNGs: same 48×48 canvas + same content fill
NORM_PY=
for s in \
  "$(cd "$(dirname "$0")" 2>/dev/null && pwd)/ps4-tray-normalize-shortcut-icons.py" \
  /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py \
  /ps4hdd/system/boot/ps4-tray-normalize-shortcut-icons.py; do
  [[ -f $s ]] && NORM_PY=$s && break
done
if [[ -n "$NORM_PY" ]]; then
  if [[ "$NORM_PY" != /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py ]]; then
    install -m755 "$NORM_PY" /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py
  fi
  cp -f /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py /ps4hdd/system/boot/ 2>/dev/null || true
  runuser -u "$U" -- python3 /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py \
    >/tmp/ps4-tray-normalize-shortcut-icons.log 2>&1 || \
    python3 /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py \
      >/tmp/ps4-tray-normalize-shortcut-icons.log 2>&1 || true
fi

# --- JWM Tray geometry + IconPath preference ---
patch_one() {
  local f=$1
  [[ -f "$f" ]] || return 0
  if grep -qE '<Tray[[:space:]]' "$f"; then
    sed -i -E "s/<Tray[[:space:]][^>]*>/<Tray height=\"${height}\" x=\"${x}\" y=\"${y}\" autohide=\"${autohide}\">/" "$f"
  fi
  # Prefer matching app icon dir (Papirus/NxN/apps)
  if [[ -d /usr/share/icons/Papirus/${SZ}x${SZ}/apps ]] \
    && ! grep -q "Papirus/${SZ}x${SZ}/apps" "$f"; then
    # drop older Papirus size paths we inserted, then add current
    sed -i "/Papirus\/[0-9]*x[0-9]*\/apps/d" "$f" 2>/dev/null || true
    sed -i "/<IconPath>/i\\
    <IconPath>\\
        /usr/share/icons/ePapirus/${SZ}x${SZ}/apps\\
    </IconPath>\\
    <IconPath>\\
        /usr/share/icons/Papirus/${SZ}x${SZ}/apps\\
    </IconPath>
" "$f" 2>/dev/null || true
  fi
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_one "$j"
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# --- SoT wiring + order ---
SOT_PY=
for s in /usr/local/bin/ps4-tray-jwmrc-sot.py /usr/local/sbin/ps4-tray-jwmrc-sot.py \
  /ps4hdd/system/boot/ps4-tray-jwmrc-sot.py; do
  [[ -x $s || -f $s ]] && SOT_PY=$s && break
done
if [[ -n "$SOT_PY" ]]; then
  python3 "$SOT_PY" "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT} 2>/dev/null || true
fi

export DISPLAY="${DISPLAY:-:0}"
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"

# Reload only when SoT/geometry patch ran — avoid empty-bar flash (clock-only frame).
# Callers that only heal applets should use ps4-tray-order-lock.sh once (skips if unchanged).
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  if ! runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} jwm -reload \
    >/tmp/ps4-tray-apply-jwm.log 2>&1; then
    # Prefer keep running jwm over restart storm
    echo "jwm -reload failed (left running)" >>/tmp/ps4-tray-apply-jwm.log 2>/dev/null || true
  fi
fi

if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
  : >/tmp/ps4-tray-order-once.log
  chown "$U:$U" /tmp/ps4-tray-order-once.log 2>/dev/null || true
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    XDG_RUNTIME_DIR=/run/user/"$uid" \
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
fi

echo "OK — tray shortcuts height=${height}px (from $CONF)"
exit 0

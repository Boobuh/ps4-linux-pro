#!/usr/bin/env bash
# Uniform JWM tray icon size + Lightshot tray button (left of Dock).
# Never touches wallpaper / pcmanfm.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# shellcheck source=/usr/local/sbin/ps4-jwmrc-safe-sed.sh
source /usr/local/sbin/ps4-jwmrc-safe-sed.sh 2>/dev/null || true

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot
# Height/scale come from ps4-tray.conf (SoT). PS4_TRAY_HEIGHT overrides once if set.
TRAY_H="${PS4_TRAY_HEIGHT:-}"

echo "=== enable-tray-uniform-lightshot $(date -Is 2>/dev/null || date) ==="

# Install Lightshot helper + single-instance tray wrapper (sound pattern)
SRC_LS="${SCRIPT_DIR}/ps4-tray-lightshot.sh"
if [[ -f "$SRC_LS" ]]; then
  install -m755 "$SRC_LS" /usr/local/bin/ps4-tray-lightshot.sh
elif [[ ! -x /usr/local/bin/ps4-tray-lightshot.sh ]]; then
  echo "missing ps4-tray-lightshot.sh" >&2
  exit 1
fi
mkdir -p "$HDD" /usr/local/share/icons /usr/local/sbin /usr/local/bin 2>/dev/null || true
cp -f /usr/local/bin/ps4-tray-lightshot.sh "$HDD/" 2>/dev/null || true
if [[ -f "${SCRIPT_DIR}/ps4-lightshot-tray-applet.py" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-lightshot-tray-applet.py" /usr/local/bin/ps4-lightshot-tray-applet.py
fi
if [[ -f "${SCRIPT_DIR}/ps4-lightshot-tray.sh" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-lightshot-tray.sh" /usr/local/bin/ps4-lightshot-tray
else
  cat >/usr/local/bin/ps4-lightshot-tray <<'WRAP'
#!/bin/bash
set -euo pipefail
uid="$(id -u)"
[[ -x /usr/local/bin/ps4-lightshot-tray-applet.py ]] || exit 0
pgrep -u "$uid" -f 'ps4-lightshot-tray-applet\.py' >/dev/null 2>&1 && exit 0
lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-lightshot-tray.lock"
exec 9>"$lock"
flock -n 9 || exit 0
pgrep -u "$uid" -f 'ps4-lightshot-tray-applet\.py' >/dev/null 2>&1 && exit 0
exec /usr/local/bin/ps4-lightshot-tray-applet.py "$@"
WRAP
  chmod 755 /usr/local/bin/ps4-lightshot-tray
fi
cp -f /usr/local/bin/ps4-lightshot-tray /usr/local/bin/ps4-lightshot-tray-applet.py "$HDD/" 2>/dev/null || true
# Tray SoT: conf + apply + order lock
mkdir -p /usr/local/share/ps4 2>/dev/null || true
if [[ -f "${SCRIPT_DIR}/ps4-tray.conf" ]]; then
  install -m644 "${SCRIPT_DIR}/ps4-tray.conf" /usr/local/share/ps4/ps4-tray.conf
  if [[ -n "$TRAY_H" ]]; then
    sed -i -E "s/^height=.*/height=${TRAY_H}/; s/^icon_size=.*/icon_size=${TRAY_H}/" \
      /usr/local/share/ps4/ps4-tray.conf
  fi
  cp -f /usr/local/share/ps4/ps4-tray.conf "$HDD/" 2>/dev/null || true
fi
for _s in ps4-tray-order-lock.sh ps4-tray-apply.sh ps4-tray-jwmrc-sot.py; do
  if [[ -f "${SCRIPT_DIR}/$_s" ]]; then
    install -m755 "${SCRIPT_DIR}/$_s" "/usr/local/sbin/$_s"
    cp -f "/usr/local/sbin/$_s" "$HDD/" 2>/dev/null || true
  fi
done
install -m755 "$0" /usr/local/sbin/enable-tray-uniform-lightshot-ps4.sh 2>/dev/null || true
cp -f /usr/local/sbin/enable-tray-uniform-lightshot-ps4.sh "$HDD/" 2>/dev/null || true
# Resolve height from SoT for any remaining local uses
TRAY_H=$(awk -F= '/^height=/{print $2; exit}' /usr/local/share/ps4/ps4-tray.conf 2>/dev/null || echo 48)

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
_cpsame() {
  local src=$1 dest=$2
  [[ -f "$src" ]] || return 0
  [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" == "$(readlink -f "$dest" 2>/dev/null || echo "$dest")" ]] && return 0
  cp -f "$src" "$dest" 2>/dev/null || true
}
if [[ -n "$FEATHER48" ]]; then
  _cpsame "$FEATHER48" /usr/local/share/icons/lightshot-feather-white-48.png
  _cpsame "$FEATHER48" /usr/local/share/icons/ps4-lightshot.png
  _cpsame "$FEATHER48" "$H/.icons/jwm/ps4-lightshot.png"
  _cpsame "$FEATHER48" "$HDD/lightshot-feather-white-48.png"
fi
if [[ -n "$FEATHER_SRC" ]]; then
  _cpsame "$FEATHER_SRC" /usr/local/share/icons/lightshot-feather-official-white.png
  _cpsame "$FEATHER_SRC" "$HDD/lightshot-feather-official-white.png"
fi
# Raster PNGs sized from ps4-tray.conf height (SoT)
if command -v convert >/dev/null 2>&1; then
  mk48() {
    local src=$1 dest=$2
    local cell=${TRAY_H:-48}
    local glyph=$((cell > 2 ? cell - 2 : cell))
    [[ -f "$src" ]] || return 0
    convert -background none "$src" -trim +repage -resize "${glyph}x${glyph}" \
      -gravity center -background none -extent "${cell}x${cell}" "$dest" 2>/dev/null || true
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
      _cpsame "$src" "$H/.icons/jwm/ps4-kb-tray-${lab}.png"
      _cpsame "$src" /usr/local/share/icons/ps4-kb-tray-${lab}.png
      _cpsame "$src" "$HDD/ps4-kb-tray-${lab}.png"
      break
    done
  done
  rm -f "$H/.icons/jwm/ps4-kb-tray.svg" /usr/local/share/icons/ps4-kb-tray.svg \
    "$H/.icons/jwm/preferences-desktop-keyboard.svg" 2>/dev/null || true
  if [[ -f "$H/.icons/jwm/ps4-kb-tray-en.png" ]]; then
    _cpsame "$H/.icons/jwm/ps4-kb-tray-en.png" "$H/.icons/jwm/ps4-kb-tray.png"
  fi
  mk48 "$H/.icons/jwm/bluetooth-tray-white.svg" "$H/.icons/jwm/bluetooth-tray-white.png"
  mk48 "$H/.icons/jwm/psxita.svg" "$H/.icons/jwm/psxita-tray.png"
  for _ic in "$H/.icons/jwm/ps4-"*.png "$H/.icons/jwm/bluetooth-tray-white.png" "$H/.icons/jwm/psxita-tray.png"; do
    [[ -f "$_ic" ]] || continue
    _cpsame "$_ic" "/usr/local/share/icons/$(basename "$_ic")"
  done
fi
chown -R "$U:$U" "$H/.icons" 2>/dev/null || true

# Stub TrayButton markers (applets via order-lock only)
for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  [[ -f "$j" ]] || continue
  python3 - "$j" <<'PY' || true
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
t2 = re.sub(
    r"<!-- PS4-KB-BEGIN -->.*?<!-- PS4-KB-END -->",
    "<!-- PS4-KB-BEGIN --><!-- tray via ps4-tray-order-lock (SoT) --><!-- PS4-KB-END -->",
    t, count=1, flags=re.S,
)
t2 = re.sub(
    r"<!-- PS4-LIGHTSHOT-BEGIN -->.*?<!-- PS4-LIGHTSHOT-END -->",
    "<!-- PS4-LIGHTSHOT-BEGIN --><!-- tray via ps4-tray-order-lock (SoT) --><!-- PS4-LIGHTSHOT-END -->",
    t2, count=1, flags=re.S,
)
t2 = t2.replace('icon="psxita.svg"', 'icon="psxita-tray.png"')
t2 = t2.replace('icon="bluetooth-tray-white.svg"', 'icon="bluetooth-tray-white.png"')
if t2 != t:
    p.write_text(t2, encoding="utf-8")
PY
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Geometry + GTK scale + order — all from ps4-tray.conf
if [[ -x /usr/local/sbin/ps4-tray-apply.sh ]]; then
  /usr/local/sbin/ps4-tray-apply.sh "$U"
else
  echo "WARN: ps4-tray-apply.sh missing" >&2
fi

echo "OK — tray SoT apply done (see /usr/local/share/ps4/ps4-tray.conf)"
exit 0

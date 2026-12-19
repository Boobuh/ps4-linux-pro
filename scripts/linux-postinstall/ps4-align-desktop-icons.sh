#!/usr/bin/env bash
# Align PCManFM desktop icons horizontally (row-major) or vertically (column-major).
# Usage: ps4-align-desktop-icons.sh horizontal|vertical
set -eu

MODE="${1:-}"
case "$MODE" in
  horizontal|horiz|h|row) MODE=horizontal ;;
  vertical|vert|v|col|column) MODE=vertical ;;
  *)
    echo "usage: $0 horizontal|vertical" >&2
    exit 2
    ;;
esac

U="${SUDO_USER:-psxita}"
if [[ "$(id -u)" -eq 0 ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
  UID_U=$(id -u "$U")
else
  U=$(id -un)
  H=${HOME:-/home/psxita}
  UID_U=$(id -u)
fi
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

CFGDIR="$H/.config/pcmanfm/default"
ITEMS="$CFGDIR/desktop-items-0.conf"
DESK="$H/Desktop"
mkdir -p "$CFGDIR" "$DESK"

W=1920
HGT=1080
if [[ -S /tmp/.X11-unix/X0 ]]; then
  export DISPLAY="${DISPLAY:-:0}"
  AUTH=
  for a in "$H/.Xauthority" /root/.Xauthority; do
    [[ -f "$a" ]] || continue
    AUTH=$a
    break
  done
  [[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
  dims=$(xdpyinfo 2>/dev/null | awk '/dimensions/{print $2; exit}') || dims=
  case "$dims" in
    *x*)
      W=${dims%x*}
      HGT=${dims#*x}
      ;;
  esac
fi

# Match ps4-desktop-icon-snap.sh lattice (shared invisible grid lines)
CELL_W=240
CELL_H=224
MARGIN_L=12
MARGIN_T=56
MARGIN_R=12
MARGIN_B=40
ICON_W=64
OX=$(( (CELL_W - ICON_W) / 2 ))
USABLE_W=$((W - MARGIN_L - MARGIN_R))
USABLE_H=$((HGT - MARGIN_T - MARGIN_B))
[[ $USABLE_W -lt $CELL_W ]] && USABLE_W=$CELL_W
[[ $USABLE_H -lt $CELL_H ]] && USABLE_H=$CELL_H
COLS=$((USABLE_W / CELL_W))
ROWS=$((USABLE_H / CELL_H))
[[ $COLS -lt 1 ]] && COLS=1
[[ $ROWS -lt 1 ]] && ROWS=1

# Collect unique icon keys (simple, no pipefail/mapfile)
KEYS_FILE=$(mktemp)
{
  if [[ -d "$DESK" ]]; then
    find "$DESK" -maxdepth 1 -mindepth 1 ! -name '.*' -printf '%f\n' 2>/dev/null || \
      ls -1 "$DESK" 2>/dev/null | grep -v '^\.' || true
  fi
  if [[ -f "$ITEMS" ]]; then
    awk -F'[][]' '/^\[/ && $2!="*"{print $2}' "$ITEMS" 2>/dev/null || true
  fi
} | awk 'NF && !seen[$0]++' | LC_ALL=C sort >"$KEYS_FILE" || true

KEY_COUNT=$(wc -l <"$KEYS_FILE" | tr -d ' ')
if [[ "${KEY_COUNT:-0}" -eq 0 ]]; then
  rm -f "$KEYS_FILE"
  echo "no desktop icons found under $DESK"
  exit 0
fi

WALL=/home/psxita/.icons/jwm/wallpsxita.png
BG='#0070D1'
FG='#ffffff'
SHADOW='#000000'
FONT='Sans 12'
SHOW_WM=1
SHOW_TRASH=1
SHOW_MOUNTS=1
SHOW_DOCS=0
if [[ -f "$ITEMS" ]]; then
  v=$(awk -F= '/^wallpaper=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && WALL=$v
  v=$(awk -F= '/^desktop_bg=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && BG=$v
  v=$(awk -F= '/^desktop_fg=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && FG=$v
  v=$(awk -F= '/^desktop_shadow=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && SHADOW=$v
  v=$(awk -F= '/^desktop_font=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && FONT=$v
  v=$(awk -F= '/^show_wm_menu=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && SHOW_WM=$v
  v=$(awk -F= '/^show_trash=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && SHOW_TRASH=$v
  v=$(awk -F= '/^show_mounts=/{print $2; exit}' "$ITEMS" 2>/dev/null || true)
  [[ -n "${v:-}" ]] && SHOW_MOUNTS=$v
fi
[[ "$BG" == "#000000" || "$BG" == "#000" ]] && BG='#0070D1'
# Never fall back to ubuntu.png — keep PSXITA wall
case "$WALL" in
  *ubuntu.png*|*ubuntu-wallpaper*|""|"#000000") WALL=/home/psxita/.icons/jwm/wallpsxita.png ;;
esac
[[ -s "$WALL" ]] || WALL=/home/psxita/.icons/jwm/wallpsxita2.png

TMP=$(mktemp)
{
  cat <<EOF
[*]
wallpaper_mode=stretch
wallpaper_common=1
wallpapers_configured=1
wallpaper0=$WALL
wallpaper=$WALL
desktop_bg=$BG
desktop_fg=$FG
desktop_shadow=$SHADOW
desktop_font=$FONT
show_wm_menu=$SHOW_WM
show_documents=$SHOW_DOCS
show_trash=$SHOW_TRASH
show_mounts=$SHOW_MOUNTS
EOF

  i=0
  while IFS= read -r key; do
    [[ -z "$key" || "$key" == "*" ]] && continue
    if [[ "$MODE" == "vertical" ]]; then
      col=$((i / ROWS))
      row=$((i % ROWS))
    else
      row=$((i / COLS))
      col=$((i % COLS))
    fi
    x=$((MARGIN_L + col * CELL_W + OX))
    y=$((MARGIN_T + row * CELL_H))
    printf '\n[%s]\nx=%d\ny=%d\n' "$key" "$x" "$y"
    i=$((i + 1))
  done <"$KEYS_FILE"
} >"$TMP"

cp -f "$TMP" "$ITEMS"
chmod 644 "$ITEMS"
rm -f "$TMP" "$KEYS_FILE"
if [[ "$(id -u)" -eq 0 ]]; then
  chown "$U:$U" "$ITEMS" 2>/dev/null || true
fi

reload_desktop() {
  export DISPLAY="${DISPLAY:-:0}"
  if [[ "$(id -u)" -eq 0 ]]; then
    pkill -u "$U" -f 'pcmanfm --desktop' 2>/dev/null || true
    sleep 0.4
    runuser -u "$U" -- env DISPLAY=:0 HOME="$H" USER="$U" LOGNAME="$U" \
      XDG_RUNTIME_DIR="/run/user/$UID_U" \
      XDG_CONFIG_HOME="$H/.config" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
      XDG_CURRENT_DESKTOP=LXDE \
      ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} \
      pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
    disown 2>/dev/null || true
  else
    pkill -f 'pcmanfm --desktop' 2>/dev/null || true
    sleep 0.4
    pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
    disown 2>/dev/null || true
  fi
}

if [[ -S /tmp/.X11-unix/X0 ]]; then
  reload_desktop
fi

echo "OK — aligned $KEY_COUNT icons ($MODE) → $ITEMS"
exit 0

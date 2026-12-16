#!/usr/bin/env bash
# Enable Align Icons (horizontal / vertical) on desktop right-click.
# PCManFM has no built-in H/V align — hand RMB to a small JWM RootMenu (button 3)
# while leaving LMB/MMB app menu on onroot=12.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# shellcheck source=/usr/local/sbin/ps4-jwmrc-safe-sed.sh
source /usr/local/sbin/ps4-jwmrc-safe-sed.sh 2>/dev/null || true

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
SRC_ALIGN="${SCRIPT_DIR}/ps4-align-desktop-icons.sh"
DEST_ALIGN=/usr/local/sbin/ps4-align-desktop-icons.sh
HDD=/ps4hdd/system/boot

echo "=== enable-desktop-icon-align $(date -Is 2>/dev/null || date) ==="

if [[ -f "$SRC_ALIGN" ]]; then
  SRC_R=$(readlink -f "$SRC_ALIGN" 2>/dev/null || echo "$SRC_ALIGN")
  DEST_R=$(readlink -f "$DEST_ALIGN" 2>/dev/null || echo "$DEST_ALIGN")
  if [[ "$SRC_R" != "$DEST_R" ]]; then
    install -m 0755 "$SRC_ALIGN" "$DEST_ALIGN"
  else
    chmod 755 "$DEST_ALIGN"
  fi
elif [[ -f "$DEST_ALIGN" ]]; then
  chmod 755 "$DEST_ALIGN"
else
  echo "missing $SRC_ALIGN and $DEST_ALIGN" >&2
  exit 1
fi
# Also keep a copy of this enable script on HDD for desktop-pre
install -m 0755 "$0" /usr/local/sbin/enable-desktop-icon-align-ps4.sh 2>/dev/null || true
mkdir -p "$HDD" 2>/dev/null || true
cp -f "$DEST_ALIGN" "$HDD/ps4-align-desktop-icons.sh" 2>/dev/null || true
cp -f /usr/local/sbin/enable-desktop-icon-align-ps4.sh "$HDD/" 2>/dev/null || true
chmod 755 "$HDD/ps4-align-desktop-icons.sh" "$HDD/enable-desktop-icon-align-ps4.sh" 2>/dev/null || true

# Keep pcmanfm's own RMB menu (Create New / Arrange / etc). Align lives in LMB JWM menu only.
# NEVER set show_wm_menu=1 — that stole the existing desktop context menu (2026-12-16).
for d in "$H/.config/pcmanfm/default" "$H/.config/pcmanfm/LXDE"; do
  mkdir -p "$d"
  for cfg in "$d/pcmanfm.conf" "$d/desktop-items-0.conf"; do
    [[ -f "$cfg" ]] || continue
    if grep -q '^show_wm_menu=' "$cfg" 2>/dev/null; then
      sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$cfg"
    fi
  done
done
CFG="$H/.config/pcmanfm/default/pcmanfm.conf"
if [[ -f "$CFG" ]]; then
  if ! grep -q '^\[desktop\]' "$CFG"; then
    printf '\n[desktop]\nshow_wm_menu=0\nshow_trash=1\nshow_mounts=1\n' >>"$CFG"
  elif ! grep -q '^show_wm_menu=' "$CFG"; then
    sed -i '/^\[desktop\]/a show_wm_menu=0' "$CFG"
  else
    sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$CFG"
  fi
fi

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-align-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true

  # Main app menu on virtual button 8 only (tray root:8). Never steal 1/2/3.
  sed -i 's/onroot="123"/onroot="8"/g' "$f" 2>/dev/null || true
  sed -i 's/onroot="13"/onroot="8"/g' "$f" 2>/dev/null || true
  sed -i 's/onroot="12"/onroot="8"/g' "$f" 2>/dev/null || true
  sed -i 's/onroot="3"/onroot="8"/g' "$f" 2>/dev/null || true
  sed -i 's/onroot="1"/onroot="8"/g' "$f" 2>/dev/null || true
  sed -i 's|>root:1</TrayButton>|>root:8</TrayButton>|g' "$f" 2>/dev/null || true
  sed -i 's|key="F1">root:1</Key>|key="F1">root:8</Key>|g' "$f" 2>/dev/null || true

  # Never steal RMB (button 3) — pcmanfm owns desktop context menu.
  # NEVER sed BEGIN,END range — orphan BEGIN wipes .jwmrc / start menu.
  if declare -F safe_block_delete >/dev/null 2>&1; then
    safe_block_delete "$f" "PS4-ALIGN-ICONS"
  else
    python3 - "$f" <<'PY' || true
import re, sys
path = sys.argv[1]
t = open(path, encoding="utf-8", errors="replace").read()
t2 = re.sub(r"<!-- PS4-ALIGN-ICONS-BEGIN -->.*?<!-- PS4-ALIGN-ICONS-END -->", "", t, flags=re.S)
t2 = re.sub(r"<!-- PS4-ALIGN-ICONS-BEGIN -->[^\n]*", "", t2)
if t2 != t:
    open(path, "w", encoding="utf-8").write(t2)
PY
  fi

  # Align Icons under LMB main menu only (keeps existing desktop RMB intact)
  if ! grep -q 'PS4-ALIGN-SUBMENU-BEGIN' "$f"; then
    if command -v python3 >/dev/null 2>&1; then
      python3 - "$f" <<'PY' || true
import pathlib, sys
p = pathlib.Path(sys.argv[1])
t = p.read_text()
if "PS4-ALIGN-SUBMENU-BEGIN" in t:
    sys.exit(0)
needle = "</RootMenu>"
block = """
        <!-- PS4-ALIGN-SUBMENU-BEGIN -->
        <Menu icon="view-grid.svg" label="Align Icons">
        <Program icon="view-grid.svg" label="Snap to grid now">/usr/local/sbin/ps4-desktop-icon-snap.sh once</Program>
        <Program icon="object-flip-horizontal.svg" label="Horizontally">/usr/local/sbin/ps4-align-desktop-icons.sh horizontal</Program>
        <Program icon="object-flip-vertical.svg" label="Vertically">/usr/local/sbin/ps4-align-desktop-icons.sh vertical</Program>
        </Menu>
        <!-- PS4-ALIGN-SUBMENU-END -->
"""
idx = t.find(needle)
if idx < 0:
    sys.exit(0)
p.write_text(t[:idx] + block + "\n    " + t[idx:])
PY
    else
      # awk fallback: insert before first </RootMenu>
      awk '
        /<\/RootMenu>/ && !done {
          print "        <!-- PS4-ALIGN-SUBMENU-BEGIN -->"
          print "        <Menu icon=\"view-grid.svg\" label=\"Align Icons\">"
          print "        <Program icon=\"object-flip-horizontal.svg\" label=\"Horizontally\">/usr/local/sbin/ps4-align-desktop-icons.sh horizontal</Program>"
          print "        <Program icon=\"object-flip-vertical.svg\" label=\"Vertically\">/usr/local/sbin/ps4-align-desktop-icons.sh vertical</Program>"
          print "        </Menu>"
          print "        <!-- PS4-ALIGN-SUBMENU-END -->"
          done=1
        }
        { print }
      ' "$f" >"$f.align-tmp" && mv "$f.align-tmp" "$f"
    fi
  fi

  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwmrc "$j"
done

chown -R "$U:$U" "$H/.config/pcmanfm" 2>/dev/null || true
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Live: reload JWM + pcmanfm desktop so RMB picks up WM menu
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.* ; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
if [[ -S /tmp/.X11-unix/X0 ]]; then
  export DISPLAY=:0
  [[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
  # Soft reload JWM config
  if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
    pkill -u "$U" -USR1 jwm 2>/dev/null || true
    sleep 0.3
    # USR1 may not re-read RootMenu on all builds — hard restart jwm if needed
    if ! grep -q 'PS4-ALIGN-ICONS-BEGIN' "$H/.jwmrc" 2>/dev/null; then
      true
    fi
  fi
  # Restart pcmanfm so show_wm_menu=1 sticks (wallpaper already in conf)
  pkill -u "$U" -f 'pcmanfm --desktop' 2>/dev/null || true
  sleep 0.4
  UID_U=$(id -u "$U")
  runuser -u "$U" -- env DISPLAY=:0 HOME="$H" USER="$U" LOGNAME="$U" \
    XDG_RUNTIME_DIR="/run/user/$UID_U" \
    XDG_CONFIG_HOME="$H/.config" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
    XDG_CURRENT_DESKTOP=LXDE \
    ${AUTH:+XAUTHORITY="$AUTH"} \
    pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  # If USR1 insufficient, restart jwm as user (keeps X)
  runuser -u "$U" -- env DISPLAY=:0 HOME="$H" ${AUTH:+XAUTHORITY="$AUTH"} \
    jwm -restart >/tmp/ps4-jwm-restart.log 2>&1 || \
    pkill -u "$U" -USR1 jwm 2>/dev/null || true
fi

echo "OK — Align Icons in left-click menu; desktop RMB stays pcmanfm"
exit 0

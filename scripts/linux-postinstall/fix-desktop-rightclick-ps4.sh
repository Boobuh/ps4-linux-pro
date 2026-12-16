#!/usr/bin/env bash
# Restore desktop empty-space right-click context menu (pcmanfm --desktop).
# Ubuntu-JWM look left RootMenu onroot="1" only and often omitted pcmanfm desktop
# → RMB on wallpaper did nothing.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
umask 022

echo "=== fix-desktop-rightclick-ps4 $(date -Is 2>/dev/null || date) ==="

# --- pcmanfm / libfm: allow desktop folder menu ---
for d in "$H/.config/pcmanfm/default" "$H/.config/pcmanfm/LXDE" "$H/.config/libfm"; do
  mkdir -p "$d"
done
CFG="$H/.config/pcmanfm/default/pcmanfm.conf"
if [[ ! -f "$CFG" ]]; then
  cat >"$CFG" <<'EOF'
[config]
bm_open_method=0

[desktop]
wallpaper_mode=stretch
desktop_bg=#0070D1
desktop_fg=#ffffff
desktop_shadow=#000000
show_wm_menu=0
show_documents=0
show_trash=1
show_mounts=1
EOF
fi
# Always prefer pcmanfm's own desktop RMB (Create New / Arrange / etc).
# Align Icons is only in the LMB JWM menu — never steal button 3.
if grep -q '^\[desktop\]' "$CFG" 2>/dev/null; then
  grep -q '^show_wm_menu=' "$CFG" && sed -i 's/^show_wm_menu=.*/show_wm_menu=0/' "$CFG" \
    || sed -i '/^\[desktop\]/a show_wm_menu=0' "$CFG"
else
  printf '\n[desktop]\nshow_wm_menu=0\nshow_trash=1\nshow_mounts=1\n' >>"$CFG"
fi
# Drop any leftover Align-on-RMB RootMenu
sed -i '/<!-- PS4-ALIGN-ICONS-BEGIN -->/,/<!-- PS4-ALIGN-ICONS-END -->/d' "$H/.jwmrc" 2>/dev/null || true

LIBFM="$H/.config/libfm/libfm.conf"
if [[ -f "$LIBFM" ]]; then
  grep -q '^show_folder_menu=' "$LIBFM" 2>/dev/null \
    && sed -i 's/^show_folder_menu=.*/show_folder_menu=1/' "$LIBFM" \
    || sed -i '/^\[config\]/a show_folder_menu=1' "$LIBFM" 2>/dev/null || true
fi

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-rightclick-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true

  # Ensure StartupCommand launches pcmanfm --desktop
  if ! grep -q 'pcmanfm --desktop' "$f" 2>/dev/null; then
    if grep -q '<StartupCommand>' "$f"; then
      sed -i '/<StartupCommand>/a\       pcmanfm --desktop \&amp;' "$f"
    else
      # Insert StartupCommand after <JWM>
      sed -i '/<JWM>/a\
    <StartupCommand>\
       pcmanfm --desktop \&amp;\
       nm-applet \&amp;\
    </StartupCommand>' "$f"
    fi
  fi

  # Start menu on virtual button 8 only (tray root:8 / Alt+F1).
  # Never bind mouse 1/2/3 — pcmanfm owns LMB select + RMB context menu.
  python3 - "$f" <<'PY2' || true
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8", errors="replace").read()
orig = text
def fix_main(m):
    tag = m.group(0)
    if 'onroot="9"' in tag:
        return tag
    tag = re.sub(r'\s*label="[^"]*"', '', tag)
    if re.search(r'onroot="[^"]*"', tag):
        tag = re.sub(r'onroot="[^"]*"', 'onroot="8"', tag)
    else:
        tag = tag.replace("<RootMenu", '<RootMenu onroot="8"', 1)
    return tag
text, n = re.subn(r"<RootMenu\b[^>]*>", fix_main, text, count=1)
text = text.replace(">root:1</TrayButton>", ">root:8</TrayButton>")
text = re.sub(r"(<TrayButton[^>]*>)root:1(</TrayButton>)", r"\1root:8\2", text)
text = text.replace('key="F1">root:1</Key>', 'key="F1">root:8</Key>')
if text != orig:
    open(path, "w", encoding="utf-8").write(text)
    print("rootmenu → onroot=8", path)
PY2

  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-de_DE" "$H/.jwmrc-es_ES" \
         "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwmrc "$j"
done

# xinitrc: make sure we are not killing desktop
if [[ -f "$H/.xinitrc" ]] && grep -q 'pcmanfm --desktop-off' "$H/.xinitrc"; then
  sed -i '/pcmanfm --desktop-off/d' "$H/.xinitrc" || true
fi

chown -R "$U:$U" "$H/.config/pcmanfm" "$H/.config/libfm" 2>/dev/null || true
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Live session: restart desktop manager for RMB menu now
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.* /run/user/$(id -u "$U" 2>/dev/null)/gdm/Xauthority; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
if [[ -n "${DISPLAY:-}" || -S /tmp/.X11-unix/X0 ]]; then
  export DISPLAY="${DISPLAY:-:0}"
  [[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
  # Kill desktop-off state and (re)start pcmanfm desktop as user
  pkill -u "$U" -f 'pcmanfm --desktop' 2>/dev/null || true
  sleep 0.3
  if command -v runuser >/dev/null; then
    runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} \
      pcmanfm --desktop >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  else
    su - "$U" -c 'DISPLAY=:0 pcmanfm --desktop' >/tmp/ps4-pcmanfm-desktop.log 2>&1 &
  fi
  # Reload JWM so StartupCommand / onroot stick next restart; try soft reload
  pkill -u "$U" -USR1 jwm 2>/dev/null || true
  echo "pcmanfm --desktop restarted (pid $!)"
fi

echo "OK — LMB/RMB → pcmanfm desktop; Start → tray mushroom / Alt+F1 (onroot=8)"
echo "If menu still missing: log out/in or: jwm -restart"
exit 0

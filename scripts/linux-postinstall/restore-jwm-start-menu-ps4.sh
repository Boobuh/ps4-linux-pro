#!/usr/bin/env bash
# Restore full JWM start menu: Applications (xdgmenumaker) + desktop favorites.
# Root cause: fix-jwm-console disabled <Include>exec: xdgmenumaker…</Include>.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
HDD=/ps4hdd/system/boot

echo "=== restore-jwm-start-menu $(date -Is 2>/dev/null || date) ==="

if [[ -f "${SCRIPT_DIR}/ps4-jwm-xdgmenu.sh" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-jwm-xdgmenu.sh" /usr/local/bin/ps4-jwm-xdgmenu
elif [[ ! -x /usr/local/bin/ps4-jwm-xdgmenu ]]; then
  echo "missing ps4-jwm-xdgmenu (install scripts/linux-postinstall/ps4-jwm-xdgmenu.sh first)" >&2
  exit 1
fi
cp -f /usr/local/bin/ps4-jwm-xdgmenu "$HDD/ps4-jwm-xdgmenu.sh" 2>/dev/null || true
cp -f "$0" /usr/local/sbin/restore-jwm-start-menu-ps4.sh 2>/dev/null || true
# Keep wrapper next to this script for HDD/self-copy layouts
cp -f /usr/local/bin/ps4-jwm-xdgmenu /usr/local/sbin/ps4-jwm-xdgmenu.sh 2>/dev/null || true

patch_one() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-startmenu-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true

  # Remove prior favorites block
  sed -i '/<!-- PS4-START-FAVORITES-BEGIN -->/,/<!-- PS4-START-FAVORITES-END -->/d' "$f" 2>/dev/null || true

  # Restore Applications Include (replace disabled comment OR old bare xdgmenumaker)
  if grep -q 'xdgmenumaker disabled' "$f"; then
    sed -i 's|<!-- xdgmenumaker disabled: breaks JWM XML on psxitarch -->|<!-- PS4-APPS-MENU --><Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>|' "$f"
  elif grep -q 'Include>exec: xdgmenumaker' "$f"; then
    sed -i 's|<Include>exec: xdgmenumaker[^<]*</Include>|<Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>|' "$f"
  elif ! grep -q 'ps4-jwm-xdgmenu' "$f"; then
    # Insert after first Separator following Text Editor / Bluetooth block
    if grep -q '<Separator/>' "$f"; then
      sed -i '0,/<Separator\/>/s|<Separator/>|<Separator/>\n\n        <!-- PS4-APPS-MENU --><Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>\n|' "$f"
    fi
  fi

  # Insert favorites after Bluetooth (or after Text Editor) inside RootMenu onroot=12
  if grep -q 'ps4-bluetooth-gui' "$f"; then
    # shellcheck disable=SC2016
    python3 - "$f" <<'PY'
import sys
path = sys.argv[1]
text = open(path, encoding="utf-8", errors="replace").read()
fav = """        <!-- PS4-START-FAVORITES-BEGIN -->
        <Program icon="firefox.svg" label="Firefox">/usr/bin/firefox</Program>
        <Program icon="discord.svg" label="Discord">/home/psxita/.local/bin/discord</Program>
        <Program icon="utilities-terminal.svg" label="Cursor">/usr/local/bin/ps4-cursor</Program>
        <Program icon="chromium.svg" label="Chrome">/usr/local/bin/ps4-chrome-lowmem</Program>
        <Program icon="applications-games.svg" label="Battle.net">/home/psxita/.local/bin/battlenet</Program>
        <Program icon="applets-screenshooter.svg" label="Lightshot">/usr/local/bin/lightshot</Program>
        <Program icon="steam.svg" label="Steam">/usr/bin/steam-runtime</Program>
        <Program icon="lutris.svg" label="Lutris">lutris</Program>
        <!-- PS4-START-FAVORITES-END -->
"""
if "PS4-START-FAVORITES-BEGIN" in text:
    open(path, "w", encoding="utf-8").write(text)
    print("favorites already present", path)
    raise SystemExit(0)
needle = 'ps4-bluetooth-gui</Program>'
idx = text.find(needle)
if idx < 0:
    needle = 'label="Text Editor">leafpad</Program>'
    idx = text.find(needle)
if idx < 0:
    print("no insert point", path)
    raise SystemExit(0)
end = idx + len(needle)
text = text[:end] + "\n\n" + fav + text[end:]
open(path, "w", encoding="utf-8").write(text)
print("favorites inserted", path)
PY
  fi

  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_one "$j"
done

chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Validate
export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
if command -v jwm >/dev/null; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    jwm -p -f "$H/.jwmrc" >/tmp/ps4-jwm-parse.log 2>&1 && echo "jwm -p OK" || {
    echo "jwm -p FAIL:" >&2
    cat /tmp/ps4-jwm-parse.log >&2 || true
  }
fi

# Soft restart
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    jwm -restart >/tmp/ps4-jwm-restart.log 2>&1 || true
fi

echo "OK — start menu: favorites + Applications (ps4-jwm-xdgmenu)"
exit 0

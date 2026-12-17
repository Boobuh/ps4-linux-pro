#!/usr/bin/env bash
# Restore compact JWM start menu (saved-default shape):
#   Terminal / File Manager / Bluetooth + favorites
#   Applications ▸ (xdg categories nested — not dumped top-level)
#   Language / Jwm Config / power
# NEVER flatten xdg categories into RootMenu (that made a full-height mess).
set -euo pipefail
# shellcheck source=/usr/local/sbin/ps4-jwmrc-safe-sed.sh
source /usr/local/sbin/ps4-jwmrc-safe-sed.sh 2>/dev/null || true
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
cp -f /usr/local/bin/ps4-jwm-xdgmenu /usr/local/sbin/ps4-jwm-xdgmenu.sh 2>/dev/null || true

patch_one() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-startmenu-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  python3 - "$f" <<'PY'
import re, sys
from pathlib import Path
path = Path(sys.argv[1])
t = path.read_text(encoding="utf-8", errors="replace")
NEW = '''    <!-- The root menu. -->
    <RootMenu onroot="8">
        <Program icon="lxterminal.svg" label="Terminal">lxterminal</Program>
        <Program icon="thunar.svg" label="File Manager">pcmanfm</Program>
        <Program icon="blueman.svg" label="Bluetooth devices">/usr/local/bin/ps4-bluetooth-gui</Program>

        <!-- PS4-START-FAVORITES-BEGIN -->
        <Program icon="firefox.svg" label="Firefox">/usr/bin/firefox</Program>
        <Program icon="discord.svg" label="Discord">/home/psxita/.local/bin/discord</Program>
        <Program icon="utilities-terminal.svg" label="Cursor">/usr/local/bin/ps4-cursor</Program>
        <Program icon="chromium.svg" label="Chrome">/usr/local/bin/ps4-chrome-lowmem</Program>
        <Program icon="battlenet.png" label="Battle.net">/home/psxita/.local/bin/battlenet</Program>
        <Program icon="applets-screenshooter.svg" label="Lightshot">/usr/local/bin/lightshot</Program>
        <Program icon="steam.svg" label="Steam">/usr/bin/steam-runtime</Program>
        <Program icon="lutris.svg" label="Lutris">lutris</Program>
        <!-- PS4-START-FAVORITES-END -->

        <Separator/>

        <!-- PS4-APPS-MENU-BEGIN -->
        <Menu icon="applications-other.svg" label="Applications">
        <Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>
        </Menu>
        <!-- PS4-APPS-MENU-END -->

        <Separator/>

        <Menu icon="accessories-character-map.svg" label="Language">
        <Program icon="preferences-desktop-locale.svg" label="System Language">lang-config</Program>
        <Program icon="preferences-desktop-keyboard-shortcuts.svg" label="Keyboard Layout">layout-config</Program>
        </Menu>

        <Separator/>

        <Menu icon="jwm-blue.svg" label="Jwm Config">
        <Program icon="preferences-desktop-wallpaper.svg" label="Desktop ON/OFF">no-desktop</Program>
        <Program icon="psxita-tray.png" label="Config Menu">leafpad /home/psxita/.jwmrc</Program>
        <Restart label="Refresh menu" icon="reload.svg"/>
        <!-- PS4-SAFE-DEFAULT-RESTORE -->
        <Program icon="reload.svg" label="Restore safe desktop">sudo /usr/local/sbin/restore-jwm-safe-default-ps4.sh</Program>
        <!-- /PS4-SAFE-DEFAULT-RESTORE -->
        <!-- PS4-ALIGN-SUBMENU-BEGIN -->
        <Menu icon="view-grid.svg" label="Align Icons">
        <Program icon="object-flip-horizontal.svg" label="Horizontally">/usr/local/sbin/ps4-align-desktop-icons.sh horizontal</Program>
        <Program icon="object-flip-vertical.svg" label="Vertically">/usr/local/sbin/ps4-align-desktop-icons.sh vertical</Program>
        </Menu>
        <!-- PS4-ALIGN-SUBMENU-END -->
        </Menu>

        <Separator/>

        <Exit label="Logout" confirm="true" icon="system-log-out.svg"/>
        <Program icon="system-reboot.svg" label="Return to ORBIS OS">/usr/local/sbin/ps4-shutdown-with-splash.sh reboot</Program>
        <Program icon="system-shut-down.svg" label="Turn off PS4">/usr/local/sbin/ps4-shutdown-with-splash.sh poweroff</Program>

    </RootMenu>
'''
m = re.search(r"<!-- The root menu\. -->\s*<RootMenu onroot=\"8\">.*?</RootMenu>", t, re.S)
if not m:
    m = re.search(r"<RootMenu onroot=\"8\">.*?</RootMenu>", t, re.S)
    if not m:
        print("no RootMenu 8", path)
        raise SystemExit(0)
    t = t[: m.start()] + NEW.replace("    <!-- The root menu. -->\n", "") + t[m.end() :]
else:
    t = t[: m.start()] + NEW + t[m.end() :]
path.write_text(t, encoding="utf-8")
print("patched", path)
PY
  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_one "$j"
done

chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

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

if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    jwm -restart >/tmp/ps4-jwm-restart.log 2>&1 || true
fi

# Refresh saved default + status
if [[ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot "$U" || true
  /usr/local/sbin/ps4-jwmrc-failsafe.sh status "$U" || true
fi

echo "OK — compact start menu: favorites + Applications submenu"
exit 0

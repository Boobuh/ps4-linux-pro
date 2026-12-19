#!/usr/bin/env bash
# Install locked tray order: R→L sound, bluetooth, wifi, lightshot, language.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
for d in "$SCRIPT_DIR" /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall; do
  [[ -f "$d/ps4-tray-order-lock.sh" ]] && SCRIPT_DIR=$d && break
done

echo "=== enable-tray-order $(date -Is 2>/dev/null || date) ==="

install -m755 "$SCRIPT_DIR/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
install -m755 "$SCRIPT_DIR/ps4-lightshot-tray-applet.py" /usr/local/bin/ps4-lightshot-tray-applet.py
install -m755 "$SCRIPT_DIR/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py 2>/dev/null || true
install -m755 "$0" /usr/local/sbin/enable-tray-order-ps4.sh 2>/dev/null || true

# User unit: restart once on failure; watch heals empty Dock after races.
UNIT_SRC="$SCRIPT_DIR/ps4-tray-order-lock.service"
UNIT_DST_SYS=/etc/xdg/systemd/user/ps4-tray-order-lock.service
UNIT_DST_USER="$H/.config/systemd/user/ps4-tray-order-lock.service"
if [[ -f "$UNIT_SRC" ]]; then
  install -D -m644 "$UNIT_SRC" "$UNIT_DST_SYS"
  mkdir -p "$H/.config/systemd/user"
  install -D -m644 "$UNIT_SRC" "$UNIT_DST_USER"
  chown -R "$U:$U" "$H/.config/systemd/user" 2>/dev/null || true
  # Reload as user when possible
  runuser -u "$U" -- systemctl --user daemon-reload 2>/dev/null || true
  runuser -u "$U" -- systemctl --user enable ps4-tray-order-lock.service 2>/dev/null || true
fi

HDD=/ps4hdd/system/boot
mkdir -p "$HDD" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-tray-order-lock.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/bin/ps4-lightshot-tray-applet.py "$HDD/" 2>/dev/null || true
[[ -f "$UNIT_SRC" ]] && cp -f "$UNIT_SRC" "$HDD/" 2>/dev/null || true

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  python3 - "$f" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
if "</JWM>" not in t:
    raise SystemExit(0)
# Lightshot: Dock applet only (no TrayButton — must sit in locked Dock order)
t = re.sub(
    r"<!-- PS4-LIGHTSHOT-BEGIN -->.*?<!-- PS4-LIGHTSHOT-END -->",
    "<!-- PS4-LIGHTSHOT-BEGIN --><!-- tray via ps4-lightshot-tray-applet.py --><!-- PS4-LIGHTSHOT-END -->",
    t,
    count=1,
    flags=re.S,
)
# Keep Print bindings
# Startup: ONLY order-lock once — never pre-start lightshot/kb/lan/wifi/pasystray
# (early Dock plugs race the lock → 3–4 visible reorder attempts).
t = re.sub(r"\s*/usr/local/sbin/ps4-tray-order-lock\.sh[^<\n]*&amp;\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-lightshot-tray-applet\.py &amp;\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-lightshot-tray(&amp;|&)?\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-kb-tray(?:-applet\.py)?(&amp;|&)?\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-lan-tray(-applet\.py)?(&amp;|&)?\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-wifi-tray(-applet\.py)?(&amp;|&)?\s*", "\n", t)
t = re.sub(r"\s*/usr/local/bin/ps4-pasystray(&amp;|&)?\s*", "\n", t)
t = re.sub(r"\s*(/usr/bin/)?nm-applet(&amp;|&)?\s*", "\n", t)
t = re.sub(
    r"[^\n]*/usr/local/sbin/ps4-tray-order-lock\.sh[^\n]*&amp;",
    "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;",
    t,
)
if "/usr/local/bin/ps4-kb-tray &amp;" not in t and "<StartupCommand>" in t:
    if "ps4-kb-layout.sh apply-default" in t:
        t = t.replace(
            "ps4-kb-layout.sh apply-default &amp;",
            "ps4-kb-layout.sh apply-default &amp;\n           /usr/local/bin/ps4-kb-tray &amp;",
            1,
        )
    else:
        t = t.replace(
            "</StartupCommand>",
            "           /usr/local/bin/ps4-kb-tray &amp;\n    </StartupCommand>",
            1,
        )
if "ps4-tray-order-lock.sh once" not in t and "<StartupCommand>" in t:
    if "/usr/local/bin/ps4-kb-tray &amp;" in t:
        t = t.replace(
            "/usr/local/bin/ps4-kb-tray &amp;",
            "/usr/local/bin/ps4-kb-tray &amp;\n       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;",
            1,
        )
    else:
        t = t.replace(
            "</StartupCommand>",
            "       /usr/local/sbin/ps4-tray-order-lock.sh once &amp;\n    </StartupCommand>",
            1,
        )
p.write_text(t, encoding="utf-8")
print("patched", p)
PY
}

for j in "$H/.jwmrc" "$H"/.jwmrc-en_US "$H"/.jwmrc-uk_UA \
         "$H"/.jwmrc-de_DE "$H"/.jwmrc-es_ES "$H"/.jwmrc-fr_FR "$H"/.jwmrc-it_IT; do
  patch_jwmrc "$j"
done

SAFE="$H/.ps4-linux-pro-ui-safe"
mkdir -p "$SAFE"
cp -a "$H/.jwmrc" "$SAFE/.jwmrc"
cp -a "$H/.jwmrc" /usr/local/share/ps4-linux-pro/jwmrc-safe-default.xml
cp -a "$H/.jwmrc" "$HDD/jwmrc-safe-default.xml" 2>/dev/null || true
REPO_ASSET=/home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml
[[ -f "$REPO_ASSET" ]] && cp -a "$H/.jwmrc" "$REPO_ASSET" || true
chown -R "$U:$U" "$H/.jwmrc" "$H"/.jwmrc-* "$SAFE" 2>/dev/null || true

# Live apply — NO jwm -restart (that races tray). One ordered embed only.
export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do [[ -f $a ]] && AUTH=$a && break; done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
pkill -u "$(id -u "$U")" -f 'ps4-tray-order-lock.sh' 2>/dev/null || true
sleep 0.3
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} \
  XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
  DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$(id -u "$U")"/bus \
  bash -c 'nohup /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 &'

echo "OK — tray order via lock only (L→R language|lightshot|wifi|lan|bluetooth|sound)"

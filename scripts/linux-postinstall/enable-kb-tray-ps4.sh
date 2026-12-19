#!/usr/bin/env bash
# Tray language switcher: single GTK EN/UA applet (same single-instance rule as sound).
# NEVER JWM TrayButton for language — that doubles the icon with the applet.
# NEVER systemd --user unit alongside JWM StartupCommand.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# shellcheck source=/usr/local/sbin/ps4-jwmrc-safe-sed.sh
source /usr/local/sbin/ps4-jwmrc-safe-sed.sh 2>/dev/null || true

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
mkdir -p "$HDD" "$ICONDIR" /usr/local/bin 2>/dev/null || true
cp -f "$DEST" "$HDD/ps4-kb-layout.sh" 2>/dev/null || true
cp -f /usr/local/sbin/enable-kb-tray-ps4.sh "$HDD/" 2>/dev/null || true

# Ship EN/UA text icons
for lab in en ua; do
  for src in \
    "${SCRIPT_DIR}/assets/tray/ps4-kb-tray-${lab}.png" \
    /usr/local/share/icons/ps4-kb-tray-${lab}.png \
    "$HDD/ps4-kb-tray-${lab}.png"
  do
    [[ -f "$src" ]] || continue
    cp -f "$src" "$ICONDIR/ps4-kb-tray-${lab}.png" 2>/dev/null || true
    cp -f "$src" /usr/local/share/icons/ps4-kb-tray-${lab}.png 2>/dev/null || true
    cp -f "$src" "$HDD/ps4-kb-tray-${lab}.png" 2>/dev/null || true
    break
  done
done
rm -f "$ICONDIR/ps4-kb-tray.svg" /usr/local/share/icons/ps4-kb-tray.svg 2>/dev/null || true
if [[ -f "$ICONDIR/ps4-kb-tray-en.png" ]]; then
  cp -f "$ICONDIR/ps4-kb-tray-en.png" "$ICONDIR/ps4-kb-tray.png" 2>/dev/null || true
fi
chown -R "$U:$U" "$H/.icons" 2>/dev/null || true

# Single-instance wrapper + applet (sound pattern)
if [[ -f "${SCRIPT_DIR}/ps4-kb-tray-applet.py" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py
fi
if [[ -f "${SCRIPT_DIR}/ps4-kb-tray.sh" ]]; then
  install -m755 "${SCRIPT_DIR}/ps4-kb-tray.sh" /usr/local/bin/ps4-kb-tray
else
  cat >/usr/local/bin/ps4-kb-tray <<'WRAP'
#!/bin/bash
set -euo pipefail
uid="$(id -u)"
[[ -x /usr/local/bin/ps4-kb-tray-applet.py ]] || exit 0
pgrep -u "$uid" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 && exit 0
lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-kb-tray.lock"
exec 9>"$lock"
flock -n 9 || exit 0
pgrep -u "$uid" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 && exit 0
exec /usr/local/bin/ps4-kb-tray-applet.py "$@"
WRAP
  chmod 755 /usr/local/bin/ps4-kb-tray
fi
cp -f /usr/local/bin/ps4-kb-tray "$HDD/" 2>/dev/null || true
cp -f /usr/local/bin/ps4-kb-tray-applet.py "$HDD/" 2>/dev/null || true

# Kill duplicate launch paths
systemctl --global disable ps4-kb-tray-applet.service 2>/dev/null || true
rm -f /etc/systemd/user/ps4-kb-tray-applet.service /etc/xdg/systemd/user/ps4-kb-tray-applet.service 2>/dev/null || true
runuser -u "$U" -- systemctl --user disable --now ps4-kb-tray-applet.service 2>/dev/null || true

patch_jwmrc() {
  local f=$1
  [[ -f "$f" ]] || return 0
  cp -a "$f" "$f.bak-kb-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  python3 - "$f" <<'PY' || true
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
t = re.sub(
    r"<!-- PS4-KB-BEGIN -->.*?<!-- PS4-KB-END -->",
    "<!-- PS4-KB-BEGIN --><!-- tray via ps4-kb-tray (single instance) --><!-- PS4-KB-END -->",
    t,
    count=1,
    flags=re.S,
)
if "PS4-KB-BEGIN" not in t and "</Tray>" in t:
    t = t.replace(
        "</Tray>",
        "        <!-- PS4-KB-BEGIN --><!-- tray via ps4-kb-tray (single instance) --><!-- PS4-KB-END -->\n    </Tray>",
        1,
    )
# Language switcher (ps4-kb-tray) is the ONLY Dock StatusIcon and MUST be prebooted
# in <StartupCommand> (matches golden jwmrc-default.xml and ps4-tray-jwmrc-sot.py).
t = re.sub(r"^[ \t]*/usr/local/bin/ps4-kb-tray(?:-applet\.py)?[ \t]*&amp;[ \t]*\n", "", t, flags=re.M)
if "ps4-kb-layout.sh apply-default" not in t and "<StartupCommand>" in t:
    t = t.replace(
        "</StartupCommand>",
        "       /usr/local/bin/ps4-kb-layout.sh apply-default &amp;\n    </StartupCommand>",
        1,
    )
if "<StartupCommand>" in t and "/usr/local/bin/ps4-kb-tray &amp;" not in t:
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
if "PS4-KB-MENU-BEGIN" not in t and "</JWM>" in t:
    t = t.replace(
        "</JWM>",
        """
    <!-- PS4-KB-MENU-BEGIN -->
    <RootMenu onroot="9" height="24">
        <Program icon="ps4-kb-tray-en.png" label="English (US)">/usr/local/bin/ps4-kb-layout.sh us</Program>
        <Program icon="ps4-kb-tray-ua.png" label="Ukrainian">/usr/local/bin/ps4-kb-layout.sh ua</Program>
    </RootMenu>
    <!-- PS4-KB-MENU-END -->
</JWM>""",
        1,
    )
p.write_text(t, encoding="utf-8")
print("patched", p)
PY
  echo "patched $f"
}

for j in "$H/.jwmrc" "$H/.jwmrc-en_US" "$H/.jwmrc-uk_UA" "$H/.jwmrc-de_DE" \
         "$H/.jwmrc-es_ES" "$H/.jwmrc-fr_FR" "$H/.jwmrc-it_IT"; do
  patch_jwmrc "$j"
done
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Live prune: one language applet only
_pids=$(pgrep -u "$U" -f 'ps4-kb-tray-applet\.py' 2>/dev/null || true)
_keep=$(printf '%s\n' $_pids | awk 'NR==1{print; exit}')
for _p in $_pids; do
  [ -n "$_keep" ] && [ "$_p" = "$_keep" ] && continue
  kill -9 "$_p" 2>/dev/null || true
done

export DISPLAY=:0
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done
[[ -n "$AUTH" ]] && export XAUTHORITY="$AUTH"
/usr/local/bin/ps4-kb-layout.sh apply-default >/dev/null 2>&1 || true
# Language icon comes from tray SoT — do not start it here (order drift).
if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
    /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
fi

echo "OK — language tray via ps4-tray-order-lock SoT; no TrayButton / no user unit"
exit 0

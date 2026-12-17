#!/usr/bin/env bash
# Freeze current start-menu + tray as the golden restore point.
# Authority: ps4-jwmrc-failsafe.sh snapshot (validator = 2026-12-17 golden).
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
HDD=/ps4hdd/system/boot
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

echo "=== snapshot-jwm-tray-safe $(date -Is 2>/dev/null || date) ==="

# /ps4hdd may be RO mid-session — never abort the golden freeze for that
mount -o remount,rw /ps4hdd 2>/dev/null || true
install -d /usr/local/sbin /usr/local/bin /usr/local/share/ps4
install -d "$HDD" 2>/dev/null || true
_inst() {
  local src=$1 dest=$2 mode=${3:-755}
  [[ -f "$src" ]] || return 0
  [[ "$(readlink -f "$src" 2>/dev/null || echo "$src")" == \
     "$(readlink -f "$dest" 2>/dev/null || echo "$dest")" ]] && return 0
  install -m"$mode" "$src" "$dest"
}

_inst "$SCRIPT_DIR/ps4-jwmrc-failsafe.sh" /usr/local/sbin/ps4-jwmrc-failsafe.sh
_inst "$SCRIPT_DIR/ps4-tray.conf" /usr/local/share/ps4/ps4-tray.conf 644
_inst "$SCRIPT_DIR/ps4-tray-order-lock.sh" /usr/local/sbin/ps4-tray-order-lock.sh
_inst "$SCRIPT_DIR/ps4-tray-apply.sh" /usr/local/sbin/ps4-tray-apply.sh
_inst "$SCRIPT_DIR/ps4-tray-jwmrc-sot.py" /usr/local/sbin/ps4-tray-jwmrc-sot.py
_inst "$SCRIPT_DIR/ps4-tray-shortcut.sh" /usr/local/bin/ps4-tray-shortcut.sh
_inst "$SCRIPT_DIR/ps4-kb-layout.sh" /usr/local/bin/ps4-kb-layout.sh
_inst "$SCRIPT_DIR/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py
_inst "$SCRIPT_DIR/ps4-kb-tray.sh" /usr/local/bin/ps4-kb-tray

# Normalize live jwmrc to SoT wiring before snapshot
python3 /usr/local/sbin/ps4-tray-jwmrc-sot.py \
  "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT} 2>/dev/null || true

# Keep Ukrainian gothic mid-clock font if present / re-assert golden TrayStyle
python3 - <<PY
from pathlib import Path
import re
p = Path("$H/.jwmrc")
t = p.read_text(encoding="utf-8", errors="replace")
# Strip JWM Clock — overlay ps4-tray-clock owns mid-tray time (no full-tray redraw)
t = re.sub(r"[ \t]*<Clock\b[^>]*>.*?</Clock>\s*", "", t, flags=re.S)
if "PS4-TRAY-CLOCK-BEGIN" not in t:
    slot = (
        "        <!-- PS4-TRAY-CLOCK-BEGIN -->\n"
        "        <Spacer width=\"420\"/>\n"
        "        <!-- PS4-TRAY-CLOCK-END -->\n"
    )
    t2, n = __import__("re").subn(
        r"(<TaskList[^/]*/>\s*<Spacer\s*/>\s*)",
        r"\1" + slot,
        t,
        count=1,
        flags=__import__("re").S,
    )
    if n:
        t = t2
if "ps4-tray-clock" not in t:
    t = t.replace(
        "/usr/local/bin/ps4-kb-tray &amp;",
        "/usr/local/bin/ps4-kb-tray &amp;\n       /usr/local/bin/ps4-tray-clock &amp;",
        1,
    )
spec = "Yeseva One-21"
def traystyle(m):
    block = m.group(0)
    if re.search(r"<Font>", block):
        return re.sub(r"<Font>[^<]*</Font>", f"<Font>{spec}</Font>", block, count=1)
    return re.sub(r"(<TrayStyle[^>]*>)", rf"\1\n        <Font>{spec}</Font>", block, count=1)
t2, n = re.subn(r"<TrayStyle\b[^>]*>.*?</TrayStyle>", traystyle, t, count=1, flags=re.S)
if n:
    t = t2
p.write_text(t, encoding="utf-8")
print("TrayStyle font patches", n)
PY
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Ensure language StatusIcon is up before we call it golden
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -e $a ]] && AUTH=$a && break
done
if pgrep -x Xorg >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    XDG_RUNTIME_DIR=/run/user/"$(id -u "$U")" \
    /usr/local/bin/ps4-kb-layout.sh apply-default >/tmp/ps4-kb-layout-snapshot.log 2>&1 || true
fi

/usr/local/sbin/ps4-jwmrc-failsafe.sh install "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh status "$U" || true
/usr/local/sbin/ps4-tray-order-lock.sh status || true

cp -f /usr/local/sbin/ps4-jwmrc-failsafe.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/share/ps4/ps4-tray.conf "$HDD/" 2>/dev/null || true
for b in ps4-kb-layout.sh ps4-kb-tray ps4-kb-tray-applet.py ps4-tray-shortcut.sh \
         ps4-tray-order-lock.sh ps4-tray-jwmrc-sot.py; do
  [[ -e /usr/local/bin/$b ]] && cp -f "/usr/local/bin/$b" "$HDD/" 2>/dev/null || true
  [[ -e /usr/local/sbin/$b ]] && cp -f "/usr/local/sbin/$b" "$HDD/" 2>/dev/null || true
done
_inst "$0" /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
cp -f /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh "$HDD/" 2>/dev/null || true

echo "OK — golden Start/tray frozen. Restore: sudo ps4-jwmrc-failsafe.sh"
exit 0

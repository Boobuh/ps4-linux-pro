#!/usr/bin/env bash
# Mid-tray clock: gothic Yeseva One via OVERLAY (ps4-tray-clock).
# Weekday/month follow system language (/etc/locale.conf) — not forced uk_UA.
# NEVER installs JWM <Clock> — that redraws the whole tray every second and
# makes TaskList (Pcmanfm) blink (NEVER-AGAIN 2026-12-17).
set -euo pipefail
U="${SUDO_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
JWMRC="$H/.jwmrc"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
REPO_FONTS=
for d in \
  "$SCRIPT_DIR/../../assets/fonts/tray-clock" \
  /usr/local/share/fonts/ps4-tray-clock \
  /tmp/tray-clock-fonts; do
  [[ -d $d ]] || continue
  ls "$d"/*.ttf >/dev/null 2>&1 && REPO_FONTS=$d && break
done
FONT_DIR=/usr/local/share/fonts/ps4-tray-clock
FONT_SPEC="Yeseva One-21"

echo "=== enable-tray-clock-uk-gothic (overlay) $(date -Is 2>/dev/null || date) ==="

install -d "$FONT_DIR"
if [[ -n "$REPO_FONTS" ]]; then
  cp -f "$REPO_FONTS"/*.ttf "$FONT_DIR/"
fi
chmod 644 "$FONT_DIR"/*.ttf 2>/dev/null || true
fc-cache -f "$FONT_DIR" 2>/dev/null || true
fc-list | grep -qi 'Yeseva One' || {
  echo "FAIL: Yeseva One not in fontconfig" >&2
  exit 1
}

# Install overlay — wrap must be a real file (never symlink to .py).
install -m 755 "$SCRIPT_DIR/ps4-tray-clock.py" /usr/local/bin/ps4-tray-clock.py
rm -f /usr/local/bin/ps4-tray-clock
if [[ -f "$SCRIPT_DIR/ps4-tray-clock.sh" ]]; then
  install -m 755 "$SCRIPT_DIR/ps4-tray-clock.sh" /usr/local/bin/ps4-tray-clock
else
  printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-tray-clock.py "$@"' \
    >/usr/local/bin/ps4-tray-clock
  chmod 755 /usr/local/bin/ps4-tray-clock
fi

# Drop legacy forced-uk LC_TIME from .xprofile (clock follows system language).
XP="$H/.xprofile"
if [[ -f "$XP" ]]; then
  sed -i '/# PS4-TRAY-CLOCK-LOCALE/,/# PS4-TRAY-CLOCK-LOCALE-END/d' "$XP" 2>/dev/null || true
  chown "$U:$U" "$XP"
fi

[[ -f "$JWMRC" ]] || { echo "missing $JWMRC" >&2; exit 1; }

python3 - <<PY
from pathlib import Path
import re
p = Path("$JWMRC")
t = p.read_text(encoding="utf-8", errors="replace")
# Remove JWM Clock entirely
t = re.sub(r"[ \t]*<Clock\b[^>]*>.*?</Clock>\s*", "", t, flags=re.S)
slot = (
    "        <!-- PS4-TRAY-CLOCK-BEGIN -->\n"
    "        <Spacer width=\"420\"/>\n"
    "        <!-- PS4-TRAY-CLOCK-END -->\n"
)
if "PS4-TRAY-CLOCK-BEGIN" not in t:
    t2, n = re.subn(
        r"(<TaskList[^/]*/>\s*<Spacer\s*/>\s*)",
        r"\1" + slot,
        t,
        count=1,
        flags=re.S,
    )
    t = t2 if n else t
if "ps4-tray-clock" not in t:
    t = t.replace(
        "/usr/local/bin/ps4-kb-tray &amp;",
        "/usr/local/bin/ps4-kb-tray &amp;\n       /usr/local/bin/ps4-tray-clock &amp;",
        1,
    )
# NEVER put gothic on TrayStyle — JWM pager 1–4 uses TrayStyle Font.
# Clock face font is ps4-tray-clock.conf (Apple SF by default); pager = SF too.
tray_spec = "SF Pro Text-12"
def _font_patch(tag, spec):
    def _inner(m):
        block = m.group(0)
        if re.search(r"<Font>", block):
            return re.sub(r"<Font>[^<]*</Font>", f"<Font>{spec}</Font>", block, count=1)
        return re.sub(rf"(<{tag}[^>]*>)", rf"\1\n        <Font>{spec}</Font>", block, count=1)
    return _inner
t, n1 = re.subn(r"<TrayStyle\b[^>]*>.*?</TrayStyle>", _font_patch("TrayStyle", tray_spec), t, count=1, flags=re.S)
t, n2 = re.subn(r"<PagerStyle\b[^>]*>.*?</PagerStyle>", _font_patch("PagerStyle", tray_spec), t, count=1, flags=re.S)
print("TrayStyle/PagerStyle font ->", tray_spec, "patches", n1, n2)
p.write_text(t, encoding="utf-8")
PY
chown "$U:$U" "$JWMRC"

export DISPLAY="${DISPLAY:-:0}"
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done

# Restart overlay only (do not thrash jwm unless Clock still present)
pkill -u "$U" -f 'ps4-tray-clock.py' 2>/dev/null || true
sleep 0.2
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  /usr/local/bin/ps4-tray-clock >/tmp/ps4-tray-clock.log 2>&1 &
sleep 0.5

if grep -q '<Clock' "$JWMRC"; then
  echo "WARN: jwmrc still has <Clock> — soft-reload jwm to drop it"
  if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
    runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
      jwm -restart >/tmp/ps4-jwm-clock-overlay.log 2>&1 || true
    sleep 2
  fi
fi

pgrep -u "$U" -f 'ps4-tray-clock.py' >/dev/null && echo "OK — overlay clock + $FONT_SPEC" || {
  echo "FAIL overlay clock" >&2
  exit 1
}

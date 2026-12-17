#!/usr/bin/env bash
# Middle tray clock: Ukrainian (LC_TIME=uk_UA) + fancy display font via TrayStyle.
# JWM 2.3.7: <Font> inside <Clock> is invalid — Clock uses TrayStyle font.
# TaskListStyle keeps DejaVu for readable window titles.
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
# Yeseva One = ornate display with full Cyrillic (true Latin blackletter lacks UA glyphs)
# Size 21 = prior live 16 + ~30%
FONT_SPEC="Yeseva One-21"

echo "=== enable-tray-clock-uk-gothic $(date -Is 2>/dev/null || date) ==="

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

XP="$H/.xprofile"
touch "$XP"
sed -i '/# PS4-TRAY-CLOCK-LOCALE/,/# PS4-TRAY-CLOCK-LOCALE-END/d' "$XP" 2>/dev/null || true
cat >>"$XP" <<'EOF'
# PS4-TRAY-CLOCK-LOCALE
export LC_TIME=uk_UA.UTF-8
# PS4-TRAY-CLOCK-LOCALE-END
EOF
chown "$U:$U" "$XP"

[[ -f "$JWMRC" ]] || { echo "missing $JWMRC" >&2; exit 1; }

python3 - <<PY
from pathlib import Path
import re
p = Path("$JWMRC")
t = p.read_text(encoding="utf-8", errors="replace")
# Remove illegal Clock/Font children (JWM 2.3.7)
t = re.sub(r"(<Clock\b[^>]*>)\s*<Font>[^<]*</Font>\s*", r"\1", t)
t = re.sub(
    r"<Clock\b[^>]*>.*?</Clock>",
    '<Clock format="%A  %d %B %Y   %H:%M:%S"><Button mask="123">exec:xclock</Button></Clock>',
    t,
    count=1,
    flags=re.S,
)
spec = "$FONT_SPEC"
def traystyle(m):
    block = m.group(0)
    if re.search(r"<Font>", block):
        return re.sub(r"<Font>[^<]*</Font>", f"<Font>{spec}</Font>", block, count=1)
    return re.sub(r"(<TrayStyle[^>]*>)", rf"\1\n        <Font>{spec}</Font>", block, count=1)
t, n = re.subn(r"<TrayStyle\b[^>]*>.*?</TrayStyle>", traystyle, t, count=1, flags=re.S)
print("TrayStyle font ->", spec, "patches", n)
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

if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    jwm -exit >/dev/null 2>&1 || true
  sleep 1
  pgrep -u "$U" -x jwm >/dev/null 2>&1 && kill -9 $(pgrep -u "$U" -x jwm) || true
  sleep 0.4
fi
runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
  LANG="${LANG:-en_US.UTF-8}" LC_TIME=uk_UA.UTF-8 \
  /usr/bin/jwm >/tmp/jwm-uk-clock.log 2>&1 &
sleep 2
pgrep -u "$U" -x jwm >/dev/null && echo "OK — clock Ukrainian + $FONT_SPEC" || {
  echo "FAIL jwm" >&2
  exit 1
}

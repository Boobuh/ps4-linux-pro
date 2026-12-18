#!/usr/bin/env bash
# Apple SF for language EN/UA glyphs + JWM pager 1–4 (TrayStyle/PagerStyle).
# Mid-tray datetime stays on ps4-tray-clock.conf (also SF by default).
# Safe: file installs + soft jwm -reload only — no NM/USB/HDMI.
set -euo pipefail
U="${SUDO_USER:-psxita}"
H=$(getent passwd "$U" 2>/dev/null | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
JWMRC="$H/.jwmrc"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
SHARE=/usr/local/share/ps4
SAFE_ICONS="$SCRIPT_DIR/assets/psxitarch-safe-default/tray-icons"
TRAY_ICONS="$SCRIPT_DIR/assets/tray"
SPEC="SF Pro Text-12"
FONT_SH=
for c in "$SCRIPT_DIR/ps4-tray-clock-font.sh" /usr/local/sbin/ps4-tray-clock-font.sh; do
  [[ -x $c ]] && FONT_SH=$c && break
done

echo "=== enable-tray-apple-sf $(date -Is 2>/dev/null || date) ==="

# Ensure SF font present for JWM/Xft (reuse clock installer if available)
if [[ -n "$FONT_SH" ]]; then
  if ! fc-list ":family=SF Pro Text" family 2>/dev/null | grep -q . && \
     ! fc-list 2>/dev/null | grep -qiE 'SF Pro Text|\.SF NS|SFNS'; then
    for cand in \
      /usr/local/share/fonts/ps4-tray-clock/SFNS.ttf \
      /tmp/SFNS.ttf \
      "$SCRIPT_DIR/../../assets/fonts/tray-clock/SFNS.ttf"; do
      if [[ -f $cand ]]; then
        bash "$FONT_SH" install-apple "$cand" || true
        break
      fi
    done
  fi
fi

install -d "$SHARE" || true
for base in "$SAFE_ICONS" "$TRAY_ICONS" /usr/local/share/ps4-linux-pro/tray-icons /tmp; do
  [[ -d $base ]] || continue
  for f in ps4-kb-tray-en.png ps4-kb-tray-ua.png ps4-kb-tray.png ps4-lang-tray.png; do
    [[ -f $base/$f ]] || continue
    # Disk EIO mid-session: never abort the jwmrc font patch on icon copy fail
    install -m 644 "$base/$f" "$SHARE/$f" 2>/dev/null || \
      cp -f "$base/$f" "$SHARE/$f" 2>/dev/null || \
      echo "WARN: skip icon $base/$f (I/O?)" >&2
  done
done
# Live Dock StatusIcon paths often under share + user icons
install -d "$H/.local/share/ps4" "$H/.icons/jwm" 2>/dev/null || true
for f in ps4-kb-tray-en.png ps4-kb-tray-ua.png; do
  [[ -f $SHARE/$f ]] || continue
  install -m 644 -o "$U" -g "$U" "$SHARE/$f" "$H/.local/share/ps4/$f" 2>/dev/null || \
    cp -f "$SHARE/$f" "$H/.local/share/ps4/$f" 2>/dev/null || true
  install -m 644 -o "$U" -g "$U" "$SHARE/$f" "$H/.icons/jwm/$f" 2>/dev/null || \
    cp -f "$SHARE/$f" "$H/.icons/jwm/$f" 2>/dev/null || true
done

[[ -f "$JWMRC" ]] || { echo "FAIL: missing $JWMRC" >&2; exit 1; }
python3 - <<PY
from pathlib import Path
import re
p = Path("$JWMRC")
t = p.read_text(encoding="utf-8", errors="replace")
spec = "$SPEC"
for tag in ("TrayStyle", "PagerStyle"):
    def _inner(m, _spec=spec, _tag=tag):
        block = m.group(0)
        if re.search(r"<Font>", block):
            return re.sub(r"<Font>[^<]*</Font>", f"<Font>{_spec}</Font>", block, count=1)
        return re.sub(
            rf"(<{_tag}[^>]*>)",
            rf"\1\n        <Font>{_spec}</Font>",
            block,
            count=1,
        )
    t, k = re.subn(rf"<{tag}\b[^>]*>.*?</{tag}>", _inner, t, count=1, flags=re.S)
    print(f"{tag} font -> {spec} patches {k}")
p.write_text(t, encoding="utf-8")
PY
chown "$U:$U" "$JWMRC"

# Soft-reload kb-tray icons (no jwm -reload for language — StatusIcon picks up file)
pkill -u "$U" -f 'ps4-kb-tray' 2>/dev/null || true
sleep 0.2

export DISPLAY="${DISPLAY:-:0}"
AUTH=
for a in "$H/.Xauthority" /tmp/serverauth.*; do
  [[ -f $a ]] || continue
  AUTH=$a
  break
done

# Soft-reload jwm for pager font (timeout — never hang SSH on wedged reload)
if pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  timeout 8 runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    jwm -reload >/tmp/ps4-jwm-apple-sf.log 2>&1 || true
  sleep 1
fi
# Re-ensure kb-tray after reload
if [[ -x /usr/local/bin/ps4-kb-tray ]]; then
  runuser -u "$U" -- env DISPLAY=:0 ${AUTH:+XAUTHORITY="$AUTH"} HOME="$H" \
    /usr/local/bin/ps4-kb-tray >/tmp/ps4-kb-tray.log 2>&1 &
fi
# Font patch is the success criterion; jwm may already be down from disk/VT EIO
if grep -q "SF Pro Text" "$JWMRC" 2>/dev/null; then
  echo "OK — Apple SF in jwmrc ($SPEC); jwm=$(pgrep -u "$U" -x jwm >/dev/null && echo up || echo down)"
else
  echo "FAIL: jwmrc missing SF Pro Text" >&2
  exit 1
fi

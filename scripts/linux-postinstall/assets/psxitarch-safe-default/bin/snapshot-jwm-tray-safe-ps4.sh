#!/usr/bin/env bash
# Freeze current desktop + Start bar + tray as the golden restore point EVERYWHERE.
#
# Covers (Lightshot-proven live session):
#   - Start menu + tray (jwmrc, overlay clock, shortcuts, Dock language)
#   - Tray SoT conf + shortcut PNGs (good ink, not wireframe)
#   - Desktop: pcmanfm/libfm conf + desktop-items (positions, wallpaper, sort=none)
#   - Desktop RMB DES-EMA actions (Align Icons + Refresh UI)
#
# Authority: ps4-jwmrc-failsafe.sh snapshot (validator = golden).
# Restore:   sudo ps4-jwmrc-failsafe.sh  OR  sudo restore-jwm-safe-default-ps4.sh
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U="${1:-psxita}"
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
HDD=/ps4hdd/system/boot
H=$(getent passwd "$U" | cut -d: -f6)
[[ -n "$H" && -d "$H" ]] || H=/home/psxita
SAFE_HOME="$H/.ps4-linux-pro-ui-safe"
REPO_ASSET=/home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/assets/psxitarch-safe-default
CFGDIR="$H/.config/pcmanfm/default"

echo "=== snapshot-jwm-tray-safe $(date -Is 2>/dev/null || date) ==="

# /ps4hdd may be RO mid-session — never abort the golden freeze for that
mount -o remount,rw /ps4hdd 2>/dev/null || true
install -d /usr/local/sbin /usr/local/bin /usr/local/share/ps4 \
  /usr/local/share/ps4-linux-pro /usr/local/share/file-manager/actions
install -d "$HDD" "$HDD/tray-icons" "$HDD/file-manager-actions" \
  "$HDD/desktop-ui" 2>/dev/null || true
install -d "$SAFE_HOME" "$SAFE_HOME/tray-icons" "$SAFE_HOME/file-manager-actions" \
  "$SAFE_HOME/desktop-ui" "$SAFE_HOME/bin" 2>/dev/null || true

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
_inst "$SCRIPT_DIR/ps4-tray-normalize-shortcut-icons.py" /usr/local/sbin/ps4-tray-normalize-shortcut-icons.py
_inst "$SCRIPT_DIR/ps4-tray-shortcut.sh" /usr/local/bin/ps4-tray-shortcut.sh
_inst "$SCRIPT_DIR/ps4-kb-layout.sh" /usr/local/bin/ps4-kb-layout.sh
_inst "$SCRIPT_DIR/ps4-kb-tray-applet.py" /usr/local/bin/ps4-kb-tray-applet.py
_inst "$SCRIPT_DIR/ps4-kb-tray.sh" /usr/local/bin/ps4-kb-tray
_inst "$SCRIPT_DIR/ps4-tray-clock.py" /usr/local/bin/ps4-tray-clock.py
_inst "$SCRIPT_DIR/ps4-tray-clock-font.sh" /usr/local/sbin/ps4-tray-clock-font.sh
_inst "$SCRIPT_DIR/enable-tray-apple-sf-ps4.sh" /usr/local/sbin/enable-tray-apple-sf-ps4.sh
# Real shell wrapper — never symlink wrap→py (writing the launcher nukes the .py)
if [[ -f "$SCRIPT_DIR/ps4-tray-clock.sh" ]]; then
  _inst "$SCRIPT_DIR/ps4-tray-clock.sh" /usr/local/bin/ps4-tray-clock
else
  printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-tray-clock.py "$@"' \
    >/usr/local/bin/ps4-tray-clock
  chmod 755 /usr/local/bin/ps4-tray-clock
fi
_inst "$SCRIPT_DIR/ps4-start-easter-egg.py" /usr/local/bin/ps4-start-easter-egg.py
if [[ -f "$SCRIPT_DIR/ps4-start-easter-egg.sh" ]]; then
  _inst "$SCRIPT_DIR/ps4-start-easter-egg.sh" /usr/local/bin/ps4-start-easter-egg
else
  printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-start-easter-egg.py "$@"' \
    >/usr/local/bin/ps4-start-easter-egg
  chmod 755 /usr/local/bin/ps4-start-easter-egg
fi
_inst "$SCRIPT_DIR/ps4-desktop-refresh-ui.sh" /usr/local/sbin/ps4-desktop-refresh-ui.sh
_inst "$SCRIPT_DIR/enable-desktop-refresh-ui-ps4.sh" /usr/local/sbin/enable-desktop-refresh-ui-ps4.sh
_inst "$SCRIPT_DIR/enable-desktop-icon-align-ps4.sh" /usr/local/sbin/enable-desktop-icon-align-ps4.sh
_inst "$SCRIPT_DIR/restore-jwm-safe-default-ps4.sh" /usr/local/sbin/restore-jwm-safe-default-ps4.sh
_inst "$SCRIPT_DIR/ps4-ui-boot-heal.sh" /usr/local/sbin/ps4-ui-boot-heal.sh

# Normalize live jwmrc to SoT wiring before snapshot
python3 /usr/local/sbin/ps4-tray-jwmrc-sot.py \
  "$H/.jwmrc" "$H"/.jwmrc-{en_US,uk_UA,de_DE,es_ES,fr_FR,it_IT} 2>/dev/null || true

# Apple SF for pager TrayStyle/PagerStyle; mid-tray clock is Gtk overlay (own conf).
python3 - <<PY
from pathlib import Path
import re
p = Path("$H/.jwmrc")
t = p.read_text(encoding="utf-8", errors="replace")
# Strip JWM Clock — overlay ps4-tray-clock owns mid-tray time
t = re.sub(r"[ \t]*<Clock\b[^>]*>.*?</Clock>\s*", "", t, flags=re.S)
if "PS4-TRAY-CLOCK-BEGIN" not in t:
    slot = (
        "        <!-- PS4-TRAY-CLOCK-BEGIN -->\n"
        "        <Spacer width=\"420\"/>\n"
        "        <!-- PS4-TRAY-CLOCK-END -->\n"
    )
    t2, n = re.subn(
        r"(<TaskList[^/]*/>\s*<Spacer\s*/>\s*)",
        r"\1" + slot,
        t,
        count=1,
        flags=re.S,
    )
    if n:
        t = t2
if "ps4-tray-clock" not in t:
    t = t.replace(
        "/usr/local/bin/ps4-kb-tray &amp;",
        "/usr/local/bin/ps4-kb-tray &amp;\n       /usr/local/bin/ps4-tray-clock &amp;",
        1,
    )
# Pager 1–4 inherits TrayStyle Font on this JWM — Apple SF, NOT gothic clock.
# Mid-tray datetime is Gtk overlay (ps4-tray-clock) with its own conf.
spec = "SF Pro Text-12"
def traystyle(m):
    block = m.group(0)
    if re.search(r"<Font>", block):
        block = re.sub(r"<Font>[^<]*</Font>", f"<Font>{spec}</Font>", block, count=1)
    else:
        block = re.sub(r"(<TrayStyle[^>]*>)", rf"\1\n        <Font>{spec}</Font>", block, count=1)
    # Opaque tray bar (0.75 looked "missing" on purple wallpaper)
    if re.search(r"<Opacity>", block):
        block = re.sub(r"<Opacity>[^<]*</Opacity>", "<Opacity>1.0</Opacity>", block, count=1)
    else:
        block = re.sub(
            r"(</TrayStyle>)",
            r"        <Opacity>1.0</Opacity>\n    \1",
            block,
            count=1,
        )
    return block
t2, n = re.subn(r"<TrayStyle\b[^>]*>.*?</TrayStyle>", traystyle, t, count=1, flags=re.S)
if n:
    t = t2
def pagerstyle(m):
    block = m.group(0)
    if re.search(r"<Font>", block):
        return re.sub(r"<Font>[^<]*</Font>", f"<Font>{spec}</Font>", block, count=1)
    return re.sub(r"(<PagerStyle[^>]*>)", rf"\1\n        <Font>{spec}</Font>", block, count=1)
t3, n3 = re.subn(r"<PagerStyle\b[^>]*>.*?</PagerStyle>", pagerstyle, t, count=1, flags=re.S)
if n3:
    t = t3
p.write_text(t, encoding="utf-8")
print("TrayStyle font/opacity patches", n, "PagerStyle font patches", n3)
PY
chown "$U:$U" "$H"/.jwmrc* 2>/dev/null || true

# Desktop: never freeze sort=mtime (reshuffles icons after restore/refresh)
if [[ -f "$CFGDIR/desktop-items-0.conf" ]]; then
  python3 - "$CFGDIR/desktop-items-0.conf" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
out, seen = [], False
for line in t.splitlines(True):
    if line.startswith("sort="):
        out.append("sort=none;\n"); seen = True
    else:
        out.append(line)
if not seen and "[*]" in t:
    o2 = []
    for line in out:
        o2.append(line)
        if line.startswith("[*]"):
            o2.append("sort=none;\n")
    out = o2
p.write_text("".join(out), encoding="utf-8")
print("desktop-items sort=none")
PY
fi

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

# --- Freeze tray shortcut PNGs (live good ink) ---
ICON_NAMES=(
  ps4-lightshot.png ps4-wifi-tray.png ps4-lan-tray.png bluetooth-tray-white.png
  ps4-sound-tray.png ps4-kb-tray.png ps4-kb-tray-en.png ps4-kb-tray-ua.png
  ps4-lang-tray.png psxita-tray.png psxita-tray-start-active.png
)
for n in "${ICON_NAMES[@]}"; do
  src=
  for d in "$H/.icons/jwm" /usr/local/share/icons; do
    [[ -f "$d/$n" ]] && src="$d/$n" && break
  done
  [[ -n "$src" ]] || continue
  # NEVER-AGAIN: refuse crushed EN/UA (shape SoT — bold solid PNGs may be <600B)
  case "$n" in
    ps4-kb-tray-en.png|ps4-kb-tray-ua.png|ps4-kb-tray.png|ps4-lang-tray.png)
      sz=$(wc -c <"$src" | tr -d ' ')
      if [[ "$sz" -lt 200 ]]; then
        echo "WARN: skip freeze empty language glyph $src (${sz}B)" >&2
        continue
      fi
      if ! python3 - "$src" <<'PY' 2>/dev/null
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA")
xs, ys = [], []
bright = 0
for y in range(im.height):
    for x in range(im.width):
        r, g, b, a = im.getpixel((x, y))
        if a > 40 and r + g + b > 180:
            xs.append(x); ys.append(y); bright += 1
if not xs:
    raise SystemExit(1)
bw = max(xs) - min(xs) + 1
bh = max(ys) - min(ys) + 1
aspect = bw / max(1, bh)
ok = bh >= 18 and bw >= 24 and bright >= 180 and 1.15 <= aspect <= 2.6
raise SystemExit(0 if ok else 1)
PY
      then
        echo "WARN: skip freeze crushed language glyph $src (bad shape)" >&2
        continue
      fi
      ;;
  esac
  cp -f "$src" "$SAFE_HOME/tray-icons/$n"
  cp -f "$src" "$HDD/tray-icons/$n" 2>/dev/null || true
  install -m644 "$src" "/usr/local/share/ps4-linux-pro/tray-icons/$n" 2>/dev/null || \
    { mkdir -p /usr/local/share/ps4-linux-pro/tray-icons; cp -f "$src" "/usr/local/share/ps4-linux-pro/tray-icons/$n"; }
done

# --- Freeze desktop UI conf ---
for f in desktop-items-0.conf pcmanfm.conf; do
  [[ -f "$CFGDIR/$f" ]] || continue
  cp -a "$CFGDIR/$f" "$SAFE_HOME/desktop-ui/$f"
  cp -a "$CFGDIR/$f" "$HDD/desktop-ui/$f" 2>/dev/null || true
  cp -a "$CFGDIR/$f" "/usr/local/share/ps4-linux-pro/desktop-ui/$f" 2>/dev/null || \
    { mkdir -p /usr/local/share/ps4-linux-pro/desktop-ui; cp -a "$CFGDIR/$f" "/usr/local/share/ps4-linux-pro/desktop-ui/$f"; }
done
if [[ -f "$H/.config/libfm/libfm.conf" ]]; then
  cp -a "$H/.config/libfm/libfm.conf" "$SAFE_HOME/desktop-ui/libfm.conf"
  cp -a "$H/.config/libfm/libfm.conf" "$HDD/desktop-ui/libfm.conf" 2>/dev/null || true
fi

# --- Freeze Apple SF clock font conf (pager fonts live in jwmrc) ---
CLOCK_CONF="$H/.config/ps4/tray-clock.conf"
if [[ ! -f "$CLOCK_CONF" ]]; then
  install -d "$H/.config/ps4"
  printf '%s\n' \
    '# ps4-tray-clock — datetime font' \
    'family=SF Pro Text' \
    'size=17' \
    'pango=SF Pro Text Regular 17' >"$CLOCK_CONF"
  chown "$U:$U" "$CLOCK_CONF" "$H/.config/ps4" 2>/dev/null || true
fi
install -d "$SAFE_HOME/desktop-ui" /usr/local/share/ps4 2>/dev/null || true
cp -a "$CLOCK_CONF" "$SAFE_HOME/desktop-ui/tray-clock.conf"
cp -a "$CLOCK_CONF" "$HDD/desktop-ui/tray-clock.conf" 2>/dev/null || true
cp -a "$CLOCK_CONF" /usr/local/share/ps4/tray-clock.conf
cp -a "$CLOCK_CONF" /usr/local/share/ps4-linux-pro/desktop-ui/tray-clock.conf 2>/dev/null || \
  { mkdir -p /usr/local/share/ps4-linux-pro/desktop-ui; cp -a "$CLOCK_CONF" /usr/local/share/ps4-linux-pro/desktop-ui/tray-clock.conf; }

# --- Freeze desktop RMB actions (Align + Refresh UI) ---
if [[ -d "$H/.local/share/file-manager/actions" ]]; then
  cp -a "$H/.local/share/file-manager/actions/." "$SAFE_HOME/file-manager-actions/" 2>/dev/null || true
  cp -a "$H/.local/share/file-manager/actions/." "$HDD/file-manager-actions/" 2>/dev/null || true
  cp -a "$H/.local/share/file-manager/actions/." /usr/local/share/file-manager/actions/ 2>/dev/null || true
  mkdir -p /usr/local/share/ps4-linux-pro/file-manager-actions
  cp -a "$H/.local/share/file-manager/actions/." /usr/local/share/ps4-linux-pro/file-manager-actions/ 2>/dev/null || true
fi

# Official jwmrc + tray.conf snapshot to all restore tiers
/usr/local/sbin/ps4-jwmrc-failsafe.sh install "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh snapshot "$U"
/usr/local/sbin/ps4-jwmrc-failsafe.sh status "$U" || true
/usr/local/sbin/ps4-tray-order-lock.sh status || true

# Enrich manifest with desktop coverage
{
  echo "snapshot=$(date -Is 2>/dev/null || date)"
  echo "covers=start-menu,tray-sot,tray-icons-fluent,lang-statusicon,apple-sf-clock,apple-sf-pager,start-easter-egg,desktop-items,pcmanfm,libfm,fm-actions-align,fm-actions-refresh-ui,ui-boot-heal"
  echo "golden=2026-12-18"
  echo "label=golden-desktop-start-tray-apple-sf"
  echo "tray_icons=Segoe Fluent (MIT) via assets/tray + apply-fluent-tray-icons-ps4.sh"
  echo "clock=ps4-tray-clock overlay SF Pro Text 17 (tray-clock.conf); pager TrayStyle/PagerStyle=SF Pro Text-12; weekday/month from /etc/locale.conf"
  echo "start_egg=ps4-start-easter-egg X11 Map/Unmap PS logo while root menu open"
  echo "tray_opacity=1.0"
  echo "desktop_sort=none"
  echo "refresh_ui=DES-EMA ps4-refresh-ui.desktop → ps4-desktop-refresh-ui.sh"
  echo "restore=sudo /usr/local/sbin/ps4-jwmrc-failsafe.sh"
  echo "restore_alt=sudo /usr/local/sbin/restore-jwm-safe-default-ps4.sh"
  echo "resnapshot=sudo /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh"
} | tee "$SAFE_HOME/TRAY-SAFE-MANIFEST.txt" | tee "$HDD/TRAY-SAFE-MANIFEST.txt" >/dev/null 2>&1 \
  || cat >"$SAFE_HOME/TRAY-SAFE-MANIFEST.txt"

# Freeze helper binaries into SAFE_HOME/bin (restore can reinstall without repo)
for b in \
  ps4-tray-clock.py ps4-tray-clock ps4-kb-tray-applet.py ps4-kb-tray \
  ps4-kb-layout.sh ps4-start-easter-egg.py ps4-start-easter-egg \
  ps4-tray-shortcut.sh ps4-tray-order-lock.sh ps4-tray-jwmrc-sot.py \
  ps4-tray-normalize-shortcut-icons.py ps4-desktop-refresh-ui.sh \
  restore-jwm-safe-default-ps4.sh ps4-jwmrc-failsafe.sh ps4-ui-boot-heal.sh
do
  for d in /usr/local/bin /usr/local/sbin; do
    [[ -f "$d/$b" ]] || continue
    cp -f "$d/$b" "$SAFE_HOME/bin/$b"
    cp -f "$d/$b" "$HDD/$b" 2>/dev/null || true
    break
  done
done

# Repo asset tree (when shared/dev is mounted on console)
if [[ -d "$REPO_ASSET" ]]; then
  cp -a "$H/.jwmrc" "$REPO_ASSET/jwmrc-default.xml"
  cp -a /usr/local/share/ps4/ps4-tray.conf "$REPO_ASSET/ps4-tray.conf" 2>/dev/null || true
  cp -f "$SAFE_HOME/TRAY-SAFE-MANIFEST.txt" "$REPO_ASSET/TRAY-SAFE-MANIFEST.txt"
  mkdir -p "$REPO_ASSET/tray-icons" "$REPO_ASSET/desktop-ui" "$REPO_ASSET/file-manager-actions" "$REPO_ASSET/bin"
  cp -a "$SAFE_HOME/tray-icons/." "$REPO_ASSET/tray-icons/" 2>/dev/null || true
  cp -a "$SAFE_HOME/desktop-ui/." "$REPO_ASSET/desktop-ui/" 2>/dev/null || true
  cp -a "$SAFE_HOME/file-manager-actions/." "$REPO_ASSET/file-manager-actions/" 2>/dev/null || true
  cp -a "$SAFE_HOME/bin/." "$REPO_ASSET/bin/" 2>/dev/null || true
fi

cp -f /usr/local/sbin/ps4-jwmrc-failsafe.sh "$HDD/" 2>/dev/null || true
cp -f /usr/local/share/ps4/ps4-tray.conf "$HDD/" 2>/dev/null || true
for b in ps4-kb-layout.sh ps4-kb-tray ps4-kb-tray-applet.py ps4-tray-shortcut.sh \
         ps4-tray-order-lock.sh ps4-tray-jwmrc-sot.py ps4-tray-clock.py ps4-tray-clock \
         ps4-start-easter-egg.py ps4-start-easter-egg \
         ps4-desktop-refresh-ui.sh enable-desktop-refresh-ui-ps4.sh \
         enable-desktop-icon-align-ps4.sh restore-jwm-safe-default-ps4.sh \
         ps4-tray-normalize-shortcut-icons.py ps4-ui-boot-heal.sh; do
  [[ -e /usr/local/bin/$b ]] && cp -f "/usr/local/bin/$b" "$HDD/" 2>/dev/null || true
  [[ -e /usr/local/sbin/$b ]] && cp -f "/usr/local/sbin/$b" "$HDD/" 2>/dev/null || true
done
_inst "$0" /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh
cp -f /usr/local/sbin/snapshot-jwm-tray-safe-ps4.sh "$HDD/" 2>/dev/null || true
chown -R "$U:$U" "$SAFE_HOME" 2>/dev/null || true

echo "OK — golden desktop+Start+tray+datetime frozen everywhere."
echo "  safe:  $SAFE_HOME/ (.jwmrc tray-icons desktop-ui bin/)"
echo "  hdd:   $HDD/{jwmrc-safe-default.xml,tray-icons,desktop-ui,file-manager-actions}"
echo "  share: /usr/local/share/ps4-linux-pro/"
echo "Restore: sudo ps4-jwmrc-failsafe.sh   OR   sudo restore-jwm-safe-default-ps4.sh"
exit 0

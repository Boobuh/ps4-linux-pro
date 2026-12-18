#!/usr/bin/env bash
# Fix JWM boot spaghetti + invalid .jwmrc, quiet console so splash/desktop can show.
#
# From the TV screenshot:
#   JWM: invalid entity: "&" / "& polkit"
#   JWM: invalid tag in WindowStyle/TrayStyle: Text
#   Kernel audit/printk mixed on tty1 → unreadable columns
#   hidepid=invisible rejected on 5.4
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U=psxita
H=/home/$U
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
STOCK="$SCRIPT_DIR/assets/psxitarch-stock/jwmrc-en_US.xml"

echo "=== fix-jwm-console-ps4 $(date) ==="

mount -o remount,rw,errors=continue / 2>/dev/null || true
umask 022

# --- 1) Quiet kernel console (LOGGER-ONLY — never raise dmesg/printk for HDMI) ---
printf '1 4 1 7' >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 1 2>/dev/null || true
mkdir -p /etc/sysctl.d
# NEVER printk=6 here — that sorted after logger-only and reopened the HDMI audit cliff.
cat >/etc/sysctl.d/99-ps4-quiet-console.conf <<'EOF'
kernel.printk = 1 4 1 7
EOF
sysctl -p /etc/sysctl.d/99-ps4-quiet-console.conf 2>/dev/null || true

# Soften bootargs on next kexec (Orbis-side files if mounted)
for ba in /ps4hdd/system/boot/bootargs.txt /data/linux/boot/bootargs.txt /ps4hdd/linux/boot/bootargs.txt; do
  if [[ -f "$ba" ]]; then
    # Drop ignore_loglevel / earlyprintk / loglevel=7 → quiet readable console
    sed -i \
      -e 's/ignore_loglevel//g' \
      -e 's/earlyprintk//g' \
      -e 's/loglevel=7/loglevel=3/g' \
      -e 's/fbcon=nodefer/fbcon=defer/g' \
      "$ba"
    grep -q ' quiet' "$ba" || sed -i 's/$/ quiet/' "$ba"
    echo "quieted $ba"
  fi
done

# --- 2) hidepid ---
if [[ -x "$SCRIPT_DIR/fix-hidepid-ps4.sh" ]]; then
  bash "$SCRIPT_DIR/fix-hidepid-ps4.sh" || true
elif [[ -x /usr/local/sbin/fix-hidepid-ps4.sh ]]; then
  bash /usr/local/sbin/fix-hidepid-ps4.sh || true
fi

# --- 3) Sanitized .jwmrc (escape &, drop invalid <Text> for this JWM) ---
mkdir -p "$H"
backup="$H/.jwmrc.broken.$(date +%Y%m%d%H%M%S)"
[[ -f "$H/.jwmrc" ]] && cp -a "$H/.jwmrc" "$backup" || true

sanitize_jwmrc() {
  local src="$1" dest="$2"
  # Start from stock if present, else from current
  if [[ -f "$src" ]]; then
    cp -a "$src" "$dest"
  elif [[ -f "$H/.jwmrc" ]]; then
    cp -a "$H/.jwmrc" "$dest"
  else
    cat >"$dest" <<'MIN'
<?xml version="1.0"?>
<JWM>
  <StartupCommand>
    setxkbmap -layout us,ua -option grp:alt_shift_toggle &amp;
    pcmanfm --desktop &amp;
    xset s off &amp;
    xset -dpms &amp;
  </StartupCommand>
  <RootMenu onroot="12">
    <Program label="Terminal">lxterminal</Program>
    <Program label="File Manager">pcmanfm</Program>
    <Exit label="Logout" confirm="true"/>
    <Program label="Return to ORBIS">/usr/local/sbin/ps4-shutdown-with-splash.sh reboot</Program>
  </RootMenu>
  <Tray x="0" y="0" autohide="off">
    <TrayButton label="J">root:1</TrayButton>
    <TaskList maxwidth="256"/>
    <Dock/>
    <Clock format="%H:%M"/>
  </Tray>
  <WindowStyle>
    <Font>DejaVuSans-10</Font>
    <Width>4</Width>
    <Height>21</Height>
    <Foreground>#FFFFFF</Foreground>
    <Background>#192124</Background>
    <Outline>#192124</Outline>
  </WindowStyle>
  <FocusModel>sloppy</FocusModel>
  <SnapMode distance="10">border</SnapMode>
  <MoveMode>opaque</MoveMode>
  <ResizeMode>opaque</ResizeMode>
</JWM>
MIN
    return
  fi

  # Escape bare & in StartupCommand / shell backgrounds (not already &amp; &#)
  # Only replace & that is not start of entity
  python3 - "$dest" <<'PY' || true
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8", errors="replace").read()
# Remove invalid <Text>...</Text> (not valid in this JWM WindowStyle schema)
text = re.sub(r"[ \t]*<Text>.*?</Text>\s*", "", text, flags=re.I|re.S)
# Escape bare ampersands
text = re.sub(r"&(?!(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)", "&amp;", text)
# xdgmenumaker needs DISPLAY + & escaping — use durable wrapper (never disable)
text = text.replace(
    "<Include>exec: xdgmenumaker -n -i -f jwm</Include>",
    "<Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>",
)
text = text.replace(
    "<!-- xdgmenumaker disabled: breaks JWM XML on psxitarch -->",
    "<Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>",
)
text = text.replace(
    "<!-- xdgmenumaker disabled: breaks JWM XML entities on psxitarch -->",
    "<Include>exec: /usr/local/bin/ps4-jwm-xdgmenu</Include>",
)
open(path, "w", encoding="utf-8").write(text)
print("sanitized", path)
PY
}

if [[ -f "$STOCK" ]]; then
  sanitize_jwmrc "$STOCK" "$H/.jwmrc-en_US"
  cp -a "$H/.jwmrc-en_US" "$H/.jwmrc"
else
  sanitize_jwmrc "$H/.jwmrc" "$H/.jwmrc"
fi

# US+UA in startup if missing
if ! grep -q 'us,ua' "$H/.jwmrc" 2>/dev/null; then
  sed -i 's|setxkbmap[^<]*|setxkbmap -layout us,ua -option grp:alt_shift_toggle \&amp;|' "$H/.jwmrc" || true
fi

chown -R "$U:$U" "$H/.jwmrc" "$H/.jwmrc-en_US" 2>/dev/null || true

# Validate: jwm -p if available
if command -v jwm >/dev/null && [[ -f "$H/.jwmrc" ]]; then
  runuser -u "$U" -- jwm -p 2>/tmp/jwm-parse-check.log && echo "jwm -p OK" || {
    echo "jwm -p still failing — installing minimal .jwmrc" >&2
    sanitize_jwmrc "" "$H/.jwmrc"
    chown "$U:$U" "$H/.jwmrc"
  }
fi

# --- 4) startx: log to files, not tty1; clear screen; quiet printk ---
cat >"$H/.ps4-startx-once" <<'EOF'
#!/bin/bash
[[ -z ${DISPLAY:-} && $(tty 2>/dev/null) == /dev/tty1 ]] || return 0 2>/dev/null || exit 0
M=/run/user/$(id -u)/ps4-startx-attempted
mkdir -p "$(dirname "$M")" 2>/dev/null || M=/tmp/ps4-startx-attempted-$(id -u)
if [[ -f "$M" ]]; then
  echo "PS4: startx already attempted — see /tmp/startx.log /tmp/jwm.log"
  return 0 2>/dev/null || exit 0
fi
touch "$M"
# Quiet fbcon spam so splash/desktop aren't buried
echo 1 >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 1 2>/dev/null || true
clear 2>/dev/null || true
export XDG_DATA_HOME=/tmp/psxita-xdg/share
mkdir -p "$XDG_DATA_HOME/xorg" /tmp
# Optional splash paint before X
[[ -x /usr/local/sbin/ps4-boot-splash.sh ]] && /usr/local/sbin/ps4-boot-splash.sh start 2>/dev/null || true
# rtyker pattern: real Xorg, NEVER -logfile (wrap+logfile = elevated-privileges fatal)
_XBIN=
for _c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg; do
  [[ -x "$_c" ]] || continue
  case "$(head -c 4 "$_c" 2>/dev/null)" in $'\x7fELF') _XBIN=$_c; break ;; esac
done
# No vt/-keeptty without logind PAM seat (caused HDMI no-signal freeze).
if [[ -n "$_XBIN" ]]; then
  startx -- "$_XBIN" -nolisten tcp >/tmp/startx.log 2>/tmp/jwm.log
else
  startx >/tmp/startx.log 2>/tmp/jwm.log
fi
rc=$?
[[ -x /usr/local/sbin/ps4-boot-splash.sh ]] && /usr/local/sbin/ps4-boot-splash.sh stop-ok 2>/dev/null || true
if [[ $rc -ne 0 ]]; then
  echo "PS4: startx failed (rc=$rc). Formatted errors:"
  echo "-------- /tmp/jwm.log (tail) --------"
  tail -40 /tmp/jwm.log 2>/dev/null || true
  echo "-------- /tmp/Xorg.0.log (EE) --------"
  grep -E '\(EE\)|Fatal' /tmp/Xorg.0.log 2>/dev/null | tail -20 || true
fi
return 0 2>/dev/null || exit 0
EOF
chown "$U:$U" "$H/.ps4-startx-once"
chmod 0755 "$H/.ps4-startx-once"

# Ensure profile uses once-script, not naked startx
for pf in "$H/.bash_profile" "$H/.profile"; do
  [[ -f "$pf" ]] || continue
  sed -i 's/^[[:space:]]*startx/# startx/' "$pf" || true
  grep -q 'ps4-startx-once' "$pf" || echo '[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once' >>"$pf"
  chown "$U:$U" "$pf"
done

# xinitrc → jwm with stderr to file
if [[ -x /usr/bin/mate-session ]]; then
  printf '%s\n' 'exec mate-session' >"$H/.xinitrc"
else
  # Wrap jwm so warnings go to /tmp/jwm.log not the root window/tty
  cat >"$H/.xinitrc" <<'EOF'
#!/bin/sh
exec jwm >/tmp/jwm-session.log 2>&1
EOF
fi
chmod 755 "$H/.xinitrc"
chown "$U:$U" "$H/.xinitrc"

# xserverrc: real Xorg, no -logfile (wrap grantor if present)
if [[ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]]; then
  /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh "$U" || true
elif [[ -x /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh ]]; then
  bash /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh "$U" || true
else
  _XBIN=
  for _c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg; do
    [[ -x "$_c" ]] || continue
    case "$(head -c 4 "$_c" 2>/dev/null)" in $'\x7fELF') _XBIN=$_c; break ;; esac
  done
  if [[ -n "$_XBIN" ]]; then
    printf '%s\n' '#!/bin/sh' "exec $_XBIN -nolisten tcp \"\$@\"" >"$H/.xserverrc"
  else
    printf '%s\n' '#!/bin/sh' 'exec /usr/bin/X -nolisten tcp "$@"' >"$H/.xserverrc"
  fi
  chmod 755 "$H/.xserverrc"
  chown "$U:$U" "$H/.xserverrc"
  cp -f "$H/.xserverrc" /etc/X11/xinit/xserverrc
fi

echo "OK — JWM sanitized, console quieted, startx logs → /tmp/{startx,jwm,Xorg}*.log"
echo "Restart session: systemctl restart getty@tty1"

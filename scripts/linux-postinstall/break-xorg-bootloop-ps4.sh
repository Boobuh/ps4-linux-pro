#!/usr/bin/env bash
# BREAK the psxitarch startx boot-loop:
#   xauth: error in locking authority file /home/psxita/.Xauthority
#   (EE) Cannot move old log file ".../.local/share/xorg/Xorg.0.log" to "...old"
#
# Run as root from another TTY (Ctrl+Alt+F2) or after Ctrl+C on tty1.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run: sudo bash $0" >&2; exit 1; }

U=psxita
H=/home/$U

echo "=== break-xorg-bootloop-ps4 $(date) ==="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
if [[ -x "$SCRIPT_DIR/ps4-fix-xorg-wrap-devnull.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-fix-xorg-wrap-devnull.sh" "$U" || true
elif [[ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]]; then
  /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh "$U" || true
fi

# --- stop the loop ---
systemctl stop getty@tty1.service 2>/dev/null || true
pkill -9 -u "$U" -x startx 2>/dev/null || true
pkill -9 -u "$U" -x xinit 2>/dev/null || true
pkill -9 -x Xorg 2>/dev/null || true
pkill -9 -x X 2>/dev/null || true
sleep 0.5

# --- root MUST be RW ---
umask 000
mount -o remount,rw,errors=continue / 2>/dev/null || mount -o remount,rw / || true
if ! touch /etc/.ps4-loop-probe 2>/dev/null; then
  echo "FATAL: / still read-only — needs e2fsck of Arch.img from Orbis" >&2
  exit 10
fi
rm -f /etc/.ps4-loop-probe
# stop remount-ro loops
if grep -q 'errors=remount-ro' /etc/fstab 2>/dev/null; then
  sed -i 's/errors=remount-ro/errors=continue/g' /etc/fstab
fi
tune2fs -e continue "$(findmnt -n -o SOURCE /)" 2>/dev/null || true

# --- FULL perms via targeted fixer (NEVER chown -R — EXT4 spam) ---
if [[ -x "$SCRIPT_DIR/ps4-fix-permissions.sh" ]]; then
  bash "$SCRIPT_DIR/ps4-fix-permissions.sh" "$U" || true
elif [[ -x /usr/local/sbin/ps4-fix-permissions.sh ]]; then
  /usr/local/sbin/ps4-fix-permissions.sh "$U" || true
fi
mkdir -p "$H" "$H/.local/share/xorg" /tmp /var/log /tmp/psxita-xdg/share/xorg
chmod 1777 /tmp
chmod 0755 "$H"
chown "$U:$U" "$H" "$H/.local" "$H/.local/share" "$H/.local/share/xorg" \
  /tmp/psxita-xdg /tmp/psxita-xdg/share /tmp/psxita-xdg/share/xorg 2>/dev/null || true
# nuke every stale auth/log/lock that causes the loop
rm -f "$H"/.Xauthority "$H"/.Xauthority-* "$H"/.Xauthority-c "$H"/.Xauthority-l "$H"/.Xauthority-n
rm -f /tmp/serverauth.* /tmp/.X*-lock /tmp/.X11-unix/X*-lock
rm -f "$H"/.local/share/xorg/Xorg.*.log "$H"/.local/share/xorg/Xorg.*.log.old
rm -f /var/log/Xorg.*.log /var/log/Xorg.*.log.old /tmp/Xorg.*.log /tmp/Xorg.*.log.old
rm -f /tmp/psxita-xdg/share/xorg/Xorg.*.log /tmp/psxita-xdg/share/xorg/Xorg.*.log.old
install -m 600 -o "$U" -g "$U" /dev/null "$H/.Xauthority"
chmod 1777 "$H/.local/share/xorg" 2>/dev/null || chmod 0777 "$H/.local/share/xorg"

# Prove rename works in the EXACT path from the screenshot
touch "$H/.local/share/xorg/Xorg.0.log"
chown "$U:$U" "$H/.local/share/xorg/Xorg.0.log"
runuser -u "$U" -- mv -f "$H/.local/share/xorg/Xorg.0.log" "$H/.local/share/xorg/Xorg.0.log.old"
rm -f "$H/.local/share/xorg/Xorg.0.log.old"
echo "OK rename test in ~/.local/share/xorg"

# --- xserverrc: rtyker pattern — real Xorg, NEVER -logfile (wrap+logfile = fatal) ---
XBIN=
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg /usr/lib/xorg-server/Xorg; do
  [[ -x "$c" ]] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF') XBIN=$c; break ;;
  esac
done
if [[ -z "$XBIN" && -x /usr/bin/Xorg ]]; then
  case "$(head -c 4 /usr/bin/Xorg 2>/dev/null)" in
    $'\x7fELF') XBIN=/usr/bin/Xorg ;;
  esac
fi
mkdir -p /etc/X11/xinit
if [[ -n "$XBIN" ]]; then
  printf '%s\n' '#!/bin/sh' "# rtyker/ps4-linux-baikal: real Xorg, no -logfile" "exec $XBIN -nolisten tcp \"\$@\"" >"$H/.xserverrc"
else
  printf '%s\n' '#!/bin/sh' 'exec /usr/bin/X -nolisten tcp "$@"' >"$H/.xserverrc"
fi
chmod 0755 "$H/.xserverrc"
chown "$U:$U" "$H/.xserverrc"
cp -f "$H/.xserverrc" /etc/X11/xinit/xserverrc
chmod 0755 /etc/X11/xinit/xserverrc
# Remove poison never-again watcher
rm -f /usr/local/sbin/ps4-xorg-never-again-watch.sh 2>/dev/null || true

# Mate / jwm session
if [[ ! -f "$H/.xinitrc" ]] || ! grep -qE 'mate-session|jwm|startxfce|exec ' "$H/.xinitrc" 2>/dev/null; then
  if [[ -x /usr/bin/mate-session ]]; then
    printf '%s\n' 'exec mate-session' >"$H/.xinitrc"
  else
    printf '%s\n' 'exec /usr/bin/jwm' >"$H/.xinitrc"
  fi
  chown "$U:$U" "$H/.xinitrc"
fi

# --- STOP infinite startx loop in shell profiles ---
# Wrap: only one attempt per boot; on failure drop to shell (no respawn storm)
for profile in "$H/.bash_profile" "$H/.profile" "$H/.zprofile" "$H/.bashrc"; do
  [[ -f "$profile" ]] || continue
  if grep -q 'startx' "$profile" 2>/dev/null; then
    cp -a "$profile" "${profile}.ps4bak.$(date +%s)" || true
  fi
done

cat >"$H/.ps4-startx-once" <<'EOF'
#!/bin/bash
# Autostart X once per boot; never tight-loop on failure.
MARKER=/run/user/$(id -u)/ps4-startx-attempted
mkdir -p "$(dirname "$MARKER")" 2>/dev/null || MARKER=/tmp/ps4-startx-attempted-$(id -u)
if [[ -z ${DISPLAY:-} ]] && [[ "$(tty 2>/dev/null)" == /dev/tty1 ]]; then
  if [[ -f "$MARKER" ]]; then
    echo "PS4: startx already failed this boot — staying on tty (see /tmp/Xorg.0.log)"
    return 0 2>/dev/null || exit 0
  fi
  touch "$MARKER"
  export XDG_DATA_HOME=/tmp/psxita-xdg/share
  export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
  mkdir -p "$XDG_DATA_HOME/xorg"
  # NEVER -logfile on cmdline — Xorg.wrap elevated privileges fatal
  if startx; then
    rm -f "$MARKER"
  else
    echo "PS4: startx FAILED — not retrying. Run: sudo bash /ps4hdd/system/boot/break-xorg-bootloop-ps4.sh"
  fi
fi
EOF
chown "$U:$U" "$H/.ps4-startx-once"
chmod 0755 "$H/.ps4-startx-once"

# Install hook at end of bash_profile (replace bare startx)
if [[ -f "$H/.bash_profile" ]]; then
  # Comment out direct startx lines
  sed -i -E 's/^[[:space:]]*startx/\# startx (disabled — use .ps4-startx-once)/' "$H/.bash_profile" || true
  if ! grep -q 'ps4-startx-once' "$H/.bash_profile"; then
    printf '\n# PS4: single-shot startx (no boot-loop)\n[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once\n' >>"$H/.bash_profile"
  fi
  chown "$U:$U" "$H/.bash_profile"
else
  printf '%s\n' '[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once' >"$H/.bash_profile"
  chown "$U:$U" "$H/.bash_profile"
fi

# Same for .profile if it calls startx
if [[ -f "$H/.profile" ]] && grep -q startx "$H/.profile"; then
  sed -i -E 's/^[[:space:]]*startx/\# startx/' "$H/.profile" || true
  grep -q 'ps4-startx-once' "$H/.profile" || printf '\n[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once\n' >>"$H/.profile"
fi

# Persist early prep unit (targeted perms — NEVER chown -R)
mkdir -p /usr/local/sbin
if [[ -f "$SCRIPT_DIR/ps4-fix-permissions.sh" ]]; then
  install -m 0755 "$SCRIPT_DIR/ps4-fix-permissions.sh" /usr/local/sbin/ps4-fix-permissions.sh
fi
if [[ -f "$SCRIPT_DIR/ps4-xorg-log-prep.sh" ]]; then
  install -m 0755 "$SCRIPT_DIR/ps4-xorg-log-prep.sh" /usr/local/sbin/ps4-xorg-log-prep.sh
else
  cat >/usr/local/sbin/ps4-xorg-log-prep.sh <<'EOF'
#!/bin/bash
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
mount -o remount,rw,errors=continue / 2>/dev/null || true
[ -x /usr/local/sbin/ps4-fix-permissions.sh ] && /usr/local/sbin/ps4-fix-permissions.sh psxita || true
[ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ] && /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh psxita || true
exit 0
EOF
  chmod 0755 /usr/local/sbin/ps4-xorg-log-prep.sh
fi
/usr/local/sbin/ps4-xorg-log-prep.sh

cat >/etc/systemd/system/ps4-xorg-log-prep.service <<'EOF'
[Unit]
Description=PS4 prep Xorg logs/home BEFORE startx (kill boot-loop)
DefaultDependencies=no
After=local-fs.target
Before=getty@tty1.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-xorg-log-prep.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ps4-xorg-log-prep.service

# Bring network up if possible (so Mac can SSH)
systemctl start NetworkManager 2>/dev/null || true
systemctl start sshd 2>/dev/null || systemctl start ssh 2>/dev/null || true
dhcpcd 2>/dev/null || true

echo "=== restarting tty1 once (single startx attempt) ==="
rm -f /run/user/*/ps4-startx-attempted /tmp/ps4-startx-attempted-*
systemctl reset-failed getty@tty1.service 2>/dev/null || true
systemctl start getty@tty1.service

echo "OK — boot-loop broken. If desktop missing, check /tmp/Xorg.0.log"
ip -4 addr show 2>/dev/null | awk '/inet /{print}' | head -5 || true

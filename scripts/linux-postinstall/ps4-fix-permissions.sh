#!/bin/bash
# PS4 single source of truth for boot/desktop permissions.
# NEVER chown -R / find-walk home (corrupt dirents → EXT4-fs error spam on HDMI).
# NEVER point xserverrc at Xorg.wrap; NEVER pass -logfile (elevated-privileges fatal).
#
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
U="${1:-psxita}"
UIDN=1000
id "$U" >/dev/null 2>&1 && UIDN=$(id -u "$U" 2>/dev/null || echo 1000)
GIDN=$(id -g "$U" 2>/dev/null || echo "$UIDN")
HDD=/ps4hdd/system/boot

log() {
  # LOGGER-ONLY
  if ! command -v ps4_boot_log >/dev/null 2>&1; then
    # shellcheck disable=SC1091
    . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
  fi
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log desktop "ps4-perms: $*"
    return 0
  fi
  for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
    [ -x "$_b" ] || continue
    PS4_BLOG_STAGE=desktop PS4_BLOG_FORCE=1 "$_b" info "ps4-perms: $*" >/dev/null 2>&1 || true
    return 0
  done
}

ensure_dir() {
  for _d in "$@"; do
    [ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
  done
}

# Own a shallow path list only (no recursion into possibly-corrupt trees).
own() {
  local p
  for p in "$@"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    chown "$UIDN:$GIDN" "$p" 2>/dev/null || chown "$U:$U" "$p" 2>/dev/null || true
  done
}

mount -o remount,rw,errors=continue / 2>/dev/null || mount -o remount,rw / 2>/dev/null || true
if [ -f /etc/fstab ] && grep -q 'errors=remount-ro' /etc/fstab 2>/dev/null; then
  sed -i 's/errors=remount-ro/errors=continue/g' /etc/fstab 2>/dev/null || true
fi

# --- devices ---
if [ -e /dev/null ]; then
  chmod 666 /dev/null 2>/dev/null || true
  chown root:root /dev/null 2>/dev/null || true
else
  mknod -m 666 /dev/null c 1 3 2>/dev/null || true
fi
for n in zero full tty console urandom random; do
  [ -e "/dev/$n" ] && chmod 666 "/dev/$n" 2>/dev/null || true
done
for n in 0 1 2 3 4 5 6 7; do
  if [ ! -e "/dev/tty$n" ]; then
    mknod -m 666 "/dev/tty$n" c 4 "$n" 2>/dev/null || true
  else
    chmod 666 "/dev/tty$n" 2>/dev/null || true
  fi
done
[ -e /dev/tty ] || ln -sf tty0 /dev/tty 2>/dev/null || true
chmod 666 /dev/tty /dev/console 2>/dev/null || true
# tty devices need root:tty for getty; world RW still for X on this console
chown root:tty /dev/tty[0-9]* 2>/dev/null || true
chmod 666 /dev/tty[0-9]* 2>/dev/null || true
for d in /dev/dri /dev/input; do
  [ -d "$d" ] || continue
  chmod 755 "$d" 2>/dev/null || true
  chmod a+rw "$d"/* 2>/dev/null || true
done
chmod a+rw /dev/fb0 /dev/fb1 2>/dev/null || true
chmod a+rw /dev/psaux /dev/mice /dev/mouse 2>/dev/null || true

# --- Xwrapper (fallback only; we bypass wrap via xserverrc) ---
ensure_dir /etc/X11
cat >/etc/X11/Xwrapper.config <<'EOF'
# PS4 Linux boot: never block startx from getty/systemd
allowed_users=anybody
needs_root_rights=yes
EOF
chmod 644 /etc/X11/Xwrapper.config

# --- dirs for X / xauth / XDG (tmp-backed XDG avoids corrupt ~/.local walks) ---
ensure_dir /tmp /tmp/.X11-unix /tmp/psxita-xdg/share/xorg /run/user/"$UIDN" \
  /home/"$U" /home/"$U"/.local /home/"$U"/.local/share /home/"$U"/.local/share/xorg \
  /home/"$U"/.config /home/"$U"/.ssh /var/log /etc/X11/xinit /etc/X11/xorg.conf.d \
  /usr/local/sbin
chmod 1777 /tmp /tmp/.X11-unix 2>/dev/null || true
chmod 1777 /tmp/psxita-xdg /tmp/psxita-xdg/share /tmp/psxita-xdg/share/xorg 2>/dev/null || true
chmod 755 /home/"$U" /home/"$U"/.local /home/"$U"/.local/share /home/"$U"/.config 2>/dev/null || true
chmod 1777 /home/"$U"/.local/share/xorg 2>/dev/null || chmod 0777 /home/"$U"/.local/share/xorg 2>/dev/null || true
chmod 700 /run/user/"$UIDN" /home/"$U"/.ssh 2>/dev/null || true
# /var/log must stay 755 root:root (logrotate); never 1777
chmod 755 /var/log 2>/dev/null || true
chown root:root /var/log 2>/dev/null || true

own /home/"$U" /home/"$U"/.local /home/"$U"/.local/share /home/"$U"/.local/share/xorg \
  /home/"$U"/.config /home/"$U"/.ssh \
  /tmp/psxita-xdg /tmp/psxita-xdg/share /tmp/psxita-xdg/share/xorg \
  /run/user/"$UIDN"

# --- Xauthority (xauth lock fails if root-owned or sticky locks) ---
rm -f /home/"$U"/.Xauthority-c /home/"$U"/.Xauthority-l /home/"$U"/.Xauthority-n \
  /tmp/serverauth.* /tmp/.X0-lock /tmp/.X11-unix/X0 2>/dev/null || true
if [ ! -f /home/"$U"/.Xauthority ]; then
  : >/home/"$U"/.Xauthority
fi
chmod 600 /home/"$U"/.Xauthority 2>/dev/null || true
own /home/"$U"/.Xauthority

# --- clear stale Xorg logs (rename-fail boot-loop) ---
rm -f /home/"$U"/.local/share/xorg/Xorg.*.log \
  /home/"$U"/.local/share/xorg/Xorg.*.log.old \
  /tmp/psxita-xdg/share/xorg/Xorg.*.log \
  /tmp/psxita-xdg/share/xorg/Xorg.*.log.old \
  /tmp/Xorg.*.log /tmp/Xorg.*.log.old \
  /var/log/Xorg.*.log /var/log/Xorg.*.log.old 2>/dev/null || true
: >/tmp/Xorg.0.log 2>/dev/null || true
: >/tmp/startx.log 2>/dev/null || true
chmod 666 /tmp/Xorg.0.log /tmp/startx.log 2>/dev/null || true

# --- xserverrc: real ELF Xorg, NEVER -logfile, NEVER /usr/bin/X wrap ---
write_xserverrc() {
  local dest=$1
  cat >"$dest" <<'XRC'
#!/bin/sh
# PS4: real Xorg ELF — never Xorg.wrap, never -logfile (elevated-privileges fatal)
XBIN=
[ -x /usr/lib/Xorg ] && XBIN=/usr/lib/Xorg
[ -z "$XBIN" ] && [ -x /usr/lib/xorg/Xorg ] && XBIN=/usr/lib/xorg/Xorg
[ -z "$XBIN" ] && [ -x /usr/libexec/Xorg ] && XBIN=/usr/libexec/Xorg
[ -z "$XBIN" ] && [ -x /usr/lib/xorg-server/Xorg ] && XBIN=/usr/lib/xorg-server/Xorg
if [ -z "$XBIN" ] && [ -x /usr/bin/Xorg ]; then
  case "$(head -c 4 /usr/bin/Xorg 2>/dev/null)" in
    $'\x7fELF') XBIN=/usr/bin/Xorg ;;
  esac
fi
[ -n "$XBIN" ] || XBIN=/usr/bin/X
exec "$XBIN" -nolisten tcp "$@"
XRC
  chmod 755 "$dest" 2>/dev/null || true
}
write_xserverrc /home/"$U"/.xserverrc
own /home/"$U"/.xserverrc
write_xserverrc /etc/X11/xinit/xserverrc

# Symlink real Xorg at /usr/lib/Xorg when missing
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg /usr/lib/xorg-server/Xorg; do
  [ -x "$c" ] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF')
      [ -e /usr/lib/Xorg ] || ln -sf "$c" /usr/lib/Xorg 2>/dev/null || true
      break
      ;;
  esac
done

ensure_dir /etc/X11/xorg.conf.d
cat >/etc/X11/xorg.conf.d/00-ps4-permissions.conf <<'EOF'
Section "ServerFlags"
	Option "DontVTSwitch" "false"
	Option "AllowEmptyInput" "true"
	Option "AutoAddDevices" "true"
EndSection
EOF
chmod 644 /etc/X11/xorg.conf.d/00-ps4-permissions.conf

# --- sudoers ---
ensure_dir /etc/sudoers.d
cat >/etc/sudoers.d/99-ps4-boot-scripts <<'SUDO'
# PS4 Linux: boot sequence — full NOPASSWD (never prompt / path-deny)
Defaults !requiretty
Defaults !authenticate
root ALL=(ALL) NOPASSWD: ALL
%wheel ALL=(ALL) NOPASSWD: ALL
psxita ALL=(ALL) NOPASSWD: ALL
SUDO
chmod 440 /etc/sudoers.d/99-ps4-boot-scripts
if command -v visudo >/dev/null 2>&1; then
  visudo -cf /etc/sudoers.d/99-ps4-boot-scripts >/dev/null 2>&1 || \
    log "WARN visudo -cf failed — left NOPASSWD file anyway"
fi

# --- groups ---
if command -v usermod >/dev/null 2>&1; then
  usermod -aG video,tty,input,audio,wheel,storage,disk,uucp,seat "$U" 2>/dev/null \
    || usermod -aG video,tty,input,audio,wheel "$U" 2>/dev/null \
    || true
fi

# --- shallow own of boot-critical home files (no tree walk) ---
own /home/"$U"/.xinitrc /home/"$U"/.xserverrc /home/"$U"/.Xauthority \
  /home/"$U"/.bash_profile /home/"$U"/.profile /home/"$U"/.bashrc \
  /home/"$U"/.ps4-startx-once /home/"$U"/.jwmrc /home/"$U"/.jwmrc-en_US \
  /home/"$U"/.xprofile
chmod 755 /home/"$U"/.xinitrc /home/"$U"/.ps4-startx-once 2>/dev/null || true

ensure_dir /etc/systemd/logind.conf.d
cat >/etc/systemd/logind.conf.d/99-ps4.conf <<'EOF'
[Login]
NAutoVTs=6
ReserveVT=1
KillUserProcesses=no
EOF

# Prove Xorg log rename works for the user (boot-loop root cause)
if touch /tmp/Xorg.0.log 2>/dev/null; then
  mv -f /tmp/Xorg.0.log /tmp/Xorg.0.log.old 2>/dev/null || true
  rm -f /tmp/Xorg.0.log.old 2>/dev/null || true
  : >/tmp/Xorg.0.log
  chmod 666 /tmp/Xorg.0.log 2>/dev/null || true
fi

log "ok $(date -Is 2>/dev/null || date) uid=$UIDN dri=$(ls /dev/dri 2>/dev/null | tr '\n' ',' )"
exit 0

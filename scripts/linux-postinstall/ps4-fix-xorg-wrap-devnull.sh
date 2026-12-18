#!/bin/bash
# PS4 boot privilege grantor — thin wrapper around ps4-fix-permissions.sh.
# Kept as this filename because heal/initramfs/desktop-pre look for it.
# NEVER-AGAIN: Xorg.wrap "elevated privileges" / "Only console users" / /dev/null EACCES
# NEVER-AGAIN: chown -R home (EXT4-fs error spam).
#
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
U="${1:-psxita}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
for cand in \
  "$SCRIPT_DIR/ps4-fix-permissions.sh" \
  /usr/local/sbin/ps4-fix-permissions.sh \
  /ps4hdd/system/boot/ps4-fix-permissions.sh \
  /data/linux/boot/ps4-fix-permissions.sh
do
  if [ -f "$cand" ]; then
    exec /bin/bash "$cand" "$U"
  fi
done

# Fallback if permissions script not yet on disk (minimal — no chown -R)
umask 000
mount -o remount,rw,errors=continue / 2>/dev/null || true
[ -e /dev/null ] && chmod 666 /dev/null 2>/dev/null || mknod -m 666 /dev/null c 1 3 2>/dev/null || true
for _d in /etc/X11 /tmp /tmp/psxita-xdg/share/xorg /home/"$U"/.local/share/xorg /run/user/1000; do
  [ -e "$_d" ] || [ -d "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
done
printf '%s\n' 'allowed_users=anybody' 'needs_root_rights=yes' >/etc/X11/Xwrapper.config
chmod 1777 /tmp
chown 1000:1000 /home/"$U" /tmp/psxita-xdg /home/"$U"/.local /home/"$U"/.local/share \
  /home/"$U"/.local/share/xorg 2>/dev/null || true
cat >/home/"$U"/.xserverrc <<'XRC'
#!/bin/sh
XBIN=
[ -x /usr/lib/Xorg ] && XBIN=/usr/lib/Xorg
[ -z "$XBIN" ] && [ -x /usr/lib/xorg/Xorg ] && XBIN=/usr/lib/xorg/Xorg
[ -z "$XBIN" ] && [ -x /usr/libexec/Xorg ] && XBIN=/usr/libexec/Xorg
if [ -z "$XBIN" ] && [ -x /usr/bin/Xorg ]; then
  case "$(head -c 4 /usr/bin/Xorg 2>/dev/null)" in
    $'\x7fELF') XBIN=/usr/bin/Xorg ;;
  esac
fi
[ -n "$XBIN" ] || XBIN=/usr/bin/X
exec "$XBIN" -nolisten tcp "$@"
XRC
chmod 755 /home/"$U"/.xserverrc
chown 1000:1000 /home/"$U"/.xserverrc 2>/dev/null || true
cp -f /home/"$U"/.xserverrc /etc/X11/xinit/xserverrc 2>/dev/null || true
# LOGGER-ONLY
# shellcheck disable=SC1091
. /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
if command -v ps4_boot_log >/dev/null 2>&1; then
  ps4_boot_log desktop "ps4-priv: fallback-ok"
elif [ -x /usr/local/sbin/ps4-boot-log.sh ]; then
  PS4_BLOG_STAGE=desktop PS4_BLOG_FORCE=1 /usr/local/sbin/ps4-boot-log.sh info "ps4-priv: fallback-ok" >/dev/null 2>&1 || true
fi
exit 0

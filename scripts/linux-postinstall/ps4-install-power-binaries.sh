#!/bin/sh
# Install Orbis reboot + shutdown splash on every path that must survive sick rootfs.
# Copies to /tmp (tmpfs) so Ctrl+Alt+F2 / SSH can always run:
#   sudo bash /tmp/ps4-orbis-reboot.sh
#   sudo bash /tmp/ps4-shutdown-with-splash.sh reboot|poweroff
umask 000
HDD=/ps4hdd/system/boot
DATA=/data/linux/boot
SELF_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)

_orb=
_shut=
for _cand in \
	"$SELF_DIR/ps4-orbis-reboot.sh" \
	/usr/local/sbin/ps4-orbis-reboot.sh \
	/bin/ps4-orbis-reboot.sh \
	"$HDD/ps4-orbis-reboot.sh" \
	"$DATA/ps4-orbis-reboot.sh"
do
	[ -r "$_cand" ] || continue
	_orb=$_cand
	break
done
for _cand in \
	"$SELF_DIR/ps4-shutdown-with-splash.sh" \
	/usr/local/sbin/ps4-shutdown-with-splash.sh \
	"$HDD/ps4-shutdown-with-splash.sh" \
	"$DATA/ps4-shutdown-with-splash.sh"
do
	[ -r "$_cand" ] || continue
	_shut=$_cand
	break
done

[ -n "$_orb" ] || exit 0
[ -e /usr/local/sbin ] || mkdir -p /usr/local/sbin 2>/dev/null || true
[ -e "$HDD" ] || [ -d "$HDD" ] || mkdir -p "$HDD" 2>/dev/null || true
[ -e "$DATA" ] || [ -d "$DATA" ] || mkdir -p "$DATA" 2>/dev/null || true

install -m 0755 "$_orb" /usr/local/sbin/ps4-orbis-reboot.sh 2>/dev/null \
	|| cp -f "$_orb" /usr/local/sbin/ps4-orbis-reboot.sh 2>/dev/null || true
chmod 755 /usr/local/sbin/ps4-orbis-reboot.sh 2>/dev/null || true
cp -f /usr/local/sbin/ps4-orbis-reboot.sh "$HDD/ps4-orbis-reboot.sh" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-orbis-reboot.sh "$DATA/ps4-orbis-reboot.sh" 2>/dev/null || true
cp -f /usr/local/sbin/ps4-orbis-reboot.sh /tmp/ps4-orbis-reboot.sh 2>/dev/null || true
chmod 755 /tmp/ps4-orbis-reboot.sh 2>/dev/null || true

if [ -n "$_shut" ]; then
	install -m 0755 "$_shut" /usr/local/sbin/ps4-shutdown-with-splash.sh 2>/dev/null \
		|| cp -f "$_shut" /usr/local/sbin/ps4-shutdown-with-splash.sh 2>/dev/null || true
	chmod 755 /usr/local/sbin/ps4-shutdown-with-splash.sh 2>/dev/null || true
	cp -f /usr/local/sbin/ps4-shutdown-with-splash.sh "$HDD/ps4-shutdown-with-splash.sh" 2>/dev/null || true
	cp -f /usr/local/sbin/ps4-shutdown-with-splash.sh "$DATA/ps4-shutdown-with-splash.sh" 2>/dev/null || true
	cp -f /usr/local/sbin/ps4-shutdown-with-splash.sh /tmp/ps4-shutdown-with-splash.sh 2>/dev/null || true
	chmod 755 /tmp/ps4-shutdown-with-splash.sh 2>/dev/null || true
fi

mkdir -p /etc/issue.d 2>/dev/null || true
printf '%s\n' \
	'' \
	'PS4 power (any time): Orbis soft-reboot:' \
	'  sudo bash /tmp/ps4-orbis-reboot.sh' \
	'  (fallback: sudo /usr/local/sbin/ps4-orbis-reboot.sh)' \
	'Shutdown splash + poweroff:' \
	'  sudo bash /tmp/ps4-shutdown-with-splash.sh poweroff' \
	'Recovery TTY: systemctl start getty@tty2  (USB keyboard)' \
	'' \
	>/etc/issue.d/ps4-power.issue 2>/dev/null || true

exit 0
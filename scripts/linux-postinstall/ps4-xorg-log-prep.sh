#!/bin/bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# Prep dirs before startx. NEVER inject wrap+-logfile. NEVER restart splash.
# NEVER chown -R (EXT4 spam). Full grantor: ps4-fix-permissions.sh.
umask 000
mount -o remount,rw,errors=continue / 2>/dev/null || true

rm -f /usr/local/sbin/ps4-xorg-never-again-watch.sh 2>/dev/null || true

if [ -x /usr/local/sbin/ps4-fix-permissions.sh ]; then
	/usr/local/sbin/ps4-fix-permissions.sh psxita || true
elif [ -x /ps4hdd/system/boot/ps4-fix-permissions.sh ]; then
	bash /ps4hdd/system/boot/ps4-fix-permissions.sh psxita || true
elif [ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]; then
	/usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh psxita || true
elif [ -x /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh ]; then
	bash /ps4hdd/system/boot/ps4-fix-xorg-wrap-devnull.sh psxita || true
fi

# logs mode: quiet RAW printk (unified emit owns style) — never re-raise to 8
if grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null \
	|| grep -qiE '^(logs|log)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null \
	|| grep -qiE '^(logs|log)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null; then
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
else
	[ -e /proc/sys/kernel/printk ] && printf '%s' '1' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
fi

# NEVER restart splash here.
exit 0

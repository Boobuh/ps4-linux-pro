#!/bin/sh
# Boot animation: reclaim HDMI from LOGGER-ONLY / fbcon text until desktop X cover.
# Safe to call often (desktop-pre, splash loop, launch).
umask 000

for _p in /usr/local/lib/ps4-boot-paths.sh /ps4hdd/system/boot/ps4-boot-paths.sh \
	/data/linux/boot/ps4-boot-paths.sh; do
	[ -f "$_p" ] && . "$_p" 2>/dev/null && break
done

if command -v ps4_boot_is_anim >/dev/null 2>&1; then
	ps4_boot_is_anim || exit 0
elif [ -f /run/ps4-anim-product-active ]; then
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && exit 0
	grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && exit 0
else
	exit 0
fi

touch /run/ps4-anim-product-active 2>/dev/null || true
rm -f /run/ps4-console-live /run/ps4-logger-only 2>/dev/null || true
printf '0 0 0 0\n' >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 0 2>/dev/null || true

_hush=
for _c in /usr/local/sbin/ps4-hush-console.sh /bin/ps4-hush-console.sh \
	/ps4hdd/system/boot/ps4-hush-console.sh /data/linux/boot/ps4-hush-console.sh; do
	[ -x "$_c" ] && _hush=$_c && break
done
[ -n "$_hush" ] && "$_hush" anim 2>/dev/null || true

_splash=/usr/local/sbin/ps4-boot-splash.sh
[ -x "$_splash" ] || _splash=/ps4hdd/system/boot/ps4-boot-splash.sh
if [ -x "$_splash" ]; then
	_mode=$(cat /run/ps4-linux-splash/mode 2>/dev/null || true)
	_pid=$(cat /run/ps4-linux-splash/pid 2>/dev/null || true)
	if [ "$_mode" = splash ] && [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
		# Spinner already owns HDMI. repaint-once paints a second time-based
		# frame on top of the live loop and looks like a hard flash.
		:
	else
		rm -f /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
		"$_splash" start >/dev/null 2>&1 || true
	fi
fi

exit 0
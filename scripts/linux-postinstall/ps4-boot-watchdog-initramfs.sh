#!/bin/sh
# Initramfs: stuck >TIMEOUT → mark FAILED on HDD + force reboot to Orbis.
# Always /bin/busybox sleep (nazky has no sleep symlink).
LOG=/ps4hdd/system/boot/ps4-boot-watchdog.log
CANCEL=/run/ps4-splash-stop
CANCEL2=/run/ps4-boot-watchdog-cancel
HEALTH=/ps4hdd/system/boot/ps4-boot-health
SEC=180
BB=/bin/busybox
SLEEP="$BB sleep"
[ -x "$BB" ] || SLEEP=sleep

if [ -f /ps4hdd/system/boot/ps4-boot-watchdog-sec.txt ]; then
	read -r SEC </ps4hdd/system/boot/ps4-boot-watchdog-sec.txt 2>/dev/null || SEC=180
fi
case "$SEC" in
	''|*[!0-9]*) SEC=180 ;;
esac
[ "$SEC" -lt 60 ] && SEC=60
[ "$SEC" -gt 900 ] && SEC=900

export PATH=/bin:/sbin:/usr/bin:/usr/sbin
mkdir -p /run /dev /ps4hdd/system/boot 2>/dev/null || true
[ -e /dev/null ] || mknod /dev/null c 1 3 2>/dev/null || true

{
	echo "watchdog start sec=$SEC bb=$BB $(date 2>/dev/null || echo nodate)"
	# Incomplete previous attempt → note it (Arch failsafe also repairs)
	prev=$(cat "$HEALTH" 2>/dev/null | tr -d ' \n\r\t')
	echo "previous health=$prev"
	printf 'BOOTING\n' >"$HEALTH" 2>/dev/null || true

	t=0
	while [ "$t" -lt "$SEC" ]; do
		[ -f "$CANCEL2" ] && echo "cancelled at t=$t" && exit 0
		# Hand off only when Arch root is mounted AND Arch watchdog unit is present
		if [ -f "$CANCEL" ] && [ -d /newroot/etc ]; then
			if [ -f /newroot/usr/local/sbin/ps4-boot-watchdog-arch.sh ] || \
			   [ -f /newroot/etc/systemd/system/ps4-boot-watchdog.service ]; then
				echo "progress newroot+arch-watchdog at t=$t — hand off"
				exit 0
			fi
		fi
		[ -f /run/ps4-ssh-hold ] && echo "ssh-hold at t=$t" && $SLEEP 1 && t=$((t + 1)) && continue
		$SLEEP 1
		t=$((t + 1))
	done

	echo "TIMEOUT ${SEC}s — FAILED + force reboot Orbis"
	printf 'FAILED\n' >"$HEALTH" 2>/dev/null || true
	echo "initramfs watchdog timeout $(date 2>/dev/null)" >/ps4hdd/system/boot/ps4-NEED_REPAIR 2>/dev/null || true
	echo "initramfs watchdog timeout" >>/ps4hdd/system/boot/ps4-boot-fail.log 2>/dev/null || true
	[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh fail "boot stuck >${SEC}s — rebooting Orbis" 2>/dev/null || true
	# NEVER bare echo >/proc/sysrq* (ash HDMI "can't create" spam)
	if [ -x /bin/ps4-orbis-reboot.sh ]; then
		/bin/ps4-orbis-reboot.sh || true
	else
		sync 2>/dev/null || $BB sync 2>/dev/null || true
		$SLEEP 1
		[ -e /proc/sys/kernel/sysrq ] && printf '1' >/proc/sys/kernel/sysrq || true
		[ -e /proc/sysrq-trigger ] && printf 'b' >/proc/sysrq-trigger || true
		$SLEEP 2
		$BB reboot -f 2>/dev/null || reboot -f 2>/dev/null || true
		[ -e /proc/sysrq-trigger ] && printf 'c' >/proc/sysrq-trigger || true
	fi
} >>"$LOG" 2>&1
exit 0

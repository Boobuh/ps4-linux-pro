#!/bin/sh
# Initramfs watchdog — hard return to Orbis if boot stalls.
#
# CRITICAL:
#   - Only cancel/success stops us — NEVER /run/ps4-splash-stop.
#   - After switch_root, initramfs /bin vanishes. A leftover WD that still
#     calls /bin/busybox busy-loops → false TIMEOUT → FAILED → LKG wipe.
#   - Cancel MUST also live on UFS (/ps4hdd|/data) because /run is replaced
#     at switch_root; kill-before-handoff is still mandatory.
#
# Early (PS4_WATCHDOG_EARLY=1): shorter pre-UFS timer, still real reboot.
# Logging: unified SoT /ps4hdd/system/boot/ps4-boot.log (stage=watchdog|fail).
# Early phase keeps an ephemeral /run log only (UFS may not exist yet).
umask 000
PS4_BOOT_PATHS_SOURCED=1
[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh
# shellcheck disable=SC1091
PS4_BOOT_HANDLER_SOURCED=1
[ -f /bin/ps4-boot-handler.sh ] && . /bin/ps4-boot-handler.sh
LOG=/ps4hdd/system/boot/ps4-boot.log
CANCEL=/run/ps4-boot-watchdog-cancel
CANCEL_HDD=/ps4hdd/system/boot/ps4-boot-watchdog-cancel
CANCEL_DATA=/data/linux/boot/ps4-boot-watchdog-cancel
SUCCESS=/run/ps4-boot-success
HEALTH=/ps4hdd/system/boot/ps4-boot-health
DATA_HEALTH=/data/linux/boot/ps4-boot-health
SEC=${PS4_WATCHDOG_SEC:-300}
EARLY=${PS4_WATCHDOG_EARLY:-0}

# NEVER bind SLEEP="/bin/busybox …" and NEVER invoke /bin/busybox in the hot loop.
# After switch_root that binary is gone; ash then prints "busybox: not found" per
# tick and races to TIMEOUT (GoldHEN evidence: 1100+ spam lines → false FAILED).
ps4_wd_sleep() {
	# Prefer PATH sleep (applet symlink while initramfs live; GNU sleep on Arch)
	if command -v sleep >/dev/null 2>&1; then
		sleep "$1" 2>/dev/null && return 0
	fi
	if [ -x /bin/sleep ]; then
		/bin/sleep "$1" 2>/dev/null && return 0
	fi
	if [ -x /usr/bin/sleep ]; then
		/usr/bin/sleep "$1" 2>/dev/null && return 0
	fi
	return 1
}

ps4_wd_cancelled() {
	[ -f "$CANCEL" ] && return 0
	[ -f "$CANCEL_HDD" ] && return 0
	[ -f "$CANCEL_DATA" ] && return 0
	return 1
}

# Leftover after switch_root: exit cleanly — NEVER mark FAILED.
ps4_wd_should_handoff() {
	[ "$EARLY" = "1" ] && return 1
	# systemd root = Arch already took over
	[ -d /run/systemd ] && return 0
	[ -d /lib/systemd/system ] && return 0
	# initramfs tools gone → rootfs replaced
	[ ! -f /bin/ps4-boot-watchdog.sh ] && return 0
	[ ! -x /bin/busybox ] && return 0
	return 1
}

wlog() {
	# LOGGER-ONLY: SoT via ps4_boot_log / emitter; /run only pre-UFS (EARLY).
	if ! command -v ps4_boot_log >/dev/null 2>&1; then
		# shellcheck disable=SC1091
		. /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
	fi
	if command -v ps4_boot_log >/dev/null 2>&1 && [ -d /ps4hdd/system/boot ]; then
		ps4_boot_log watchdog "$*"
		return 0
	fi
	for _b in /bin/ps4-boot-log.sh /usr/local/sbin/ps4-boot-log.sh /ps4hdd/system/boot/ps4-boot-log.sh; do
		[ -x "$_b" ] || continue
		[ -d /ps4hdd/system/boot ] || [ -d /data/linux/boot ] || continue
		PS4_BLOG_STAGE=watchdog PS4_BLOG_FORCE=1 "$_b" info "$*" >/dev/null 2>&1 || true
		return 0
	done
	# Pre-UFS tmpfs only (not SoT — flushed later)
	echo "[watchdog] $*" >>/run/ps4-boot-watchdog-early.log 2>/dev/null || true
}

if [ "$EARLY" = "1" ]; then
	SEC=${PS4_WATCHDOG_SEC:-120}
fi

for _f in /ps4hdd/system/boot/ps4-boot-watchdog-sec.txt \
	/data/linux/boot/ps4-boot-watchdog-sec.txt \
	/etc/ps4-boot-watchdog-sec.txt; do
	if [ -f "$_f" ]; then
		read -r SEC <"$_f" 2>/dev/null || true
		break
	fi
done
case "$SEC" in
	''|*[!0-9]*) SEC=300 ;;
esac
[ "$SEC" -lt 60 ] && SEC=60
# Install (mkfs+extract) can exceed the normal 40 min cap — stamp set by installer/init.
_wd_cap=2400
if [ -f /run/ps4-install-active ] || [ -f /ps4hdd/system/boot/ps4-install-active ] \
	|| [ -f /data/linux/boot/ps4-install-active ]; then
	_wd_cap=7200
fi
[ "$SEC" -gt "$_wd_cap" ] && SEC=$_wd_cap

export PATH=/bin:/sbin:/usr/bin:/usr/sbin
if command -v ps4_ensure_boot_tree >/dev/null 2>&1; then
	ps4_ensure_boot_tree
else
	for _d in /run /dev /ps4hdd/system/boot /data/linux/boot; do
		[ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
		[ -d "$_d" ] && chmod 0777 "$_d" 2>/dev/null || true
	done
	[ -e /dev/null ] || mknod -m 666 /dev/null c 1 3 >/dev/null 2>&1 || true
fi

health_failed() {
	if command -v ps4_health_set >/dev/null 2>&1; then
		ps4_health_set FAILED
	elif command -v ps4_write >/dev/null 2>&1; then
		ps4_write "$HEALTH" "FAILED"
		[ -d /ps4hdd/data/linux/boot ] && ps4_write /ps4hdd/data/linux/boot/ps4-boot-health "FAILED"
		[ -d /data/linux ] && ps4_write "$DATA_HEALTH" "FAILED"
		ps4_write /ps4hdd/system/boot/ps4-NEED_REPAIR "initramfs watchdog timeout $(date 2>/dev/null)"
		ps4_write /ps4hdd/system/boot/ps4-arch-e2fsck-force "watchdog-timeout"
		ps4_write /data/linux/boot/ps4-arch-e2fsck-force "watchdog-timeout"
	else
		[ -d /ps4hdd/system/boot ] && printf 'FAILED\n' >"$HEALTH" 2>/dev/null || true
		[ -d /ps4hdd/data/linux/boot ] && printf 'FAILED\n' >/ps4hdd/data/linux/boot/ps4-boot-health 2>/dev/null || true
		[ -d /data/linux/boot ] && printf 'FAILED\n' >"$DATA_HEALTH" 2>/dev/null || true
		echo "initramfs watchdog timeout $(date 2>/dev/null)" >/ps4hdd/system/boot/ps4-NEED_REPAIR 2>/dev/null || true
		printf 'watchdog-timeout\n' >/ps4hdd/system/boot/ps4-arch-e2fsck-force 2>/dev/null || true
		printf 'watchdog-timeout\n' >/data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
	fi
	wlog "FAIL: initramfs watchdog timeout"
	if command -v ps4_boot_fail >/dev/null 2>&1; then
		ps4_boot_fail watchdog_timeout "initramfs watchdog timeout"
	fi
}

force_reboot() {
	if [ -x /bin/ps4-orbis-reboot.sh ]; then
		/bin/ps4-orbis-reboot.sh || true
		return 0
	fi
	sync 2>/dev/null || true
	ps4_wd_sleep 1 || true
	[ -e /proc/sys/kernel/sysrq ] && printf '1' >/proc/sys/kernel/sysrq || true
	[ -e /proc/sysrq-trigger ] && printf 'b' >/proc/sysrq-trigger || true
	ps4_wd_sleep 2 || true
	reboot -f 2>/dev/null || true
	[ -e /proc/sysrq-trigger ] && printf 'c' >/proc/sysrq-trigger || true
	[ -e /proc/sysrq-trigger ] && printf 'f' >/proc/sysrq-trigger || true
}

# NEVER rotate/truncate unified SoT (would wipe Orbis/splash/grow lines).

wlog "watchdog start early=$EARLY sec=$SEC $(date 2>/dev/null || echo nodate)"
if [ "$EARLY" != "1" ]; then
	prev=$(cat "$HEALTH" 2>/dev/null | tr -d ' \n\r\t')
	[ -n "$prev" ] || prev=$(cat "$DATA_HEALTH" 2>/dev/null | tr -d ' \n\r\t')
	wlog "previous health=$prev"
	if command -v ps4_health_set >/dev/null 2>&1; then
		ps4_health_set BOOTING
	elif command -v ps4_write >/dev/null 2>&1; then
		ps4_write "$HEALTH" "BOOTING"
		[ -d /ps4hdd/data/linux/boot ] && ps4_write /ps4hdd/data/linux/boot/ps4-boot-health "BOOTING"
		[ -d /data/linux ] && ps4_write "$DATA_HEALTH" "BOOTING"
	else
		[ -d /ps4hdd/system/boot ] && printf 'BOOTING\n' >"$HEALTH" 2>/dev/null || true
		[ -d /ps4hdd/data/linux/boot ] && printf 'BOOTING\n' >/ps4hdd/data/linux/boot/ps4-boot-health 2>/dev/null || true
		[ -d /data/linux/boot ] && printf 'BOOTING\n' >"$DATA_HEALTH" 2>/dev/null || true
	fi
fi

t=0
_sleep_fail=0
while [ "$t" -lt "$SEC" ]; do
	if ps4_wd_cancelled; then
		wlog "cancelled at t=$t (durable cancel)"
		exit 0
	fi
	if [ -f "$SUCCESS" ]; then
		wlog "success at t=$t"
		exit 0
	fi
	if ps4_wd_should_handoff; then
		wlog "handoff at t=$t (initramfs gone / systemd root) — no TIMEOUT"
		exit 0
	fi
	if [ "$EARLY" = "1" ]; then
		if grep -q ' /ps4hdd ' /proc/mounts 2>/dev/null; then
			wlog "UFS up at t=$t — early watchdog handoff"
			exit 0
		fi
	fi
	if [ -f /run/ps4-ssh-hold ]; then
		wlog "ssh-hold at t=$t (timer still runs)"
	fi
	if ps4_wd_sleep 1; then
		_sleep_fail=0
	else
		_sleep_fail=$((_sleep_fail + 1))
		wlog "sleep failed ($_sleep_fail) at t=$t"
		# 3 consecutive sleep failures ≈ post-switch_root tool loss — exit clean
		if [ "$_sleep_fail" -ge 3 ]; then
			wlog "sleep broken — handoff exit (no false TIMEOUT)"
			exit 0
		fi
	fi
	t=$((t + 1))
done

# Final handoff check before declaring failure (race with switch_root)
if ps4_wd_cancelled || ps4_wd_should_handoff || [ -f "$SUCCESS" ]; then
	wlog "TIMEOUT window hit but handoff/cancel/success — exit 0"
	exit 0
fi

if [ "$EARLY" = "1" ]; then
	wlog "EARLY TIMEOUT ${SEC}s — force reboot Orbis"
	[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh warn "early boot stuck >${SEC}s — rebooting" 2>/dev/null || true
	force_reboot
	exit 1
fi

wlog "TIMEOUT ${SEC}s — FAILED + force reboot Orbis"
health_failed
[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh warn "boot stuck >${SEC}s — rebooting Orbis" 2>/dev/null || true
force_reboot
exit 0

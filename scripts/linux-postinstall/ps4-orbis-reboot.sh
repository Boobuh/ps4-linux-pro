#!/bin/sh
# Force reboot back to Orbis without HDMI ash spam / System halted.
#
# NEVER-AGAIN: busybox `halt -f` / `poweroff -f` print "reboot: System halted"
# on this PS4/neocine kernel and strand the boot. Soft reboot to Orbis only
# works via Magic SysRq when present; otherwise exit 1 and CONTINUE boot
# (LKG already on disk for next Orbis→Linux Boot).
#
# Exit 0 = reboot initiated (should not return). Exit 1 = still alive — continue.
umask 000
LOG=/ps4hdd/system/boot/ps4-boot.log
[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh
if command -v ps4_ensure_boot_tree >/dev/null 2>&1; then
	ps4_ensure_boot_tree
else
	for _d in /proc /sys /dev /run /ps4hdd/system/boot; do
		[ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
	done
fi
if [ ! -d /proc/self ]; then
	mount -t proc proc /proc 2>/dev/null || true
fi
if [ ! -d /sys/class ]; then
	mount -t sysfs sysfs /sys 2>/dev/null || true
fi

sysw() {
	[ "$#" -ge 2 ] || return 0
	_path=$1
	_val=$2
	[ -e "$_path" ] || return 0
	printf '%s' "$_val" >"$_path" || true
}

_log() {
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log fail "orbis-reboot: $*"
	elif command -v ps4_append >/dev/null 2>&1; then
		ps4_append "$LOG" "[fail] orbis-reboot: $*"
		ps4_append /data/linux/boot/ps4-boot.log "[fail] orbis-reboot: $*"
	else
		[ -e /ps4hdd/system/boot ] || mkdir -p /ps4hdd/system/boot >/dev/null 2>&1 || true
		printf '%s\n' "[fail] orbis-reboot: $*" >>"$LOG" 2>/dev/null || true
	fi
}

sync 2>/dev/null || true
[ -x /bin/busybox ] && /bin/busybox sync 2>/dev/null || true

_have_sysrq=0
[ -e /proc/sysrq-trigger ] && _have_sysrq=1
_have_sysctl=0
[ -e /proc/sys/kernel/sysrq ] && _have_sysctl=1
_log "start sysrq-trigger=$_have_sysrq sysctl_sysrq=$_have_sysctl"

# Preferred: Magic SysRq reboot (returns to Orbis when kernel supports it)
if [ "$_have_sysrq" = "1" ]; then
	sysw /proc/sys/kernel/sysrq 1
	sysw /proc/sysrq-trigger b
	[ -x /bin/busybox ] && /bin/busybox sleep 2 2>/dev/null || sleep 2
	# If still here, SysRq did not take us out
	_log "sysrq-b returned — still alive"
fi

# One soft reboot attempt ONLY — never poweroff/halt (those → "System halted")
if [ -x /bin/busybox ]; then
	_log "try /bin/busybox reboot -f"
	/bin/busybox reboot -f 2>/dev/null || true
else
	_log "try reboot -f"
	reboot -f 2>/dev/null || true
fi
[ -x /bin/busybox ] && /bin/busybox sleep 1 2>/dev/null || sleep 1

_log "FAILED still alive (no soft reboot to Orbis — continue boot, do NOT halt)"
exit 1

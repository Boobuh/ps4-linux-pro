#!/bin/sh
# PS4 HDMI console control — MUST be mode-aware.
# NEVER-AGAIN 2026-12-16: unconditional vtcon unbind after switch_root →
# "Console: switching to colour dummy device" and Boot logs freeze on last line.
umask 000

MODE=anim
grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /data/linux/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-no-boot-anim ] || [ -f /data/linux/boot/ps4-no-boot-anim ] && MODE=logs
# Explicit argv wins
case "${1:-}" in
printk|quiet|logs) MODE=logs ;;
anim|unbind) MODE=anim ;;
esac

sysw() {
	[ "$#" -ge 2 ] || return 0
	[ -e "$1" ] || return 0
	printf '%s' "$2" >"$1" || true
}

# Always unblank
sysw /sys/class/graphics/fb0/blank 0

if [ "$MODE" = "logs" ]; then
	sysw /proc/sys/kernel/printk "6 4 1 7"
	dmesg -n 6 2>/dev/null || true
	# KEEP / REBIND vtcon — console owns HDMI until X
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			sysw "$v/bind" 1
		done
	fi
	sysw /sys/class/graphics/fbcon/cursor_blink 1
	exit 0
fi

# Animation mode: quiet + unbind so splash/X own HDMI
sysw /proc/sys/kernel/printk "0 4 1 7"
dmesg -n 1 2>/dev/null || true
if [ -d /sys/class/vtconsole ]; then
	for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
		[ -e "$v/bind" ] || continue
		sysw "$v/bind" 0
	done
fi
sysw /sys/class/graphics/fbcon/cursor_blink 0
sysw /sys/class/graphics/fb0/blank 0
exit 0

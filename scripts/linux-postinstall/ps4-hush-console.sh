#!/bin/sh
# PS4 HDMI console control — MUST be mode-aware.
# NEVER-AGAIN 2026-12-16: unconditional vtcon unbind after switch_root →
# "Console: switching to colour dummy device" and Boot logs freeze on last line.
# NEVER-AGAIN 2026-12-17: argv `printk`/`quiet` were aliased to MODE=logs →
# mid-boot rebind of vtcon during Boot animation → kernel logs on HDMI + wrap.
umask 000

MODE=anim
grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /data/linux/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-no-boot-anim ] || [ -f /data/linux/boot/ps4-no-boot-anim ] && MODE=logs

# Explicit argv wins.
#   printk|quiet = printk-only hush (NO vtcon unbind — safe before first paint)
#   anim|unbind  = full anim hush (unbind vtcon so splash owns HDMI)
#   logs|…       = console product
# NEVER map printk→logs (that rebound vtcon mid-animation).
case "${1:-}" in
logs|log|verbose|console|text) MODE=logs ;;
printk|quiet) MODE=printk ;;
anim|unbind|"") MODE=anim ;;
esac

# Cmdline wins for product mode (not for printk-only early call)
if [ "$MODE" != "printk" ]; then
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && [ "${1:-}" != "logs" ] && MODE=anim
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
fi

sysw() {
	[ "$#" -ge 2 ] || return 0
	[ -e "$1" ] || return 0
	printf '%s' "$2" >"$1" || true
}

# Always unblank
sysw /sys/class/graphics/fb0/blank 0

# Early boot: quiet printk only — vtcon unbind before paint blacks Baikal HDMI
if [ "$MODE" = "printk" ]; then
	sysw /proc/sys/kernel/printk "0 0 0 0"
	dmesg -n 0 2>/dev/null || true
	sysw /sys/class/graphics/fb0/blank 0
	exit 0
fi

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
	# Full-width wrap — default ~80 cols wraps mid-HDMI with large fbcon font
	if [ -c /dev/tty0 ]; then
		stty cols 240 rows 67 </dev/tty0 2>/dev/null || true
		stty cols 240 rows 67 </dev/console 2>/dev/null || true
	fi
	# Kernel vt default if present
	sysw /sys/module/vt/parameters/default_utf8 1
	exit 0
fi

# Animation mode: kill console noise so splash owns HDMI
sysw /proc/sys/kernel/printk "0 0 0 0"
dmesg -n 0 2>/dev/null || true
if [ -d /sys/class/vtconsole ]; then
	for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
		[ -e "$v/bind" ] || continue
		sysw "$v/bind" 0
	done
fi
sysw /sys/class/graphics/fbcon/cursor_blink 0
sysw /sys/class/graphics/fb0/blank 0
exit 0

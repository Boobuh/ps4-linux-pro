#!/bin/sh
# PS4 HDMI console control — MUST be mode-aware.
# NEVER-AGAIN 2026-12-16: unconditional vtcon unbind after switch_root →
# "Console: switching to colour dummy device" and Boot logs freeze on last line.
# NEVER-AGAIN 2026-12-17: argv `printk`/`quiet` were aliased to MODE=logs →
# mid-boot rebind of vtcon during Boot animation → kernel logs on HDMI + wrap.
# NEVER-AGAIN 2026-12-17: logs left at stty 80x25 → mid-word wrap mix; early
#   lines scrolled away before "ps4-linux:" — geom + dmesg replay in logs mode.
umask 000

MODE=anim
grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /data/linux/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-no-boot-anim ] || [ -f /data/linux/boot/ps4-no-boot-anim ] && MODE=logs

# Explicit argv wins when provided.
#   printk|quiet = printk-only hush (NO vtcon unbind — safe before first paint)
#   anim|unbind  = full anim hush (unbind vtcon so splash owns HDMI)
#   logs|…       = console product
#   (empty)      = keep MODE from cmdline/files above — NEVER force anim over logs
# NEVER map printk→logs (that rebound vtcon mid-animation).
case "${1:-}" in
logs|log|verbose|console|text) MODE=logs ;;
printk|quiet) MODE=printk ;;
anim|unbind) MODE=anim ;;
"") ;; # auto: cmdline/file detection already set MODE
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
	# Match Nazky stock: keep console visible + printk 8 (NOT quiet).
	# NEVER-AGAIN: printk 0 after logs enable → HDMI only from ~11s (amdgpu bind).
	sysw /proc/sys/kernel/printk "8"
	dmesg -n 8 2>/dev/null || true
	# KEEP / REBIND vtcon — console owns HDMI until X (never dummy)
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			if [ -r "$v/name" ]; then
				case "$(cat "$v/name" 2>/dev/null)" in
				*dummy*) sysw "$v/bind" 0; continue ;;
				esac
			fi
			sysw "$v/bind" 1
		done
	fi
	sysw /sys/class/graphics/fbcon/cursor_blink 1
	sysw /sys/module/vt/parameters/default_utf8 1
	sysw /sys/class/graphics/fb0/blank 0
	touch /run/ps4-console-live 2>/dev/null || true
	# Geom + await/replay (does NOT mute — Nazky never muted).
	# Do NOT redirect to /dev/null — fallback printf must still hit the console.
	if [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh start-logs || true
	elif [ -x /ps4hdd/system/boot/ps4-boot-log.sh ]; then
		/ps4hdd/system/boot/ps4-boot-log.sh start-logs || true
	else
		_cols=240
		_rows=67
		if [ -r /sys/class/graphics/fb0/virtual_size ]; then
			_w=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
			_h=$(cut -d, -f2 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
			[ -n "$_w" ] && [ "$_w" -gt 0 ] 2>/dev/null && _cols=$(expr "$_w" / 8 2>/dev/null || echo 240)
			[ -n "$_h" ] && [ "$_h" -gt 0 ] 2>/dev/null && _rows=$(expr "$_h" / 16 2>/dev/null || echo 67)
		fi
		for _t in /dev/tty0 /dev/tty1 /dev/console; do
			[ -c "$_t" ] || continue
			stty cols "$_cols" rows "$_rows" <"$_t" 2>/dev/null || true
		done
	fi
	# Ensure Nazky-level printk still on after helper
	sysw /proc/sys/kernel/printk "8"
	dmesg -n 8 2>/dev/null || true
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

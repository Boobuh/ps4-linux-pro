#!/bin/sh
# PS4 boot display — CLEAR SEPARATION of two products:
#   logs  = HDMI console from t=0 (no splash)
#   anim  = splash / boot animation (independent; tune frames/fps here only)
#
# Usage:
#   ps4-boot-display.sh resolve          → prints logs|animation
#   ps4-boot-display.sh apply-logs       → enable console-from-start
#   ps4-boot-display.sh apply-anim       → hush + start splash animator
#   ps4-boot-display.sh handoff-logs     → P5 keep/raise console (idempotent)
#   ps4-boot-display.sh handoff-anim     → P5 freeze splash before Arch
set -u
umask 000

cmd=${1:-resolve}

resolve_mode() {
	MODE=animation
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && MODE=animation
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
	_anim_file=0
	for _bd in /data/linux/boot/ps4-boot-display.txt /ps4hdd/system/boot/ps4-boot-display.txt; do
		[ -f "$_bd" ] || continue
		_bv=$(cat "$_bd" 2>/dev/null | tr -d ' \n\r\t' | tr 'A-Z' 'a-z')
		case "$_bv" in
		logs|log|verbose|console|text) MODE=logs ;;
		animation|anim|splash) _anim_file=1 ;;
		esac
	done
	[ "$MODE" != "logs" ] && [ "$_anim_file" = 1 ] && MODE=animation
	# Cmdline wins (launcher WriteBootFiles). If both tokens ever appear, LOGS wins —
	# NEVER-AGAIN: anim-last made Boot logs resolve→animation → splash hush → ~11s mute.
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && MODE=animation
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
	echo "$MODE"
}

persist_mode() {
	_m=$1
	ps4_write() {
		_path=$1
		shift
		_dir=${_path%/*}
		[ -n "$_dir" ] && [ "$_dir" != "$_path" ] && { [ -e "$_dir" ] || mkdir -p "$_dir" 2>/dev/null || true; }
		printf '%s\n' "$*" >"$_path" 2>/dev/null || true
	}
	ps4_write /data/linux/boot/ps4-boot-display.txt "$_m"
	ps4_write /ps4hdd/system/boot/ps4-boot-display.txt "$_m"
}

# --- LOGS PRODUCT (do not call splash helpers) ---
apply_logs() {
	touch /run/ps4-console-live /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
	: >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true
	: >/data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
	# Quiet raw kernel on HDMI — unified logger paints Welcome + datetime replay
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
	for _v in /sys/class/vtconsole/vtcon*; do
		[ -e "$_v/bind" ] || continue
		if [ -r "$_v/name" ]; then
			case "$(cat "$_v/name" 2>/dev/null)" in
			*dummy*) echo 0 >"$_v/bind" 2>/dev/null || true; continue ;;
			esac
		fi
		echo 1 >"$_v/bind" 2>/dev/null || true
	done
	echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
	# hush = quiet+geom; start-logs = clear → Welcome → replay (full-width, wall clock)
	[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh logs || true
	[ -x /bin/ps4-boot-log.sh ] && /bin/ps4-boot-log.sh start-logs || true
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
	printf 'logs:from-start\n' >/ps4hdd/system/boot/ps4-splash-handoff.txt 2>/dev/null || true
	printf 'logs:from-start\n' >/data/linux/boot/ps4-splash-handoff.txt 2>/dev/null || true
	command -v ps4_splash_mark_closed >/dev/null 2>&1 && ps4_splash_mark_closed "logs" || true
	persist_mode logs
}

handoff_logs() {
	# Idempotent raise before switch_root
	touch /run/ps4-splash-stop /run/ps4-splash-closed /run/ps4-splash-frozen 2>/dev/null || true
	if command -v ps4_splash_kill_animators >/dev/null 2>&1; then
		ps4_splash_kill_animators
	else
		[ -f /run/ps4-splash.pid ] && kill -9 "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
		pkill -9 -f 'ps4-init-splash' 2>/dev/null || true
	fi
	rm -f /run/ps4-splash.pid 2>/dev/null || true
	for _v in /sys/class/vtconsole/vtcon*; do
		[ -e "$_v/bind" ] || continue
		if [ -r "$_v/name" ]; then
			case "$(cat "$_v/name" 2>/dev/null)" in
			*dummy*) echo 0 >"$_v/bind" 2>/dev/null || true; continue ;;
			esac
		fi
		echo 1 >"$_v/bind" 2>/dev/null || true
	done
	echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
	touch /run/ps4-console-live 2>/dev/null || true
	: >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true
	: >/data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
	# Quiet + geom; keep unified style (no raw uptime flood at handoff)
	[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh logs || true
	[ -x /bin/ps4-boot-log.sh ] && /bin/ps4-boot-log.sh ok "console handoff (logs mode)" || true
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
	printf 'logs:from-start\n' >/ps4hdd/system/boot/ps4-splash-handoff.txt 2>/dev/null || true
	printf 'logs:from-start\n' >/data/linux/boot/ps4-splash-handoff.txt 2>/dev/null || true
	persist_mode logs
	command -v ps4_splash_mark_closed >/dev/null 2>&1 && ps4_splash_mark_closed "logs" || true
}

# --- ANIMATION PRODUCT (splash only — tune fps/frames in ps4-init-splash.sh) ---
apply_anim() {
	rm -f /run/ps4-console-live /ps4hdd/system/boot/ps4-no-boot-anim /data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
	[ -e /proc/sys/kernel/printk ] && printf '0 0 0 0' >/proc/sys/kernel/printk || true
	dmesg -n 0 2>/dev/null || true
	[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh anim || true
	persist_mode animation

	if command -v ps4_splash_is_closed >/dev/null 2>&1 && ps4_splash_is_closed; then
		return 0
	fi
	if command -v ps4_splash_stop_clean >/dev/null 2>&1; then
		ps4_splash_stop_clean
		rm -f /run/ps4-splash-stop 2>/dev/null || true
		[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh once >/dev/null 2>&1 || true
		if command -v ps4_splash_start_animate >/dev/null 2>&1; then
			ps4_splash_start_animate
		elif [ -x /bin/ps4-init-splash.sh ]; then
			/bin/ps4-init-splash.sh animate >/dev/null 2>&1 &
			echo $! >/run/ps4-splash.pid 2>/dev/null || true
		fi
		return 0
	fi
	rm -f /run/ps4-splash-stop 2>/dev/null || true
	[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh once >/dev/null 2>&1 || true
	[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh animate >/dev/null 2>&1 &
	echo $! >/run/ps4-splash.pid 2>/dev/null || true
}

handoff_anim() {
	# ONLY anim→desktop bridge: graceful stop + freeze this exact status line.
	# Proven last splash marker from SUCCESS caches: "starting Arch desktop..."
	if command -v ps4_splash_handoff_freeze >/dev/null 2>&1; then
		ps4_splash_handoff_freeze "starting Arch desktop..."
	else
		touch /run/ps4-splash-stop /run/ps4-splash-frozen /run/ps4-splash-closed 2>/dev/null || true
		[ -f /run/ps4-splash.pid ] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
		printf '%s\n' "starting Arch desktop..." >/run/ps4-boot-status 2>/dev/null || true
		[ -x /bin/ps4-fbstatus.sh ] && /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
		PS4_SPLASH_HANDOFF=1 /bin/ps4-init-splash.sh once >/dev/null 2>&1 || true
	fi
	# Never allow a later apply-anim to revive the spinner this boot
	command -v ps4_splash_mark_closed >/dev/null 2>&1 && ps4_splash_mark_closed "handoff:starting Arch desktop..." || true
	[ -e /proc/sys/kernel/printk ] && printf '%s' '0' >/proc/sys/kernel/printk || true
}

case "$cmd" in
resolve)
	resolve_mode
	;;
apply-logs)
	apply_logs
	;;
apply-anim)
	apply_anim
	;;
handoff-logs)
	handoff_logs
	;;
handoff-anim)
	handoff_anim
	;;
apply)
	# Convenience: resolve then apply the matching product
	m=$(resolve_mode)
	export PS4_BOOT_DISPLAY=$m
	if [ "$m" = "logs" ]; then
		apply_logs
	else
		apply_anim
	fi
	;;
handoff)
	m=$(resolve_mode)
	export PS4_BOOT_DISPLAY=$m
	if [ "$m" = "logs" ]; then
		handoff_logs
	else
		handoff_anim
	fi
	;;
*)
	echo "usage: $0 resolve|apply|apply-logs|apply-anim|handoff|handoff-logs|handoff-anim" >&2
	exit 1
	;;
esac
exit 0

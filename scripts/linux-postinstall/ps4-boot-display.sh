#!/bin/sh
# PS4 boot display — TWO HDMI products, ONE file log stack (ps4_boot_log / ps4-boot.log):
#   logs  = HDMI >>> console (never calls splash animate)
#   anim  = fb splash (never calls start-logs / >>> on vtcon)
# Mode SoT: ps4_boot_resolve_mode in ps4-boot-paths.sh
#
# Usage:
#   resolve | apply | apply-logs | apply-anim | handoff | handoff-logs | handoff-anim
#   arch-pre-logs | arch-pre-anim  — Arch ps4-desktop-pre HDMI only (no full init splash)
set -u
umask 000

for _p in /bin/ps4-boot-paths.sh /usr/local/lib/ps4-boot-paths.sh \
	/data/linux/boot/ps4-boot-paths.sh /ps4hdd/system/boot/ps4-boot-paths.sh; do
	[ -f "$_p" ] && . "$_p" 2>/dev/null && break
done
unset _p

cmd=${1:-resolve}

resolve_mode() {
	if command -v ps4_boot_resolve_mode >/dev/null 2>&1; then
		ps4_boot_resolve_mode
		return 0
	fi
	echo animation
}

# P2 runs BEFORE UFS. Writing /ps4hdd or /data here can hang the only PID 1
# path to cryptsetup → no HDMI logs, leftover health SUCCESS (2026-12-19).
ps4_ufs_boot_ready() {
	mountpoint -q /ps4hdd 2>/dev/null && return 0
	[ -d /ps4hdd/system/boot ] && return 0
	[ -d /ps4hdd/home ] && return 0
	return 1
}

persist_mode() {
	_m=$1
	ps4_write() {
		_path=$1
		shift
		_dir=${_path%/*}
		[ -d "$_dir" ] || return 0
		printf '%s\n' "$*" >"$_path" 2>/dev/null || true
	}
	# /data is the GoldHEN alias; only touch it when that tree already exists.
	[ -d /data/linux/boot ] && ps4_write /data/linux/boot/ps4-boot-display.txt "$_m"
	ps4_ufs_boot_ready && ps4_write /ps4hdd/system/boot/ps4-boot-display.txt "$_m"
}

# --- LOGS PRODUCT (do not call splash helpers) ---
apply_logs() {
	rm -f /run/ps4-anim-product-active 2>/dev/null || true
	touch /run/ps4-console-live /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
	# NEVER-AGAIN 2026-12-19: do not touch /ps4hdd|/data before UFS (P2 hang → no-signal).
	if ps4_ufs_boot_ready; then
		: >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true
	fi
	[ -d /data/linux/boot ] && : >/data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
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
	# hush already kicks start-logs-bg. NEVER join the logger in apply —
	# P2 apply is foreground; await+dmesg replay stalls UFS and HDMI (docs NEVER-AGAIN).
	[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh logs || true
	[ -x /bin/ps4-boot-log.sh ] && /bin/ps4-boot-log.sh start-logs-bg || true
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
	if ps4_ufs_boot_ready; then
		printf 'logs:from-start\n' >/ps4hdd/system/boot/ps4-splash-handoff.txt 2>/dev/null || true
	fi
	[ -d /data/linux/boot ] && printf 'logs:from-start\n' >/data/linux/boot/ps4-splash-handoff.txt 2>/dev/null || true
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
	touch /run/ps4-anim-product-active 2>/dev/null || true
	rm -f /run/ps4-console-live /ps4hdd/system/boot/ps4-no-boot-anim /data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
	command -v ps4_splash_clear_for_new_boot >/dev/null 2>&1 && ps4_splash_clear_for_new_boot || true
	[ -e /proc/sys/kernel/printk ] && printf '0 0 0 0' >/proc/sys/kernel/printk || true
	dmesg -n 0 2>/dev/null || true
	[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh anim || true
	persist_mode animation
	# NEVER-AGAIN 2026-12-19: early return on is_closed skipped fill → black HDMI entire boot
	[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh fill >/dev/null 2>&1 || true
	printf '0' >/sys/class/graphics/fb0/blank 2>/dev/null || true
	if command -v ps4_splash_is_closed >/dev/null 2>&1 && ps4_splash_is_closed; then
		[ -x /bin/ps4-fbstatus.sh ] && /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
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
	touch /run/ps4-anim-product-active 2>/dev/null || true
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

# --- Arch desktop-pre HDMI hooks (reuse products; no initramfs splash restart) ---
_bdisp_sysw() {
	[ "$#" -ge 2 ] || return 0
	[ -e "$1" ] || return 0
	_cur=$(cat "$1" 2>/dev/null || true)
	[ "$_cur" = "$2" ] && return 0
	printf '%s' "$2" >"$1" 2>/dev/null || true
}

arch_pre_logs() {
	printf '1 4 1 7' >/proc/sys/kernel/printk 2>/dev/null || true
	dmesg -n 1 2>/dev/null || true
	if [ ! -f /run/ps4-arch-blog-hello ] && [ ! -f /run/ps4-printk-quieted ]; then
		for _v in /sys/class/vtconsole/vtcon*; do
			[ -e "$_v/name" ] || continue
			case "$(cat "$_v/name" 2>/dev/null)" in
			*dummy*) _bdisp_sysw "$_v/bind" 0 ;;
			*'frame buffer'*) _bdisp_sysw "$_v/bind" 1 ;;
			esac
		done
	fi
	_bdisp_sysw /sys/class/graphics/fb0/blank 0
	_blog=
	for _c in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh /ps4hdd/system/boot/ps4-boot-log.sh; do
		[ -x "$_c" ] && _blog=$_c && break
	done
	if [ -n "$_blog" ]; then
		"$_blog" continue-logs >/dev/null 2>&1 || true
		PS4_BLOG_STAGE=desktop "$_blog" info "desktop-pre: preparing X11 & desktop" >/dev/null 2>&1 || true
	fi
	touch /run/ps4-splash-stop /run/ps4-splash-closed /run/ps4-console-live 2>/dev/null || true
	: >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true
	: >/data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
	ln -sf /dev/null /etc/systemd/system/ps4-boot-splash.service 2>/dev/null || true
	rm -f /etc/systemd/system/multi-user.target.wants/ps4-boot-splash.service 2>/dev/null || true
	_spl=/usr/local/sbin/ps4-boot-splash.sh
	[ -x "$_spl" ] || _spl=/ps4hdd/system/boot/ps4-boot-splash.sh
	[ -x "$_spl" ] && "$_spl" stop >/dev/null 2>&1 || true
	for _p in $(pidof ps4-boot-splash 2>/dev/null); do kill -9 "$_p" 2>/dev/null || true; done
	persist_mode logs
}

arch_pre_anim() {
	touch /run/ps4-anim-product-active 2>/dev/null || true
	rm -f /run/ps4-console-live /run/ps4-logger-only 2>/dev/null || true
	printf '0 0 0 0\n' >/proc/sys/kernel/printk 2>/dev/null || true
	dmesg -n 0 2>/dev/null || true
	ln -sf /dev/null /etc/systemd/system/ps4-hush-console-early.service 2>/dev/null || true
	rm -f /etc/systemd/system/sysinit.target.wants/ps4-hush-console-early.service 2>/dev/null || true
	for _ag in /usr/local/sbin/ps4-anim-hdmi-guard.sh /data/linux/boot/ps4-anim-hdmi-guard.sh \
		/bin/ps4-anim-hdmi-guard.sh /ps4hdd/system/boot/ps4-anim-hdmi-guard.sh; do
		[ -x "$_ag" ] && "$_ag" >/dev/null 2>&1 && break
	done
	persist_mode animation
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
arch-pre-logs)
	arch_pre_logs
	;;
arch-pre-anim)
	arch_pre_anim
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
	echo "usage: $0 resolve|apply|apply-logs|apply-anim|handoff|handoff-logs|handoff-anim|arch-pre-logs|arch-pre-anim" >&2
	exit 1
	;;
esac
exit 0

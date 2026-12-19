#!/bin/sh
# Display-first splash. Busybox sleep is INTEGER only — never sleep 0.xx.
# NEVER redirect to missing /sys|/proc (ash: "can't create …").
# NEVER leave HDMI black: paint fbraw OR rebind console + big error.
umask 000
# Display-first: only lightweight dirs before paint. NEVER block on status/fonts here.
PS4_BOOT_PATHS_SOURCED=1
[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh
if command -v ps4_ensure_display_tree >/dev/null 2>&1; then
	ps4_ensure_display_tree
else
	for _d in /run /tmp /etc/ps4-splash /dev; do
		[ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
		[ -d "$_d" ] && chmod 0777 "$_d" 2>/dev/null || true
	done
fi

# Boot log SoT only — /run used solely when UFS boot dirs are not mounted yet.
# LOGGER-ONLY: never printf >>ps4-boot.log
slog() {
	if ! command -v ps4_boot_log >/dev/null 2>&1; then
		# shellcheck disable=SC1091
		. /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
	fi
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log splash "$*"
	elif [ -x /bin/ps4-boot-log.sh ]; then
		PS4_BLOG_STAGE=splash PS4_BLOG_FORCE=1 /bin/ps4-boot-log.sh info "$*" >/dev/null 2>&1 || true
	else
		# Pre-UFS only (tmpfs) — flushed into SoT once paths exist
		printf '%s\n' "[splash] $*" >>/run/ps4-splash.log 2>/dev/null || true
	fi
	# Only surface FAIL/warn on the status line — never paint/animate spam.
	# MUST quote "$*" — unquoted case breaks on "paint ok: … (8294400)" → ash
	# "syntax error: unexpected word (expecting \")\")" on HDMI.
	case "$*" in
	FAIL:*|fail:*|WARN:*|warn:*|restored*|STOPPED*|*"boot stuck"*|*"early boot"*)
		printf '%s\n' "$*" >/run/ps4-boot-status 2>/dev/null || true
		;;
	esac
}

# Seed /run strip from baked default so first frames never lack text.
ps4_status_seed_strip() {
	[ -s /run/ps4-status-strip.raw ] && return 0
	if [ -s /etc/ps4-splash/status-default.raw ]; then
		cp -f /etc/ps4-splash/status-default.raw /run/ps4-status-strip.raw 2>/dev/null || \
			cat /etc/ps4-splash/status-default.raw >/run/ps4-status-strip.raw 2>/dev/null || true
		# First splash status — Welcome; later steps overwrite (e2fsck/disk/…)
		printf '%s\n' "Welcome To Linux!" >/run/ps4-boot-status 2>/dev/null || true
		return 0
	fi
	return 1
}

# Re-paint status AFTER every full-frame paint (frames cover the text band).
# NEVER-AGAIN: blit-every-3rd-frame made text vanish between frames (looked "gone").
# Inline dd — no fork of fbstatus.sh per frame (that was too slow / flaky).
paint_status() {
	[ "${PS4_SKIP_STATUS:-0}" = "1" ] && return 0
	FB=/dev/fb0
	[ -e "$FB" ] || return 0
	if [ ! -s /run/ps4-status-strip.raw ]; then
		ps4_status_seed_strip || true
		if [ ! -s /run/ps4-status-strip.raw ]; then
			_miss=${PS4_STATUS_MISS:-0}
			_miss=$((_miss + 1))
			PS4_STATUS_MISS=$_miss
			export PS4_STATUS_MISS
			# Rebuild strip often while empty — missing strip looked like text "vanished"
			[ $((_miss % 3)) -eq 1 ] || return 0
			[ -x /bin/ps4-fbstatus.sh ] && PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
			[ -s /run/ps4-status-strip.raw ] || return 0
		fi
	fi
	# Cache geometry once
	if [ -z "${PS4_STATUS_Y:-}" ] || [ -z "${PS4_STATUS_STRIDE:-}" ]; then
		_sw=1920
		_sh=1080
		if [ -r /sys/class/graphics/fb0/virtual_size ]; then
			OLDIFS=$IFS
			IFS=,
			read -r _sw _sh </sys/class/graphics/fb0/virtual_size 2>/dev/null || true
			IFS=$OLDIFS
		fi
		[ -n "$_sw" ] || _sw=1920
		[ -n "$_sh" ] || _sh=1080
		[ "$_sw" -gt 1920 ] 2>/dev/null && _sw=1920
		_ss=
		[ -r /sys/class/graphics/fb0/stride ] && _ss=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
		case $_ss in ''|*[!0-9]*) _ss=$((_sw * 4)) ;; esac
		_gh=16
		_spin=$((_sh * 847 / 1080))
		_band=$((_sh - _spin))
		_sy=$((_spin + (_band - _gh) / 2))
		[ "$_sy" -gt $((_sh - _gh - 4)) ] && _sy=$((_sh - _gh - 4))
		[ "$_sy" -lt "$_spin" ] && _sy=$_spin
		[ "$_sy" -lt 0 ] && _sy=0
		PS4_STATUS_Y=$_sy
		PS4_STATUS_STRIDE=$_ss
		PS4_STATUS_GH=$_gh
		PS4_STATUS_NEED=$((_sw * _gh * 4))
		export PS4_STATUS_Y PS4_STATUS_STRIDE PS4_STATUS_GH PS4_STATUS_NEED
	fi
	_sz=$(wc -c </run/ps4-status-strip.raw 2>/dev/null | tr -d ' ')
	[ "$_sz" = "${PS4_STATUS_NEED:-122880}" ] || return 0
	dd if=/run/ps4-status-strip.raw of="$FB" bs="${PS4_STATUS_STRIDE}" \
		seek="${PS4_STATUS_Y}" count="${PS4_STATUS_GH}" conv=notrunc 2>/dev/null || true
}

# Prefer centralized singleton from boot-paths; tiny fallback if not sourced.
if ! command -v ps4_status_worker_start >/dev/null 2>&1; then
	ps4_status_worker_start() {
		[ -x /bin/ps4-fbstatus.sh ] || return 0
		command -v ps4_pid_alive >/dev/null 2>&1 && ps4_pid_alive /run/ps4-fbstatus.pid && return 0
		(
			PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
			while [ ! -f /run/ps4-splash-stop ]; do
				PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
				sleep 1
			done
		) &
		echo $! >/run/ps4-fbstatus.pid 2>/dev/null || true
	}
fi

sysw() {
	[ -e "$1" ] || return 0
	# Skip redundant writes to vtcon*/bind or fb*/blank (avoids fbcon rebind black flash)
	case "$1" in
	*/bind|*/blank)
		[ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0
		;;
	esac
	printf '%s' "$2" >"$1" || true
}

ensure_fs() {
	for _d in /proc /sys /dev /run /tmp; do
		[ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
	done
	[ -d /proc/sys ] || mount -t proc proc /proc 2>/dev/null || true
	[ -d /sys/class ] || mount -t sysfs sysfs /sys 2>/dev/null || true
}

bind_vtcon() {
	ensure_fs
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			sysw "$v/bind" 1
		done
	fi
	# LOGGER-ONLY: never raise console (was 4 — raw kmsg on HDMI in logs mode)
	sysw /proc/sys/kernel/printk "1 4 1 7"
	dmesg -n 1 2>/dev/null || true
}

unbind_vtcon() {
	ensure_fs
	sysw /proc/sys/kernel/printk "0 0 0 0"
	dmesg -n 0 2>/dev/null || true
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			sysw "$v/bind" 0
		done
	fi
	sysw /sys/class/graphics/fbcon/cursor_blink 0
}

hush() {
	# Explicit anim — bare argv used to force anim then race cmdline; keep splash≠logs.
	if [ -x /bin/ps4-hush-console.sh ]; then
		/bin/ps4-hush-console.sh anim || true
		return 0
	fi
	unbind_vtcon
	sysw /sys/class/graphics/fb0/blank 0
}

unblank() {
	sysw /sys/class/graphics/fb0/blank 0
}

# Wait until /dev/fb0 exists (devtmpfs + mdev). Never paint into the void.
wait_fb0() {
	ensure_fs
	[ -e /dev/fb0 ] && return 0
	# Populate /dev if empty
	if [ -x /bin/mdev ]; then
		/bin/mdev -s 2>/dev/null || true
	elif [ -x /sbin/mdev ]; then
		/sbin/mdev -s 2>/dev/null || true
	fi
	# Some kernels need the graphics node created manually
	if [ ! -e /dev/fb0 ] && [ -e /sys/class/graphics/fb0/dev ]; then
		majmin=$(cat /sys/class/graphics/fb0/dev 2>/dev/null)
		maj=${majmin%:*}
		min=${majmin#*:}
		if [ -n "$maj" ] && [ -n "$min" ] && [ ! -e /dev/fb0 ]; then
			mknod -m 666 /dev/fb0 c "$maj" "$min" 2>/dev/null || true
		fi
	fi
	n=0
	while [ "$n" -lt 40 ]; do
		[ -e /dev/fb0 ] && return 0
		if [ -x /bin/busybox ]; then
			/bin/busybox usleep 100000 2>/dev/null || sleep 1
		else
			sleep 1
		fi
		n=$((n + 1))
	done
	return 1
}

fb_geom() {
	W=1920
	H=1080
	BPP=32
	STRIDE=0
	need=8294400
	if [ -r /sys/class/graphics/fb0/virtual_size ]; then
		OLDIFS=$IFS
		IFS=,
		read -r W H </sys/class/graphics/fb0/virtual_size 2>/dev/null || true
		IFS=$OLDIFS
	fi
	[ -n "$W" ] || W=1920
	[ -n "$H" ] || H=1080
	[ -r /sys/class/graphics/fb0/bits_per_pixel ] && BPP=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null)
	[ -n "$BPP" ] || BPP=32
	need=$((W * H * (BPP / 8)))
	if [ -r /sys/class/graphics/fb0/stride ]; then
		STRIDE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
		[ -n "$STRIDE" ] && [ "$STRIDE" -gt 0 ] 2>/dev/null && need=$((STRIDE * H))
	fi
	# Export for callers
	FB_W=$W
	FB_H=$H
	FB_NEED=$need
}

# Paint sources: tmpfs first, then initramfs /etc ONLY during anim.
# NEVER read /ps4hdd|/data during spin — that freezes the spinner on "waiting for disk".
DIRS="/run/ps4-splash-ram /etc/ps4-splash /etc"

# Background: copy frames /etc → /run (tmpfs). Animator must NOT wait on this.
# GIF is NOT decoded here (no busybox GIF) — Mac bake expands GIF → .fbraw.
ps4_splash_preload_ram() {
	_ram=/run/ps4-splash-ram
	[ -f "$_ram/.ready" ] && return 0
	command -v ps4_ensure_dir >/dev/null 2>&1 && ps4_ensure_dir "$_ram" || mkdir -p "$_ram" 2>/dev/null || true
	fb_geom
	_need=$FB_NEED
	_w=$FB_W
	_h=$FB_H
	_avail=
	[ -r /proc/meminfo ] && _avail=$(awk '/MemAvailable:/ {print int($2/1024)}' /proc/meminfo 2>/dev/null)
	_need_mb=$((_need * 12 / 1048576))
	[ "$_need_mb" -lt 1 ] && _need_mb=1
	if [ -n "$_avail" ] && [ "$_avail" -gt 0 ] 2>/dev/null; then
		if [ "$_need_mb" -gt 128 ] || [ "$((_avail - _need_mb))" -lt 256 ]; then
			slog "preload skip: need=${_need_mb}MiB avail=${_avail}MiB (paint from /etc)"
			: >"$_ram/.skip" 2>/dev/null || true
			return 1
		fi
	fi
	_n=0
	_i=0
	while [ "$_i" -lt 12 ]; do
		_idx=$(printf '%02d' "$_i")
		_src=
		# /etc only — already in RAM from initramfs; never block on UFS/HDD
		for _c in \
			"/etc/ps4-splash/ps4-arch-boot-splash-${_w}x${_h}-frame${_idx}.fbraw" \
			"/etc/ps4-splash/ps4-arch-boot-splash-frame${_idx}.fbraw"
		do
			[ -r "$_c" ] || continue
			_sz=$(wc -c <"$_c" 2>/dev/null | tr -d ' ')
			[ "$_sz" = "$_need" ] || [ "$_sz" = "8294400" ] || continue
			_src=$_c
			break
		done
		if [ -n "$_src" ]; then
			cat "$_src" >"$_ram/ps4-arch-boot-splash-frame${_idx}.fbraw" 2>/dev/null || \
				cp -f "$_src" "$_ram/ps4-arch-boot-splash-frame${_idx}.fbraw" 2>/dev/null || true
			[ -s "$_ram/ps4-arch-boot-splash-frame${_idx}.fbraw" ] && _n=$((_n + 1))
		fi
		_i=$((_i + 1))
	done
	if [ "$_n" -ge 1 ]; then
		: >"$_ram/.ready" 2>/dev/null || true
		slog "preload ok: ${_n} frames → $_ram (${_w}x${_h})"
		return 0
	fi
	slog "preload: no frames copied"
	return 1
}

# Fire-and-forget preload so spinner starts immediately (never blocks animate).
ps4_splash_preload_ram_bg() {
	[ -f /run/ps4-splash-ram/.ready ] && return 0
	[ -f /run/ps4-splash-ram/.skip ] && return 0
	# Idle priority vs animator (renice/ionice on animate PID)
	( ps4_splash_preload_ram || true ) &
	echo $! >/run/ps4-splash-preload.pid 2>/dev/null || true
	return 0
}

print_error_banner() {
	clear 2>/dev/null || true
	echo ""
	echo "**********************************************"
	echo "  PS4 Linux boot — STOPPED (boot error)"
	echo "  $*"
	echo "  Boot will NOT continue."
	echo "  Reboot to Orbis (Ctrl+Alt+Del / power) then fix."
	echo "  log: /ps4hdd/system/boot/ps4-boot.log"
	echo "**********************************************"
	echo ""
}

show_error() {
	if command -v ps4_splash_stop_clean >/dev/null 2>&1; then
		ps4_splash_stop_clean
	else
		touch /run/ps4-splash-stop 2>/dev/null || true
		[ -f /run/ps4-splash.pid ] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
	fi
	[ -f /run/ps4-fbstatus.pid ] && kill "$(cat /run/ps4-fbstatus.pid)" 2>/dev/null || true
	slog "FAIL: $*"
	# NEVER zero the FB first — that leaves pure black if console rebind fails.
	bind_vtcon
	unblank
	print_error_banner "$*"
}

# Hard stop: show error and never return (callers must not continue boot).
halt_error() {
	show_error "$*"
	# Keep message visible; watchdog may still reboot Orbis later.
	while true; do
		sleep 15
		print_error_banner "$*"
	done
}

# Instant first pixels — no wc/geom/status. Used before hush.
fast_paint() {
	f=$1
	FB=/dev/fb0
	[ -n "$f" ] && [ -r "$f" ] || return 1
	[ -e "$FB" ] || return 1
	unblank
	command -v ps4_fb_lock >/dev/null 2>&1 && ps4_fb_lock || true
	dd if="$f" of="$FB" bs=8294400 count=1 2>/dev/null || \
		dd if="$f" of="$FB" bs=1M count=8 2>/dev/null || \
		cat "$f" >"$FB" 2>/dev/null || {
			command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
			return 1
		}
	command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
	unblank
	return 0
}

# Paint a prebuilt .fbraw with dd (fast). Returns 0 on success.
# ANIM_PAINT=1 → skip fsync/size checks (steady fps path).
paint_file() {
	f=$1
	FB=/dev/fb0
	[ -n "$f" ] && [ -r "$f" ] || return 1
	[ -e "$FB" ] || return 1
	# ANIM_PAINT already unblanked once at animate start. Writing blank=0 every
	# frame rebinds the FB and flashes HDMI black on Baikal.
	if [ "${ANIM_PAINT:-0}" != "1" ]; then
		unblank
	fi
	if [ "${ANIM_PAINT:-0}" = "1" ]; then
		# Steady animation: hold FB lock for frame; status blit is outside (animate loop).
		command -v ps4_fb_lock >/dev/null 2>&1 && ps4_fb_lock || true
		PS4_FB_LOCK_HELD=1
		export PS4_FB_LOCK_HELD
		dd if="$f" of="$FB" bs=8294400 count=1 2>/dev/null || \
			dd if="$f" of="$FB" bs=1M count=8 2>/dev/null || \
			cat "$f" >"$FB" 2>/dev/null || {
				PS4_FB_LOCK_HELD=0
				command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
				return 1
			}
		PS4_FB_LOCK_HELD=0
		command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
		return 0
	fi
	fb_geom
	sz=$(wc -c <"$f" 2>/dev/null | tr -d ' ')
	if [ "$sz" = "$FB_NEED" ] || [ "$sz" = "8294400" ]; then
		command -v ps4_fb_lock >/dev/null 2>&1 && ps4_fb_lock || true
		PS4_FB_LOCK_HELD=1
		export PS4_FB_LOCK_HELD
		dd if="$f" of="$FB" bs="$sz" count=1 conv=fsync 2>/dev/null || \
			dd if="$f" of="$FB" bs=1M conv=fsync 2>/dev/null || \
			cat "$f" >"$FB" 2>/dev/null || {
				PS4_FB_LOCK_HELD=0
				command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
				return 1
			}
		unblank
		[ "${PS4_SKIP_STATUS:-0}" = "1" ] || paint_status
		PS4_FB_LOCK_HELD=0
		command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
		slog "paint ok: $f ($sz)"
		return 0
	fi
	if fast_paint "$f"; then
		slog "paint ok (raw): $f sz=$sz need=$FB_NEED"
		return 0
	fi
	slog "paint skip size mismatch: $f sz=$sz need=$FB_NEED"
	return 1
}

pick_frame() {
	idx=$1
	fb_geom
	for d in $DIRS; do
		for c in \
			"$d/ps4-arch-boot-splash-${FB_W}x${FB_H}-frame${idx}.fbraw" \
			"$d/ps4-arch-boot-splash-frame${idx}.fbraw"
		do
			[ -r "$c" ] || continue
			sz=$(wc -c <"$c" 2>/dev/null | tr -d ' ')
			[ "$sz" = "$FB_NEED" ] || [ "$sz" = "8294400" ] || continue
			echo "$c"
			return 0
		done
	done
	return 1
}

pick_static() {
	fb_geom
	for d in $DIRS; do
		for c in \
			"$d/ps4-arch-boot-splash-${FB_W}x${FB_H}-frame00.fbraw" \
			"$d/ps4-arch-boot-splash-frame00.fbraw" \
			"$d/ps4-blue-hold.fbraw" \
			"$d/ps4-arch-boot-splash-${FB_W}x${FB_H}.fbraw" \
			"$d/ps4-arch-boot-splash-1080p.fbraw" \
			"$d/ps4-arch-boot-splash-1920x1080.fbraw"
		do
			[ -r "$c" ] || continue
			sz=$(wc -c <"$c" 2>/dev/null | tr -d ' ')
			[ "$sz" = "$FB_NEED" ] || [ "$sz" = "8294400" ] || continue
			echo "$c"
			return 0
		done
	done
	return 1
}

# Solid blue hold — prefer baked fbraw (instant). Shell loop is last resort only.
fill_blue() {
	FB=/dev/fb0
	[ -e "$FB" ] || return 1
	for d in $DIRS; do
		if paint_file "$d/ps4-blue-hold.fbraw"; then
			return 0
		fi
	done
	# Last resort: slow ash fill (should almost never run if blue baked in)
	slog "fill_blue: falling back to ash pixel loop"
	unblank
	fb_geom
	W=$FB_W
	H=$FB_H
	CHUNK=/tmp/ps4-blue64.raw
	LINE=/tmp/ps4-blueline.raw
	: >"$CHUNK" 2>/dev/null || return 1
	i=0
	while [ "$i" -lt 64 ]; do
		printf '\321\160\000\000' >>"$CHUNK"
		i=$((i + 1))
	done
	: >"$LINE"
	need_px=$W
	while [ "$need_px" -ge 64 ]; do
		cat "$CHUNK" >>"$LINE"
		need_px=$((need_px - 64))
	done
	while [ "$need_px" -gt 0 ]; do
		printf '\321\160\000\000' >>"$LINE"
		need_px=$((need_px - 1))
	done
	{
		y=0
		while [ "$y" -lt "$H" ]; do
			cat "$LINE"
			y=$((y + 1))
		done
	} >"$FB" 2>/dev/null || return 1
	unblank
	slog "fill_blue: ash loop ok"
	return 0
}

# First visible pixels: frame00 > blue hold. MUST succeed or show_error.
paint_something() {
	if ! wait_fb0; then
		show_error "no /dev/fb0 — cannot paint HDMI"
		return 1
	fi
	f=$(pick_frame 00 2>/dev/null)
	[ -z "$f" ] && f=$(pick_static 2>/dev/null)
	if [ -n "$f" ] && paint_file "$f"; then
		return 0
	fi
	if fill_blue; then
		return 0
	fi
	show_error "framebuffer paint failed (no fbraw + fill failed)"
	return 1
}

# Monotonic time in microseconds (from /proc/uptime). Busybox ash integer only.
now_us() {
	_up=
	read -r _up _rest </proc/uptime 2>/dev/null || { echo 0; return; }
	_whole=${_up%.*}
	_frac=${_up#*.}
	case $_whole in ''|*[!0-9]*) _whole=0 ;; esac
	# Normalize fractional to exactly 6 digits (usec)
	case ${#_frac} in
		0) _frac=000000 ;;
		1) _frac="${_frac}00000" ;;
		2) _frac="${_frac}0000" ;;
		3) _frac="${_frac}000" ;;
		4) _frac="${_frac}00" ;;
		5) _frac="${_frac}0" ;;
		6) ;;
		*) _frac=$(printf '%s' "$_frac" | cut -c1-6) ;;
	esac
	case $_frac in ''|*[!0-9]*) _frac=0 ;; esac
	echo $((_whole * 1000000 + _frac))
}

usleep_us() {
	_u=$1
	[ -n "$_u" ] && [ "$_u" -gt 0 ] 2>/dev/null || return 0
	if [ -x /bin/busybox ]; then
		/bin/busybox usleep "$_u" 2>/dev/null && return 0
	fi
	usleep "$_u" 2>/dev/null && return 0
	# NEVER no-op: missing usleep used to busy-loop paint → HDMI looks frozen
	# at whatever status was last blitted (e.g. "booting... (15s)").
	if [ "$_u" -ge 1000000 ]; then
		sleep $((_u / 1000000)) 2>/dev/null && return 0
	fi
	# Sub-second: sleep 1 is coarse (~1fps) but keeps the system alive
	sleep 1 2>/dev/null || true
}

ensure_fs
MODE=${1:-once}

# NEVER paint/hush in Boot logs — splash unbind+printk0 fights Nazky loud console (~11s mute).
# Cmdline logs forbids immediately (do NOT wait for P5 console-live / no-boot-anim).
ps4_splash_logs_forbid() {
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
	[ -f /run/ps4-console-live ] && return 0
	for _bd in /ps4hdd/system/boot/ps4-boot-display.txt /data/linux/boot/ps4-boot-display.txt; do
		[ -f "$_bd" ] || continue
		_bv=$(tr -d ' \n\r\t' <"$_bd" 2>/dev/null | tr 'A-Z' 'a-z')
		case "$_bv" in logs|log|verbose|console|text) return 0 ;; esac
	done
	[ -f /ps4hdd/system/boot/ps4-splash-handoff.txt ] || [ -f /data/linux/boot/ps4-splash-handoff.txt ] || return 1
	_ho=
	[ -f /ps4hdd/system/boot/ps4-splash-handoff.txt ] && \
		_ho=$(tr -d ' \n\r\t' </ps4hdd/system/boot/ps4-splash-handoff.txt 2>/dev/null)
	[ -z "$_ho" ] && [ -f /data/linux/boot/ps4-splash-handoff.txt ] && \
		_ho=$(tr -d ' \n\r\t' </data/linux/boot/ps4-splash-handoff.txt 2>/dev/null)
	case "$_ho" in logs:*|logs) return 0 ;; esac
	return 1
}
if [ "$MODE" != "stop" ] && [ "$MODE" != "fail" ] && [ "$MODE" != "fail-halt" ] && [ "$MODE" != "warn" ]; then
	if ps4_splash_logs_forbid; then
		touch /run/ps4-splash-stop /run/ps4-splash-closed /run/ps4-splash-frozen 2>/dev/null || true
		slog "refuse $MODE — Boot logs / no-anim (no HDMI splash paint)"
		exit 0
	fi
fi

if [ "$MODE" = fail ] || [ "$MODE" = fail-halt ]; then
	shift
	halt_error "$*"
	exit 1
fi

# Soft warning — MUST NOT look like hard FAIL (that stopped spinner then restarted it).
# Callers continue boot after this; only `fail`/`fail-halt` show the FAILED banner.
if [ "$MODE" = warn ]; then
	shift
	slog "WARN: $*"
	# Keep HDMI splash alive; status line only (no vtcon error banner).
	if [ -x /bin/ps4-fbstatus.sh ]; then
		/bin/ps4-fbstatus.sh set "$*" 2>/dev/null || true
	fi
	exit 0
fi

if [ "$MODE" = hush ]; then
	# Only hush AFTER something was painted this boot if possible
	[ -e /run/ps4-splash-painted ] || paint_something || true
	hush
	unblank
	exit 0
fi

if [ "$MODE" = stop ]; then
	if command -v ps4_splash_stop_clean >/dev/null 2>&1; then
		ps4_splash_stop_clean
	else
		touch /run/ps4-splash-stop 2>/dev/null || true
		[ -f /run/ps4-splash.pid ] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
	fi
	exit 0
fi

if [ "$MODE" = fill ]; then
	# Display-first: INSTANT dd first (no geom/status), THEN hush vtcon.
	# Early printk-only hush may already have run; full vtcon unbind only here.
	PS4_SKIP_STATUS=1
	export PS4_SKIP_STATUS
	if ! wait_fb0; then
		show_error "no /dev/fb0 — cannot paint HDMI"
		exit 1
	fi
	painted=0
	for f in \
		/etc/ps4-splash/ps4-arch-boot-splash-frame00.fbraw \
		/etc/ps4-splash/ps4-blue-hold.fbraw
	do
		if fast_paint "$f"; then
			painted=1
			slog "fill fast_paint ok: $f"
			break
		fi
	done
	if [ "$painted" != 1 ]; then
		# Fall back to full picker / ash blue
		paint_something || exit 1
	fi
	touch /run/ps4-splash-painted 2>/dev/null || true
	hush
	unblank
	# Do NOT start status worker here — animate starts the singleton next
	# (fill+animate both starting workers was a strip race).
	exit 0
fi

STOP=/run/ps4-splash-stop
if command -v ps4_ensure_dir >/dev/null 2>&1; then
	ps4_ensure_dir /run
else
	[ -e /run ] || mkdir -p /run >/dev/null 2>&1 || true
fi

if [ "$MODE" = animate ]; then
	# NEVER restart after handoff / close / error (direct invoke bypasses start_animate).
	if command -v ps4_splash_is_closed >/dev/null 2>&1 && ps4_splash_is_closed; then
		exit 0
	fi
	[ -f /run/ps4-splash-frozen ] && exit 0
	[ -f /run/ps4-splash-closed ] && exit 0
	[ -f /ps4hdd/system/boot/ps4-splash-handoff.txt ] && exit 0
	[ -f /ps4hdd/system/boot/ps4-splash-closed ] && exit 0
	# Claim singleton: if another animator holds the pid and is live, exit
	# (replacement must go through ps4_splash_start_animate which stops first).
	if [ -f /run/ps4-splash.pid ]; then
		_old=$(cat /run/ps4-splash.pid 2>/dev/null)
		if [ -n "$_old" ] && [ "$_old" != "$$" ] && kill -0 "$_old" 2>/dev/null; then
			exit 0
		fi
	fi
	if command -v ps4_splash_is_closed >/dev/null 2>&1 && ps4_splash_is_closed; then
		exit 0
	fi
	[ -f /run/ps4-splash-frozen ] && exit 0
	rm -f "$STOP"
	echo $$ >/run/ps4-splash.pid 2>/dev/null || true
	if ! paint_something; then
		rm -f /run/ps4-splash.pid 2>/dev/null || true
		exit 1
	fi
	touch /run/ps4-splash-painted 2>/dev/null || true
	hush
	unblank

	# Status under spinner — seed baked strip FIRST (instant text), then worker
	# refreshes from ps4_blog. Every frame re-blits after full-frame paint.
	if command -v ps4_boot_splash_t0_ensure >/dev/null 2>&1; then
		ps4_boot_splash_t0_ensure
	elif [ ! -f /run/ps4-splash-t0 ]; then
		cut -d. -f1 /proc/uptime >/run/ps4-splash-t0 2>/dev/null || echo 0 >/run/ps4-splash-t0
	fi
	if [ ! -s /run/ps4-boot-status ]; then
		printf '%s\n' "Welcome To Linux!" >/run/ps4-boot-status 2>/dev/null || true
	fi
	ps4_status_seed_strip || true
	# Rebuild strip only (no FB blit) — animator owns blits under ps4_fb_lock
	[ -x /bin/ps4-fbstatus.sh ] && PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
	paint_status
	ps4_status_worker_start

	# NEVER block the spinner on preload — start spinning from /etc NOW,
	# copy into /run in background (idle ionice). Not a GIF decode issue.
	ps4_splash_preload_ram_bg || true

	# Cache 12 frame paths once — prefer /run then /etc (never HDD)
	fb_geom
	nframes=0
	i=0
	while [ "$i" -lt 12 ]; do
		idx=$(printf '%02d' "$i")
		f=$(pick_frame "$idx" 2>/dev/null)
		eval "F_$i=\"\$f\""
		[ -n "$f" ] && nframes=$((nframes + 1))
		i=$((i + 1))
	done
	if [ "$nframes" -lt 1 ]; then
		f=$(pick_static 2>/dev/null)
		F_0=$f
		nframes=1
	fi
	# One full spin / second → 12 fps when 12 frames present
	if [ "$nframes" -ge 12 ]; then
		nframes=12
		PERIOD_US=83333
	else
		PERIOD_US=$((1000000 / nframes))
		[ "$PERIOD_US" -lt 50000 ] && PERIOD_US=50000
	fi
	slog "animate: nframes=$nframes period_us=$PERIOD_US (target 1 spin/sec, bg preload)"

	# Highest priority for animator vs disk/e2fsck workers
	if command -v renice >/dev/null 2>&1; then
		renice -n -15 -p $$ >/dev/null 2>&1 || true
	fi
	if command -v ionice >/dev/null 2>&1; then
		ionice -c1 -n0 -p $$ >/dev/null 2>&1 || ionice -c2 -n0 -p $$ >/dev/null 2>&1 || true
	fi

	ANIM_PAINT=1
	export ANIM_PAINT
	start_us=$(now_us)
	frame_i=0
	_refresh_paths=0
	while [ ! -f "$STOP" ] && [ ! -f /run/ps4-splash-frozen ]; do
		# Re-check stop immediately before paint — stop mid-sleep still wiped text
		[ -f "$STOP" ] && break
		[ -f /run/ps4-splash-frozen ] && break
		# Skip ahead if we fell behind (keeps wall-clock 1 spin/sec)
		now=$(now_us)
		elapsed=$((now - start_us))
		[ "$elapsed" -lt 0 ] && elapsed=0
		target_i=$((elapsed / PERIOD_US))
		if [ "$target_i" -gt "$frame_i" ]; then
			frame_i=$target_i
		fi
		# Once tmpfs preload finishes, refresh paths (still never touch HDD)
		if [ "$_refresh_paths" = 0 ] && [ -f /run/ps4-splash-ram/.ready ]; then
			_refresh_paths=1
			_j=0
			while [ "$_j" -lt 12 ]; do
				_ix=$(printf '%02d' "$_j")
				_nf=$(pick_frame "$_ix" 2>/dev/null)
				[ -n "$_nf" ] && eval "F_$_j=\"\$_nf\""
				_j=$((_j + 1))
			done
		fi
		idx=$((frame_i % nframes))
		eval "f=\$F_$idx"
		if [ -n "$f" ]; then
			paint_file "$f" || true
			paint_status
		else
			fill_blue || true
			paint_status
		fi
		# Re-quiet printk only — full anim hush every frame fought e2fsck for CPU/IO.
		if [ $((frame_i % 96)) -eq 0 ]; then
			if [ -x /bin/ps4-hush-console.sh ]; then
				/bin/ps4-hush-console.sh printk || true
			else
				unbind_vtcon
			fi
		fi
		frame_i=$((frame_i + 1))
		# Sleep until next deadline (wake early if stop/frozen)
		now=$(now_us)
		next_deadline=$((start_us + frame_i * PERIOD_US))
		delay=$((next_deadline - now))
		if [ "$delay" -gt 1000 ]; then
			# Cap sleep slices so STOP is noticed within ~50ms
			_left=$delay
			while [ "$_left" -gt 1000 ]; do
				[ -f "$STOP" ] && break
				[ -f /run/ps4-splash-frozen ] && break
				_slice=$_left
				[ "$_slice" -gt 50000 ] && _slice=50000
				usleep_us "$_slice"
				_left=$((_left - _slice))
			done
		fi
	done
	# Graceful exit: one last status blit so HDMI keeps the phase line
	paint_status
	slog "animate: graceful stop"
	[ -f /run/ps4-fbstatus.pid ] && kill "$(cat /run/ps4-fbstatus.pid)" 2>/dev/null || true
	rm -f /run/ps4-splash.pid /run/ps4-fbstatus.pid 2>/dev/null || true
	exit 0
fi

# once
if paint_something; then
	touch /run/ps4-splash-painted 2>/dev/null || true
	hush
	unblank
	# Handoff freeze / stop: never start worker (races wipe the frozen status line)
	if [ "${PS4_SPLASH_HANDOFF:-0}" != "1" ] && [ ! -f /run/ps4-splash-stop ] && [ ! -f /run/ps4-splash-frozen ]; then
		ps4_status_worker_start
	fi
	paint_status
	exit 0
fi
exit 1

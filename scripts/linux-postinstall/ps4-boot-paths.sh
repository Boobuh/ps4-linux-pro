#!/bin/sh
# Ensure every boot path exists with FULL permissions (umask 000 / mode 0777).
# Source from initramfs helpers:  . /bin/ps4-boot-paths.sh
# Or run: /bin/ps4-boot-paths.sh ensure-all
#
# NEVER write logs/health/status without ps4_ensure_parent first — ash
# "can't create … nonexistent directory" on HDMI otherwise.
#
# NEVER-AGAIN: check existence BEFORE create. If the path already exists
# (file, dir, mount, device), do NOT call mkdir/mknod/touch. Blind mkdir on
# an existing /ps4hdd mount prints "File exists" on HDMI and looks like a crash.
umask 000

# mkdir ONLY if path is completely absent. Never mkdir over an existing node.
# Args: dir…
ps4_ensure_dir() {
	_d=
	for _d in "$@"; do
		[ -n "$_d" ] || continue
		# Already there (dir, file, mount, device) — never mkdir
		if [ -e "$_d" ] || [ -L "$_d" ] || [ -d "$_d" ]; then
			[ -d "$_d" ] && chmod 0777 "$_d" 2>/dev/null || chmod a+rwx "$_d" 2>/dev/null || true
			continue
		fi
		# Missing — create once; swallow all mkdir noise
		mkdir -p "$_d" >/dev/null 2>&1 || true
		[ -d "$_d" ] || continue
		chmod 0777 "$_d" 2>/dev/null || chmod a+rwx "$_d" 2>/dev/null || true
	done
	return 0
}

# Alias — all boot code must use this instead of bare mkdir
ps4_mkdir() {
	ps4_ensure_dir "$@"
}

# Ensure parent directory of a file path exists (full perms).
ps4_ensure_parent() {
	_f=$1
	[ -n "$_f" ] || return 0
	_dir=${_f%/*}
	[ -n "$_dir" ] && [ "$_dir" != "$_f" ] && ps4_ensure_dir "$_dir"
	return 0
}

# Byte size without ash redirect. NEVER `wc -c <"$f"` — missing file prints
# `sh: can't open …: no such file` on HDMI even with 2>/dev/null on wc.
ps4_filesize() {
	_f=$1
	[ -n "$_f" ] && [ -f "$_f" ] || { echo 0; return 0; }
	# wc FILE → "1234 filename" — first field only
	_s=$(wc -c "$_f" 2>/dev/null | tr -s ' \t' ' ')
	_s=${_s# }
	echo "${_s%% *}"
	return 0
}

# chmod only when the path exists (missing LIVE → no HDMI spam).
ps4_chmod_existing() {
	_mode=$1
	shift
	_p=
	for _p in "$@"; do
		[ -n "$_p" ] || continue
		[ -e "$_p" ] || continue
		chmod "$_mode" "$_p" 2>/dev/null || true
	done
	return 0
}

# Create an empty file ONLY if missing (never truncate an existing file).
ps4_ensure_file() {
	_path=$1
	[ -n "$_path" ] || return 0
	[ -e "$_path" ] && return 0
	ps4_ensure_parent "$_path"
	[ -e "$_path" ] && return 0
	: >>"$_path" 2>/dev/null || true
	chmod a+rw "$_path" 2>/dev/null || true
	return 0
}

# Device node: create ONLY if missing.
ps4_ensure_node() {
	_path=$1
	_type=$2
	_maj=$3
	_min=$4
	_mode=${5:-666}
	[ -n "$_path" ] || return 0
	[ -e "$_path" ] && return 0
	ps4_ensure_parent "$_path"
	[ -e "$_path" ] && return 0
	mknod -m "$_mode" "$_path" "$_type" "$_maj" "$_min" >/dev/null 2>&1 || true
	return 0
}

# --- Race-safe locks / singletons / atomic writes (boot never-again) ---
# mkdir-based locks: work on busybox without flock(1).
ps4_lock_acquire() {
	_lockroot=${PS4_LOCK_DIR:-/run}
	_lk="${_lockroot}/ps4-lock.${1:-anon}"
	_tries=${2:-40}
	_n=0
	ps4_ensure_dir "$_lockroot"
	while ! mkdir "$_lk" 2>/dev/null; do
		_n=$((_n + 1))
		# Stale lock breaker: holder crashed mid-paint → forever-block looks like freeze
		if [ "$_n" -eq 10 ] || [ "$_n" -eq 25 ]; then
			rmdir "$_lk" 2>/dev/null || true
		fi
		[ "$_n" -ge "$_tries" ] && return 1
		if [ -x /bin/busybox ]; then
			/bin/busybox usleep 25000 2>/dev/null || true
		else
			# must not spin hot if usleep missing
			sleep 1 2>/dev/null || true
		fi
	done
	return 0
}

# Drop leftover lock dirs from a killed animator (call on splash start).
ps4_locks_reset() {
	_lockroot=${PS4_LOCK_DIR:-/run}
	rmdir "${_lockroot}/ps4-lock.fb" 2>/dev/null || true
	rmdir "${_lockroot}/ps4-lock.fbstatus" 2>/dev/null || true
	rmdir "${_lockroot}/ps4-lock.splash_start" 2>/dev/null || true
	rmdir "${_lockroot}/ps4-lock.fbstatus_worker" 2>/dev/null || true
	rm -rf /run/ps4-fbstatus.lock 2>/dev/null || true
	return 0
}

ps4_lock_release() {
	_lockroot=${PS4_LOCK_DIR:-/run}
	rmdir "${_lockroot}/ps4-lock.${1:-anon}" 2>/dev/null || true
}

# True if pidfile names a live process.
ps4_pid_alive() {
	_pf=$1
	[ -f "$_pf" ] || return 1
	_pid=$(cat "$_pf" 2>/dev/null)
	[ -n "$_pid" ] || return 1
	kill -0 "$_pid" 2>/dev/null
}

# Kill process from pidfile and wait briefly so a replacement can start cleanly.
ps4_kill_pidfile() {
	_pf=$1
	[ -f "$_pf" ] || return 0
	_pid=$(cat "$_pf" 2>/dev/null)
	rm -f "$_pf" 2>/dev/null || true
	[ -n "$_pid" ] || return 0
	kill "$_pid" 2>/dev/null || true
	_n=0
	while kill -0 "$_pid" 2>/dev/null; do
		_n=$((_n + 1))
		[ "$_n" -gt 30 ] && { kill -9 "$_pid" 2>/dev/null || true; break; }
		if [ -x /bin/busybox ]; then
			/bin/busybox usleep 50000 2>/dev/null || true
		else
			sleep 1 2>/dev/null || true
		fi
	done
	return 0
}

# Framebuffer paint/blit mutex — animate + status must not tear HDMI.
ps4_fb_lock() { ps4_lock_acquire fb 80; }
ps4_fb_unlock() { ps4_lock_release fb; }

# Parent directory must exist BEFORE any redirect. ash prints
# "can't create …" on HDMI even when the redirect has 2>/dev/null.
ps4_parent_ready() {
	_pd=${1%/*}
	[ -n "$_pd" ] && [ "$_pd" != "$1" ] || return 1
	[ -d "$_pd" ] && return 0
	return 1
}

# True when the file now holds exactly this payload (plus the newline we wrote).
ps4_write_matches() {
	_path=$1
	shift
	[ -f "$_path" ] || return 1
	_got=$(cat "$_path" 2>/dev/null | tr -d '\r')
	[ "$_got" = "$*" ] && return 0
	return 1
}

# Write a small stamp. Prefer in-place overwrite of an existing file:
# dirty UFS often cannot allocate a new inode (tmp), and a stuck node
# makes the next Boot logs paint "can't create …/ps4-boot-health".
# NEVER redirect unless the parent directory is already there.
ps4_write() {
	_path=$1
	shift
	[ -n "$_path" ] || return 0
	# A directory with this name cannot be a stamp file.
	[ -d "$_path" ] && return 0
	ps4_ensure_parent "$_path"
	ps4_parent_ready "$_path" || return 0

	if [ -f "$_path" ] && [ -w "$_path" ]; then
		printf '%s\n' "$*" >"$_path" 2>/dev/null || true
		chmod a+rw "$_path" 2>/dev/null || true
		ps4_write_matches "$_path" "$*" && return 0
	fi

	# Stuck or unwritable node: unlink, then create again.
	if [ -e "$_path" ] || [ -L "$_path" ]; then
		rm -f "$_path" 2>/dev/null || true
	fi
	[ -e "$_path" ] && return 0
	_dir=${_path%/*}
	[ -w "$_dir" ] || return 0

	_tmp="${_path}.tmp.$$"
	if [ ! -e "$_tmp" ] && [ -w "$_dir" ]; then
		printf '%s\n' "$*" >"$_tmp" 2>/dev/null || true
	fi
	if [ -f "$_tmp" ]; then
		chmod a+rw "$_tmp" 2>/dev/null || true
		mv -f "$_tmp" "$_path" 2>/dev/null || {
			rm -f "$_tmp" 2>/dev/null || true
		}
	fi
	if ! ps4_write_matches "$_path" "$*"; then
		# Last try: create the stamp directly (no new tmp inode).
		[ -e "$_path" ] || printf '%s\n' "$*" >"$_path" 2>/dev/null || true
	fi
	chmod a+rw "$_path" 2>/dev/null || true
	return 0
}

# Durable boot health. Linux sees GoldHEN /data as /ps4hdd/data — never
# mkdir /data on the initramfs ramdisk just to hold a health stamp.
ps4_health_set() {
	_st=$1
	[ -n "$_st" ] || return 0
	if [ -d /ps4hdd/system ] || [ -d /ps4hdd/home ] || mountpoint -q /ps4hdd 2>/dev/null; then
		ps4_ensure_dir /ps4hdd/system/boot
		ps4_write /ps4hdd/system/boot/ps4-boot-health "$_st"
	fi
	if [ -d /ps4hdd/data ]; then
		ps4_ensure_dir /ps4hdd/data/linux/boot
		ps4_write /ps4hdd/data/linux/boot/ps4-boot-health "$_st"
	fi
	if [ -d /data/linux ]; then
		ps4_ensure_dir /data/linux/boot
		ps4_write /data/linux/boot/ps4-boot-health "$_st"
	fi
	if [ -d /user/system/boot ]; then
		ps4_write /user/system/boot/ps4-boot-health "$_st"
	fi
	return 0
}

# Append line; ensure parent first.
ps4_append() {
	_path=$1
	shift
	ps4_ensure_parent "$_path"
	# Brief lock so concurrent appends don't interleave mid-line on some FS
	if ps4_lock_acquire "append.$(echo "$_path" | tr '/.' '__')" 20; then
		printf '%s\n' "$*" >>"$_path" 2>/dev/null || true
		ps4_lock_release "append.$(echo "$_path" | tr '/.' '__')"
	else
		printf '%s\n' "$*" >>"$_path" 2>/dev/null || true
	fi
	chmod a+rw "$_path" 2>/dev/null || true
	return 0
}

# Kill every leftover animator via pidfile + pkill + /proc cmdline scan.
# Pidfile races left orphans that kept spinning and wiped the status strip.
ps4_splash_kill_animators() {
	ps4_kill_pidfile /run/ps4-splash.pid
	if [ -f /run/ps4-splash.pid ]; then
		_pid=$(cat /run/ps4-splash.pid 2>/dev/null)
		rm -f /run/ps4-splash.pid 2>/dev/null || true
		[ -n "$_pid" ] && kill -9 "$_pid" 2>/dev/null || true
	fi
	pkill -9 -f 'ps4-init-splash.sh animate' 2>/dev/null || true
	[ -x /bin/busybox ] && /bin/busybox pkill -9 -f 'ps4-init-splash.sh animate' 2>/dev/null || true
	for _p in /proc/[0-9]*; do
		[ -r "$_p/cmdline" ] || continue
		_cmd=$(tr '\0' ' ' <"$_p/cmdline" 2>/dev/null)
		case "$_cmd" in
		*ps4-init-splash.sh*animate*)
			_pid=${_p#/proc/}
			[ "$_pid" = "$$" ] && continue
			kill -9 "$_pid" 2>/dev/null || true
			;;
		esac
	done
	return 0
}

ps4_splash_animator_alive() {
	ps4_pid_alive /run/ps4-splash.pid && return 0
	for _p in /proc/[0-9]*; do
		[ -r "$_p/cmdline" ] || continue
		_cmd=$(tr '\0' ' ' <"$_p/cmdline" 2>/dev/null)
		case "$_cmd" in
		*ps4-init-splash.sh*animate*) return 0 ;;
		esac
	done
	return 1
}

# Graceful stop: raise stop flag and let animate finish its frame loop.
# Only SIGKILL if still alive after ~2s (one spin + margin).
ps4_splash_stop_graceful() {
	touch /run/ps4-splash-stop 2>/dev/null || true
	ps4_kill_pidfile /run/ps4-fbstatus.pid
	# Soft signal first (animate checks STOP between frames)
	if [ -f /run/ps4-splash.pid ]; then
		_pid=$(cat /run/ps4-splash.pid 2>/dev/null)
		[ -n "$_pid" ] && kill "$_pid" 2>/dev/null || true
	fi
	_n=0
	while ps4_splash_animator_alive; do
		_n=$((_n + 1))
		[ "$_n" -gt 40 ] && break
		if [ -x /bin/busybox ]; then
			/bin/busybox usleep 50000 2>/dev/null || true
		else
			sleep 1 2>/dev/null || true
		fi
	done
	# Hard kill only if graceful wait timed out
	if ps4_splash_animator_alive; then
		ps4_splash_kill_animators
	fi
	return 0
}

# Stop splash animator (stop flag FIRST). Prefer graceful; force if needed.
ps4_splash_stop_clean() {
	ps4_splash_stop_graceful
	# Do NOT clear stop here — caller clears when starting a replacement
	return 0
}

# Handoff: graceful spin exit, THEN freeze ONE frame with ONE status line.
# NEVER-AGAIN bugs this fixes:
# 1) paint while animate still runs → next frame wipes text, spinner keeps going
# 2) hardcoded dd seek Y=915 while real status Y≈955 → duplicated text on HDMI
# Arch splash may resume after switch_root until X/jwm — that path must stop-ok.
ps4_splash_handoff_freeze() {
	_msg=${1:-starting Arch desktop...}
	touch /run/ps4-splash-stop 2>/dev/null || true
	ps4_splash_stop_graceful
	ps4_kill_pidfile /run/ps4-fbstatus.pid
	# Prove animator is dead before any freeze paint (orphan = spin + wipe)
	_n=0
	while ps4_splash_animator_alive; do
		ps4_splash_kill_animators
		_n=$((_n + 1))
		[ "$_n" -gt 10 ] && break
		if [ -x /bin/busybox ]; then
			/bin/busybox usleep 40000 2>/dev/null || true
		else
			sleep 1 2>/dev/null || true
		fi
	done
	if command -v ps4_write >/dev/null 2>&1; then
		ps4_write /run/ps4-boot-status "$_msg"
	else
		printf '%s\n' "$_msg" >/run/ps4-boot-status 2>/dev/null || true
	fi
	# Keep stop + freeze + closed so NOTHING can restart animate this boot
	touch /run/ps4-splash-stop /run/ps4-splash-frozen 2>/dev/null || true
	command -v ps4_splash_mark_closed >/dev/null 2>&1 && ps4_splash_mark_closed "handoff:$_msg"
	# Durable hint for Arch ( /run is replaced at switch_root )
	for _d in /ps4hdd/system/boot /data/linux/boot /newroot/ps4hdd/system/boot; do
		[ -d "$_d" ] || continue
		printf '%s\n' "$_msg" >"$_d/ps4-splash-handoff.txt" 2>/dev/null || true
		chmod a+rw "$_d/ps4-splash-handoff.txt" 2>/dev/null || true
	done
	[ -x /bin/ps4-fbstatus.sh ] && /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
	# once: single static frame; PS4_SPLASH_HANDOFF skips status-worker restart
	if [ -x /bin/ps4-init-splash.sh ]; then
		PS4_SKIP_STATUS=0 PS4_SPLASH_HANDOFF=1 /bin/ps4-init-splash.sh once >/dev/null 2>&1 || true
	fi
	# Blit with fbstatus geometry ONLY — never hardcoded Y (that duplicated the line)
	[ -x /bin/ps4-fbstatus.sh ] && /bin/ps4-fbstatus.sh blit >/dev/null 2>&1 || true
	touch /run/ps4-splash-stop /run/ps4-splash-frozen /run/ps4-splash-closed 2>/dev/null || true
	command -v ps4_splash_mark_closed >/dev/null 2>&1 && ps4_splash_mark_closed "handoff:$_msg"
	return 0
}

# True if splash was permanently closed this boot (handoff / stop-ok / error) — NEVER restart.
ps4_splash_is_closed() {
	[ -f /run/ps4-splash-frozen ] && return 0
	[ -f /run/ps4-splash-closed ] && return 0
	[ -f /run/ps4-linux-boot/failed ] && return 0
	# Durable markers only count after this boot's handoff (see clear_for_new_boot)
	[ -f /run/ps4-splash-closed-armed ] || return 1
	[ -f /ps4hdd/system/boot/ps4-splash-handoff.txt ] && return 0
	[ -f /ps4hdd/system/boot/ps4-splash-closed ] && return 0
	[ -f /data/linux/boot/ps4-splash-handoff.txt ] && return 0
	[ -f /data/linux/boot/ps4-splash-closed ] && return 0
	return 1
}

# True while ps4-desktop-polish.sh runs (async boot). ensure/watchdog must not reset X.
ps4_desktop_polish_active() {
	[ -f /run/ps4-desktop-polish-active ] || return 1
	_now=0 _t=0
	_now=$(date +%s 2>/dev/null || echo 0)
	_t=$(cat /run/ps4-desktop-polish-active 2>/dev/null || echo 0)
	[ "$_t" -gt 0 ] 2>/dev/null || return 1
	[ $((_now - _t)) -le 900 ] 2>/dev/null || {
		rm -f /run/ps4-desktop-polish-active 2>/dev/null || true
		return 1
	}
	if command -v systemctl >/dev/null 2>&1; then
		systemctl is-active --quiet ps4-desktop-polish.service 2>/dev/null && return 0
	fi
	pgrep -f 'ps4-desktop-polish\.sh' >/dev/null 2>&1 && return 0
	return 1
}

ps4_desktop_polish_stamp_begin() {
	date +%s >/run/ps4-desktop-polish-active 2>/dev/null || true
	chmod 644 /run/ps4-desktop-polish-active 2>/dev/null || true
}

ps4_desktop_polish_stamp_end() {
	rm -f /run/ps4-desktop-polish-active 2>/dev/null || true
}

# Call once at early boot BEFORE first animate — drop last boot's durable close flags.
ps4_splash_clear_for_new_boot() {
	rm -f /run/ps4-splash-frozen /run/ps4-splash-closed /run/ps4-splash-closed-armed \
		/run/ps4-splash-stop 2>/dev/null || true
	for _d in /ps4hdd/system/boot /data/linux/boot; do
		[ -d "$_d" ] || continue
		rm -f "$_d/ps4-splash-handoff.txt" "$_d/ps4-splash-closed" 2>/dev/null || true
	done
	return 0
}

# Mark splash permanently closed — start_animate / Arch start must no-op for rest of this boot.
ps4_splash_mark_closed() {
	_why=${1:-closed}
	touch /run/ps4-splash-stop /run/ps4-splash-closed /run/ps4-splash-closed-armed 2>/dev/null || true
	for _d in /run /ps4hdd/system/boot /data/linux/boot /newroot/ps4hdd/system/boot; do
		[ -d "$_d" ] || continue
		printf '%s\n' "$_why" >"$_d/ps4-splash-closed" 2>/dev/null || true
		chmod a+rw "$_d/ps4-splash-closed" 2>/dev/null || true
	done
	return 0
}

# Start animate as a singleton background worker (kills prior animator first).
# NEVER restart after handoff / explicit close / boot error.
ps4_splash_start_animate() {
	[ -x /bin/ps4-init-splash.sh ] || return 1
	if ps4_splash_is_closed; then
		touch /run/ps4-splash-stop 2>/dev/null || true
		return 0
	fi
	if ! ps4_lock_acquire splash_start 60; then
		ps4_locks_reset
		ps4_lock_acquire splash_start 20 || return 1
	fi
	if ps4_splash_is_closed; then
		ps4_lock_release splash_start
		return 0
	fi
	ps4_splash_stop_clean
	ps4_locks_reset
	# Refuse to clear stop if something closed us during stop_clean
	if ps4_splash_is_closed; then
		touch /run/ps4-splash-stop 2>/dev/null || true
		ps4_lock_release splash_start
		return 0
	fi
	rm -f /run/ps4-splash-stop 2>/dev/null || true
	# Seed status so HDMI never sits on bare "booting..." with no phase
	if command -v ps4_write >/dev/null 2>&1; then
		ps4_write /run/ps4-boot-status "waiting for disk..."
	else
		printf '%s\n' "waiting for disk..." >/run/ps4-boot-status 2>/dev/null || true
	fi
	# Highest scheduling class for splash worker (disk wait must not freeze frames)
	if command -v ionice >/dev/null 2>&1 && command -v nice >/dev/null 2>&1; then
		ionice -c1 -n0 nice -n -15 /bin/ps4-init-splash.sh animate >/dev/null 2>&1 &
	elif command -v nice >/dev/null 2>&1; then
		nice -n -15 /bin/ps4-init-splash.sh animate >/dev/null 2>&1 &
	else
		/bin/ps4-init-splash.sh animate >/dev/null 2>&1 &
	fi
	echo $! >/run/ps4-splash.pid 2>/dev/null || true
	ps4_lock_release splash_start
	return 0
}

# Start status worker once (locked claim).
ps4_status_worker_start() {
	[ -x /bin/ps4-fbstatus.sh ] || return 0
	if ! ps4_lock_acquire fbstatus_worker 40; then
		# Stale lock → spinner with no text; break and retry once
		ps4_locks_reset
		ps4_lock_acquire fbstatus_worker 20 || return 0
	fi
	if ps4_pid_alive /run/ps4-fbstatus.pid; then
		ps4_lock_release fbstatus_worker
		return 0
	fi
	rm -f /run/ps4-fbstatus.pid 2>/dev/null || true
	(
		# Async strip rebuild only — never contend with animator for fb0
		PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
		while [ ! -f /run/ps4-splash-stop ]; do
			PS4_STATUS_NO_BLIT=1 /bin/ps4-fbstatus.sh >/dev/null 2>&1 || true
			if [ -x /bin/busybox ]; then
				/bin/busybox sleep 1 2>/dev/null || sleep 1
			else
				sleep 1
			fi
		done
	) &
	echo $! >/run/ps4-fbstatus.pid 2>/dev/null || true
	ps4_lock_release fbstatus_worker
	return 0
}

# Durable cancel paths — /run alone is wiped/replaced at switch_root, so a
# leftover WD would miss /run cancel and false-TIMEOUT (GoldHEN: busybox spam).
ps4_watchdog_cancel_touch() {
	ps4_ensure_dir /run /ps4hdd/system/boot /data/linux/boot
	touch /run/ps4-boot-watchdog-cancel 2>/dev/null || true
	touch /ps4hdd/system/boot/ps4-boot-watchdog-cancel 2>/dev/null || true
	touch /data/linux/boot/ps4-boot-watchdog-cancel 2>/dev/null || true
	return 0
}

ps4_watchdog_cancel_clear() {
	rm -f /run/ps4-boot-watchdog-cancel \
		/ps4hdd/system/boot/ps4-boot-watchdog-cancel \
		/data/linux/boot/ps4-boot-watchdog-cancel \
		/run/ps4-boot-success 2>/dev/null || true
	return 0
}

# Kill initramfs WD hard before switch_root. Cancel-on-/run is NOT enough —
# after switch_root /run is new and /bin/busybox is gone; survivor → FAILED.
ps4_watchdog_handoff_kill() {
	ps4_watchdog_cancel_touch
	for _pf in /run/ps4-boot-watchdog.pid /run/ps4-boot-watchdog-early.pid; do
		[ -f "$_pf" ] || continue
		_pid=$(cat "$_pf" 2>/dev/null)
		rm -f "$_pf" 2>/dev/null || true
		[ -n "$_pid" ] || continue
		kill "$_pid" 2>/dev/null || true
		kill -9 "$_pid" 2>/dev/null || true
		_n=0
		while kill -0 "$_pid" 2>/dev/null; do
			_n=$((_n + 1))
			[ "$_n" -gt 20 ] && break
			if [ -x /bin/busybox ]; then
				/bin/busybox usleep 50000 2>/dev/null || sleep 1 2>/dev/null || true
			else
				sleep 1 2>/dev/null || true
			fi
		done
	done
	# Belt: any leftover ash still running the script name
	if [ -x /bin/busybox ]; then
		/bin/busybox pkill -9 -f 'ps4-boot-watchdog.sh' 2>/dev/null || true
	fi
	pkill -9 -f 'ps4-boot-watchdog.sh' 2>/dev/null || true
	return 0
}

# Start post-UFS watchdog as singleton (cancel early first).
ps4_watchdog_start_postufs() {
	[ -x /bin/ps4-boot-watchdog.sh ] || return 1
	if ! ps4_lock_acquire watchdog_start 40; then
		return 1
	fi
	# Hand off: cancel early WD, wait for it to notice, then start 300s WD
	ps4_watchdog_cancel_touch
	ps4_kill_pidfile /run/ps4-boot-watchdog-early.pid
	ps4_kill_pidfile /run/ps4-boot-watchdog.pid
	ps4_watchdog_cancel_clear
	PS4_WATCHDOG_SEC=${1:-300} /bin/ps4-boot-watchdog.sh >/dev/null 2>&1 &
	echo $! >/run/ps4-boot-watchdog.pid 2>/dev/null || true
	ps4_lock_release watchdog_start
	return 0
}

# =============================================================================
# Boot display products — logs vs animation (HDMI only). File SoT (ps4_boot_log) is
# shared; never branch anim helpers inside the logs product or vice versa.
# Resolver: ps4_boot_resolve_mode → logs | animation
# =============================================================================
ps4_boot_resolve_mode() {
	MODE=animation
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
	grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && MODE=logs
	_anim_file=0
	for _bd in /data/linux/boot/ps4-boot-display.txt /ps4hdd/system/boot/ps4-boot-display.txt; do
		[ -f "$_bd" ] || continue
		_bv=$(cat "$_bd" 2>/dev/null | tr -d ' \n\r\t' | tr 'A-Z' 'a-z')
		case "$_bv" in
		logs | log | verbose | console | text) MODE=logs ;;
		animation | anim | splash) _anim_file=1 ;;
		esac
	done
	if [ -f /run/ps4-boot-display ]; then
		_bv=$(tr -d ' \n\r\t' </run/ps4-boot-display 2>/dev/null | tr 'A-Z' 'a-z')
		case "$_bv" in
		logs | log | verbose | console | text) MODE=logs ;;
		animation | anim | splash) MODE=animation ;;
		esac
	fi
	[ "$MODE" != "logs" ] && [ "$_anim_file" = 1 ] && MODE=animation
	# Cmdline wins (if both tokens, logs wins — NEVER-AGAIN anim-last bug)
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && MODE=animation
	grep -q 'ps4_bootdisp=anim' /run/ps4-cmdline 2>/dev/null && MODE=animation
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
	grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && MODE=logs
	printf '%s\n' "$MODE"
}

# HDMI >>> / console product (never true during anim HDMI unless logs cmdline says so).
ps4_boot_is_logs() {
	[ -f /run/ps4-console-live ] && return 0
	[ -f /run/ps4-logs-started ] && return 0
	case "$(ps4_boot_resolve_mode 2>/dev/null || echo animation)" in
	logs | log | verbose | console | text) return 0 ;;
	esac
	if [ -f /run/ps4-anim-product-active ]; then
		grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
		grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && return 0
		return 1
	fi
	return 1
}

# Animation product — fb/X splash owns HDMI until desktop startup cover ends.
ps4_boot_is_anim() {
	ps4_boot_is_logs && return 1
	if [ -f /run/ps4-anim-product-active ]; then
		return 0
	fi
	case "$(ps4_boot_resolve_mode 2>/dev/null || echo animation)" in
	animation | anim | splash) return 0 ;;
	esac
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && return 0
	grep -q 'ps4_bootdisp=anim' /run/ps4-cmdline 2>/dev/null && return 0
	return 1
}

# Anim status strip: seconds since Linux start (set once at Welcome — not at animate).
ps4_boot_splash_t0_ensure() {
	[ -f /run/ps4-splash-t0 ] && return 0
	[ -e /run ] || mkdir -p /run >/dev/null 2>&1 || true
	cut -d. -f1 /proc/uptime 2>/dev/null >/run/ps4-splash-t0 || echo 0 >/run/ps4-splash-t0
	chmod 644 /run/ps4-splash-t0 2>/dev/null || true
}

# =============================================================================
# Unified boot log SoT — ONE durable file (NEVER dual-append).
# Canonical: /ps4hdd/system/boot/ps4-boot.log
# Visible aliases (symlinks → same file, not copies):
#   /ps4hdd/data/linux/boot/ps4-boot.log   (GoldHEN / Orbis /data on UFS)
#   /data/linux/boot/ps4-boot.log          (Arch path → absolute link to SoT)
# Legacy names (console/e2fsck/splash/fail/…) are also symlinks → SoT basename.
# Format: [YYYY-MM-DD HH:MM:SS] [stage] message
# Stages: orbis|init|splash|grow|watchdog|fail|desktop|timeline|console|boot|heal
# Policy: boot writers MUST use ps4_boot_log / this SoT only — never side .log files.
# HDMI Boot logs: same emit path (ps4-boot-log.sh) paints >>> AND appends once here.
# Permissions: always 0666 (a+rw) on the file; boot dirs 0777.
# =============================================================================
PS4_BOOT_LOG="${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}"
# Compat aliases for older scripts
PS4_BOOT_LOG_HDD="${PS4_BOOT_LOG_HDD:-$PS4_BOOT_LOG}"
PS4_BOOT_LOG_DATA="${PS4_BOOT_LOG_DATA:-/data/linux/boot/ps4-boot.log}"

ps4_boot_log_stamp() {
	date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '????-??-?? ??:??:??'
}

# Replace $_alias with a symlink to the SoT file (merge leftover regular file once).
# $_target is the path stored in the symlink (absolute preferred).
ps4_boot_log_make_symlink() {
	_alias=$1
	_target=$2
	_sot=$3
	[ -n "$_alias" ] && [ -n "$_target" ] && [ -n "$_sot" ] || return 0
	ps4_ensure_parent "$_alias" 2>/dev/null || true
	# Already correct link?
	if [ -L "$_alias" ]; then
		_cur=$(readlink "$_alias" 2>/dev/null || true)
		if [ "$_cur" = "$_target" ] || [ "$_cur" = "$_sot" ]; then
			return 0
		fi
		rm -f "$_alias" 2>/dev/null || true
	elif [ -f "$_alias" ]; then
		# Same inode already?
		if [ "$_alias" -ef "$_sot" ] 2>/dev/null; then
			return 0
		fi
		# Merge orphan copy into SoT once, then replace with link
		if [ "$_alias" != "$_sot" ]; then
			cat "$_alias" >>"$_sot" 2>/dev/null || true
			rm -f "$_alias" 2>/dev/null || true
		fi
	elif [ -e "$_alias" ]; then
		return 0
	fi
	ln -sfn "$_target" "$_alias" 2>/dev/null || true
	return 0
}

# Create SoT (real file) + alias symlinks. NEVER a second real log file.
# Only touches absolute /ps4hdd|/data trees when those mounts already exist
# (never mkdir host /ps4hdd during unit tests / Mac builds).
ps4_boot_log_ensure() {
	umask 000
	_sot=${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}
	_sot_dir=$(dirname "$_sot")
	ps4_ensure_dir "$_sot_dir" 2>/dev/null || true
	[ -d "$_sot_dir" ] && chmod 0777 "$_sot_dir" 2>/dev/null || true
	ps4_ensure_parent "$_sot" 2>/dev/null || true
	# SoT must be a real file (unwrap accidental symlink-to-self loops)
	if [ -L "$_sot" ]; then
		_tgt=$(readlink -f "$_sot" 2>/dev/null || true)
		rm -f "$_sot" 2>/dev/null || true
		[ -n "$_tgt" ] && [ -f "$_tgt" ] && [ "$_tgt" != "$_sot" ] && cp -f "$_tgt" "$_sot" 2>/dev/null || true
	fi
	[ -e "$_sot" ] || : >>"$_sot" 2>/dev/null || true
	chmod 0666 "$_sot" 2>/dev/null || chmod a+rw "$_sot" 2>/dev/null || true

	# GoldHEN / Orbis path on UFS (same volume as /ps4hdd) — production only
	if [ -d /ps4hdd ]; then
		ps4_ensure_dir /ps4hdd/data/linux/boot 2>/dev/null || true
		chmod 0777 /ps4hdd/data/linux/boot 2>/dev/null || true
		# Prefer relative link when SoT is the canonical UFS path
		if [ "$_sot" = "/ps4hdd/system/boot/ps4-boot.log" ]; then
			ps4_boot_log_make_symlink /ps4hdd/data/linux/boot/ps4-boot.log \
				../../../system/boot/ps4-boot.log "$_sot"
		else
			ps4_boot_log_make_symlink /ps4hdd/data/linux/boot/ps4-boot.log "$_sot" "$_sot"
		fi
	fi
	# Arch /data/… — absolute link so mistaken writers still hit UFS SoT
	if [ -d /data/linux ] || [ -d /data ]; then
		ps4_ensure_dir /data/linux/boot 2>/dev/null || true
		chmod 0777 /data/linux/boot 2>/dev/null || true
		ps4_boot_log_make_symlink /data/linux/boot/ps4-boot.log "$_sot" "$_sot"
	fi
	return 0
}

# Usage: ps4_boot_log <stage> message…
# Appends ONCE to the canonical SoT (aliases are symlinks — no second write).
ps4_boot_log() {
	_stage=${1:-boot}
	shift
	# Never log empty or whitespace-only lines
	case "$*" in
	*[![:space:]]*) ;;
	*) return 0 ;;
	esac
	ps4_boot_log_ensure
	_sot=${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}
	_line="[$(ps4_boot_log_stamp)] [${_stage}] $*"
	ps4_append "$_sot" "$_line" 2>/dev/null || true
	chmod 0666 "$_sot" 2>/dev/null || chmod a+rw "$_sot" 2>/dev/null || true
	return 0
}

# Point legacy log filenames at SoT (symlink). Migrates leftover separate files once.
ps4_boot_log_alias_dir() {
	_dir=$1
	_sot=$2
	[ -n "$_dir" ] && [ -n "$_sot" ] || return 0
	[ -d "$_dir" ] || return 0
	ps4_ensure_parent "$_sot"
	[ -e "$_sot" ] || : >>"$_sot" 2>/dev/null || true
	chmod 0666 "$_sot" 2>/dev/null || chmod a+rw "$_sot" 2>/dev/null || true
	_base=$(basename "$_sot")
	for _n in \
		ps4-boot-console.log \
		ps4-initramfs-console.log \
		ps4-e2fsck.log \
		ps4-splash.log \
		ps4-boot-fail.log \
		ps4-boot-watchdog.log \
		ps4-boot-timeline.log \
		ps4-desktop-start.log \
		ps4-linux-app.log \
		ps4-startx.log \
		ps4-init-heal.log \
		ps4-desktop-relaunch.log \
		ps4-initramfs-ssh.log
	do
		_t="$_dir/$_n"
		# Already linked to SoT
		if [ -L "$_t" ]; then
			_cur=$(readlink "$_t" 2>/dev/null || true)
			[ "$_cur" = "$_base" ] || [ "$_cur" = "$_sot" ] && continue
			rm -f "$_t" 2>/dev/null || true
		elif [ -f "$_t" ]; then
			# Same file already?
			if [ "$_t" -ef "$_sot" ] 2>/dev/null; then
				continue
			fi
			# Merge once into SoT then replace
			cat "$_t" >>"$_sot" 2>/dev/null || true
			rm -f "$_t" 2>/dev/null || true
		elif [ -e "$_t" ]; then
			continue
		fi
		ln -sfn "$_base" "$_t" 2>/dev/null || true
	done
	chmod 0666 "$_sot" 2>/dev/null || chmod a+rw "$_sot" 2>/dev/null || true
	return 0
}

ps4_boot_log_aliases() {
	_sot=${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}
	ps4_boot_log_ensure
	_sot_dir=$(dirname "$_sot")
	# Legacy names next to the SoT (relative basename links)
	ps4_boot_log_alias_dir "$_sot_dir" "$_sot"
	# Production absolute trees only when mounted
	if [ -d /data/linux/boot ]; then
		ps4_boot_log_alias_dir /data/linux/boot "$_sot"
		ps4_boot_log_make_symlink /data/linux/boot/ps4-boot.log "$_sot" "$_sot"
	fi
	if [ -d /ps4hdd/data/linux/boot ]; then
		ps4_boot_log_alias_dir /ps4hdd/data/linux/boot "$_sot"
		if [ "$_sot" = "/ps4hdd/system/boot/ps4-boot.log" ]; then
			ps4_boot_log_make_symlink /ps4hdd/data/linux/boot/ps4-boot.log \
				../../../system/boot/ps4-boot.log "$_sot"
		else
			ps4_boot_log_make_symlink /ps4hdd/data/linux/boot/ps4-boot.log "$_sot" "$_sot"
		fi
	fi
	# Unit-test / alternate trees: honor PS4_BOOT_LOG_DATA when under same fixture
	if [ -n "${PS4_BOOT_LOG_DATA:-}" ] && [ "$PS4_BOOT_LOG_DATA" != "$_sot" ]; then
		_ddir=$(dirname "$PS4_BOOT_LOG_DATA")
		if [ -d "$_ddir" ]; then
			ps4_boot_log_make_symlink "$PS4_BOOT_LOG_DATA" "$_sot" "$_sot"
			ps4_boot_log_alias_dir "$_ddir" "$_sot"
		fi
	fi
	return 0
}

# After UFS: merge any orphan Orbis/Arch copies into ONE SoT, symlink aliases, banner.
ps4_boot_log_begin_linux() {
	umask 000
	_sot=${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}
	ps4_ensure_dir /ps4hdd/system/boot
	chmod 0777 /ps4hdd/system/boot 2>/dev/null || true
	ps4_ensure_parent "$_sot"
	[ -e "$_sot" ] || : >>"$_sot" 2>/dev/null || true
	# Merge orphan real files (never leave a second log body behind)
	for _orphan in \
		/data/linux/boot/ps4-boot.log \
		/ps4hdd/data/linux/boot/ps4-boot.log \
		/user/system/boot/ps4-boot.log
	do
		[ -f "$_orphan" ] || continue
		[ -L "$_orphan" ] && continue
		[ "$_orphan" -ef "$_sot" ] 2>/dev/null && continue
		ps4_append "$_sot" "----- merge $(echo "$_orphan" | tr '/' '_') -----"
		cat "$_orphan" >>"$_sot" 2>/dev/null || true
		rm -f "$_orphan" 2>/dev/null || true
	done
	ps4_boot_log_ensure
	ps4_boot_log_aliases
	# Drain pre-UFS tmpfs scraps into SoT (then drop them)
	for _early in /run/ps4-splash.log /run/ps4-boot-watchdog-early.log /run/ps4-boot.log; do
		if [ -s "$_early" ]; then
			ps4_append "$_sot" "----- flush $(basename "$_early") -----"
			cat "$_early" >>"$_sot" 2>/dev/null || true
			rm -f "$_early" 2>/dev/null || true
		fi
	done
	chmod 0666 "$_sot" 2>/dev/null || true
	# First Linux userspace line — always (HDMI already painted in logs via start-logs)
	if command -v ps4_blog_welcome >/dev/null 2>&1; then
		ps4_blog_welcome
	elif [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh welcome 2>/dev/null || true
	else
		ps4_boot_log init "Welcome To Linux!"
	fi
	ps4_boot_log init "===== LINUX INIT display=${PS4_BOOT_DISPLAY:-?} ====="
	return 0
}

# Lightweight tree for display-first (BEFORE UFS).
ps4_ensure_display_tree() {
	umask 000
	ps4_ensure_dir /dev /run /tmp /proc /sys /etc /etc/ps4-splash
	ps4_ensure_node /dev/null c 1 3 666
	ps4_ensure_node /dev/zero c 1 5 666
	ps4_ensure_node /dev/urandom c 1 9 666
	ps4_ensure_node /dev/ptmx c 5 2 666
	return 0
}

# Full boot trees — AFTER /ps4hdd and /data exist (or as mount points only).
ps4_ensure_boot_tree() {
	umask 000
	ps4_ensure_display_tree
	ps4_ensure_dir \
		/etc/dropbear \
		/var /var/run /var/lib /var/lib/ps4-linux-boot \
		/root /root/.ssh \
		/ps4hdd /data /newroot
	if [ -d /ps4hdd ] && { mountpoint -q /ps4hdd 2>/dev/null || [ -d /ps4hdd/system ] || [ -d /ps4hdd/home ]; }; then
		ps4_ensure_dir /ps4hdd/system /ps4hdd/system/boot /ps4hdd/home
	fi
	if [ -d /data ] && { mountpoint -q /data 2>/dev/null || [ -d /data/linux ]; }; then
		ps4_ensure_dir /data/linux /data/linux/boot /data/pkg
	fi
	ps4_boot_log_aliases 2>/dev/null || true
	chmod a+rwx /bin/ps4-*.sh /bin/install-HDD.sh /bin/install-arch.sh 2>/dev/null || true
	for _d in /ps4hdd/system/boot /data/linux/boot /bin /sbin /usr/local/sbin; do
		[ -d "$_d" ] || continue
		chmod a+rwx "$_d" 2>/dev/null || true
		chmod a+rwx "$_d"/ps4-*.sh "$_d"/*.sh 2>/dev/null || true
	done
	return 0
}

if [ "${PS4_BOOT_PATHS_SOURCED:-}" != "1" ]; then
	case ${0##*/} in
	ps4-boot-paths.sh)
		ps4_ensure_boot_tree
		exit 0
		;;
	esac
fi

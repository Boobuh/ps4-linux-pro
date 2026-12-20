#!/bin/sh
# PS4 boot HDMI log helper — Nazky better-initramfs formatting for ALL lines.
# Reference: initramfs.nazky.cpio.gz functions.sh
#   einfo  = >>> cyan
#   ewarn  = >>> yellow
#   eerror = >>> red
# Usage (CLI):
#   ps4-boot-log.sh geom
#   ps4-boot-log.sh await-video
#   ps4-boot-log.sh start-logs
#   ps4-boot-log.sh ok|warn|err|info "message…"
#   ps4-boot-log.sh replay-dmesg
#   . /bin/ps4-boot-log.sh
#
# NEVER-AGAIN: do not call from animation mode (steals splash HDMI).
# NEVER-AGAIN: [OK]/[!!]/[ERR] brackets — not Nazky; always >>> .
# Busybox ash OK — no bashisms.
umask 000

# Exact Nazky ANSI prefixes (functions.sh). ok → einfo (cyan); no separate green bracket.
PS4_BLOG_INFO='\033[1;30m>\033[0;36m>\033[1;36m>'
PS4_BLOG_OK=$PS4_BLOG_INFO
PS4_BLOG_WARN='\033[1;30m>\033[0;33m>\033[1;33m>'
PS4_BLOG_ERR='\033[1;30m>\033[0;31m>\033[1;31m>'
PS4_BLOG_RESET='\033[0m'

ps4_blog_is_logs() {
	# HDMI >>> product only — delegate to boot-paths (shared with hush/display/e2fsck).
	if command -v ps4_boot_is_logs >/dev/null 2>&1; then
		ps4_boot_is_logs
		return $?
	fi
	# Minimal fallback if paths not sourced yet (initramfs early)
	[ -f /run/ps4-console-live ] && return 0
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
	return 1
}

# Geometry from fb0. Prefer 8×16 (240×67 @ 1080p). NEVER leave 80-col defaults —
# that wraps mid-line at ~half HDMI with empty space on the right.
ps4_blog_geom() {
	_cols=240
	_rows=67
	_fw=8
	_fh=16
	# Optional font name hint (VGA8x8 / VGA8x16 / …)
	if [ -r /sys/module/fbcon/parameters/font ]; then
		_fn=$(cat /sys/module/fbcon/parameters/font 2>/dev/null)
		case "$_fn" in
		*8x8*|*8x14*|*8x16*) _fw=8 ;;
		*16x*) _fw=16 ;;
		esac
	fi
	if [ -r /sys/class/graphics/fb0/virtual_size ]; then
		_w=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		_h=$(cut -d, -f2 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		# shellcheck disable=SC2003
		[ -n "$_w" ] && [ "$_w" -gt 0 ] 2>/dev/null && _cols=$(expr "$_w" / "$_fw" 2>/dev/null || echo 240)
		[ -n "$_h" ] && [ "$_h" -gt 0 ] 2>/dev/null && _rows=$(expr "$_h" / "$_fh" 2>/dev/null || echo 67)
	fi
	# Floor: never softer than 160 cols on HD — 80-col wrap is the half-screen bug
	[ "$_cols" -ge 160 ] 2>/dev/null || _cols=240
	[ "$_rows" -ge 25 ] 2>/dev/null || _rows=25
	[ "$_cols" -gt 240 ] 2>/dev/null && _cols=240
	export COLUMNS="$_cols" LINES="$_rows" PS4_BLOG_COLS="$_cols" PS4_BLOG_ROWS="$_rows"
	for _t in /dev/tty0 /dev/tty1 /dev/console; do
		[ -c "$_t" ] || continue
		stty cols "$_cols" rows "$_rows" <"$_t" 2>/dev/null || true
		# Force winsize again (some fbcon resets to 80x25 after bind)
		stty cols "$_cols" rows "$_rows" <"$_t" 2>/dev/null || true
	done
	if [ -t 0 ]; then
		stty cols "$_cols" rows "$_rows" 2>/dev/null || true
	fi
	[ -e /sys/module/vt/parameters/default_utf8 ] && printf '1' >/sys/module/vt/parameters/default_utf8 2>/dev/null || true
	return 0
}

# Raw kernel [uptime] on HDMI is forbidden once unified logger owns the screen.
# Ring buffer still fills — we replay through emit with wall-clock stamps.
ps4_blog_console_quiet_raw() {
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk 2>/dev/null || true
	dmesg -n 1 2>/dev/null || true
	# NEVER-AGAIN 2026-12-18: systemd paints raw `audit: type=1130/1131/1138 …`
	# on HDMI while loglevel=6 (post switch_root cliff). Mute audit if tools exist;
	# durable fix is cmdline audit=0 (ps4-linux-sync logs bootargs).
	if command -v auditctl >/dev/null 2>&1; then
		auditctl -e 0 >/dev/null 2>&1 || true
	fi
	return 0
}

# Apply Orbis wall clock written by the launcher before kexec (unix epoch seconds).
# Without this, initramfs/date stays 1970 and stamps look like a boot timer.
# Idempotent: only sets clock when year looks unset (<2020).
ps4_blog_apply_orbis_clock() {
	[ -f /run/ps4-orbis-clock-applied ] && return 0
	_epoch=
	# Cmdline first — available before UFS (/data|/ps4hdd) so Welcome stamps are real datetime
	if [ -r /proc/cmdline ]; then
		_epoch=$(cat /proc/cmdline 2>/dev/null | tr ' ' '\n' | sed -n 's/^ps4_orbis_utc=//p' | head -n 1 | tr -cd '0-9')
		[ -n "$_epoch" ] && [ "$_epoch" -gt 1700000000 ] 2>/dev/null || _epoch=
	fi
	if [ -z "$_epoch" ]; then
		for _f in \
			/run/ps4-linux-orbis-utc.txt \
			/user/system/boot/ps4-linux-orbis-utc.txt \
			/data/linux/boot/ps4-linux-orbis-utc.txt \
			/ps4hdd/system/boot/ps4-linux-orbis-utc.txt
		do
			[ -r "$_f" ] || continue
			_epoch=$(tr -cd '0-9' <"$_f" 2>/dev/null | head -c 12)
			[ -n "$_epoch" ] && [ "$_epoch" -gt 1700000000 ] 2>/dev/null && break
			_epoch=
		done
	fi
	[ -n "$_epoch" ] || return 1
	_y=
	if command -v date >/dev/null 2>&1; then
		_y=$(date '+%Y' 2>/dev/null) || _y=
	fi
	# Already have a real clock — keep it
	if [ -n "$_y" ] && [ "$_y" -ge 2020 ] 2>/dev/null; then
		touch /run/ps4-orbis-clock-applied 2>/dev/null || true
		return 0
	fi
	# GNU / busybox: date -s @epoch
	if date -s "@${_epoch}" >/dev/null 2>&1; then
		:
	elif command -v busybox >/dev/null 2>&1 && busybox date -s "@${_epoch}" >/dev/null 2>&1; then
		:
	else
		# Fallback: formatted UTC string (busybox without @)
		_fmt=
		if command -v busybox >/dev/null 2>&1; then
			_fmt=$(busybox date -u -d "@${_epoch}" '+%Y-%m-%d %H:%M:%S' 2>/dev/null) || _fmt=
		fi
		[ -n "$_fmt" ] || return 1
		date -u -s "$_fmt" >/dev/null 2>&1 || busybox date -u -s "$_fmt" >/dev/null 2>&1 || return 1
	fi
	touch /run/ps4-orbis-clock-applied 2>/dev/null || true
	printf 'ps4-linux: wall clock from Orbis utc epoch=%s\n' "$_epoch" >/dev/kmsg 2>/dev/null || true
	return 0
}

# Wall clock for every line — no heartbeat timers; duration = stamp delta.
# Format: [YYYY-MM-DD HH:MM:SS]
ps4_blog_stamp() {
	ps4_blog_apply_orbis_clock >/dev/null 2>&1 || true
	_s=
	if command -v date >/dev/null 2>&1; then
		_s=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) || _s=
	fi
	# If still 1970, prefer uptime-relative T+ only as last resort (docs fallback)
	_y=$(date '+%Y' 2>/dev/null) || _y=
	if [ -z "$_s" ] || { [ -n "$_y" ] && [ "$_y" -lt 2020 ] 2>/dev/null; }; then
		_up=$(cut -d. -f1 /proc/uptime 2>/dev/null) || _up=0
		printf '[T+%ss]' "${_up:-0}"
		return 0
	fi
	printf '[%s]' "$_s"
}

# Word-aware wrap to COLUMNS (busybox often has no fold -s).
# Break only at spaces near the RIGHT edge — never at ~half screen.
ps4_blog_wrap() {
	_w=${PS4_BLOG_COLS:-${COLUMNS:-240}}
	[ "$_w" -ge 160 ] 2>/dev/null || _w=240
	# Leave room for stamp "[YYYY-MM-DD HH:MM:SS] " (21) + Nazky ">>> " (4) = 25
	_w=$(expr "$_w" - 25 2>/dev/null || echo 215)
	[ "$_w" -ge 120 ] 2>/dev/null || _w=200
	_in=$1
	# Prefer fold -s when present
	if command -v fold >/dev/null 2>&1; then
		printf '%s\n' "$_in" | fold -s -w "$_w"
		return 0
	fi
	# awk word wrap — long tokens (hex) soft-split only when longer than width
	if command -v awk >/dev/null 2>&1; then
		printf '%s\n' "$_in" | awk -v w="$_w" '
		{
			line=""
			n=split($0, a, / /)
			for (i=1; i<=n; i++) {
				word=a[i]
				while (length(word) > w) {
					if (line!="") { print line; line="" }
					print substr(word,1,w)
					word=substr(word,w+1)
				}
				if (line=="") { line=word; continue }
				if (length(line)+1+length(word) <= w) line=line " " word
				else { print line; line=word }
			}
			if (line!="") print line
		}'
		return 0
	fi
	printf '%s\n' "$_in"
}

# Queue early lines until Welcome+replay owns HDMI (same SoT style later).
ps4_blog_queue_early() {
	_kind=$1
	shift
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	# kind<TAB>message — flushed after Welcome with wall stamps
	printf '%s\t%s\n' "$_kind" "$*" >>/run/ps4-early-blog.txt 2>/dev/null || true
	# SoT immediately when UFS up (same unified file)
	[ "${PS4_BLOG_HDMI_ONLY:-0}" = "1" ] && return 0
	_stage=${PS4_BLOG_STAGE:-init}
	_ts=$(ps4_blog_stamp)
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log "$_stage" "$*"
	else
		printf '%s [%s] %s\n' "$_ts" "$_stage" "$*" >>/ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
		chmod 0666 /ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
	fi
	return 0
}

ps4_blog_flush_early() {
	[ -s /run/ps4-early-blog.txt ] || return 0
	# shellcheck disable=SC2162
	while IFS= read -r _eline || [ -n "$_eline" ]; do
		[ -n "$_eline" ] || continue
		_ek=${_eline%%	*}
		_em=${_eline#*	}
		[ "$_ek" = "$_eline" ] && _ek=info
		PS4_BLOG_HDMI_ONLY=1 PS4_BLOG_FORCE=1 ps4_blog_emit "$_ek" "$_em"
	done </run/ps4-early-blog.txt
	rm -f /run/ps4-early-blog.txt 2>/dev/null || true
	return 0
}

# Nazky: stamp + >>>  (eerror: message stays red until reset)
# Args: kind(info|warn|err) message…
# NEVER-AGAIN: periodic "still running (Ns)" heartbeats — stamp each real event instead.
# NEVER-AGAIN: raw printk [  11.609590] / bare printf on HDMI — always this emitter.
ps4_blog_emit() {
	_kind=$1
	shift
	_msg=$*
	# Never emit empty or whitespace-only log lines (HDMI or SoT)
	case "$_msg" in
	*[![:space:]]*) ;;
	*) return 0 ;;
	esac
	# Boot animation: SoT/file only — NEVER >>> on /dev/console (cliff FORCE included).
	if ! ps4_blog_is_logs; then
		[ "${PS4_BLOG_HDMI_ONLY:-0}" = "1" ] && return 0
		_stage=${PS4_BLOG_STAGE:-console}
		if command -v ps4_boot_log >/dev/null 2>&1; then
			ps4_boot_log "$_stage" "$_msg"
		else
			printf '%s [%s] %s\n' "$(ps4_blog_stamp)" "$_stage" "$_msg" \
				>>/ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
		fi
		return 0
	fi
	# Before unified takeover: queue (no half-screen raw paint)
	if [ "${PS4_BLOG_FORCE:-0}" != "1" ] && [ ! -f /run/ps4-logs-started ]; then
		ps4_blog_queue_early "$_kind" "$_msg"
		return 0
	fi
	ps4_blog_geom
	_ts=$(ps4_blog_stamp)
	case "$_kind" in
	warn) _mark=$PS4_BLOG_WARN ;;
	err) _mark=$PS4_BLOG_ERR ;;
	*) _mark=$PS4_BLOG_INFO ;;
	esac
	_out=/dev/console
	[ -c /dev/tty0 ] && _out=/dev/tty0
	# Collect wrapped lines then print (avoid pipeline subshell losing state)
	_wrapped=$(ps4_blog_wrap "$_msg")
	_first=1
	printf '%s\n' "$_wrapped" | while IFS= read -r _ln || [ -n "$_ln" ]; do
		case "$_ln" in
		*[![:space:]]*) ;;
		*) continue ;;
		esac
		if [ "$_first" = 1 ]; then
			if [ "$_kind" = "err" ]; then
				printf '%s %b %s%b\n' "$_ts" "$_mark" "$_ln" "$PS4_BLOG_RESET" >"$_out" 2>/dev/null \
					|| printf '%s %b %s%b\n' "$_ts" "$_mark" "$_ln" "$PS4_BLOG_RESET"
			else
				printf '%s %b %b%s\n' "$_ts" "$_mark" "$PS4_BLOG_RESET" "$_ln" >"$_out" 2>/dev/null \
					|| printf '%s %b %b%s\n' "$_ts" "$_mark" "$PS4_BLOG_RESET" "$_ln"
			fi
			_first=0
		else
			# Continuation: pad under message (keep stamp column; full-width remainder)
			printf '%s     %s\n' "$_ts" "$_ln" >"$_out" 2>/dev/null || printf '%s     %s\n' "$_ts" "$_ln"
		fi
	done
	# Durable SoT (plain text, stamped, no ANSI) — ONE file only.
	# HDMI >>> above is the live display of the same event; never a second log body.
	# Skip file when PS4_BLOG_HDMI_ONLY=1 (caller already wrote SoT).
	[ "${PS4_BLOG_HDMI_ONLY:-0}" = "1" ] && return 0
	_stage=${PS4_BLOG_STAGE:-console}
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log "$_stage" "$_msg"
	else
		_plain="${_ts} [${_stage}] ${_msg}"
		printf '%s\n' "$_plain" >>/ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
		chmod 0666 /ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
	fi
}

# Every line goes through the ONE emitter: it decides HDMI (logs) vs SoT-file-only (anim).
# NEVER-AGAIN 2026-12-20: an `is_logs || return 0` gate here dropped ALL init lines
# from ps4-boot.log on animation boots (SoT showed only "Welcome", no timings).
ps4_blog_ok() { ps4_blog_emit info "$@"; }
ps4_blog_warn() { ps4_blog_emit warn "$@"; }
ps4_blog_err() { ps4_blog_emit err "$@"; }
ps4_blog_info() { ps4_blog_emit info "$@"; }

# First visible boot line — always. Idempotent per boot (/run stamp).
# HDMI (logs): top of screen after clear. SoT: first Linux userspace banner.
# Anim: seeds /run/ps4-boot-status for splash strip when console is hush.
ps4_blog_welcome() {
	[ -f /run/ps4-welcome-shown ] && return 0
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	if command -v ps4_boot_splash_t0_ensure >/dev/null 2>&1; then
		ps4_boot_splash_t0_ensure
	elif [ ! -f /run/ps4-splash-t0 ]; then
		cut -d. -f1 /proc/uptime >/run/ps4-splash-t0 2>/dev/null || echo 0 >/run/ps4-splash-t0
	fi
	_msg="Welcome To Linux!"
	# Status strip (anim) + file stamp even before HDMI console is live
	printf '%s\n' "$_msg" >/run/ps4-boot-status 2>/dev/null || true
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log init "$_msg"
	else
		_ts=$(ps4_blog_stamp 2>/dev/null || date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '[boot]')
		[ -n "$_ts" ] || _ts='[boot]'
		printf '%s [init] %s\n' "$_ts" "$_msg" >>/ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
		chmod 0666 /ps4hdd/system/boot/ps4-boot.log 2>/dev/null || true
	fi
	# HDMI only in logs product (never steal splash)
	if ps4_blog_is_logs; then
		ps4_blog_geom
		_out=/dev/console
		[ -c /dev/tty0 ] && _out=/dev/tty0
		_ts=$(ps4_blog_stamp)
		# Bright cyan >>> Welcome — first painted line after clear
		printf '%s %b %b%s\n' "$_ts" "$PS4_BLOG_INFO" "$PS4_BLOG_RESET" "$_msg" >"$_out" 2>/dev/null \
			|| printf '%s\n' "$_msg" >"$_out" 2>/dev/null \
			|| printf '%s\n' "$_msg" || true
	fi
	touch /run/ps4-welcome-shown 2>/dev/null || true
	return 0
}

# Classify a raw dmesg/line → ok|warn|err|info
# Yellow = Baikal noise / non-blocking; red = real trouble; green = success markers.
ps4_blog_classify() {
	_l=$1
	case "$_l" in
	*"Call Trace"*|*"Kernel panic"*|*"Oops:"*|*"BUG:"*|*"FATAL"*|*"I/O error"*|*"reset failed"*|*"task abort"*)
		echo err; return ;;
	*"mounted filesystem"*|*"VFS: Mounted"*|*"link is Up"*|*" OK ("*|*"SUCCESS"*|*"carrier: link up"*|*" OK — "*|*" OK "*)
		echo ok; return ;;
	# Known-noise WARN → yellow (does not matter for boot success)
	*"ACPI_MTX_Tables"*|*"AE_BAD_PARAMETER"*|*"Mutex ["*|*"link_train"*|*"failed with error -22"*|*"over-current"*|*"overcurrent condition"*|*"clock recovery failed"*|*"callbacks suppressed"*|*"amdgpu: [powerplay]"*|*"nobody cared"*)
		echo warn; return ;;
	*"error"*|*"Error"*|*"ERROR"*|*"fail"*|*"Fail"*|*"FAIL"*|*"warn"*|*"Warn"*|*"WARN"*)
		# Generic fail/warn — yellow unless matched err above
		echo warn; return ;;
	esac
	echo info
}

# True when real HDMI fbcon can paint text (not dummy / 0-size / unbound).
# NEVER-AGAIN: fb0 sized early while vtcon still unbound → await returns,
# dmesg replay goes nowhere, stamps stick → HDMI top line looks like ~11s
# (first *live* printk after amdgpu bind) with empty space above.
ps4_blog_video_ready() {
	[ -r /sys/class/graphics/fb0/virtual_size ] || return 1
	_w=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
	_h=$(cut -d, -f2 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
	[ -n "$_w" ] && [ "$_w" -ge 640 ] 2>/dev/null || return 1
	[ -n "$_h" ] && [ "$_h" -ge 480 ] 2>/dev/null || return 1
	# Require a *bound* non-dummy frame-buffer vtcon (amdgpu). fb0 alone is
	# not enough on Baikal — text is invisible until this binds (~10–12s).
	if [ -d /sys/class/vtconsole ]; then
		for _v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -r "$_v/name" ] || continue
			case "$(cat "$_v/name" 2>/dev/null)" in
			*dummy*) continue ;;
			*'frame buffer'*|*'Frame Buffer'*)
				if [ -r "$_v/bind" ] && [ "$(cat "$_v/bind" 2>/dev/null)" = "1" ]; then
					return 0
				fi
				;;
			esac
		done
		return 1
	fi
	# No vtconsole sysfs — fall back to sized fb0 only
	return 0
}

# Home + clear tty so replay owns the top of the screen (first line ≈ t=0 / ~1s).
ps4_blog_clear_screen() {
	_out=/dev/tty0
	[ -c "$_out" ] || _out=/dev/console
	[ -c "$_out" ] || return 0
	# ESC[H home, ESC[2J clear, ESC[3J clear scrollback when supported
	printf '\033[H\033[2J\033[3J' >"$_out" 2>/dev/null || \
		printf '\033[H\033[2J' >"$_out" 2>/dev/null || true
}

ps4_blog_console_loud() {
	# Legacy name — MUST NOT raise printk 8 (that drops unified format after eumount).
	# Keep vtcon bindable; quiet raw kernel; userspace emit paints HDMI.
	ps4_blog_console_quiet_raw
}

# Wait until HDMI/fbcon can show text. Quiet raw printk while waiting —
# unified logger paints Welcome + replay (datetime), never [  11.609590].
ps4_blog_await_video() {
	ps4_blog_is_logs || return 0
	# Only skip await if we already painted a real bound fbcon
	if [ -f /run/ps4-video-ready ] && ps4_blog_video_ready; then
		return 0
	fi
	rm -f /run/ps4-video-ready 2>/dev/null || true
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	# Keep ring buffer filling; do NOT paint raw uptime stamps on HDMI
	ps4_blog_console_quiet_raw
	_max=${PS4_BLOG_WAIT_SEC:-45}
	_t=0
	while ! ps4_blog_video_ready; do
		_t=$(expr "$_t" + 1 2>/dev/null || echo "$_t")
		[ "$_t" -ge "$_max" ] 2>/dev/null && break
		if [ -d /sys/class/vtconsole ]; then
			for _v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
				[ -e "$_v/bind" ] || continue
				if [ -r "$_v/name" ]; then
					case "$(cat "$_v/name" 2>/dev/null)" in
					*dummy*) printf '0' >"$_v/bind" 2>/dev/null || true; continue ;;
					esac
				fi
				printf '1' >"$_v/bind" 2>/dev/null || true
			done
		fi
		[ -e /sys/class/graphics/fb0/blank ] && printf '0' >/sys/class/graphics/fb0/blank 2>/dev/null || true
		ps4_blog_console_quiet_raw
		sleep 1 2>/dev/null || busybox sleep 1 2>/dev/null || true
	done
	ps4_blog_geom
	ps4_blog_console_quiet_raw
	if ps4_blog_video_ready; then
		touch /run/ps4-video-ready 2>/dev/null || true
		_vs=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		printf 'ps4-linux: HDMI/fbcon ready (fb %s)\n' "${_vs:-?}" >/dev/kmsg 2>/dev/null || true
	else
		printf 'ps4-linux: HDMI/fbcon not confirmed — replay anyway\n' >/dev/kmsg 2>/dev/null || true
	fi
	return 0
}

# Cover switch_root → hush-early cliff: stamp ring lines that never painted via logger.
# Raw HDMI must already be quiet (ps4-printk-quiet / quiet_raw); this is SoT+HDMI catch-up.
ps4_blog_cliff_catchup() {
	[ -f /run/ps4-cliff-caught ] && return 0
	if ! ps4_blog_is_logs; then
		touch /run/ps4-cliff-caught 2>/dev/null || true
		[ -x /usr/local/sbin/ps4-anim-hdmi-guard.sh ] && \
			/usr/local/sbin/ps4-anim-hdmi-guard.sh 2>/dev/null || true
		return 0
	fi
	command -v dmesg >/dev/null 2>&1 || {
		touch /run/ps4-cliff-caught 2>/dev/null || true
		return 0
	}
	_since=
	[ -r /run/ps4-switch-root-mono ] && _since=$(tr -cd '0-9' </run/ps4-switch-root-mono | head -c 12)
	# Without init stamp: only the recent Arch sysinit window (avoid re-Welcome flood)
	if [ -z "$_since" ]; then
		_up=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)
		_since=$(expr "${_up:-0}" - 90 2>/dev/null || echo 0)
		[ "${_since:-0}" -lt 0 ] 2>/dev/null && _since=0
	fi
	[ -n "$_since" ] || _since=0
	PS4_BLOG_STAGE=sysinit PS4_BLOG_FORCE=1 ps4_blog_info \
		"Arch PID1 cliff catch-up (since mono ${_since}s) — LOGGER-ONLY" 2>/dev/null || true
	_n=0
	_max=200
	# Timed dmesg: skip pre-switch_root (already Welcome-replayed in initramfs).
	# shellcheck disable=SC2162
	dmesg 2>/dev/null | while IFS= read -r _raw || [ -n "$_raw" ]; do
		_sec=$(printf '%s' "$_raw" | sed -n 's/^\[[[:space:]]*\([0-9][0-9]*\)\..*\].*/\1/p')
		[ -n "$_sec" ] || continue
		[ "$_sec" -ge "$_since" ] 2>/dev/null || continue
		_line=$(printf '%s' "$_raw" | sed 's/^\[[[:space:]]*[0-9.]*\][[:space:]]*//')
		[ -n "$_line" ] || continue
		case "$_line" in
		audit:*|*"callbacks suppressed"*|*"message rate-limited"*)
			continue ;;
		esac
		# Skip lines already mirrored by init stamps (avoid double "Switching root")
		case "$_line" in
		*"Switching root"*|*"Run /sbin/init"*|*"ps4-linux:"*)
			continue ;;
		esac
		_n=$(expr "${_n:-0}" + 1 2>/dev/null || echo 0)
		[ "${_n:-0}" -gt "$_max" ] 2>/dev/null && break
		_cls=$(ps4_blog_classify "$_line")
		case "$_cls" in
		ok) PS4_BLOG_STAGE=sysinit PS4_BLOG_FORCE=1 ps4_blog_emit info "$_line" ;;
		warn) PS4_BLOG_STAGE=sysinit PS4_BLOG_FORCE=1 ps4_blog_emit warn "$_line" ;;
		err) PS4_BLOG_STAGE=sysinit PS4_BLOG_FORCE=1 ps4_blog_emit err "$_line" ;;
		*) PS4_BLOG_STAGE=sysinit PS4_BLOG_FORCE=1 ps4_blog_emit info "$_line" ;;
		esac
	done
	touch /run/ps4-cliff-caught 2>/dev/null || true
	return 0
}

# After switch_root / Arch hush: keep LOGGER-ONLY — NEVER clear or re-Welcome.
# NEVER-AGAIN 2026-12-18: second start-logs wiped stamps → black HDMI + full
# dmesg replay again → looked frozen on "pnp: PnP ACPI: disabled".
ps4_blog_continue_logs() {
	if ! ps4_blog_is_logs; then
		rm -f /run/ps4-console-live /run/ps4-logger-only 2>/dev/null || true
		touch /run/ps4-anim-product-active 2>/dev/null || true
		[ -x /usr/local/sbin/ps4-anim-hdmi-guard.sh ] && \
			/usr/local/sbin/ps4-anim-hdmi-guard.sh 2>/dev/null || true
		return 0
	fi
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	ps4_blog_console_quiet_raw
	# Skip geom/stty when already continued — tty resize mid-paint blinks HDMI
	if [ ! -f /run/ps4-arch-blog-hello ]; then
		ps4_blog_geom >/dev/null 2>&1 || true
	fi
	touch /run/ps4-logs-started /run/ps4-logger-only /run/ps4-console-live /run/ps4-dmesg-replayed 2>/dev/null || true
	# Dual SoT writable (UFS + GoldHEN /data) — never lose append mid-Arch
	for _lf in /ps4hdd/system/boot/ps4-boot.log /data/linux/boot/ps4-boot.log /user/system/boot/ps4-boot.log; do
		_ld=${_lf%/*}
		[ -d "$_ld" ] || mkdir -p "$_ld" 2>/dev/null || true
		touch "$_lf" 2>/dev/null || true
		chmod 0666 "$_lf" 2>/dev/null || true
	done
	# Fill the /sbin/init → continue gap with stamped ring lines (raw must stay quiet)
	# Do this BEFORE the continues banner so SoT has no hole; HDMI catch-up is
	# quiet-only when printk already muted (no raw audit paint).
	if [ ! -f /run/ps4-cliff-caught ]; then
		ps4_blog_cliff_catchup 2>/dev/null || true
	fi
	# Keep HDMI emitter alive seamlessly until X/splash owns the glass (no filler banner)
	if [ ! -f /run/ps4-arch-blog-hello ]; then
		touch /run/ps4-arch-blog-hello 2>/dev/null || true
	fi
	return 0
}

# Background kick — Welcome+replay as soon as fbcon binds, WITHOUT blocking UFS unlock.
# NEVER-AGAIN: sync start-logs at post-emount stalled cryptsetup up to 45s.
ps4_blog_start_logs_bg() {
	ps4_blog_is_logs || return 0
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	if [ -f /run/ps4-dmesg-replayed ] || [ -f /run/ps4-logger-only ]; then
		ps4_blog_continue_logs
		return 0
	fi
	if [ -f /run/ps4-start-logs.pid ]; then
		_p=$(cat /run/ps4-start-logs.pid 2>/dev/null)
		[ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && return 0
	fi
	_blog=/bin/ps4-boot-log.sh
	[ -x "$_blog" ] || _blog=/usr/local/sbin/ps4-boot-log.sh
	[ -x "$_blog" ] || _blog=/ps4hdd/system/boot/ps4-boot-log.sh
	if [ -x "$_blog" ]; then
		( "$_blog" start-logs; rm -f /run/ps4-start-logs.pid ) >/dev/kmsg 2>&1 &
		echo $! >/run/ps4-start-logs.pid 2>/dev/null || true
	else
		ps4_blog_start_logs &
		echo $! >/run/ps4-start-logs.pid 2>/dev/null || true
	fi
	return 0
}

# Full logs product: await → clear → Welcome → dmesg replay → early flush → quiet raw.
# ONCE per boot — never wipe stamps / re-clear after switch_root.
ps4_blog_start_logs() {
	ps4_blog_is_logs || return 0
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	if [ -f /run/ps4-dmesg-replayed ] || [ -f /run/ps4-logger-only ]; then
		ps4_blog_continue_logs
		return 0
	fi
	if ! mkdir /run/ps4-start-logs.lock 2>/dev/null; then
		_w=0
		while [ ! -f /run/ps4-dmesg-replayed ] && [ ! -f /run/ps4-logger-only ] && [ "$_w" -lt 60 ]; do
			_w=$((_w + 1))
			sleep 1 2>/dev/null || busybox sleep 1 2>/dev/null || true
		done
		ps4_blog_continue_logs
		return 0
	fi
	ps4_blog_apply_orbis_clock >/dev/null 2>&1 || true
	ps4_blog_await_video
	# First paint only — do NOT rm stamps (Arch re-replay caused black + PnP freeze look)
	ps4_blog_replay_dmesg
	touch /run/ps4-logs-started /run/ps4-logger-only /run/ps4-dmesg-replayed 2>/dev/null || true
	printf '1\n' >/run/ps4-logger-only 2>/dev/null || true
	ps4_blog_console_quiet_raw
	rmdir /run/ps4-start-logs.lock 2>/dev/null || true
	return 0
}

ps4_blog_replay_dmesg() {
	ps4_blog_is_logs || return 0
	[ -f /run/ps4-dmesg-replayed ] && return 0
	ps4_blog_geom
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	# Clear first so TOP of HDMI is Welcome, then unified lines (no raw uptime).
	ps4_blog_clear_screen
	ps4_blog_apply_orbis_clock >/dev/null 2>&1 || true
	# ALWAYS first visible boot log line (then everything else)
	PS4_BLOG_FORCE=1 ps4_blog_welcome
	# Temporarily mark started so emit paints (not queues) during replay
	touch /run/ps4-logs-started 2>/dev/null || true
	PS4_BLOG_FORCE=1 ps4_blog_info "kernel log from t=0 (stamps = Orbis wall clock)"
	# Cap so we do not flood forever; head of buffer = earliest (cutoff fix)
	if ! command -v dmesg >/dev/null 2>/dev/null; then
		PS4_BLOG_FORCE=1 ps4_blog_warn "dmesg missing — cannot replay early log"
		touch /run/ps4-dmesg-replayed 2>/dev/null || true
		return 0
	fi
	_n=0
	_max=800
	# shellcheck disable=SC2162
	dmesg 2>/dev/null | while IFS= read -r _line || [ -n "$_line" ]; do
		_n=$(expr "$_n" + 1 2>/dev/null || echo "$_n")
		[ "$_n" -gt "$_max" ] 2>/dev/null && break
		# Drop kernel [uptime] prefix + padded spaces — our stamp is wall clock
		_line=$(printf '%s' "$_line" | sed 's/^\[[[:space:]]*[0-9.]*\][[:space:]]*//')
		[ -n "$_line" ] || continue
		# Drop pure printk ratelimit noise (looks like "improper" mid-format)
		case "$_line" in
		*"callbacks suppressed"*|*"message rate-limited"*)
			continue ;;
		esac
		# LOGGER-ONLY: systemd unit audit (type=1130/1131/1138+) — raw on HDMI cliff
		case "$_line" in
		audit:*)
			continue ;;
		esac
		_cls=$(ps4_blog_classify "$_line")
		case "$_cls" in
		ok) PS4_BLOG_FORCE=1 ps4_blog_emit info "$_line" ;;
		warn) PS4_BLOG_FORCE=1 ps4_blog_emit warn "$_line" ;;
		err) PS4_BLOG_FORCE=1 ps4_blog_emit err "$_line" ;;
		*) PS4_BLOG_FORCE=1 ps4_blog_emit info "$_line" ;;
		esac
	done
	ps4_blog_flush_early
	PS4_BLOG_FORCE=1 ps4_blog_info "end buffered log — unified logger owns HDMI"
	# Stamp only after emit attempt (screen already cleared + early lines painted)
	touch /run/ps4-dmesg-replayed 2>/dev/null || true
	ps4_blog_console_quiet_raw
	return 0
}

# CLI entry (skip when sourced)
case "${0##*/}" in
ps4-boot-log.sh)
	cmd=${1:-}
	[ -n "$cmd" ] && shift
	case "$cmd" in
	geom) ps4_blog_geom; echo "cols=${PS4_BLOG_COLS:-?} rows=${PS4_BLOG_ROWS:-?}" ;;
	await|await-video) ps4_blog_await_video ;;
	start|start-logs) ps4_blog_start_logs ;;
	start-bg|start-logs-bg) ps4_blog_start_logs_bg ;;
	continue|continue-logs) ps4_blog_continue_logs ;;
	cliff|cliff-catchup) ps4_blog_cliff_catchup ;;
	welcome) ps4_blog_welcome ;;
	ok|success) ps4_blog_ok "$@" ;;
	warn|warning) ps4_blog_warn "$@" ;;
	err|error|fail) ps4_blog_err "$@" ;;
	info|log) ps4_blog_info "$@" ;;
	replay|replay-dmesg) ps4_blog_replay_dmesg ;;
	classify) ps4_blog_classify "$*" ;;
	*)
		echo "usage: $0 geom|await-video|start-logs|start-logs-bg|continue-logs|welcome|ok|warn|err|info|replay-dmesg [msg]" >&2
		exit 1
		;;
	esac
	;;
esac

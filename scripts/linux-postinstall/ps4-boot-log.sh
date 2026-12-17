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
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
	[ -f /run/ps4-console-live ] && return 0
	[ -f /ps4hdd/system/boot/ps4-boot-display.txt ] && \
		grep -qiE '^(logs|log|verbose|console|text)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null && return 0
	[ -f /data/linux/boot/ps4-boot-display.txt ] && \
		grep -qiE '^(logs|log|verbose|console|text)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null && return 0
	return 1
}

# Geometry from fb0 assuming 8×16 cell (matches stty 240×67 @ 1080p).
ps4_blog_geom() {
	_cols=240
	_rows=67
	if [ -r /sys/class/graphics/fb0/virtual_size ]; then
		_w=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		_h=$(cut -d, -f2 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		# shellcheck disable=SC2003
		[ -n "$_w" ] && [ "$_w" -gt 0 ] 2>/dev/null && _cols=$(expr "$_w" / 8 2>/dev/null || echo 240)
		[ -n "$_h" ] && [ "$_h" -gt 0 ] 2>/dev/null && _rows=$(expr "$_h" / 16 2>/dev/null || echo 67)
	fi
	[ "$_cols" -ge 80 ] 2>/dev/null || _cols=80
	[ "$_rows" -ge 25 ] 2>/dev/null || _rows=25
	# Cap soft wrap to real fbcon width so userspace matches kernel line breaks
	[ "$_cols" -gt 240 ] 2>/dev/null && _cols=240
	export COLUMNS="$_cols" LINES="$_rows" PS4_BLOG_COLS="$_cols" PS4_BLOG_ROWS="$_rows"
	for _t in /dev/tty0 /dev/tty1 /dev/console; do
		[ -c "$_t" ] || continue
		stty cols "$_cols" rows "$_rows" <"$_t" 2>/dev/null || true
	done
	# Also current stdin if it's a tty
	if [ -t 0 ]; then
		stty cols "$_cols" rows "$_rows" 2>/dev/null || true
	fi
	[ -e /sys/module/vt/parameters/default_utf8 ] && printf '1' >/sys/module/vt/parameters/default_utf8 2>/dev/null || true
	return 0
}

# Apply Orbis wall clock written by the launcher before kexec (unix epoch seconds).
# Without this, initramfs/date stays 1970 and stamps look like a boot timer.
# Idempotent: only sets clock when year looks unset (<2020).
ps4_blog_apply_orbis_clock() {
	[ -f /run/ps4-orbis-clock-applied ] && return 0
	_epoch=
	for _f in \
		/user/system/boot/ps4-linux-orbis-utc.txt \
		/data/linux/boot/ps4-linux-orbis-utc.txt \
		/ps4hdd/system/boot/ps4-linux-orbis-utc.txt
	do
		[ -r "$_f" ] || continue
		_epoch=$(tr -cd '0-9' <"$_f" 2>/dev/null | head -c 12)
		[ -n "$_epoch" ] && [ "$_epoch" -gt 1700000000 ] 2>/dev/null && break
		_epoch=
	done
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
ps4_blog_wrap() {
	_w=${PS4_BLOG_COLS:-${COLUMNS:-240}}
	[ "$_w" -ge 40 ] 2>/dev/null || _w=80
	# Leave room for stamp "[YYYY-MM-DD HH:MM:SS] " (21) + Nazky ">>> " (4)
	_w=$(expr "$_w" - 25 2>/dev/null || echo 55)
	[ "$_w" -ge 40 ] 2>/dev/null || _w=40
	_in=$1
	# Prefer fold -s when present
	if command -v fold >/dev/null 2>&1; then
		printf '%s\n' "$_in" | fold -s -w "$_w"
		return 0
	fi
	# awk word wrap
	if command -v awk >/dev/null 2>&1; then
		printf '%s\n' "$_in" | awk -v w="$_w" '
		{
			line=""
			n=split($0, a, / /)
			for (i=1; i<=n; i++) {
				word=a[i]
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

# Nazky: stamp + >>>  (eerror: message stays red until reset)
# Args: kind(info|warn|err) message…
# NEVER-AGAIN: periodic "still running (Ns)" heartbeats — stamp each real event instead.
ps4_blog_emit() {
	_kind=$1
	shift
	_msg=$*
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

ps4_blog_ok() { ps4_blog_is_logs || return 0; ps4_blog_geom; ps4_blog_emit info "$@"; }
ps4_blog_warn() { ps4_blog_is_logs || return 0; ps4_blog_geom; ps4_blog_emit warn "$@"; }
ps4_blog_err() { ps4_blog_is_logs || return 0; ps4_blog_geom; ps4_blog_emit err "$@"; }
ps4_blog_info() { ps4_blog_is_logs || return 0; ps4_blog_geom; ps4_blog_emit info "$@"; }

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
	# Nazky stock: echo 8 > /proc/sys/kernel/printk — keep console visible
	[ -e /proc/sys/kernel/printk ] && printf '8' >/proc/sys/kernel/printk 2>/dev/null || true
	dmesg -n 8 2>/dev/null || true
}

# Wait until HDMI/fbcon can show text. Does NOT mute (Nazky never muted).
# Wall-clock until paint is still ~10–12s on Baikal (amdgpu); we cannot
# invent earlier pixels — only buffer + replay so top lines are ~t=0 / ~1s.
ps4_blog_await_video() {
	ps4_blog_is_logs || return 0
	# Only skip await if we already painted a real bound fbcon
	if [ -f /run/ps4-video-ready ] && ps4_blog_video_ready; then
		return 0
	fi
	rm -f /run/ps4-video-ready 2>/dev/null || true
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	ps4_blog_console_loud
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
		# Silent poll — no timer spam; stamps on real events after paint
		sleep 1 2>/dev/null || busybox sleep 1 2>/dev/null || true
	done
	ps4_blog_console_loud
	ps4_blog_geom
	if ps4_blog_video_ready; then
		touch /run/ps4-video-ready 2>/dev/null || true
		_vs=$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null)
		printf 'ps4-linux: HDMI/fbcon ready (fb %s)\n' "${_vs:-?}" >/dev/kmsg 2>/dev/null || true
	else
		printf 'ps4-linux: HDMI/fbcon not confirmed — replay anyway\n' >/dev/kmsg 2>/dev/null || true
	fi
	return 0
}

# Full logs product entry: await video → clear → dump early dmesg → live printk.
ps4_blog_start_logs() {
	ps4_blog_is_logs || return 0
	# Re-enter if prior start ran before real fbcon (stamp without paint)
	if [ -f /run/ps4-logs-started ] && [ -f /run/ps4-dmesg-replayed ] && ps4_blog_video_ready; then
		return 0
	fi
	# Set wall clock ASAP so every stamp is real datetime (not 1970 / T+)
	ps4_blog_apply_orbis_clock >/dev/null 2>&1 || true
	ps4_blog_await_video
	# Force visible replay after real paint path
	rm -f /run/ps4-dmesg-replayed /run/ps4-logs-started 2>/dev/null || true
	ps4_blog_replay_dmesg
	touch /run/ps4-logs-started 2>/dev/null || true
	return 0
}

ps4_blog_replay_dmesg() {
	ps4_blog_is_logs || return 0
	[ -f /run/ps4-dmesg-replayed ] && return 0
	ps4_blog_geom
	[ -e /run ] || [ -d /run ] || mkdir -p /run >/dev/null 2>&1 || true
	# Clear first so TOP of HDMI is early kernel time (~0–1s), not blank + [11.x]
	ps4_blog_clear_screen
	ps4_blog_apply_orbis_clock >/dev/null 2>&1 || true
	ps4_blog_info "kernel log from t=0 (HDMI paint ~10-12s wall; stamps are Orbis wall clock)"
	# Cap so we do not flood forever; head of buffer = earliest (cutoff fix)
	if ! command -v dmesg >/dev/null 2>/dev/null; then
		ps4_blog_warn "dmesg missing — cannot replay early log"
		touch /run/ps4-dmesg-replayed 2>/dev/null || true
		return 0
	fi
	# Prefer chronological full buffer; raise cap so pre-fbcon (~12s) is included
	_n=0
	_max=800
	# shellcheck disable=SC2162
	dmesg 2>/dev/null | while IFS= read -r _line || [ -n "$_line" ]; do
		_n=$(expr "$_n" + 1 2>/dev/null || echo "$_n")
		[ "$_n" -gt "$_max" ] 2>/dev/null && break
		# Drop kernel [uptime] prefix — our stamp is wall clock (Orbis UTC)
		_line=$(printf '%s' "$_line" | sed 's/^\[[[:space:]]*[0-9.]*\][[:space:]]*//')
		_cls=$(ps4_blog_classify "$_line")
		case "$_cls" in
		ok) ps4_blog_emit info "$_line" ;;
		warn) ps4_blog_emit warn "$_line" ;;
		err) ps4_blog_emit err "$_line" ;;
		*) ps4_blog_emit info "$_line" ;;
		esac
	done
	ps4_blog_info "end buffered log — live printk from here"
	# Stamp only after emit attempt (screen already cleared + early lines painted)
	touch /run/ps4-dmesg-replayed 2>/dev/null || true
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
	ok|success) ps4_blog_ok "$@" ;;
	warn|warning) ps4_blog_warn "$@" ;;
	err|error|fail) ps4_blog_err "$@" ;;
	info|log) ps4_blog_info "$@" ;;
	replay|replay-dmesg) ps4_blog_replay_dmesg ;;
	classify) ps4_blog_classify "$*" ;;
	*)
		echo "usage: $0 geom|await-video|start-logs|ok|warn|err|info|replay-dmesg [msg]" >&2
		exit 1
		;;
	esac
	;;
esac

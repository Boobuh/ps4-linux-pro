#!/bin/sh
# Timed root-image e2fsck before mount. Never stall boot forever.
# Requires musl e2fsck + libs in initramfs (/lib/libcom_err, libblkid, libuuid, …).
#
# Not every boot. A clean superblock (proper shutdown) skips the scan.
# Unclean journal (Orbis button, power loss, freeze without sync) → journal replay only.
# Full repair only for filesystem errors, FORCE, or a previous boot that
# ended FAILED / still BOOTING / PENDING_LKG (broke or froze before SUCCESS).
#
# NEVER-AGAIN: missing musl libs → rc=127 → EXT4 errors forever.
# NEVER-AGAIN: skip marker must not win over force (corruption repair).
# Multi-slot: checks active Arch.img or Ubuntu.img (see ps4-linux-slot.sh).

# shellcheck disable=SC1091
[ -f /bin/ps4-linux-slot.sh ] && . /bin/ps4-linux-slot.sh
if command -v ps4_slot_load_intent >/dev/null 2>&1; then
	ps4_slot_load_intent
	IMG=${PS4_ACTIVE_IMG:-/ps4hdd/home/Arch.img}
else
	IMG=/ps4hdd/home/Arch.img
fi

# Unified boot SoT (legacy ps4-e2fsck.log → symlink via ps4_boot_log_aliases)
LOG=/ps4hdd/system/boot/ps4-boot.log
[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh 2>/dev/null || true
# shellcheck disable=SC1091
PS4_BOOT_HANDLER_SOURCED=1
[ -f /bin/ps4-boot-handler.sh ] && . /bin/ps4-boot-handler.sh 2>/dev/null || true
command -v ps4_boot_log_ensure >/dev/null 2>&1 && ps4_boot_log_ensure 2>/dev/null || true
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
FORCE=/ps4hdd/system/boot/ps4-arch-e2fsck-force
DONE=/ps4hdd/system/boot/ps4-arch-e2fsck-done
SKIP=/ps4hdd/system/boot/ps4-arch-e2fsck-skip
# NEVER-AGAIN: stale /ps4hdd copy called e2fsck_splash before it existed → silent
# boot hang + kernel spam on HDMI. Pick newest SoT (FTP /data, initramfs /bin).
ps4_e2fsck_reexec_newest() {
	[ "${PS4_E2FSCK_REEXEC:-0}" = 1 ] && return 0
	# Initramfs: packed /bin is canonical — stale /data or /ps4hdd mtime must not win (2026-12-19).
	if [ -x /bin/ps4-e2fsck-arch.sh ] && [ -f /init ] && [ ! -f /newroot/usr/lib/systemd/systemd ]; then
		case "$0" in
		*/bin/ps4-e2fsck-arch.sh) return 0 ;;
		esac
		PS4_E2FSCK_REEXEC=1 export PS4_E2FSCK_REEXEC
		exec /bin/sh /bin/ps4-e2fsck-arch.sh
	fi
	_best=
	_best_m=0
	for _c in /bin/ps4-e2fsck-arch.sh /data/linux/boot/ps4-e2fsck-arch.sh \
		/ps4hdd/system/boot/ps4-e2fsck-arch.sh; do
		[ -f "$_c" ] || continue
		_m=$(stat -c %Y "$_c" 2>/dev/null || echo 0)
		[ "$_m" -gt "$_best_m" ] && _best=$_c && _best_m=$_m
	done
	[ -n "$_best" ] || return 0
	case "$0" in
	*"$_best"*) return 0 ;;
	esac
	PS4_E2FSCK_REEXEC=1 export PS4_E2FSCK_REEXEC
	exec /bin/sh "$_best"
}
ps4_e2fsck_reexec_newest
for _bp in /bin/ps4-boot-paths.sh /data/linux/boot/ps4-boot-paths.sh \
	/ps4hdd/system/boot/ps4-boot-paths.sh; do
	[ -f "$_bp" ] && . "$_bp" 2>/dev/null && break
done
unset _bp
# Boot logs → HDMI + file; anim → fb status + splash (never silent kernel only).
ps4_e2_logs_mode() {
	if command -v ps4_boot_is_logs >/dev/null 2>&1; then
		ps4_boot_is_logs
		return $?
	fi
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
	[ -f /run/ps4-console-live ] && return 0
	return 1
}
# HDMI status during grow/repair — defined FIRST so no stale partial script can miss it.
e2fsck_splash() {
	if [ -x /bin/ps4-fbstatus.sh ]; then
		/bin/ps4-fbstatus.sh set "$*" 2>/dev/null || true
	fi
	[ -e /run ] && printf '%s\n' "$*" >/run/ps4-boot-status 2>/dev/null || true
	ps4_e2_logs_mode && return 0
	for _ag in /bin/ps4-anim-hdmi-guard.sh /usr/local/sbin/ps4-anim-hdmi-guard.sh; do
		[ -x "$_ag" ] && "$_ag" 2>/dev/null && break
	done
}
E2FSCK=/sbin/e2fsck
BB=/bin/busybox
SLEEP="$BB sleep"
[ -x "$BB" ] || SLEEP=sleep
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
# Musl e2fsck libs live in /lib — force search path (Nazky may lack ld cache)
export LD_LIBRARY_PATH="/lib:/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

[ -f "$IMG" ] || exit 0
command -v ps4_boot_splash_t0_ensure >/dev/null 2>&1 && ps4_boot_splash_t0_ensure
printf 'ps4-linux: e2fsck-arch begin img=%s\n' "$IMG" >/dev/kmsg 2>/dev/null || true
e2fsck_splash "Checking root image…"

# busybox ash does not hoist functions — define before grow path calls e2fsck_probe_fs (2026-12-19).
e2fsck_read_prev_health() {
	_h=${PREV_HEALTH:-}
	if [ -z "$_h" ] && [ -f /run/ps4-prev-boot-health ]; then
		_h=$(tr -d ' \n\r\t' </run/ps4-prev-boot-health 2>/dev/null) || _h=
	fi
	if [ -z "$_h" ] && [ -f /ps4hdd/system/boot/ps4-prev-boot-health ]; then
		_h=$(tr -d ' \n\r\t' </ps4hdd/system/boot/ps4-prev-boot-health 2>/dev/null) || _h=
	fi
	if [ -z "$_h" ] && [ -f /data/linux/boot/ps4-prev-boot-health ]; then
		_h=$(tr -d ' \n\r\t' </data/linux/boot/ps4-prev-boot-health 2>/dev/null) || _h=
	fi
	printf '%s' "$_h"
}

e2_hex() {
	if [ -x "$BB" ]; then
		"$BB" hexdump "$@"
	else
		hexdump "$@"
	fi
}

# FS_KIND=clean|unclean|errors|unknown from the superblock only (no inode walk).
e2fsck_probe_fs() {
	FS_KIND=unknown
	_out=
	if [ -x /sbin/tune2fs ]; then
		_out=$(/sbin/tune2fs -l "$IMG" 2>/dev/null) || _out=
	elif [ -x /usr/sbin/tune2fs ]; then
		_out=$(/usr/sbin/tune2fs -l "$IMG" 2>/dev/null) || _out=
	elif [ -x "$BB" ]; then
		_out=$("$BB" tune2fs -l "$IMG" 2>/dev/null) || _out=
	fi
	if [ -n "$_out" ]; then
		_st=$(printf '%s\n' "$_out" | sed -n 's/^Filesystem state:[[:space:]]*//p')
		case "$_st" in
		*error*) FS_KIND=errors; return 0 ;;
		esac
		case "$_out" in
		*needs_recovery*) FS_KIND=unclean; return 0 ;;
		esac
		case "$_st" in
		clean) FS_KIND=clean; return 0 ;;
		"") ;;
		*) FS_KIND=unclean; return 0 ;;
		esac
	fi
	if [ -d /run ] && [ -w /run ]; then
		_sb=/run/ps4-e2-sb
	else
		_sb=/tmp/ps4-e2-sb
	fi
	dd if="$IMG" of="$_sb" bs=1024 skip=1 count=1 >/dev/null 2>&1 || return 0
	_magic=$(e2_hex -s 56 -n 2 -e '1/2 "%u"' "$_sb" 2>/dev/null | tr -cd '0-9') || _magic=
	[ "$_magic" = "61267" ] || return 0
	_state=$(e2_hex -s 58 -n 2 -e '1/2 "%u"' "$_sb" 2>/dev/null | tr -cd '0-9') || return 0
	_inc=$(e2_hex -s 96 -n 4 -e '1/4 "%u"' "$_sb" 2>/dev/null | tr -cd '0-9') || return 0
	[ -n "$_state" ] && [ -n "$_inc" ] || return 0
	# EXT2_ERROR_FS=2, EXT2_VALID_FS=1, EXT3_FEATURE_INCOMPAT_RECOVER=4
	if [ $((_state & 2)) -ne 0 ]; then
		FS_KIND=errors
		return 0
	fi
	if [ $((_inc & 4)) -ne 0 ] || [ $((_state & 1)) -eq 0 ]; then
		FS_KIND=unclean
		return 0
	fi
	FS_KIND=clean
}

# Nazky >>> helpers (grow + regular e2fsck share these in logs mode)
_e2_out=/dev/tty0
[ -c "$_e2_out" ] || _e2_out=/dev/console
grow_stamp() {
	date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '????-??-?? ??:??:??'
}
grow_log() {
	# SoT once, then HDMI-only (never second file append via boot-log.sh).
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log grow "$*"
	else
		echo "[$(grow_stamp)] [grow] $*" >>"$LOG" 2>/dev/null || true
		chmod 0666 "$LOG" 2>/dev/null || true
	fi
	grow_hdmi "$*"
}
grow_ok() { grow_log "$*"; }
grow_warn() {
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log grow "WARN $*"
	else
		echo "[$(grow_stamp)] [grow] WARN $*" >>"$LOG" 2>/dev/null || true
	fi
	ps4_e2_logs_mode || return 0
	PS4_BLOG_STAGE=grow
	PS4_BLOG_HDMI_ONLY=1
	if [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh warn "$*" 2>/dev/null || true
	elif [ -x /usr/local/sbin/ps4-boot-log.sh ]; then
		/usr/local/sbin/ps4-boot-log.sh warn "$*" 2>/dev/null || true
	fi
	unset PS4_BLOG_HDMI_ONLY
}
grow_err() {
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log grow "ERR $*"
	else
		echo "[$(grow_stamp)] [grow] ERR $*" >>"$LOG" 2>/dev/null || true
	fi
	ps4_e2_logs_mode || return 0
	PS4_BLOG_STAGE=grow
	PS4_BLOG_HDMI_ONLY=1
	if [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh err "$*" 2>/dev/null || true
	elif [ -x /usr/local/sbin/ps4-boot-log.sh ]; then
		/usr/local/sbin/ps4-boot-log.sh err "$*" 2>/dev/null || true
	fi
	unset PS4_BLOG_HDMI_ONLY
}
grow_banner() { grow_log "$*"; }

# HDMI only (no second LOG append — caller already wrote the durable line)
grow_hdmi() {
	# Animation: always paint fb status (not silent kernel); logs use boot-log HDMI.
	if ! ps4_e2_logs_mode; then
		e2fsck_splash "$*"
	fi
	ps4_e2_logs_mode || return 0
	PS4_BLOG_STAGE=grow
	PS4_BLOG_HDMI_ONLY=1
	if [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh info "$*" 2>/dev/null || true
	elif [ -x /usr/local/sbin/ps4-boot-log.sh ]; then
		/usr/local/sbin/ps4-boot-log.sh info "$*" 2>/dev/null || true
	fi
	unset PS4_BLOG_HDMI_ONLY
}

# One tool line → SoT via ps4_boot_log (grow) + HDMI via grow_hdmi (LOGGER-ONLY).
grow_stream_emit() {
	_lbl=$1
	_ln=$2
	[ -n "$_ln" ] || return 0
	case "$_ln" in
	Pass*|Running\ additional*|Multiply*|Inode\ *|Fix\?*|e2fsck\ *|Error\ *)
		_pass_hint=$_ln
		;;
	esac
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log grow "${_lbl}: $_ln"
	else
		echo "[$(grow_stamp)] [grow] ${_lbl}: $_ln" >>"$LOG" 2>/dev/null || true
	fi
	case "$_ln" in
	*[0-9]'%'*)
		if [ "$_ln" != "$_last_hdmi" ]; then
			grow_hdmi "${_lbl}: $_ln"
			_last_hdmi=$_ln
		fi
		;;
	*)
		grow_hdmi "${_lbl}: $_ln"
		_last_hdmi=$_ln
		;;
	esac
	_last_line_t=${_t:-0}
}

# Run e2fsck/resize2fs with verbose + progress on HDMI (logs mode).
# - e2fsck: -v -C 0 (pass detail + % progress; CR→NL)
# - resize2fs: -p when supported
# Sets STREAM_RC. Args: LABEL MAX_SEC cmd [args…]
grow_stream_cmd() {
	_lbl=$1
	_max=$2
	shift 2
	_outf=/run/ps4-e2-stream.out
	_norm=/run/ps4-e2-stream.norm
	[ -e /run ] || mkdir -p /run 2>/dev/null || true
	: >"$_outf" 2>/dev/null || { _outf=/tmp/ps4-e2-stream.out; _norm=/tmp/ps4-e2-stream.norm; }
	: >"$_outf"
	: >"$_norm"
	_last_hdmi=
	_pass_hint=
	_last_line_t=0
	grow_log "${_lbl}: starting ($*) — stream lines → ps4_boot_log [grow]"
	grow_log "${_lbl}: note — Pass 1 can be quiet 1–3 min; heartbeats every 10s until % or pass lines appear"
	# POSIX only — initramfs runs busybox ash (no bash arrays; `( … )` = syntax error).
	if command -v stdbuf >/dev/null 2>&1; then
		stdbuf -oL -eL "$@" >"$_outf" 2>&1 &
	else
		"$@" >"$_outf" 2>&1 &
	fi
	_spid=$!
	grow_log "${_lbl}: pid $_spid (elapsed 0s / max ${_max}s)"
	_t=0
	_seen=0
	_hb_tick=0
	while kill -0 "$_spid" 2>/dev/null; do
		_t=$((_t + 1))
		# Emit new lines (e2fsck -C 0 uses \r — normalize once per tick)
		if [ -f "$_outf" ]; then
			tr '\r' '\n' <"$_outf" 2>/dev/null | sed '/^$/d' >"$_norm" 2>/dev/null || true
			_cur=$(wc -l <"$_norm" 2>/dev/null | tr -cd '0-9')
			[ -n "$_cur" ] || _cur=0
			while [ "$_seen" -lt "$_cur" ] 2>/dev/null; do
				_seen=$((_seen + 1))
				_ln=$(sed -n "${_seen}p" "$_norm" 2>/dev/null)
				grow_stream_emit "$_lbl" "$_ln"
			done
		fi
		# Heartbeat every 10s (SoT + HDMI) — e2fsck buffers stdout for minutes on huge images.
		_idle=$((_t - _last_line_t))
		if [ "$_t" -ge 10 ] 2>/dev/null && [ $((_t - _hb_tick)) -ge 10 ] 2>/dev/null; then
			_hb_tick=$_t
			_hb="${_lbl}: still running (${_t}s / max ${_max}s; idle ${_idle}s since last line)"
			[ -n "$_pass_hint" ] && _hb="$_hb — $_pass_hint"
			[ -z "$_pass_hint" ] && [ "$_idle" -gt 20 ] 2>/dev/null && \
				_hb="$_hb — scanning inodes (normal quiet phase)"
			grow_log "$_hb"
			e2fsck_splash "$_hb"
		fi
		# Soft timeout only (no periodic timer lines on HDMI)
		if [ "$_t" -ge "$_max" ] 2>/dev/null; then
			grow_err "TIMEOUT ${_lbl} (limit ${_max}s) — see [grow] stamps in ps4-boot.log"
			kill "$_spid" 2>/dev/null || true
			$SLEEP 1
			kill -9 "$_spid" 2>/dev/null || true
			break
		fi
		$SLEEP 1
	done
	wait "$_spid" 2>/dev/null
	STREAM_RC=$?
	if [ -f "$_norm" ]; then
		_cur=$(wc -l <"$_norm" 2>/dev/null | tr -cd '0-9')
		[ -n "$_cur" ] || _cur=0
		while [ "$_seen" -lt "$_cur" ] 2>/dev/null; do
			_seen=$((_seen + 1))
			_ln=$(sed -n "${_seen}p" "$_norm" 2>/dev/null)
			grow_stream_emit "$_lbl" "$_ln"
		done
	fi
	grow_log "${_lbl}: finished rc=$STREAM_RC (${_t}s elapsed)"
	return 0
}

# NEVER-AGAIN 2026-12-18: grow_stream_cmd cap 300s → SIGKILL e2fsck (rc=137) on 150G+.
grow_e2fsck_budget_sec() {
	_gb=${1:-100}
	_sec=$((480 + _gb * 6))
	[ "$_sec" -lt 600 ] 2>/dev/null && _sec=600
	[ "$_sec" -gt 1800 ] 2>/dev/null && _sec=1800
	echo "$_sec"
}

grow_resize_budget_sec() {
	_gb=${1:-150}
	_sec=$((300 + _gb * 3))
	[ "$_sec" -lt 420 ] 2>/dev/null && _sec=420
	[ "$_sec" -gt 900 ] 2>/dev/null && _sec=900
	echo "$_sec"
}

grow_arm_watchdog() {
	_sec=${1:-1200}
	touch /run/ps4-boot-watchdog-cancel 2>/dev/null || true
	for _d in /ps4hdd/system/boot /data/linux/boot /user/system/boot; do
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null || true
		[ -d "$_d" ] || continue
		touch "$_d/ps4-boot-watchdog-cancel" 2>/dev/null || true
		printf '%s\n' "$_sec" >"$_d/ps4-boot-watchdog-sec.txt" 2>/dev/null || true
		chmod 0666 "$_d/ps4-boot-watchdog-sec.txt" 2>/dev/null || true
	done
}

grow_restore_watchdog_default() {
	for _d in /ps4hdd/system/boot /data/linux/boot; do
		[ -d "$_d" ] || continue
		printf '300\n' >"$_d/ps4-boot-watchdog-sec.txt" 2>/dev/null || true
	done
}

# =============================================================================
# Arch.img size SoT (ONE place to control target size)
# Canonical file:  ps4-arch-size-gb   (plain integer GB, e.g. 150)
# Mirrors:         /ps4hdd/system/boot/ + /data/linux/boot/
# Also accepted:   ps4-install-gb.txt (Orbis WriteBootFiles) and legacy ps4-arch-grow-gb
# Policy: size SoT is NEVER deleted on success — grow retries every boot until
#         verified file size >= target. Only legacy grow-gb is cleared.
# NEVER-AGAIN: packed init must call HDD e2fsck first; /bin stub (sparse-extend)
#              is a UFS no-op and leaves Arch.img at 100G forever.
# =============================================================================
RESIZE2FS=/sbin/resize2fs
[ -x /usr/bin/resize2fs ] && RESIZE2FS=/usr/bin/resize2fs
[ -x /sbin/resize2fs ] && RESIZE2FS=/sbin/resize2fs

# Unformatted images skip the e2fsck scan (do not walk 100G of zeros).
# Size still aligns to SoT after resolve — see unfinished align below.
SIZE_SOT=
SIZE_SOT_SRC=
# Default when Orbis forgot to write size SoT but image is still small.
# NEVER-AGAIN 2026-12-18: empty SoT → "skipped" was misread as "grow failed / still 100G".
GROW_DEFAULT_GB=150
GROW_STATUS=/ps4hdd/system/boot/ps4-arch-grow-status
GROW_STATUS_PS4HDD_DATA=/ps4hdd/data/linux/boot/ps4-arch-grow-status
GROW_STATUS_DATA=/data/linux/boot/ps4-arch-grow-status

# Read integer GB from a stamp. Prefer sed (always in busybox); tr -cd as fallback.
# NEVER-AGAIN: empty parse used to skip grow silently when size SoT was written
# after init already ran — always log the resolve result below.
grow_read_gb_file() {
	_gf=$1
	[ -f "$_gf" ] || return 1
	_graw=$(cat "$_gf" 2>/dev/null) || return 1
	_gcand=$(printf '%s' "$_graw" | sed 's/[^0-9]//g' 2>/dev/null)
	[ -n "$_gcand" ] || _gcand=$(printf '%s' "$_graw" | tr -cd '0-9' 2>/dev/null)
	[ -n "$_gcand" ] && [ "$_gcand" -gt 0 ] 2>/dev/null || return 1
	printf '%s\n' "$_gcand"
	return 0
}

# Durable grow outcome — agents/UI read THIS, not old cur_mb=102400 log lines.
# Args: STATE IMG_GB TARGET_GB REASON…
# STATE: DONE | NEEDED | FAILED | RUNNING | SKIP_ALREADY
# Keep ps4-linux-installed.meta arch_gb in lockstep with real image GB (Orbis + Linux paths).
# Defined before grow_status_write so DONE can call it.
grow_meta_arch_gb_write() {
	_gb=$1
	[ -n "$_gb" ] && [ "$_gb" -gt 0 ] 2>/dev/null || return 0
	_meta="distro=psxitarch
arch_gb=${_gb}
install_complete=1
"
	for _d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null || true
		[ -d "$_d" ] || continue
		for _f in ps4-linux-installed.meta ps4-linux-installed.meta.txt; do
			printf '%s' "$_meta" >"$_d/$_f" 2>/dev/null || true
			chmod 0666 "$_d/$_f" 2>/dev/null || true
		done
	done
	grow_log "meta arch_gb synced → ${_gb}G (installed.meta dual-write)"
}

grow_status_write() {
	_st=$1
	_ig=$2
	_tg=$3
	shift 3
	_reason=$*
	_when=$(grow_stamp)
	case "$_st" in
	DONE|SKIP_ALREADY)
		_verdict="VERDICT: DONE img=${_ig}G target=${_tg}G — ${_reason}"
		;;
	FAILED)
		_verdict="VERDICT: FAILED img=${_ig}G target=${_tg}G — ${_reason}"
		;;
	NEEDED)
		_verdict="VERDICT: NEEDED img=${_ig}G target=${_tg}G — ${_reason}"
		;;
	RUNNING)
		_verdict="VERDICT: RUNNING img=${_ig}G target=${_tg}G — ${_reason}"
		;;
	*)
		_verdict="VERDICT: ${_st} img=${_ig}G target=${_tg}G — ${_reason}"
		;;
	esac
	_body="STATE=${_st}
IMG_GB=${_ig}
TARGET_GB=${_tg}
WHEN=${_when}
REASON=${_reason}
${_verdict}
"
	for _sf in "$GROW_STATUS" "$GROW_STATUS_PS4HDD_DATA" "$GROW_STATUS_DATA"; do
		_sd=$(dirname "$_sf")
		[ -d "$_sd" ] || mkdir -p "$_sd" 2>/dev/null || true
		[ -d "$_sd" ] || continue
		printf '%s' "$_body" >"$_sf" 2>/dev/null || true
		chmod 0666 "$_sf" 2>/dev/null || true
	done
	# NEVER-AGAIN: Orbis sandbox cannot read /user/system/boot — always dual-write /data.
	# On DONE, also bump install meta arch_gb so launcher never sticks at 100 after grow.
	case "$_st" in
	DONE|SKIP_ALREADY)
		grow_meta_arch_gb_write "$_ig"
		grow_restore_watchdog_default
		;;
	esac
	# Always mirror the one-line verdict into the boot SoT (grep-friendly).
	case "$_st" in
	FAILED) grow_err "$_verdict" ;;
	NEEDED|RUNNING) grow_warn "$_verdict" ;;
	*) grow_ok "$_verdict" ;;
	esac
}

# NEVER-AGAIN 2026-12-18: Orbis launcher is sandboxed and can only write /data/linux/boot/*
# (= /ps4hdd/data/linux/boot/* on Linux), NOT /user/system/boot/* (= /ps4hdd/system/boot/*).
# Scan ALL candidate paths with /ps4hdd/data/linux/boot/* FIRST and take the MAX valid GB
# (Arch.img can only grow, never shrink — so a stale 150 in /ps4hdd/system/boot/ can NEVER
# shadow a fresh 160 written by the launcher to /ps4hdd/data/linux/boot/ps4-arch-grow-gb).
for _sf in \
	/ps4hdd/data/linux/boot/ps4-arch-grow-gb \
	/ps4hdd/data/linux/boot/ps4-arch-size-gb \
	/ps4hdd/data/linux/boot/ps4-install-gb.txt \
	/data/linux/boot/ps4-arch-grow-gb \
	/data/linux/boot/ps4-arch-size-gb \
	/data/linux/boot/ps4-install-gb.txt \
	/ps4hdd/system/boot/ps4-arch-grow-gb \
	/ps4hdd/system/boot/ps4-arch-size-gb \
	/ps4hdd/system/boot/ps4-install-gb.txt \
	/user/system/boot/ps4-arch-size-gb \
	/user/system/boot/ps4-install-gb.txt
do
	_cand=$(grow_read_gb_file "$_sf") || continue
	if [ -z "$SIZE_SOT" ] || [ "$_cand" -gt "$SIZE_SOT" ] 2>/dev/null; then
		SIZE_SOT=$_cand
		SIZE_SOT_SRC=$_sf
	fi
done
# Always stamp resolve into boot log (even when empty) so a skipped grow is visible.
_cur_pre=$(stat -c %s "$IMG" 2>/dev/null || wc -c "$IMG" 2>/dev/null || echo 0)
_cur_pre=${_cur_pre%% *}
_cur_pre_g=$((_cur_pre / 1073741824))
grow_log "size SoT resolve: '${SIZE_SOT:-}' from '${SIZE_SOT_SRC:-none}' img=${_cur_pre_g}G (${_cur_pre} bytes)"
if [ -z "$SIZE_SOT" ]; then
	if [ "$_cur_pre_g" -lt "$GROW_DEFAULT_GB" ] 2>/dev/null; then
		SIZE_SOT=$GROW_DEFAULT_GB
		SIZE_SOT_SRC="default:${GROW_DEFAULT_GB}"
		grow_warn "size SoT missing — DEFAULT target ${GROW_DEFAULT_GB}G (img=${_cur_pre_g}G); will grow (not a silent skip)"
	else
		grow_status_write DONE "$_cur_pre_g" "$_cur_pre_g" \
			"no size SoT; image already ${_cur_pre_g}G (NOT a grow failure)"
	fi
fi

# Mirror resolved target onto both size SoT paths (single durable control).
grow_size_sot_write() {
	_gb=$1
	[ -n "$_gb" ] || return 0
	for _d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null || true
		[ -d "$_d" ] || continue
		printf '%s\n' "$_gb" >"$_d/ps4-arch-size-gb" 2>/dev/null || true
		chmod 0666 "$_d/ps4-arch-size-gb" 2>/dev/null || true
		# Compat: install-gb lockstep; grow-gb only while still below target
		printf '%s\n' "$_gb" >"$_d/ps4-install-gb.txt" 2>/dev/null || true
		chmod 0666 "$_d/ps4-install-gb.txt" 2>/dev/null || true
	done
	# Do NOT write installed.meta here — SIZE_SOT is desired GB; meta arch_gb is current IMG_GB
	# (updated only from grow_status_write DONE / SKIP_ALREADY).
}

# Clear only legacy one-shot grow flag after SUCCESS (keep size SoT).
grow_flag_clear() {
	rm -f /ps4hdd/data/linux/boot/ps4-arch-grow-gb /ps4hdd/system/boot/ps4-arch-grow-gb /data/linux/boot/ps4-arch-grow-gb 2>/dev/null || true
}

# Stamp arch_gb to the real file GB. Do not claim install_complete on zeros.
grow_meta_arch_gb_sync_actual() {
	_gb=$1
	[ -n "$_gb" ] && [ "$_gb" -gt 0 ] 2>/dev/null || return 0
	for _d in /ps4hdd/home /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
		[ -d "$_d" ] || continue
		for _f in ps4-linux-installed.meta ps4-linux-installed.meta.txt; do
			_p="$_d/$_f"
			[ -f "$_p" ] || continue
			if grep -q '^arch_gb=' "$_p" 2>/dev/null; then
				sed "s/^arch_gb=.*/arch_gb=${_gb}/" "$_p" >"${_p}.tmp" 2>/dev/null \
					&& mv -f "${_p}.tmp" "$_p" 2>/dev/null || true
			fi
			chmod 0666 "$_p" 2>/dev/null || true
		done
	done
	grow_log "meta arch_gb aligned to real image ${_gb}G"
}

# NEVER-AGAIN 2026-12-19: unfinished 100G zeros skipped grow while SoT/app said 160.
# Align the file + stamps to size SoT, then skip e2fsck (no superblock to scan).
if command -v ps4_slot_image_has_ext_magic >/dev/null 2>&1; then
	if ! ps4_slot_image_has_ext_magic "$IMG"; then
		e2fsck_splash "Aligning root image size to ${SIZE_SOT:-?}G"
		grow_log "unfinished image — align size to SoT ${SIZE_SOT:-none}G (no e2fsck scan)"
		if [ -n "$SIZE_SOT" ]; then
			grow_size_sot_write "$SIZE_SOT"
			_cur_b=$(stat -c %s "$IMG" 2>/dev/null || echo 0)
			_cur_b=${_cur_b%% *}
			_cur_g=$((_cur_b / 1073741824))
			_need_b=$((SIZE_SOT * 1073741824))
			if [ "${_cur_b:-0}" -lt "$_need_b" ]; then
				grow_arm_watchdog 1200
				avail_kb=$(df -k /ps4hdd 2>/dev/null | awk 'NR==2{print $4}')
				avail_mb=$(( ${avail_kb:-0} / 1024 ))
				add_mb=$(( (SIZE_SOT * 1024) - (_cur_b / 1048576) ))
				need_mb=$((add_mb + 10240))
				grow_log "unfinished extend ${_cur_g}G→${SIZE_SOT}G free=${avail_mb}M need~${need_mb}M"
				if [ "$avail_mb" -lt "$need_mb" ]; then
					grow_status_write NEEDED "$_cur_g" "$SIZE_SOT" \
						"not enough free space to align unfinished image to ${SIZE_SOT}G"
				elif command -v ps4_slot_extend_image_gb >/dev/null 2>&1 \
					&& ps4_slot_extend_image_gb "$IMG" "$SIZE_SOT"; then
					_new_b=$(stat -c %s "$IMG" 2>/dev/null || echo 0)
					_new_g=$((_new_b / 1073741824))
					grow_ok "unfinished image aligned ${_cur_g}G→${_new_g}G (${_new_b} bytes)"
					grow_meta_arch_gb_sync_actual "$_new_g"
					grow_status_write NEEDED "$_new_g" "$SIZE_SOT" \
						"file aligned to ${SIZE_SOT}G; filesystem still unfinished"
					grow_restore_watchdog_default
				else
					grow_status_write FAILED "$_cur_g" "$SIZE_SOT" \
						"unfinished image extend to ${SIZE_SOT}G failed (still ${_cur_g}G)"
					grow_meta_arch_gb_sync_actual "$_cur_g"
				fi
			else
				grow_ok "unfinished image already ${_cur_g}G (>= SoT ${SIZE_SOT}G)"
				grow_meta_arch_gb_sync_actual "$_cur_g"
				grow_status_write NEEDED "$_cur_g" "$SIZE_SOT" \
					"file already at size SoT; filesystem still unfinished"
			fi
		else
			_cur_b=$(stat -c %s "$IMG" 2>/dev/null || echo 0)
			_cur_g=$((_cur_b / 1073741824))
			grow_meta_arch_gb_sync_actual "$_cur_g"
		fi
		exit 0
	fi
fi

if [ -n "$SIZE_SOT" ]; then
	grow_size_sot_write "$SIZE_SOT"
	grow_banner "ARCH IMAGE GROW — explicit progress (do NOT power off)"
	touch /run/ps4-arch-grow-ran 2>/dev/null || true
	e2fsck_splash "Arch grow in progress — may take 15–25 min"
	grow_log "=== ps4-arch-grow $(date 2>/dev/null || echo now) ==="
	grow_log "size SoT: ${SIZE_SOT}G (from $SIZE_SOT_SRC)"
	# Grow can exceed default 300s watchdog (scaled e2fsck + resize2fs).
	grow_arm_watchdog 1200
	umount /newroot 2>/dev/null || true
	target_gb=$SIZE_SOT
	grow_log "image: $IMG"
	grow_log "requested target: ${target_gb}G (size SoT)"
	if [ -z "$target_gb" ] || [ "$target_gb" -le 0 ] 2>/dev/null; then
		grow_status_write FAILED "$_cur_pre_g" "0" "invalid target_gb in size SoT"
	elif [ ! -x "$RESIZE2FS" ] || [ ! -x "$E2FSCK" ]; then
		grow_log "  e2fsck=$E2FSCK present=$([ -x "$E2FSCK" ] && echo yes || echo NO)"
		grow_log "  resize2fs=$RESIZE2FS present=$([ -x "$RESIZE2FS" ] && echo yes || echo NO)"
		grow_status_write NEEDED "$_cur_pre_g" "$target_gb" \
			"tools missing in initramfs — Boot again after packing e2fsck/resize2fs (img still ${_cur_pre_g}G)"
	elif ! "$RESIZE2FS" 2>&1 | grep -qi 'resize2fs'; then
		grow_status_write NEEDED "$_cur_pre_g" "$target_gb" \
			"resize2fs linkage failed (musl libs?) — img still ${_cur_pre_g}G"
	else
		cur_bytes=$(stat -c %s "$IMG" 2>/dev/null || wc -c "$IMG" 2>/dev/null || echo 0)
		cur_bytes=${cur_bytes%% *}
		target_mb=$((target_gb * 1024))
		cur_mb=$((cur_bytes / 1048576))
		cur_gb=$((cur_mb / 1024))
		add_mb=$((target_mb - cur_mb))
		grow_log "current size: ${cur_gb}G (${cur_mb}M, ${cur_bytes} bytes)"
		grow_log "target size:  ${target_gb}G (${target_mb}M)"
		grow_log "will add:     ${add_mb}M (UFS-safe extend — NEVER sparse-extend/count=0)"
		# Arm pending grow-gb only while below target (Disk space UI)
		if [ "$add_mb" -gt 0 ]; then
			for _d in /ps4hdd/system/boot /data/linux/boot; do
				[ -d "$_d" ] || continue
				printf '%s\n' "$target_gb" >"$_d/ps4-arch-grow-gb" 2>/dev/null || true
				chmod 0666 "$_d/ps4-arch-grow-gb" 2>/dev/null || true
			done
		fi
		if [ "$add_mb" -le 0 ]; then
			grow_ok "already >= ${target_gb}G — no extend needed this boot"
			grow_flag_clear
			grow_status_write DONE "$cur_gb" "$target_gb" \
				"image already at/above target (grow applied earlier or online)"
		else
			grow_status_write RUNNING "$cur_gb" "$target_gb" "extending ${cur_gb}G→${target_gb}G"
			avail_kb=$(df -k /ps4hdd 2>/dev/null | awk 'NR==2{print $4}')
			avail_mb=$(( ${avail_kb:-0} / 1024 ))
			need_mb=$((add_mb + 10240))
			grow_log "/ps4hdd free: ${avail_mb}M (need ~${need_mb}M including 10G headroom)"
			if [ "$avail_mb" -lt "$need_mb" ]; then
				grow_status_write NEEDED "$cur_gb" "$target_gb" \
					"not enough free space on /ps4hdd (need ~${need_mb}M, have ${avail_mb}M) — stamp KEPT"
			else
				e2fsck_probe_fs
				ckrc=127
				_grow_need_full=0
				if [ -f "$FORCE" ] || [ -f /data/linux/boot/ps4-arch-e2fsck-force ]; then
					_grow_need_full=1
				fi
				case "${FS_KIND:-}" in
				errors) _grow_need_full=1 ;;
				esac
				if [ "$_grow_need_full" != 1 ]; then
					grow_banner "STEP 1/3 — e2fsck journal_only (fast gate, max 300s) ${cur_gb}G→${target_gb}G"
					grow_stream_cmd "e2fsck-journal" 300 "$E2FSCK" -fp -E journal_only -C 0 "$IMG"
					ckrc=${STREAM_RC:-127}
					grow_log "e2fsck_journal_before_grow_rc=$ckrc"
				fi
				if [ "$_grow_need_full" = 1 ] || { [ "$ckrc" != "0" ] && [ "$ckrc" != "1" ]; }; then
					_e2_budget=$(grow_e2fsck_budget_sec "$cur_gb")
					grow_banner "STEP 1/3 — e2fsck -fyv -C0 (max ${_e2_budget}s) ${cur_gb}G→${target_gb}G"
					grow_log "Pass detail + completion % on HDMI; durable copy in $LOG"
					grow_stream_cmd "e2fsck" "$_e2_budget" "$E2FSCK" -fyv -C 0 "$IMG"
					ckrc=${STREAM_RC:-127}
					grow_log "e2fsck_before_grow_rc=$ckrc"
					if [ "$ckrc" != "0" ] && [ "$ckrc" != "1" ]; then
						grow_warn "e2fsck -fyv rc=$ckrc — retry journal_only for grow gate"
						grow_stream_cmd "e2fsck-preen" 300 "$E2FSCK" -fp -E journal_only -C 0 "$IMG"
						ckrc=${STREAM_RC:-127}
						grow_log "e2fsck_preen_before_grow_rc=$ckrc"
					fi
				fi
				if [ "$ckrc" = "0" ] || [ "$ckrc" = "1" ]; then
					grow_ok "STEP 1/3 done — filesystem clean enough to grow (rc=$ckrc)"
					# NEVER-AGAIN 2026-12-17: on PS4 UFS, `dd count=0 seek=` is a NO-OP
					# (file stays 100G; resize2fs says "already N blocks"). Real extend:
					#   1) truncate -s Ng   OR
					#   2) dd bs=1 count=1 seek=$((bytes-1))  (forces EOF on UFS)
					target_bytes=$((target_gb * 1024 * 1024 * 1024))
					grow_banner "STEP 2/3 — extend Arch.img file to ${target_gb}G (UFS-safe)"
					_ext_ok=0
					if command -v truncate >/dev/null 2>&1 || [ -x /usr/bin/truncate ] || [ -x /bin/truncate ]; then
						_tr=$(command -v truncate 2>/dev/null || true)
						[ -x /usr/bin/truncate ] && _tr=/usr/bin/truncate
						[ -x /bin/truncate ] && _tr=/bin/truncate
						grow_log "extend via truncate -s ${target_gb}G ($_tr)"
						if "$_tr" -s "${target_gb}G" "$IMG" >>"$LOG" 2>&1; then
							_ext_ok=1
						else
							grow_warn "truncate failed — trying dd one-byte-at-EOF"
						fi
					fi
					if [ "$_ext_ok" != 1 ]; then
						_seek=$((target_bytes - 1))
						grow_log "extend via dd bs=1 count=1 seek=${_seek} (UFS-safe; NOT count=0)"
						if dd if=/dev/zero of="$IMG" bs=1 count=1 seek="$_seek" conv=notrunc >>"$LOG" 2>&1; then
							_ext_ok=1
						fi
					fi
					new_bytes=$(stat -c %s "$IMG" 2>/dev/null || echo 0)
					new_gb=$((new_bytes / 1073741824))
					grow_log "after extend: ${new_bytes} bytes (~${new_gb}G), want ${target_bytes}"
					if [ "$_ext_ok" != 1 ] || [ "$new_bytes" -lt "$target_bytes" ]; then
						grow_status_write FAILED "$new_gb" "$target_gb" \
							"file extend failed (still ${new_gb}G) — stamp KEPT; Boot continues undersized"
					else
						grow_ok "STEP 2/3 done — Arch.img file is now ${new_gb}G on disk"
						grow_banner "STEP 3/3 — resize2fs (grow ext FS; -p % if supported)"
						# Prefer -fp (force + percentage). Fallback -f if musl build lacks -p.
						_rsz_budget=$(grow_resize_budget_sec "$target_gb")
						grow_stream_cmd "resize2fs" "$_rsz_budget" "$RESIZE2FS" -fp "$IMG"
						rrc=${STREAM_RC:-127}
						if [ "$rrc" != "0" ] && grep -qiE 'invalid option|unrecognized' /run/ps4-e2-stream.out /tmp/ps4-e2-stream.out 2>/dev/null; then
							grow_warn "resize2fs -p not supported — retrying -f only"
							grow_stream_cmd "resize2fs" "$_rsz_budget" "$RESIZE2FS" -f "$IMG"
							rrc=${STREAM_RC:-127}
						fi
						grow_log "resize2fs_rc=$rrc"
						final_bytes=$(stat -c %s "$IMG" 2>/dev/null || echo 0)
						final_gb=$((final_bytes / 1073741824))
						# Verify FS grew: prefer tune2fs Block count; else file size + resize2fs log
						_want_blocks=$((target_bytes / 4096))
						_old_blocks=$((cur_bytes / 4096))
						_blk=
						if command -v tune2fs >/dev/null 2>&1 || [ -x /sbin/tune2fs ]; then
							_blk=$(tune2fs -l "$IMG" 2>/dev/null | awk '/Block count:/{print $3; exit}')
						fi
						grow_log "ext2 Block count=${_blk:-n/a} want>=${_want_blocks} (was ~${_old_blocks})"
						_fs_ok=0
						if [ "$rrc" = "0" ] && [ -n "$_blk" ] && [ "$_blk" -ge "$_want_blocks" ] 2>/dev/null; then
							_fs_ok=1
						elif [ "$rrc" = "0" ] && [ "$final_bytes" -ge "$target_bytes" ] \
							&& ! grep -q "The filesystem is already ${_old_blocks}" "$LOG" 2>/dev/null; then
							# No tune2fs: accept if file grew and resize2fs did not claim old size
							_fs_ok=1
						fi
						if [ "$_fs_ok" = 1 ]; then
							touch "$DONE" 2>/dev/null || true
							sync 2>/dev/null || true
							grow_ok "STEP 3/3 done — resize2fs OK (blocks=${_blk:-ok})"
							grow_banner "GROW COMPLETE — Arch.img is now ${final_gb}G (was ${cur_gb}G)"
							grow_flag_clear
							grow_status_write DONE "$final_gb" "$target_gb" \
								"boot-time grow applied ${cur_gb}G→${final_gb}G blocks=${_blk:-ok}"
						else
							grow_status_write FAILED "$final_gb" "$target_gb" \
								"resize2fs_rc=$rrc blocks=${_blk:-?} — stamp KEPT for retry"
						fi
						sync 2>/dev/null || true
					fi
				else
					grow_status_write NEEDED "$cur_gb" "$target_gb" \
						"e2fsck_before_grow_rc=$ckrc (need 0 or 1) — stamp KEPT"
				fi
			fi
		fi
	fi
	grow_log "=== ps4-arch-grow end (grep VERDICT: for outcome — ignore older cur_mb lines) ==="
	grow_log ""
	# NEVER chain a second full e2fsck after grow already scanned (watchdog FORCE → 300s hang loop).
	for _gf in /ps4hdd/system/boot/ps4-arch-grow-status /data/linux/boot/ps4-arch-grow-status; do
		[ -f "$_gf" ] || continue
		_gst=$(grep '^STATE=' "$_gf" 2>/dev/null | head -1)
		case "$_gst" in
		STATE=NEEDED|STATE=RUNNING|STATE=FAILED)
			rm -f "$FORCE" /data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
			grow_log "post-grow: skip duplicate e2fsck ($_gst) — continuing boot"
			exit 0
			;;
		esac
	done
fi

# Sets E2_MODE=skip|journal|full and E2_REASON.
e2fsck_decide() {
	E2_MODE=skip
	E2_REASON=clean
	_prev=$(e2fsck_read_prev_health)
	e2fsck_probe_fs
	# Stale FORCE after a SUCCESS boot must not full-scan forever (2026-12-15 force-perms+ext4).
	if [ -f "$FORCE" ] || [ -f /data/linux/boot/ps4-arch-e2fsck-force ]; then
		if [ "$_prev" = "SUCCESS" ] && [ "$FS_KIND" = "clean" ]; then
			grow_log "e2fsck: clear stale FORCE (prev=SUCCESS, fs=clean)"
			rm -f "$FORCE" /data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
		else
			E2_MODE=full
			E2_REASON=force
			return 0
		fi
	fi
	case "$_prev" in
	FAILED)
		E2_MODE=full
		E2_REASON="health=$_prev"
		return 0
		;;
	BOOTING|PENDING_LKG)
		# ext2 has no journal — treat incomplete boot like unclean without a full walk
		# unless FORCE / fs-errors. Prefer skip when superblock is clean.
		if [ "$FS_KIND" = "clean" ]; then
			E2_MODE=skip
			E2_REASON="health=$_prev-but-clean"
			return 0
		fi
		E2_MODE=journal
		E2_REASON="health=$_prev"
		return 0
		;;
	esac
	case "$FS_KIND" in
	errors)
		E2_MODE=full
		E2_REASON=fs-errors
		;;
	unclean)
		E2_MODE=journal
		E2_REASON=unclean-shutdown
		;;
	clean)
		E2_MODE=skip
		E2_REASON=clean
		;;
	*)
		# Superblock unreadable: do not scan every boot.
		if [ -f "$DONE" ]; then
			E2_MODE=skip
			E2_REASON=unreadable-superblock
		else
			E2_MODE=journal
			E2_REASON=never-checked
		fi
		;;
	esac
}

# /data force (heal / watchdog) must reach the UFS path initramfs actually reads.
if [ ! -f "$FORCE" ] && [ -f /data/linux/boot/ps4-arch-e2fsck-force ]; then
	cat /data/linux/boot/ps4-arch-e2fsck-force >"$FORCE" 2>/dev/null || : >"$FORCE" 2>/dev/null || true
fi

# Force always wins over skip (Mac/heal schedules repair; skip must not block it)
if [ -f "$FORCE" ]; then
	rm -f "$SKIP" "$DONE" 2>/dev/null || true
fi

# Auto-reforce once if last recorded rc was 127 / missing libs (stale log moved aside)
lastrc=$(grep 'e2fsck_rc=' "$LOG" 2>/dev/null | tail -1)
case "$lastrc" in
*e2fsck_rc=127*)
	# A stale rc=127 must not full-scan every later boot once libs work.
	if [ -x "$E2FSCK" ] && "$E2FSCK" -V >/dev/null 2>&1; then
		grow_log "e2fsck libs ok — ignore stale rc=127"
	else
		mv -f "$LOG" "${LOG}.broken-libs" 2>/dev/null || true
		rm -f "$SKIP" "$DONE" 2>/dev/null || true
		: >"$FORCE" 2>/dev/null || true
	fi
	;;
esac
if [ -f "$LOG" ] && grep -q 'Error loading shared library\|FATAL: e2fsck will not run' "$LOG" 2>/dev/null \
	&& ! grep -q 'e2fsck_rc=' "$LOG" 2>/dev/null; then
	mv -f "$LOG" "${LOG}.broken-libs" 2>/dev/null || true
	rm -f "$SKIP" "$DONE" 2>/dev/null || true
	: >"$FORCE" 2>/dev/null || true
fi

if [ -f "$SKIP" ]; then
	grow_log "skip marker $SKIP"
	exit 0
fi

# Decide before touching printk or execing e2fsck. A clean image must not scan.
e2fsck_decide
grow_log "e2fsck policy: mode=$E2_MODE reason=$E2_REASON fs=${FS_KIND:-?}"
printf 'ps4-linux: e2fsck policy mode=%s reason=%s fs=%s\n' "$E2_MODE" "$E2_REASON" "${FS_KIND:-?}" >/dev/kmsg 2>/dev/null || true
if [ "$E2_MODE" = "skip" ]; then
	grow_log "mode=skip reason=$E2_REASON fs=${FS_KIND:-?}"
	exit 0
fi

# NEVER-AGAIN: unconditional printk 0 blanks anim; printk 8 in logs drops unified format.
# Logs: quiet raw; grow progress goes through ps4_boot_log / emit.
if ps4_e2_logs_mode; then
	[ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk || true
	dmesg -n 1 2>/dev/null || true
else
	[ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
	dmesg -n 0 2>/dev/null || true
fi

grow_log "=== ps4-e2fsck $(date) ==="
grow_log "img=$IMG"
grow_log "LD_LIBRARY_PATH=$LD_LIBRARY_PATH"
umount /newroot 2>/dev/null || true

if [ ! -x "$E2FSCK" ]; then
	grow_err "FATAL: $E2FSCK missing — skip"
	exit 0
fi
# Smoke-test linkage (missing libcom_err caused rc=127 and EXT4 errors forever)
if ! "$E2FSCK" -V >/dev/null 2>&1; then
	grow_err "FATAL: e2fsck will not run (missing libs?) — dump follows"
	_dump=/run/ps4-e2fsck-libdump.$$
	"$E2FSCK" -V 2>&1 | head -20 >"$_dump" 2>/dev/null || true
	while IFS= read -r _dl; do
		grow_log "e2fsck -V: $_dl"
	done <"$_dump"
	ls -la /lib/ld-musl* /lib/libcom_err* /lib/libblkid* /lib/libuuid* /lib/libext2fs* /lib/libe2p* 2>&1 | head -40 >"$_dump" 2>/dev/null || true
	while IFS= read -r _dl; do
		grow_log "libs: $_dl"
	done <"$_dump"
	rm -f "$_dump" 2>/dev/null || true
	# Do NOT touch DONE — next boot with fixed libs must retry
	exit 0
fi
_e2ver=$("$E2FSCK" -V 2>&1 | head -1)
grow_log "e2fsck_ok=$_e2ver"
grow_log "e2fsck: $_e2ver"

# Full repair vs journal replay. Always continue boot.
# -v -C 0 = pass detail + % on HDMI. journal_only does not walk the inode tables.
case "$E2_MODE" in
full)
	_img_gb=$(( $(stat -c %s "$IMG" 2>/dev/null || echo 0) / 1073741824 ))
	[ "$_img_gb" -lt 1 ] && _img_gb=100
	_full_budget=$(grow_e2fsck_budget_sec "$_img_gb")
	e2fsck_splash "e2fsck repair ($E2_REASON)..."
	grow_banner "e2fsck FULL — -fyv -C0 ($E2_REASON, max ${_full_budget}s)"
	grow_stream_cmd "e2fsck" "$_full_budget" "$E2FSCK" -fyv -C 0 "$IMG"
	rc=${STREAM_RC:-127}
	;;
journal)
	e2fsck_splash "e2fsck journal ($E2_REASON)..."
	grow_banner "e2fsck journal replay — -p -E journal_only ($E2_REASON, max 90s)"
	grow_stream_cmd "e2fsck" 90 "$E2FSCK" -p -E journal_only -C 0 "$IMG"
	rc=${STREAM_RC:-127}
	;;
	*)
	grow_log "mode=skip reason=$E2_REASON fs=${FS_KIND:-?}"
	exit 0
	;;
esac

grow_log "e2fsck_rc=$rc"
if [ "$rc" = "0" ] || [ "$rc" = "1" ]; then
	grow_ok "e2fsck done rc=$rc"
elif [ "$rc" = "127" ]; then
	grow_err "e2fsck rc=127 (missing libs?) — will retry next boot"
else
	grow_warn "e2fsck rc=$rc (boot continues)"
fi
rm -f "$FORCE" /data/linux/boot/ps4-arch-e2fsck-force
# Only mark done if e2fsck actually ran (not killed before start)
if [ -n "$rc" ] && [ "$rc" != "127" ]; then
	touch "$DONE"
fi

exit 0

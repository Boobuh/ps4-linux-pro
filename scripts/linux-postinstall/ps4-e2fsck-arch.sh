#!/bin/sh
# Timed root-image e2fsck before mount. Never stall boot forever.
# Requires musl e2fsck + libs in initramfs (/lib/libcom_err, libblkid, libuuid, …).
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
command -v ps4_boot_log_ensure >/dev/null 2>&1 && ps4_boot_log_ensure 2>/dev/null || true
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
FORCE=/ps4hdd/system/boot/ps4-arch-e2fsck-force
DONE=/ps4hdd/system/boot/ps4-arch-e2fsck-done
SKIP=/ps4hdd/system/boot/ps4-arch-e2fsck-skip
E2FSCK=/sbin/e2fsck
BB=/bin/busybox
SLEEP="$BB sleep"
[ -x "$BB" ] || SLEEP=sleep
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
# Musl e2fsck libs live in /lib — force search path (Nazky may lack ld cache)
export LD_LIBRARY_PATH="/lib:/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

[ -f "$IMG" ] || exit 0

# Boot logs → HDMI + file; anim → file only (splash owns HDMI).
ps4_e2_logs_mode() {
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
	[ -f /run/ps4-console-live ] && return 0
	return 1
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
	else
		printf '[%s] \033[1;30m>\033[0;33m>\033[1;33m> \033[0m%s\n' "$(grow_stamp)" "$*" >"$_e2_out" 2>/dev/null || true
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
	else
		printf '[%s] \033[1;30m>\033[0;31m>\033[1;31m> %s\033[0m\n' "$(grow_stamp)" "$*" >"$_e2_out" 2>/dev/null || true
	fi
	unset PS4_BLOG_HDMI_ONLY
}
grow_banner() { grow_log "$*"; }

# HDMI only (no second LOG append — caller already wrote the durable line)
grow_hdmi() {
	ps4_e2_logs_mode || return 0
	PS4_BLOG_STAGE=grow
	PS4_BLOG_HDMI_ONLY=1
	if [ -x /bin/ps4-boot-log.sh ]; then
		/bin/ps4-boot-log.sh info "$*" 2>/dev/null || true
	else
		_ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '????-??-?? ??:??:??')
		printf '[%s] \033[1;30m>\033[0;36m>\033[1;36m> \033[0m%s\n' "$_ts" "$*" >"$_e2_out" 2>/dev/null || true
	fi
	unset PS4_BLOG_HDMI_ONLY
}

# Run e2fsck/resize2fs with verbose + progress on HDMI (logs mode).
# - e2fsck: -v -C 0 (pass detail + % progress; CR→NL)
# - resize2fs: -p when supported
# Sets STREAM_RC. Args: LABEL MAX_SEC cmd [args…]
# No "still running (Ns)" spam — each tool line is date-stamped; duration = stamp delta.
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
	grow_log "${_lbl}: starting ($*)"
	"$@" >"$_outf" 2>&1 &
	_spid=$!
	_t=0
	_seen=0
	_last_hdmi=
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
				[ -n "$_ln" ] || continue
				echo "${_lbl}: $_ln" >>"$LOG" 2>/dev/null || true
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
			done
		fi
		# Soft timeout only (no periodic timer lines on HDMI)
		if [ "$_t" -ge "$_max" ] 2>/dev/null; then
			grow_err "TIMEOUT ${_lbl} (limit ${_max}s) — see stamps above for duration"
			kill "$_spid" 2>/dev/null || true
			$SLEEP 1
			kill -9 "$_spid" 2>/dev/null || true
			break
		fi
		$SLEEP 1
	done
	wait "$_spid" 2>/dev/null
	STREAM_RC=$?
	grow_log "${_lbl}: finished rc=$STREAM_RC"
	return 0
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
SIZE_SOT=
SIZE_SOT_SRC=
# Default when Orbis forgot to write size SoT but image is still small.
# NEVER-AGAIN 2026-12-18: empty SoT → "skipped" was misread as "grow failed / still 100G".
GROW_DEFAULT_GB=150
GROW_STATUS=/ps4hdd/system/boot/ps4-arch-grow-status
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
	for _sf in "$GROW_STATUS" "$GROW_STATUS_DATA"; do
		_sd=$(dirname "$_sf")
		[ -d "$_sd" ] || mkdir -p "$_sd" 2>/dev/null || true
		[ -d "$_sd" ] || continue
		printf '%s' "$_body" >"$_sf" 2>/dev/null || true
		chmod 0666 "$_sf" 2>/dev/null || true
	done
	# Always mirror the one-line verdict into the boot SoT (grep-friendly).
	case "$_st" in
	FAILED) grow_err "$_verdict" ;;
	NEEDED|RUNNING) grow_warn "$_verdict" ;;
	*) grow_ok "$_verdict" ;;
	esac
}

for _sf in \
	/ps4hdd/system/boot/ps4-arch-size-gb \
	/ps4hdd/data/linux/boot/ps4-arch-size-gb \
	/data/linux/boot/ps4-arch-size-gb \
	/user/system/boot/ps4-arch-size-gb \
	/ps4hdd/system/boot/ps4-install-gb.txt \
	/ps4hdd/data/linux/boot/ps4-install-gb.txt \
	/data/linux/boot/ps4-install-gb.txt \
	/user/system/boot/ps4-install-gb.txt \
	/ps4hdd/system/boot/ps4-arch-grow-gb \
	/data/linux/boot/ps4-arch-grow-gb
do
	_cand=$(grow_read_gb_file "$_sf") || continue
	SIZE_SOT=$_cand
	SIZE_SOT_SRC=$_sf
	break
done
# Always stamp resolve into boot log (even when empty) so a skipped grow is visible.
_cur_pre=$(stat -c %s "$IMG" 2>/dev/null || wc -c <"$IMG" 2>/dev/null || echo 0)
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
	for _d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot; do
		[ -d "$_d" ] || mkdir -p "$_d" 2>/dev/null || true
		[ -d "$_d" ] || continue
		printf '%s\n' "$_gb" >"$_d/ps4-arch-size-gb" 2>/dev/null || true
		chmod 0666 "$_d/ps4-arch-size-gb" 2>/dev/null || true
		# Compat: install-gb lockstep; grow-gb only while still below target
		printf '%s\n' "$_gb" >"$_d/ps4-install-gb.txt" 2>/dev/null || true
		chmod 0666 "$_d/ps4-install-gb.txt" 2>/dev/null || true
	done
}

# Clear only legacy one-shot grow flag after SUCCESS (keep size SoT).
grow_flag_clear() {
	rm -f /ps4hdd/system/boot/ps4-arch-grow-gb /data/linux/boot/ps4-arch-grow-gb 2>/dev/null || true
}

if [ -n "$SIZE_SOT" ]; then
	grow_size_sot_write "$SIZE_SOT"
	grow_banner "ARCH IMAGE GROW — explicit progress (do NOT power off)"
	grow_log "=== ps4-arch-grow $(date 2>/dev/null || echo now) ==="
	grow_log "size SoT: ${SIZE_SOT}G (from $SIZE_SOT_SRC)"
	# Grow can exceed default 300s watchdog (e2fsck 300 + extend + resize2fs 300).
	# Pause WD for this boot; desktop SUCCESS still marks health later.
	touch /run/ps4-boot-watchdog-cancel /ps4hdd/system/boot/ps4-boot-watchdog-cancel 2>/dev/null || true
	printf '900\n' >/ps4hdd/system/boot/ps4-boot-watchdog-sec.txt 2>/dev/null || true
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
		cur_bytes=$(stat -c %s "$IMG" 2>/dev/null || wc -c <"$IMG" 2>/dev/null || echo 0)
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
				grow_banner "STEP 1/3 — e2fsck -fyv -C0 (verbose + % progress)  ${cur_gb}G→${target_gb}G"
				grow_log "Pass detail + completion % on HDMI; durable copy in $LOG"
				grow_stream_cmd "e2fsck" 300 "$E2FSCK" -fyv -C 0 "$IMG"
				ckrc=${STREAM_RC:-127}
				grow_log "e2fsck_before_grow_rc=$ckrc"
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
						grow_stream_cmd "resize2fs" 300 "$RESIZE2FS" -fp "$IMG"
						rrc=${STREAM_RC:-127}
						if [ "$rrc" != "0" ] && grep -qiE 'invalid option|unrecognized' /run/ps4-e2-stream.out /tmp/ps4-e2-stream.out 2>/dev/null; then
							grow_warn "resize2fs -p not supported — retrying -f only"
							grow_stream_cmd "resize2fs" 300 "$RESIZE2FS" -f "$IMG"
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
fi

# Force always wins over skip (Mac/heal schedules repair; skip must not block it)
if [ -f "$FORCE" ]; then
	rm -f "$SKIP" "$DONE" 2>/dev/null || true
fi

# Auto-reforce once if last recorded rc was 127 / missing libs (stale log moved aside)
lastrc=$(grep 'e2fsck_rc=' "$LOG" 2>/dev/null | tail -1)
case "$lastrc" in
*e2fsck_rc=127*)
	mv -f "$LOG" "${LOG}.broken-libs" 2>/dev/null || true
	rm -f "$SKIP" "$DONE" 2>/dev/null || true
	: >"$FORCE" 2>/dev/null || true
	;;
esac
if [ -f "$LOG" ] && grep -q 'Error loading shared library\|FATAL: e2fsck will not run' "$LOG" 2>/dev/null \
	&& ! grep -q 'e2fsck_rc=' "$LOG" 2>/dev/null; then
	mv -f "$LOG" "${LOG}.broken-libs" 2>/dev/null || true
	rm -f "$SKIP" "$DONE" 2>/dev/null || true
	: >"$FORCE" 2>/dev/null || true
fi

if [ -f "$SKIP" ]; then
	echo "skip marker $SKIP" >>"$LOG" 2>/dev/null || true
	exit 0
fi

# NEVER-AGAIN: unconditional printk 0 here blanks Boot logs (grow/e2fsck HDMI progress).
# Anim mode may quiet; logs mode must stay Nazky-loud (printk 8).
if ps4_e2_logs_mode; then
	[ -e /proc/sys/kernel/printk ] && printf '8' >/proc/sys/kernel/printk || true
	dmesg -n 8 2>/dev/null || true
else
	[ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
	dmesg -n 0 2>/dev/null || true
fi

echo "=== ps4-e2fsck $(date) ===" >>"$LOG" 2>/dev/null || true
echo "img=$IMG" >>"$LOG" 2>/dev/null || true
echo "LD_LIBRARY_PATH=$LD_LIBRARY_PATH" >>"$LOG" 2>/dev/null || true
umount /newroot 2>/dev/null || true

if [ ! -x "$E2FSCK" ]; then
	grow_err "FATAL: $E2FSCK missing — skip"
	exit 0
fi
# Smoke-test linkage (missing libcom_err caused rc=127 and EXT4 errors forever)
if ! "$E2FSCK" -V >/dev/null 2>&1; then
	grow_err "FATAL: e2fsck will not run (missing libs?) — dump follows"
	"$E2FSCK" -V 2>&1 | head -20 >>"$LOG" 2>/dev/null || true
	ls -la /lib/ld-musl* /lib/libcom_err* /lib/libblkid* /lib/libuuid* /lib/libext2fs* /lib/libe2p* 2>&1 | head -40 >>"$LOG" 2>/dev/null || true
	# Do NOT touch DONE — next boot with fixed libs must retry
	exit 0
fi
_e2ver=$("$E2FSCK" -V 2>&1 | head -1)
echo "e2fsck_ok=$_e2ver" >>"$LOG" 2>/dev/null || true
grow_log "e2fsck: $_e2ver"

# Full -yv when forced (corruption). Else timed preen -pv. Always continue boot.
# -v = pass/inode detail; -C 0 = % completion (HDMI in Boot logs).
if [ -f "$FORCE" ]; then
	grow_banner "e2fsck FORCE — -yv -C0 (max 300s)"
	grow_stream_cmd "e2fsck" 300 "$E2FSCK" -yv -C 0 "$IMG"
	rc=${STREAM_RC:-127}
elif [ ! -f "$DONE" ]; then
	grow_banner "e2fsck preen — -pv -C0 (max 90s)"
	grow_stream_cmd "e2fsck" 90 "$E2FSCK" -pv -C 0 "$IMG"
	rc=${STREAM_RC:-127}
else
	echo "mode=skip (touch $FORCE to recheck)" >>"$LOG" 2>/dev/null || true
	exit 0
fi

echo "e2fsck_rc=$rc" >>"$LOG" 2>/dev/null || true
if [ "$rc" = "0" ] || [ "$rc" = "1" ]; then
	grow_ok "e2fsck done rc=$rc"
elif [ "$rc" = "127" ]; then
	grow_err "e2fsck rc=127 (missing libs?) — will retry next boot"
else
	grow_warn "e2fsck rc=$rc (boot continues)"
fi
rm -f "$FORCE"
# Only mark done if e2fsck actually ran (not killed before start)
if [ -n "$rc" ] && [ "$rc" != "127" ]; then
	touch "$DONE"
fi

exit 0

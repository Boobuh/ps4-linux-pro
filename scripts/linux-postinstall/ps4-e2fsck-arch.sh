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

LOG=/ps4hdd/system/boot/ps4-e2fsck.log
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

# One-shot offline image grow before mount (e.g. echo 150 > /ps4hdd/system/boot/ps4-arch-grow-gb).
# EXPLICIT HDMI progress — never silent (user must see 100→150G steps, not a "freeze").
GROW_FLAG=/ps4hdd/system/boot/ps4-arch-grow-gb
RESIZE2FS=/sbin/resize2fs
if [ -f "$GROW_FLAG" ]; then
	# Dual sink: durable log + HDMI/tty0 (Boot logs mode)
	_grow_out=/dev/tty0
	[ -c "$_grow_out" ] || _grow_out=/dev/console
	# Nazky >>> only (via ps4-boot-log.sh) — never bare text / [OK] brackets
	grow_log() {
		echo "$*" >>"$LOG" 2>/dev/null || true
		if [ -x /bin/ps4-boot-log.sh ]; then
			/bin/ps4-boot-log.sh info "$*" 2>/dev/null || true
		else
			printf '\033[1;30m>\033[0;36m>\033[1;36m> \033[0m%s\n' "$*" >"$_grow_out" 2>/dev/null \
				|| printf '>>> %s\n' "$*" >&2
		fi
	}
	grow_ok() {
		echo "$*" >>"$LOG" 2>/dev/null || true
		if [ -x /bin/ps4-boot-log.sh ]; then
			/bin/ps4-boot-log.sh ok "$*" 2>/dev/null || true
		else
			printf '\033[1;30m>\033[0;36m>\033[1;36m> \033[0m%s\n' "$*" >"$_grow_out" 2>/dev/null || true
		fi
	}
	grow_warn() {
		echo "$*" >>"$LOG" 2>/dev/null || true
		if [ -x /bin/ps4-boot-log.sh ]; then
			/bin/ps4-boot-log.sh warn "$*" 2>/dev/null || true
		else
			printf '\033[1;30m>\033[0;33m>\033[1;33m> \033[0m%s\n' "$*" >"$_grow_out" 2>/dev/null || true
		fi
	}
	grow_err() {
		echo "$*" >>"$LOG" 2>/dev/null || true
		if [ -x /bin/ps4-boot-log.sh ]; then
			/bin/ps4-boot-log.sh err "$*" 2>/dev/null || true
		else
			printf '\033[1;30m>\033[0;31m>\033[1;31m> %s\033[0m\n' "$*" >"$_grow_out" 2>/dev/null || true
		fi
	}
	grow_banner() {
		grow_log "$*"
	}

	grow_banner "ARCH IMAGE GROW — explicit progress (do NOT power off)"
	grow_log "=== ps4-arch-grow $(date 2>/dev/null || echo now) ==="
	umount /newroot 2>/dev/null || true
	target_gb=$(tr -cd '0-9' <"$GROW_FLAG" 2>/dev/null)
	grow_log "image: $IMG"
	grow_log "requested target: ${target_gb}G (from $GROW_FLAG)"
	if [ -z "$target_gb" ] || [ "$target_gb" -le 0 ] 2>/dev/null; then
		grow_warn "SKIP grow: invalid target_gb in $GROW_FLAG"
		rm -f "$GROW_FLAG" 2>/dev/null || true
	elif [ ! -x "$RESIZE2FS" ] || [ ! -x "$E2FSCK" ]; then
		grow_err "SKIP grow: resize2fs or e2fsck missing in initramfs"
		grow_log "  e2fsck=$E2FSCK present=$([ -x "$E2FSCK" ] && echo yes || echo NO)"
		grow_log "  resize2fs=$RESIZE2FS present=$([ -x "$RESIZE2FS" ] && echo yes || echo NO)"
	elif ! "$RESIZE2FS" 2>&1 | grep -qi 'resize2fs'; then
		grow_err "SKIP grow: resize2fs linkage failed (musl libs?)"
	else
		cur_bytes=$(stat -c %s "$IMG" 2>/dev/null || wc -c <"$IMG" 2>/dev/null || echo 0)
		target_mb=$((target_gb * 1024))
		cur_mb=$((cur_bytes / 1048576))
		cur_gb=$((cur_mb / 1024))
		add_mb=$((target_mb - cur_mb))
		grow_log "current size: ${cur_gb}G (${cur_mb}M, ${cur_bytes} bytes)"
		grow_log "target size:  ${target_gb}G (${target_mb}M)"
		grow_log "will add:     ${add_mb}M sparse"
		if [ "$add_mb" -le 0 ]; then
			grow_ok "SKIP grow: image already >= ${target_gb}G — nothing to do"
			rm -f "$GROW_FLAG" 2>/dev/null || true
		else
			avail_kb=$(df -k /ps4hdd 2>/dev/null | awk 'NR==2{print $4}')
			avail_mb=$(( ${avail_kb:-0} / 1024 ))
			need_mb=$((add_mb + 10240))
			grow_log "/ps4hdd free: ${avail_mb}M (need ~${need_mb}M including 10G headroom)"
			if [ "$avail_mb" -lt "$need_mb" ]; then
				grow_err "ABORT grow: not enough free space on /ps4hdd"
				rm -f "$GROW_FLAG" 2>/dev/null || true
			else
				grow_banner "STEP 1/3 — e2fsck -fy (check before expand)  ${cur_gb}G image"
				grow_log "This can take several minutes. Heartbeat every 15s…"
				"$E2FSCK" -fy "$IMG" >>"$LOG" 2>&1 &
				ckpid=$!
				t=0
				while kill -0 "$ckpid" 2>/dev/null; do
					t=$((t + 1))
					if [ $((t % 15)) -eq 0 ]; then
						grow_log "  … e2fsck still running (${t}s) — expanding ${cur_gb}G→${target_gb}G, please wait"
					fi
					if [ "$t" -ge 300 ]; then
						grow_err "TIMEOUT e2fsck before grow at ${t}s — aborting grow"
						kill "$ckpid" 2>/dev/null || true
						$SLEEP 1
						kill -9 "$ckpid" 2>/dev/null || true
						break
					fi
					$SLEEP 1
				done
				wait "$ckpid" 2>/dev/null
				ckrc=$?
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
						grow_err "FAIL: file still ${new_gb}G (need ${target_gb}G) — stamp KEPT for retry"
						grow_warn "Boot continues on 100G image; fix extend tool / free space"
						# Do NOT remove GROW_FLAG — next Boot retries
					else
						grow_ok "STEP 2/3 done — Arch.img file is now ${new_gb}G on disk"
						grow_banner "STEP 3/3 — resize2fs (grow ext filesystem inside image)"
						grow_log "This can take several minutes. Heartbeat every 15s…"
						"$RESIZE2FS" -f "$IMG" >>"$LOG" 2>&1 &
						rpid=$!
						t=0
						while kill -0 "$rpid" 2>/dev/null; do
							t=$((t + 1))
							if [ $((t % 15)) -eq 0 ]; then
								grow_log "  … resize2fs still running (${t}s) — growing FS to ${target_gb}G, please wait"
							fi
							if [ "$t" -ge 300 ]; then
								grow_err "TIMEOUT resize2fs after ${t}s"
								kill "$rpid" 2>/dev/null || true
								$SLEEP 1
								kill -9 "$rpid" 2>/dev/null || true
								break
							fi
							$SLEEP 1
						done
						wait "$rpid" 2>/dev/null
						rrc=$?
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
							rm -f "$GROW_FLAG" 2>/dev/null || true
							grow_ok "grow stamp removed — safe to continue boot"
						else
							grow_err "GROW FAILED — resize2fs_rc=$rrc file=${final_gb}G blocks=${_blk:-?} — stamp KEPT for retry"
							grow_warn "Boot continues; check $LOG"
						fi
						sync 2>/dev/null || true
					fi
				else
					grow_err "ABORT grow: e2fsck_before_grow_rc=$ckrc (need 0 or 1) — stamp KEPT"
				fi
			fi
		fi
	fi
	grow_log "=== ps4-arch-grow end ==="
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
if grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null \
	|| [ -f /run/ps4-console-live ]; then
	[ -e /proc/sys/kernel/printk ] && printf '8' >/proc/sys/kernel/printk || true
	dmesg -n 8 2>/dev/null || true
else
	[ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
	dmesg -n 0 2>/dev/null || true
fi

{
	echo "=== ps4-e2fsck $(date) ==="
	echo "img=$IMG"
	echo "LD_LIBRARY_PATH=$LD_LIBRARY_PATH"
	umount /newroot 2>/dev/null || true

	if [ ! -x "$E2FSCK" ]; then
		echo "FATAL: $E2FSCK missing — skip"
		exit 0
	fi
	# Smoke-test linkage (missing libcom_err caused rc=127 and EXT4 errors forever)
	if ! "$E2FSCK" -V >/dev/null 2>&1; then
		echo "FATAL: e2fsck will not run (missing libs?) — dump:"
		"$E2FSCK" -V 2>&1 | head -20
		ls -la /lib/ld-musl* /lib/libcom_err* /lib/libblkid* /lib/libuuid* /lib/libext2fs* /lib/libe2p* 2>&1 | head -40
		# Do NOT touch DONE — next boot with fixed libs must retry
		exit 0
	fi
	echo "e2fsck_ok=$("$E2FSCK" -V 2>&1 | head -1)"

	# Full -y only when forced (corruption). Else timed preen. Always continue boot.
	if [ -f "$FORCE" ]; then
		echo "mode=force-timed (-y, max 300s)"
		"$E2FSCK" -y "$IMG" &
		ckpid=$!
		max=300
	elif [ ! -f "$DONE" ]; then
		echo "mode=preen-timed (-p, max 90s)"
		"$E2FSCK" -p "$IMG" &
		ckpid=$!
		max=90
	else
		echo "mode=skip (touch $FORCE to recheck)"
		exit 0
	fi

	t=0
	while kill -0 "$ckpid" 2>/dev/null; do
		t=$((t + 1))
		if [ "$t" -ge "$max" ]; then
			echo "TIMEOUT killing e2fsck after ${t}s — continuing boot"
			kill "$ckpid" 2>/dev/null || true
			$SLEEP 1
			kill -9 "$ckpid" 2>/dev/null || true
			break
		fi
		$SLEEP 1
	done
	wait "$ckpid" 2>/dev/null
	rc=$?
	echo "e2fsck_rc=$rc"
	rm -f "$FORCE"
	# Only mark done if e2fsck actually ran (not killed before start)
	if [ -n "$rc" ] && [ "$rc" != "127" ]; then
		touch "$DONE"
	fi
} >>"$LOG" 2>&1

exit 0

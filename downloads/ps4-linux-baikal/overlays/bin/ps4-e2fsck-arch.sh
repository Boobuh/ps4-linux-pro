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

[ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
dmesg -n 0 2>/dev/null || true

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

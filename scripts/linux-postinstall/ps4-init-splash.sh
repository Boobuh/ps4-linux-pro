#!/bin/sh
# Paint splash stably. Busybox sleep is INTEGER only — never sleep 0.xx.
# NEVER redirect to missing /sys|/proc nodes (ash: "can't create …").
umask 000

sysw() {
	[ -e "$1" ] || return 0
	printf '%s' "$2" >"$1" || true
}

ensure_fs() {
	mkdir -p /proc /sys /dev 2>/dev/null || true
	[ -d /proc/sys ] || mount -t proc proc /proc 2>/dev/null || true
	[ -d /sys/class ] || mount -t sysfs sysfs /sys 2>/dev/null || true
}

hush() {
	ensure_fs
	if [ -x /bin/ps4-hush-console.sh ]; then
		/bin/ps4-hush-console.sh || true
		return 0
	fi
	sysw /proc/sys/kernel/printk "0 4 1 7"
	dmesg -n 1 2>/dev/null || true
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			sysw "$v/bind" 0
		done
	fi
}

show_error() {
	touch /run/ps4-splash-stop 2>/dev/null || true
	[ -f /run/ps4-splash.pid ] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
	if [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			sysw "$v/bind" 1
		done
	fi
	sysw /proc/sys/kernel/printk "4 4 1 7"
	dmesg -n 4 2>/dev/null || true
	clear 2>/dev/null || true
	echo ""
	echo "**********************************************"
	echo "  PS4 Linux boot FAILED"
	echo "  $*"
	echo "  See /ps4hdd/system/boot/ps4-initramfs-console.log"
	echo "**********************************************"
	echo ""
	sleep 8
}

unblank() {
	sysw /sys/class/graphics/fb0/blank 0
}

# Solid PS3 blue (#0070D1 BGRX) — no frame files (before /ps4hdd is mounted)
fill_blue() {
	FB=/dev/fb0
	[ -e "$FB" ] || return 0
	unblank
	W=1920
	H=1080
	if [ -r /sys/class/graphics/fb0/virtual_size ]; then
		OLDIFS=$IFS
		IFS=,
		read -r W H </sys/class/graphics/fb0/virtual_size 2>/dev/null || true
		IFS=$OLDIFS
	fi
	[ -n "$W" ] || W=1920
	[ -n "$H" ] || H=1080
	CHUNK=/tmp/ps4-blue64.raw
	LINE=/tmp/ps4-blueline.raw
	: >"$CHUNK" 2>/dev/null || return 0
	# 64 blue pixels
	i=0
	while [ "$i" -lt 64 ]; do
		printf '\321\160\000\000' >>"$CHUNK"
		i=$((i + 1))
	done
	: >"$LINE"
	# Build one scanline (W may not be multiple of 64 — close enough)
	need_px=$W
	while [ "$need_px" -ge 64 ]; do
		cat "$CHUNK" >>"$LINE"
		need_px=$((need_px - 64))
	done
	while [ "$need_px" -gt 0 ]; do
		printf '\321\160\000\000' >>"$LINE"
		need_px=$((need_px - 1))
	done
	# Stream H scanlines to fb0 in one go
	{
		y=0
		while [ "$y" -lt "$H" ]; do
			cat "$LINE"
			y=$((y + 1))
		done
	} >"$FB" 2>/dev/null || true
	unblank
}

ensure_fs
# Modes that must not require reading geometry first
MODE=${1:-once}
if [ "$MODE" = fill ]; then
	hush
	fill_blue
	exit 0
fi

hush
unblank
# Do NOT clear — clear flashes black between paints

FB=/dev/fb0
[ -e "$FB" ] || exit 0

W=1920
H=1080
if [ -r /sys/class/graphics/fb0/virtual_size ]; then
	OLDIFS=$IFS
	IFS=,
	read -r W H </sys/class/graphics/fb0/virtual_size 2>/dev/null || true
	IFS=$OLDIFS
fi
[ -n "$W" ] || W=1920
[ -n "$H" ] || H=1080
BPP=32
[ -r /sys/class/graphics/fb0/bits_per_pixel ] && BPP=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null)
need=$((W * H * (BPP / 8)))
if [ -r /sys/class/graphics/fb0/stride ]; then
	STRIDE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
	[ -n "$STRIDE" ] && [ "$STRIDE" -gt 0 ] 2>/dev/null && need=$((STRIDE * H))
fi
# Prefer HDD frames; also allow tiny initramfs copy under /etc/ps4-splash
DIRS="/ps4hdd/system/boot /data/linux/boot /etc/ps4-splash /etc"

pick_frame() {
	idx=$1
	for d in $DIRS; do
		c="$d/ps4-arch-boot-splash-frame${idx}.fbraw"
		[ -r "$c" ] || continue
		sz=$(wc -c <"$c" 2>/dev/null | tr -d ' ')
		[ "$sz" = "$need" ] || continue
		echo "$c"
		return 0
	done
	if [ "$need" = "8294400" ] || [ "$W" = "1920" ]; then
		for d in $DIRS; do
			c="$d/ps4-arch-boot-splash-frame${idx}.fbraw"
			[ -r "$c" ] || continue
			sz=$(wc -c <"$c" 2>/dev/null | tr -d ' ')
			[ "$sz" = "8294400" ] || continue
			echo "$c"
			return 0
		done
	fi
	return 1
}

pick_static() {
	for d in $DIRS; do
		for c in \
			"$d/ps4-arch-boot-splash-frame00.fbraw" \
			"$d/ps4-arch-boot-splash-1080p.fbraw" \
			"$d/ps4-arch-boot-splash-1920x1080.fbraw"
		do
			[ -r "$c" ] || continue
			sz=$(wc -c <"$c" 2>/dev/null | tr -d ' ')
			[ "$sz" = "$need" ] || [ "$sz" = "8294400" ] || continue
			echo "$c"
			return 0
		done
	done
	return 1
}

splash_sleep() {
	if [ -x /bin/busybox ]; then
		/bin/busybox usleep 250000 2>/dev/null && return 0
	fi
	usleep 250000 2>/dev/null && return 0
	sleep 1
}

paint() {
	f=$1
	[ -n "$f" ] && [ -r "$f" ] || return 1
	unblank
	dd if="$f" of="$FB" bs="$need" count=1 conv=fsync 2>/dev/null || \
		dd if="$f" of="$FB" bs=1M count=8 conv=fsync 2>/dev/null || \
		cat "$f" >"$FB" 2>/dev/null || true
}

MODE=${1:-once}
STOP=/run/ps4-splash-stop
mkdir -p /run 2>/dev/null || true

if [ "$MODE" = fail ]; then
	shift
	show_error "$*"
	exit 1
fi

if [ "$MODE" = hush ]; then
	hush
	unblank
	exit 0
fi

if [ "$MODE" = stop ]; then
	touch "$STOP" 2>/dev/null || true
	[ -f /run/ps4-splash.pid ] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
	exit 0
fi

if [ "$MODE" = animate ]; then
	rm -f "$STOP"
	i=0
	f=$(pick_frame 00 2>/dev/null)
	[ -z "$f" ] && f=$(pick_static 2>/dev/null)
	if [ -n "$f" ]; then
		paint "$f"
	else
		fill_blue
	fi
	echo $$ >/run/ps4-splash.pid 2>/dev/null || true
	while [ ! -f "$STOP" ]; do
		splash_sleep
		[ -f "$STOP" ] && break
		i=$((i + 1))
		[ "$i" -ge 12 ] && i=0
		idx=$(printf '%02d' "$i")
		f=$(pick_frame "$idx" 2>/dev/null)
		[ -z "$f" ] && f=$(pick_frame 00 2>/dev/null)
		if [ -z "$f" ]; then
			# No frames yet — keep blue hold (don't go black)
			continue
		fi
		paint "$f"
	done
	rm -f /run/ps4-splash.pid 2>/dev/null || true
	exit 0
fi

# once
f=$(pick_frame 00 2>/dev/null)
[ -z "$f" ] && f=$(pick_static 2>/dev/null)
if [ -n "$f" ]; then
	paint "$f"
else
	fill_blue
fi
hush
unblank
exit 0

#!/bin/sh
# White centered status under splash spinner — Linux boot log line (NOT splash paint spam).
#   ps4-fbstatus.sh set "msg"
#   ps4-fbstatus.sh          — refresh from boot logs + blit
#   ps4-fbstatus.sh blit     — blit cached strip only (never rebuild)
#
# NEVER-AGAIN: concurrent rebuilds + mid-write blit caused "worked → distorted → gone".
# - mkdir lock serializes rebuild
# - unique TMP + atomic mv only when size is EXACT
# - blit refuses wrong-sized strips (keeps last good pixels until next good strip)
umask 000
STATUS=/run/ps4-boot-status
STRIP=/run/ps4-status-strip.raw
STRIP_KEY=/run/ps4-status-strip.key
LOCK=/run/ps4-fbstatus.lock
FONT=/etc/ps4-splash/font
BLUE_LINE=/etc/ps4-splash/status-blue-line.bin
FB=/dev/fb0
W=1920
H=1080
STRIDE=0
GW=16
GH=16

[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh
if command -v ps4_ensure_dir >/dev/null 2>&1; then
	ps4_ensure_dir /run /tmp /etc/ps4-splash "$FONT"
else
	for _d in /run /tmp /etc/ps4-splash "$FONT"; do
		[ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
		[ -d "$_d" ] && chmod 0777 "$_d" 2>/dev/null || true
	done
fi

if [ "${1:-}" = set ]; then
	shift
	MSG=$(printf '%s' "$*" | tr -cd '\11\12\15\40-\176' | tr '\n' ' ')
	if command -v ps4_write >/dev/null 2>&1; then
		ps4_write "$STATUS" "$MSG"
	else
		printf '%s\n' "$MSG" >"$STATUS"
	fi
	exit 0
fi

[ -e "$FB" ] || exit 0

if [ -r /sys/class/graphics/fb0/virtual_size ]; then
	OLDIFS=$IFS
	IFS=,
	read -r W H </sys/class/graphics/fb0/virtual_size 2>/dev/null || true
	IFS=$OLDIFS
fi
[ -n "$W" ] || W=1920
[ -n "$H" ] || H=1080
# Status assets are baked for 1920 — never invent a wider strip than blue-line
[ "$W" -gt 1920 ] 2>/dev/null && W=1920
[ "$W" -lt 320 ] 2>/dev/null && W=1920
[ "$H" -lt 200 ] 2>/dev/null && H=1080
if [ -r /sys/class/graphics/fb0/stride ]; then
	STRIDE=$(cat /sys/class/graphics/fb0/stride 2>/dev/null)
fi
case $STRIDE in ''|*[!0-9]*) STRIDE=$((W * 4)) ;; esac
[ "$STRIDE" -gt 0 ] || STRIDE=$((W * 4))

BLIT_ONLY=0
[ "${1:-}" = blit ] && BLIT_ONLY=1
# While animator runs, only rebuild /run strip — animator blits under FB lock.
# Avoids FB lock contention that hitch-stalls the spinner.
NO_BLIT=0
[ "${PS4_STATUS_NO_BLIT:-0}" = "1" ] && NO_BLIT=1
if [ "$NO_BLIT" != 1 ] && [ "$BLIT_ONLY" != 1 ]; then
	if command -v ps4_splash_animator_alive >/dev/null 2>&1 && ps4_splash_animator_alive; then
		NO_BLIT=1
	elif [ -f /run/ps4-splash.pid ]; then
		_ap=$(cat /run/ps4-splash.pid 2>/dev/null)
		[ -n "$_ap" ] && kill -0 "$_ap" 2>/dev/null && NO_BLIT=1
	fi
fi

_lock_acquire() {
	if command -v ps4_lock_acquire >/dev/null 2>&1; then
		ps4_lock_acquire fbstatus 50
		return $?
	fi
	_n=0
	while ! mkdir "$LOCK" 2>/dev/null; do
		_n=$((_n + 1))
		[ "$_n" -gt 50 ] && return 1
		[ -x /bin/busybox ] && /bin/busybox usleep 20000 2>/dev/null || true
	done
	return 0
}

_lock_release() {
	if command -v ps4_lock_release >/dev/null 2>&1; then
		ps4_lock_release fbstatus
		return 0
	fi
	rmdir "$LOCK" 2>/dev/null || true
}

_tail_line() {
	[ -s "$1" ] || return 1
	tail -n 60 "$1" 2>/dev/null | tr -d '\r' | tr -cd '\11\12\15\40-\176\n' \
		| grep -v '^[[:space:]]*$' \
		| grep -v '^[=#*-][=#*-]*$' \
		| tail -n 1
}

_is_splash_noise() {
	case "$1" in
	paint\ ok:*|paint\ skip*|paint\ file*|fill_blue:*|animate:*|ANIM_*|nframes=*|period_us=*)
		return 0 ;;
	---\ Mac*|---\ mac*|cleared\ after*|===*)
		return 0 ;;
	esac
	printf '%s' "$1" | grep -qE '^(paint |fill_blue|animate:|slog |--- Mac)' && return 0
	printf '%s' "$1" | grep -qE 'ps4-arch-boot-splash-frame|fbraw|period_us|nframes=' && return 0
	return 1
}

_pick_from_logs() {
	_best=
	_best_m=0
	for _f in "$@"; do
		[ -s "$_f" ] || continue
		_line=$(_tail_line "$_f") || continue
		[ -n "$_line" ] || continue
		_is_splash_noise "$_line" && continue
		_m=$(stat -c %Y "$_f" 2>/dev/null || stat -f %m "$_f" 2>/dev/null || date -r "$_f" +%s 2>/dev/null || echo 0)
		case $_m in ''|*[!0-9]*) _m=0 ;; esac
		if [ -z "$_best" ] || [ "$_m" -ge "$_best_m" ]; then
			_best=$_line
			_best_m=$_m
		fi
	done
	[ -n "$_best" ] || return 1
	printf '%s' "$_best" | tr -s '[:space:]' ' ' | sed 's/^ //;s/ $//'
}

_pick_latest_msg() {
	# One-shot message from Exit→reboot/poweroff (ps4-shutdown-with-splash.sh).
	for _pf in /ps4hdd/system/boot/ps4-boot-status-pending.txt \
		/data/linux/boot/ps4-boot-status-pending.txt; do
		[ -s "$_pf" ] || continue
		_s=$(tr -d '\r\n' <"$_pf" 2>/dev/null | tr -s '[:space:]' ' ')
		rm -f "$_pf" 2>/dev/null || true
		case "$_s" in
		''|booting|booting...|booting…) continue ;;
		*)
			printf '%s' "$_s"
			return 0
			;;
		esac
	done
	# Prefer live STATUS from ps4_blog/ps4_status (drives HDMI immediately).
	if [ -s "$STATUS" ]; then
		# HDMI strip shows the short phase only — "(detail)" stays in the SoT log.
		_s=$(tr -d '\r\n' <"$STATUS" 2>/dev/null | sed 's/ *([^)]*)//g')
		case "$_s" in
		''|booting|booting...|booting…) ;;
		---\ Mac*|---\ mac*) ;;
		*)
			printf '%s' "$_s"
			return 0
			;;
		esac
	fi
	# Animation product: NEVER pull console log tails onto the status strip
	# (that looked like "logs during boot animation"). Phases only.
	_anim=1
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && _anim=0
	[ -f /run/ps4-console-live ] && _anim=0
	if [ "$_anim" = 1 ]; then
		printf '%s' "waiting for disk..."
		return 0
	fi
	# Logs product only — status strip from ONE SoT (aliases are symlinks)
	if _pick_from_logs /ps4hdd/system/boot/ps4-boot.log; then
		return 0
	fi
	printf '%s' "waiting for disk..."
}

_blit_strip() {
	[ -s "$STRIP" ] || return 1
	_need=$((W * GH * 4))
	_sz=$(wc -c <"$STRIP" 2>/dev/null | tr -d ' ')
	# Exact size only — half-size strips looked like "distorted then gone"
	[ "$_sz" = "$_need" ] || return 1

	SPIN_BOT=$((H * 847 / 1080))
	BAND=$((H - SPIN_BOT))
	Y=$((SPIN_BOT + (BAND - GH) / 2))
	[ "$Y" -gt $((H - GH - 4)) ] && Y=$((H - GH - 4))
	[ "$Y" -lt "$SPIN_BOT" ] && Y=$SPIN_BOT
	[ "$Y" -lt 0 ] && Y=0

	# If caller already holds FB lock (animate paint_file), skip re-lock
	_took_fb=0
	if [ "${PS4_FB_LOCK_HELD:-0}" != "1" ] && command -v ps4_fb_lock >/dev/null 2>&1; then
		ps4_fb_lock || true
		_took_fb=1
	fi
	if [ "$STRIDE" -eq $((W * 4)) ]; then
		dd if="$STRIP" of="$FB" bs="$STRIDE" seek="$Y" count="$GH" conv=notrunc 2>/dev/null || {
			[ "$_took_fb" = 1 ] && command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
			return 1
		}
	else
		row=0
		while [ "$row" -lt "$GH" ]; do
			OFF=$(( (Y + row) * STRIDE ))
			dd if="$STRIP" of="$FB" bs=1 skip=$((row * W * 4)) seek="$OFF" count=$((W * 4)) conv=notrunc 2>/dev/null || true
			row=$((row + 1))
		done
	fi
	[ "$_took_fb" = 1 ] && command -v ps4_fb_unlock >/dev/null 2>&1 && ps4_fb_unlock || true
	return 0
}

if [ "$BLIT_ONLY" = 1 ]; then
	_blit_strip || true
	exit 0
fi
# set-only / rebuild-only path still falls through; final blit respects NO_BLIT

# --- rebuild path (locked) ---
if ! _lock_acquire; then
	# Another rebuild in progress — blit last good strip unless animator owns FB
	[ "$NO_BLIT" = 1 ] || _blit_strip || true
	exit 0
fi

MSG=$(_pick_latest_msg)
case "$MSG" in
booting|booting...|booting…) ;;
*)
	printf '%s\n' "$MSG" >"$STATUS" 2>/dev/null || true
	;;
esac

BASE_KEY=$MSG
ELAPSED=
EL_BUCKET=0
if [ -f /run/ps4-splash-t0 ]; then
	T0=$(cat /run/ps4-splash-t0 2>/dev/null)
	case $T0 in ''|*[!0-9]*) T0=0 ;; esac
	if command -v awk >/dev/null 2>&1; then
		_el=$(awk -v t0="$T0" '{u=$1+0; e=u-t0; if (e<0) e=0; printf "%.1f", e}' /proc/uptime 2>/dev/null)
		case $_el in
		''|*[!0-9.]*)
			_el=
			;;
		esac
		if [ -n "$_el" ]; then
			ELAPSED=${_el%.*}
			case $ELAPSED in
			''|*[!0-9]*) ELAPSED=0 ;;
			esac
			EL_BUCKET=$ELAPSED
			MSG="$MSG  (${_el}s)"
		fi
	fi
	if [ -z "$ELAPSED" ] && [ "$EL_BUCKET" -eq 0 ] 2>/dev/null; then
		NOW=$(cut -d. -f1 /proc/uptime 2>/dev/null)
		case $NOW in ''|*[!0-9]*) NOW=0 ;; esac
		ELAPSED=$((NOW - T0))
		[ "$ELAPSED" -lt 0 ] && ELAPSED=0
		EL_BUCKET=$ELAPSED
		MSG="$MSG  (${ELAPSED}s)"
	fi
fi
# Rebuild when phase text OR boot second changes (was /30 — counter looked frozen 10s+).

MAXC=$((W / GW - 2))
[ "$MAXC" -gt 56 ] && MAXC=56
[ "$MAXC" -lt 8 ] && MAXC=8
MSG=$(printf '%s' "$MSG" | cut -c1-"$MAXC")

KEY="$BASE_KEY|$EL_BUCKET|$W|$H|$STRIDE"
OLD=$(cat "$STRIP_KEY" 2>/dev/null)
_need=$((W * GH * 4))

if [ "$KEY" != "$OLD" ] || [ ! -s "$STRIP" ] || [ "$(wc -c <"$STRIP" 2>/dev/null | tr -d ' ')" != "$_need" ]; then
	MLEN=$(printf '%s' "$MSG" | wc -c | tr -d ' ')
	[ "$MLEN" -lt 1 ] && MLEN=1
	PAD_L=$(( (W - MLEN * GW) / 2 ))
	[ "$PAD_L" -lt 0 ] && PAD_L=0
	PAD_R=$((W - PAD_L - MLEN * GW))
	[ "$PAD_R" -lt 0 ] && PAD_R=0

	CODES=""
	POS=0
	while [ "$POS" -lt "$MLEN" ]; do
		CH=$(printf '%s' "$MSG" | dd bs=1 skip="$POS" count=1 2>/dev/null)
		CODE=$(printf '%s' "$CH" | od -An -tu1 | tr -d ' \n')
		case $CODE in ''|*[!0-9]*) CODE=63 ;; esac
		[ "$CODE" -lt 32 ] && CODE=63
		[ "$CODE" -gt 127 ] && CODE=63
		CODES="$CODES $CODE"
		POS=$((POS + 1))
	done

	TMP=/run/ps4-status-strip.tmp.$$
	: >"$TMP"
	row=0
	_ok=1
	while [ "$row" -lt "$GH" ]; do
		if [ "$PAD_L" -gt 0 ] && [ -r "$BLUE_LINE" ]; then
			dd if="$BLUE_LINE" bs=1 count=$((PAD_L * 4)) 2>/dev/null >>"$TMP" || _ok=0
		fi
		for CODE in $CODES; do
			GF=$(printf '%s/g_%03d.bin' "$FONT" "$CODE")
			[ -r "$GF" ] || GF="$FONT/g_063.bin"
			if [ -r "$GF" ]; then
				dd if="$GF" bs=64 skip="$row" count=1 2>/dev/null >>"$TMP" || _ok=0
			else
				# missing glyph — blue pad for that cell
				dd if="$BLUE_LINE" bs=1 count=$((GW * 4)) 2>/dev/null >>"$TMP" || _ok=0
			fi
		done
		if [ "$PAD_R" -gt 0 ] && [ -r "$BLUE_LINE" ]; then
			dd if="$BLUE_LINE" bs=1 skip=$(( (PAD_L + MLEN * GW) * 4 )) count=$((PAD_R * 4)) 2>/dev/null >>"$TMP" || _ok=0
		fi
		row=$((row + 1))
	done
	_tsz=$(wc -c <"$TMP" 2>/dev/null | tr -d ' ')
	# EXACT size only — never install a partial strip (distortion source)
	if [ "$_ok" = 1 ] && [ "$_tsz" = "$_need" ]; then
		mv -f "$TMP" "$STRIP" 2>/dev/null || {
			# last resort copy without truncating live strip first
			cat "$TMP" >"$STRIP.new" 2>/dev/null && mv -f "$STRIP.new" "$STRIP" 2>/dev/null || true
			rm -f "$TMP" 2>/dev/null || true
		}
		printf '%s\n' "$KEY" >"$STRIP_KEY"
	else
		rm -f "$TMP" 2>/dev/null || true
	fi
fi

if [ "$NO_BLIT" = 1 ]; then
	: # strip updated in /run; animator owns HDMI blit
else
	_blit_strip || true
fi
_lock_release
exit 0

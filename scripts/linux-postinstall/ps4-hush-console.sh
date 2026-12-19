#!/bin/sh
# PS4 HDMI console control — MUST be mode-aware.
# NEVER-AGAIN 2026-12-16: unconditional vtcon unbind after switch_root →
# "Console: switching to colour dummy device" and Boot logs freeze on last line.
# NEVER-AGAIN 2026-12-17: argv `printk`/`quiet` were aliased to MODE=logs →
# mid-boot rebind of vtcon during Boot animation → kernel logs on HDMI + wrap.
# NEVER-AGAIN 2026-12-17: logs left at stty 80x25 → mid-word wrap mix; early
#   lines scrolled away before "ps4-linux:" — geom + dmesg replay in logs mode.
umask 000

for _p in /bin/ps4-boot-paths.sh /usr/local/lib/ps4-boot-paths.sh /ps4hdd/system/boot/ps4-boot-paths.sh; do
	[ -f "$_p" ] && . "$_p" 2>/dev/null && break
done
unset _p

MODE=anim
# /run first — works after eumount /proc and after switch_root (mirrored into /newroot/run)
[ -f /run/ps4-console-live ] && MODE=logs
[ -f /run/ps4-boot-display ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /run/ps4-boot-display 2>/dev/null && MODE=logs
grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && MODE=logs
[ -f /ps4hdd/system/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
[ -f /data/linux/boot/ps4-boot-display.txt ] && \
	grep -qiE '^(logs|log|verbose|console|text)$' /data/linux/boot/ps4-boot-display.txt 2>/dev/null && MODE=logs
# ps4-no-boot-anim = "fb splash stopped" (desktop handoff), NOT Boot logs product.
[ -f /run/ps4-anim-product-active ] && MODE=anim
# Anim product wins over stale console-live / logger-only (heal, old handoff).
if command -v ps4_boot_is_anim >/dev/null 2>&1 && ps4_boot_is_anim; then
	MODE=anim
fi

# Explicit argv wins when provided.
#   printk|quiet = printk-only hush (NO vtcon unbind — safe before first paint)
#   anim|unbind  = full anim hush (unbind vtcon so splash owns HDMI)
#   logs|…       = console product
#   (empty)      = keep MODE from cmdline/files above — NEVER force anim over logs
# NEVER map printk→logs (that rebound vtcon mid-animation).
case "${1:-}" in
logs|log|verbose|console|text) MODE=logs ;;
printk|quiet) MODE=printk ;;
anim|unbind) MODE=anim ;;
"") ;; # auto: cmdline/file detection already set MODE
esac

# Cmdline wins for product mode (not for printk-only early call)
if [ "$MODE" != "printk" ]; then
	grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null && [ "${1:-}" != "logs" ] && MODE=anim
	grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && MODE=logs
fi

sysw() {
	[ "$#" -ge 2 ] || return 0
	[ -e "$1" ] || return 0
	# Skip redundant writes to vtcon*/bind or fb*/blank (avoids fbcon rebind black flash)
	case "$1" in
	*/bind|*/blank)
		[ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0
		;;
	esac
	printf '%s' "$2" >"$1" || true
}

# Always unblank
sysw /sys/class/graphics/fb0/blank 0

# Early boot: quiet printk only — vtcon unbind before paint blacks Baikal HDMI
if [ "$MODE" = "printk" ]; then
	sysw /proc/sys/kernel/printk "0 0 0 0"
	dmesg -n 0 2>/dev/null || true
	sysw /sys/class/graphics/fb0/blank 0
	exit 0
fi

if [ "$MODE" = "logs" ]; then
	# Quiet RAW printk. Kick Welcome+replay in BACKGROUND —
	# NEVER-AGAIN: sync start-logs here stalls UFS unlock up to 45s.
	# Bg paints from first fbcon frame; apply-logs joins/waits if still running.
	sysw /proc/sys/kernel/printk "1 4 1 7"
	dmesg -n 1 2>/dev/null || true
	# Mute systemd audit → kmsg (type=1130/1131/1138) before units spam HDMI
	command -v auditctl >/dev/null 2>&1 && auditctl -e 0 >/dev/null 2>&1 || true
	# NEVER-AGAIN 2026-12-18: after "Arch root — unified logger continues", full
	# hush rebound vtcon → black flash then text. Skip bind storm when logger
	# already owns HDMI (continue-logs / printk-quiet already ran).
	_skip_vtcon=0
	if [ -f /run/ps4-arch-blog-hello ] || [ -f /run/ps4-cliff-caught ] \
		|| [ -f /run/ps4-printk-quieted ]; then
		_skip_vtcon=1
	fi
	if [ "$_skip_vtcon" != "1" ] && [ -d /sys/class/vtconsole ]; then
		for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
			[ -e "$v/bind" ] || continue
			if [ -r "$v/name" ]; then
				case "$(cat "$v/name" 2>/dev/null)" in
				*dummy*) sysw "$v/bind" 0; continue ;;
				esac
			fi
			sysw "$v/bind" 1
		done
		sysw /sys/class/graphics/fbcon/cursor_blink 1
		sysw /sys/module/vt/parameters/default_utf8 1
	fi
	sysw /sys/class/graphics/fb0/blank 0
	touch /run/ps4-console-live 2>/dev/null || true
	_blog=
	for _c in /bin/ps4-boot-log.sh /usr/local/sbin/ps4-boot-log.sh /ps4hdd/system/boot/ps4-boot-log.sh; do
		[ -x "$_c" ] && _blog=$_c && break
	done
	if [ -n "$_blog" ]; then
		"$_blog" geom >/dev/null 2>&1 || true
		# NEVER-AGAIN: after switch_root flags exist — continue only (no clear/Welcome/replay)
		if [ -f /run/ps4-dmesg-replayed ] || [ -f /run/ps4-logger-only ]; then
			"$_blog" continue-logs || true
		else
			# Initramfs first paint: await fbcon + Welcome + dmesg while unlock continues
			"$_blog" start-logs-bg || true
		fi
	else
		_cols=240
		_rows=67
		if [ -r /sys/class/graphics/fb0/virtual_size ]; then
			_w=$(cut -d, -f1 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
			_h=$(cut -d, -f2 /sys/class/graphics/fb0/virtual_size 2>/dev/null)
			[ -n "$_w" ] && [ "$_w" -gt 0 ] 2>/dev/null && _cols=$(expr "$_w" / 8 2>/dev/null || echo 240)
			[ -n "$_h" ] && [ "$_h" -gt 0 ] 2>/dev/null && _rows=$(expr "$_h" / 16 2>/dev/null || echo 67)
		fi
		[ "$_cols" -ge 160 ] 2>/dev/null || _cols=240
		for _t in /dev/tty0 /dev/tty1 /dev/console; do
			[ -c "$_t" ] || continue
			stty cols "$_cols" rows "$_rows" <"$_t" 2>/dev/null || true
		done
	fi
	sysw /proc/sys/kernel/printk "1 4 1 7"
	dmesg -n 1 2>/dev/null || true
	# Continuity line is inside continue-logs (idempotent via /run/ps4-arch-blog-hello)
	exit 0
fi

# Animation mode: kill console noise so splash owns HDMI
sysw /proc/sys/kernel/printk "0 0 0 0"
dmesg -n 0 2>/dev/null || true
if [ -d /sys/class/vtconsole ]; then
	for v in /sys/class/vtconsole/vtcon[0-9] /sys/class/vtconsole/vtcon[0-9][0-9]; do
		[ -e "$v/bind" ] || continue
		sysw "$v/bind" 0
	done
fi
sysw /sys/class/graphics/fbcon/cursor_blink 0
sysw /sys/class/graphics/fb0/blank 0
exit 0

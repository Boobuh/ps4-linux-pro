#!/bin/sh
# Unified PS4 boot handler — SoT logger + error classify + self-heal.
# Busybox ash. Source from init / e2fsck / watchdog / Arch failsafe / install-HDD.
#
#   . /bin/ps4-boot-handler.sh
#   ps4_boot_ok init "root image ok"
#   ps4_boot_warn grow "e2fsck rc=8 — grow deferred"
#   ps4_boot_catch mount_root "cannot mount root image" "$PS4_ROOT_IMG"
#
# LOGGER-ONLY: durable lines go through ps4_boot_log / ps4-boot-log.sh.
# STOP / halt is not a boot outcome. Catch → classify type+severity → heal or skip
# → continue. If already booting, leave it alone.

PS4_BOOT_HEAL_MAX=${PS4_BOOT_HEAL_MAX:-12}

ps4_boot_handler_source_deps() {
	if ! command -v ps4_boot_log >/dev/null 2>&1; then
		# shellcheck disable=SC1091
		[ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh 2>/dev/null || true
		[ -f /usr/local/lib/ps4-boot-paths.sh ] && . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
		[ -f /ps4hdd/system/boot/ps4-boot-paths.sh ] && . /ps4hdd/system/boot/ps4-boot-paths.sh 2>/dev/null || true
	fi
	command -v ps4_boot_log_ensure >/dev/null 2>&1 && ps4_boot_log_ensure 2>/dev/null || true
	command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
	if ! command -v ps4_slot_image_magic_state >/dev/null 2>&1; then
		# shellcheck disable=SC1091
		[ -f /bin/ps4-linux-slot.sh ] && . /bin/ps4-linux-slot.sh 2>/dev/null || true
	fi
}

ps4_boot_handler_log() {
	_lvl=$1
	_stage=$2
	shift 2
	ps4_boot_handler_source_deps
	# HDMI + SoT via the unified emitter (never a second log body).
	for _b in /bin/ps4-boot-log.sh /usr/local/sbin/ps4-boot-log.sh /ps4hdd/system/boot/ps4-boot-log.sh; do
		[ -x "$_b" ] || continue
		PS4_BLOG_STAGE=$_stage PS4_BLOG_FORCE=1 "$_b" "$_lvl" "$*" >/dev/null 2>&1 || true
		return 0
	done
	if command -v ps4_boot_log >/dev/null 2>&1; then
		ps4_boot_log "$_stage" "$*"
		return 0
	fi
}

ps4_boot_handler_health() {
	_st=$1
	ps4_boot_handler_source_deps
	if command -v ps4_health_set >/dev/null 2>&1; then
		ps4_health_set "$_st"
		return 0
	fi
	if command -v health_set >/dev/null 2>&1; then
		health_set "$_st"
		return 0
	fi
	for _d in /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
		[ -d "$_d" ] || continue
		printf '%s\n' "$_st" >"$_d/ps4-boot-health" 2>/dev/null || true
		chmod 0666 "$_d/ps4-boot-health" 2>/dev/null || true
	done
}

ps4_boot_handler_reason() {
	_code=$1
	shift
	_msg=$*
	_line="code=${_code} type=${PS4_BOOT_ERR_TYPE:-unknown} sev=${PS4_BOOT_ERR_SEV:-heal} action=${PS4_BOOT_ERR_ACTION:-heal} msg=${_msg}"
	for _d in /run /ps4hdd/system/boot /ps4hdd/data/linux/boot /data/linux/boot /user/system/boot; do
		[ "$_d" = /run ] || [ -d "$_d" ] || continue
		printf '%s\n' "$_line" >"$_d/ps4-boot-fail-reason.txt" 2>/dev/null || true
		chmod 0666 "$_d/ps4-boot-fail-reason.txt" 2>/dev/null || true
	done
	printf '%s\n' "$_code" >/run/ps4-boot-fail-code 2>/dev/null || true
}

ps4_boot_ok() {
	_stage=${1:-boot}
	shift
	ps4_boot_handler_log info "$_stage" "OK: $*"
}

ps4_boot_warn() {
	_stage=${1:-boot}
	shift
	ps4_boot_handler_log warn "$_stage" "WARN: $*"
}

# Classify: type, severity (skip|warn|heal|recover), action.
ps4_boot_classify() {
	_code=${1:-boot_error}
	PS4_BOOT_ERR_TYPE=$_code
	case "$_code" in
	skip|nonfatal|e2fsck_clean|grow_deferred)
		PS4_BOOT_ERR_SEV=skip
		PS4_BOOT_ERR_ACTION=skip
		;;
	watchdog_timeout|failsafe)
		PS4_BOOT_ERR_SEV=recover
		PS4_BOOT_ERR_ACTION=lkg
		;;
	unfinished_root|missing|missing_archive|empty_root|empty_extract)
		PS4_BOOT_ERR_SEV=recover
		PS4_BOOT_ERR_ACTION=install
		;;
	unreadable_root)
		PS4_BOOT_ERR_SEV=recover
		PS4_BOOT_ERR_ACTION=retry_read
		;;
	mount_root)
		PS4_BOOT_ERR_SEV=recover
		PS4_BOOT_ERR_ACTION=e2fsck
		;;
	refuse_mkfs)
		PS4_BOOT_ERR_SEV=heal
		PS4_BOOT_ERR_ACTION=e2fsck
		;;
	extract_failed|install)
		PS4_BOOT_ERR_SEV=recover
		PS4_BOOT_ERR_ACTION=install
		;;
	missing_helper)
		PS4_BOOT_ERR_SEV=heal
		PS4_BOOT_ERR_ACTION=restore_helpers
		;;
	*)
		PS4_BOOT_ERR_SEV=heal
		PS4_BOOT_ERR_ACTION=heal
		;;
	esac
	export PS4_BOOT_ERR_TYPE PS4_BOOT_ERR_SEV PS4_BOOT_ERR_ACTION
}

# Record + classify. Does not halt. Health stays BOOTING while we heal.
ps4_boot_fail() {
	_code=${1:-boot_error}
	shift
	_msg=${*:-boot error}
	ps4_boot_classify "$_code"
	# Do not clobber FAILED from watchdog/failsafe. Heal path keeps BOOTING.
	ps4_boot_handler_reason "$_code" "$_msg"
	ps4_boot_handler_log err fail "CATCH[${_code}] type=${PS4_BOOT_ERR_TYPE} sev=${PS4_BOOT_ERR_SEV} action=${PS4_BOOT_ERR_ACTION}: ${_msg}"
	if [ -x /bin/ps4-init-splash.sh ]; then
		/bin/ps4-init-splash.sh warn "recovering: $_msg" 2>/dev/null || true
	elif [ -x /ps4hdd/system/boot/ps4-init-splash.sh ]; then
		/ps4hdd/system/boot/ps4-init-splash.sh warn "recovering: $_msg" 2>/dev/null || true
	fi
}

# Classify root image: missing | unreadable | ext | none
ps4_boot_root_state() {
	_img=${1:-/ps4hdd/home/Arch.img}
	ps4_boot_handler_source_deps
	if command -v ps4_slot_image_magic_state >/dev/null 2>&1; then
		ps4_slot_image_magic_state "$_img"
		return 0
	fi
	[ -f "$_img" ] || { echo missing; return 0; }
	echo unreadable
}

ps4_boot_archive_ready() {
	_arch=$1
	[ -n "$_arch" ] && [ -f "$_arch" ] || return 1
	_b=$(stat -c %s "$_arch" 2>/dev/null || true)
	if [ -z "$_b" ] && [ -x /bin/busybox ]; then
		_b=$(/bin/busybox stat -c %s "$_arch" 2>/dev/null || true)
	fi
	[ "${_b:-0}" -gt 8388608 ]
}

ps4_boot_find_archive() {
	_arch=${PS4_TARGET_ARCHIVE:-}
	if ps4_boot_archive_ready "$_arch"; then
		echo "$_arch"
		return 0
	fi
	if command -v ps4_slot_resolve_archive >/dev/null 2>&1; then
		_arch=$(ps4_slot_resolve_archive "${PS4_DISTRO:-psxitarch}" 2>/dev/null || true)
		if ps4_boot_archive_ready "$_arch"; then
			echo "$_arch"
			return 0
		fi
	fi
	for _arch in \
		/ps4hdd/system/boot/arch.tar.xz \
		/ps4hdd/home/arch.tar.xz \
		/data/linux/boot/arch.tar.xz \
		/user/system/boot/arch.tar.xz \
		/ps4hdd/system/boot/ubuntu.tar.xz \
		/data/linux/boot/ubuntu.tar.xz
	do
		if ps4_boot_archive_ready "$_arch"; then
			echo "$_arch"
			return 0
		fi
	done
	return 1
}

ps4_boot_root_mounted() {
	[ -d /newroot/etc ] || [ -d /newroot/sbin ] || [ -d /newroot/usr ]
}

ps4_boot_try_mount() {
	_img=${1:-${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}}
	[ -d /newroot ] || return 1
	if ps4_boot_root_mounted; then
		return 0
	fi
	mount -o rw,loop,errors=continue "$_img" /newroot 2>/dev/null && return 0
	mount -o rw,loop "$_img" /newroot 2>/dev/null && return 0
	return 1
}

# Restore boot helpers from initramfs /bin onto HDD (file restoration).
ps4_boot_restore_helpers() {
	for _bf in ps4-boot-paths.sh ps4-boot-handler.sh ps4-boot-log.sh ps4-boot-display.sh \
		ps4-init-splash.sh ps4-e2fsck-arch.sh ps4-linux-slot.sh install-HDD.sh \
		ps4-boot-watchdog.sh ps4-hush-console.sh
	do
		[ -f "/bin/$_bf" ] || continue
		for _d in /ps4hdd/system/boot /data/linux/boot; do
			[ -d "$_d" ] || continue
			cp -f "/bin/$_bf" "$_d/$_bf" 2>/dev/null || true
			chmod 755 "$_d/$_bf" 2>/dev/null || true
		done
	done
	unset _bf _d
	ps4_boot_handler_log info heal "restored boot helpers from initramfs /bin"
}

ps4_boot_run_e2fsck() {
	_img=${1:-${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}}
	: >/ps4hdd/system/boot/ps4-arch-e2fsck-force 2>/dev/null || true
	[ -d /data/linux/boot ] && : >/data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
	if [ -x /bin/ps4-e2fsck-arch.sh ]; then
		ps4_boot_handler_log info heal "HDD check e2fsck $_img"
		/bin/ps4-e2fsck-arch.sh >/dev/null 2>&1 || true
		return 0
	fi
	if [ -x /ps4hdd/system/boot/ps4-e2fsck-arch.sh ]; then
		/ps4hdd/system/boot/ps4-e2fsck-arch.sh >/dev/null 2>&1 || true
		return 0
	fi
	return 1
}

# Extract into an already-mounted empty ext root. Never mkfs here.
ps4_boot_repair_extract() {
	_arch=$(ps4_boot_find_archive) || return 1
	ps4_boot_root_mounted || return 1
	ps4_boot_handler_log warn heal "empty/corrupt root — extract ${_arch##*/} without mkfs"
	( cd /newroot && tar -xJf "$_arch" ) || return 1
	ps4_boot_root_mounted
}

ps4_boot_run_installer() {
	_why=${1:-resume installer}
	# Confirmed zeros/missing only — never mkfs a readable ext root.
	_st=$(ps4_boot_root_state "${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}")
	case "$_st" in
	none|missing) ;;
	ext)
		ps4_boot_handler_log warn heal "refuse installer mkfs — root still has ext superblock"
		return 1
		;;
	*)
		ps4_boot_handler_log warn heal "refuse installer — superblock not confirmed unfinished (state=${_st})"
		return 1
		;;
	esac
	ps4_boot_find_archive >/dev/null 2>&1 || {
		ps4_boot_handler_log warn heal "archive not ready — keep looking"
		return 1
	}
	if command -v ps4_start_installer >/dev/null 2>&1; then
		ps4_start_installer "$_why"
	fi
	[ -x /bin/install-HDD.sh ] || return 1
	touch /run/ps4-install-active 2>/dev/null || true
	exec sh /bin/install-HDD.sh
}

ps4_boot_try_sibling() {
	_cur=${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}
	_sib=/ps4hdd/home/Ubuntu.img
	[ "$_cur" = "$_sib" ] && _sib=/ps4hdd/home/Arch.img
	_sst=$(ps4_boot_root_state "$_sib")
	[ "$_sst" = "ext" ] || return 1
	ps4_boot_handler_log warn heal "try sibling slot ${_sib##*/}"
	PS4_ROOT_IMG=$_sib
	export PS4_ROOT_IMG
	ps4_boot_try_mount "$_sib"
}

# One heal pass for the classified action. 0 = boot can continue.
ps4_boot_heal() {
	_code=${1:-boot_error}
	_img=${2:-${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}}
	PS4_ROOT_IMG=$_img
	ps4_boot_classify "$_code"
	ps4_boot_restore_helpers
	case "$PS4_BOOT_ERR_ACTION" in
	skip)
		ps4_boot_handler_log info heal "skip ${_code} — boot continues"
		return 0
		;;
	esac
	# Already mounted and populated → booting, all ok.
	if ps4_boot_root_mounted && [ "$_code" != "empty_root" ] && [ "$_code" != "empty_extract" ]; then
		ps4_boot_handler_log info heal "root already mounted — boot continues"
		return 0
	fi
	_st=$(ps4_boot_root_state "$_img")
	case "$_st" in
	none|missing)
		ps4_boot_run_installer "root unfinished (state=${_st}) — resume installer"
		;;
	unreadable)
		_n=0
		while [ "$_n" -lt 5 ]; do
			_n=$((_n + 1))
			sleep 1 2>/dev/null || true
			_st=$(ps4_boot_root_state "$_img")
			[ "$_st" = "unreadable" ] || break
		done
		if [ "$_st" = "ext" ]; then
			ps4_boot_run_e2fsck "$_img"
			ps4_boot_try_mount "$_img" && return 0
		elif [ "$_st" = "none" ] || [ "$_st" = "missing" ]; then
			ps4_boot_run_installer "root became unfinished after retry — resume installer"
		fi
		;;
	ext)
		ps4_boot_run_e2fsck "$_img"
		if ps4_boot_try_mount "$_img"; then
			if ps4_boot_root_mounted; then
				return 0
			fi
			ps4_boot_repair_extract && return 0
		fi
		;;
	esac
	if [ "$_code" = "empty_root" ] || [ "$_code" = "empty_extract" ]; then
		ps4_boot_repair_extract && return 0
	fi
	ps4_boot_try_sibling && return 0
	ps4_boot_try_mount "$_img" && ps4_boot_root_mounted && return 0
	return 1
}

# Catch immediately, classify, heal or skip. Never STOP. Returns 0 when boot can continue.
ps4_boot_catch() {
	_code=${1:-boot_error}
	shift
	_msg=$1
	shift || true
	_img=${1:-${PS4_ROOT_IMG:-/ps4hdd/home/Arch.img}}
	[ -n "$_msg" ] || _msg=$_code
	ps4_boot_fail "$_code" "$_msg"
	if [ "${PS4_BOOT_ERR_SEV:-heal}" = "skip" ]; then
		ps4_boot_heal "$_code" "$_img"
		return 0
	fi
	_tries=0
	while [ "$_tries" -lt "$PS4_BOOT_HEAL_MAX" ]; do
		_tries=$((_tries + 1))
		ps4_boot_handler_log warn heal "heal pass ${_tries}/${PS4_BOOT_HEAL_MAX} for ${_code}"
		if ps4_boot_heal "$_code" "$_img"; then
			ps4_boot_ok heal "healed ${_code} — boot continues"
			ps4_boot_handler_health BOOTING
			return 0
		fi
		sleep 2 2>/dev/null || true
	done
	# Still not bootable: keep healing. Watchdog is the stall guard — never STOPPED.
	ps4_boot_handler_log warn heal "heal passes exhausted for ${_code} — keep recovering (no STOP)"
	while true; do
		if ps4_boot_heal "$_code" "$_img"; then
			ps4_boot_ok heal "healed ${_code} after retry — boot continues"
			return 0
		fi
		sleep 5 2>/dev/null || sleep 5
	done
}

# Compatibility: old halt API now self-heals. STOP is not an option.
ps4_boot_fail_halt() {
	ps4_boot_catch "$@"
}

# CLI — NEVER run when sourced. `exit` here would kill PID 1 / the watchdog
# (2026-12-19 no-signal: early WD + apply never reached UFS / logger).
# Callers must set PS4_BOOT_HANDLER_SOURCED=1 before `.` this file.
if [ "${PS4_BOOT_HANDLER_SOURCED:-}" != "1" ]; then
	case ${0##*/} in
	ps4-boot-handler.sh)
		_cmd=${1:-}
		shift || true
		case "$_cmd" in
		ok) ps4_boot_ok "$@" ;;
		warn) ps4_boot_warn "$@" ;;
		fail) ps4_boot_fail "$@" ;;
		catch|heal) ps4_boot_catch "$@" ;;
		halt|fail-halt) ps4_boot_fail_halt "$@" ;;
		classify) ps4_boot_classify "$@"; echo "type=$PS4_BOOT_ERR_TYPE sev=$PS4_BOOT_ERR_SEV action=$PS4_BOOT_ERR_ACTION" ;;
		root-state) ps4_boot_root_state "$@" ;;
		health) ps4_boot_handler_health "$@" ;;
		*)
			echo "usage: ps4-boot-handler.sh ok|warn|fail|catch|halt|classify|root-state|health …" >&2
			exit 2
			;;
		esac
		;;
	esac
fi

#!/bin/sh
# PS4 Linux multi-slot helpers (Arch.img / Ubuntu.img on Orbis UFS).
# Sourced by install-HDD.sh, ps4-e2fsck-arch.sh, and init-auto-install.snippet.
#
# Slots:
#   psxitarch → /ps4hdd/home/Arch.img   + arch.tar.xz
#   ubuntu    → /ps4hdd/home/Ubuntu.img + ubuntu.tar.xz

ps4_slot_read_file() {
	_v=""
	for _f in "$@"; do
		[ -f "$_f" ] || continue
		_v=$(tr -d '[:space:]' <"$_f" 2>/dev/null)
		[ -n "$_v" ] && break
	done
	printf '%s' "$_v"
}

ps4_slot_normalize_distro() {
	case "$1" in
	ubuntu|Ubuntu|UBUNTU) echo ubuntu ;;
	psxitarch|arch|Arch|PSXITARCH|"") echo psxitarch ;;
	*) echo psxitarch ;;
	esac
}

ps4_slot_normalize_mode() {
	case "$1" in
	new_slot|new|allocate|Allocate) echo new_slot ;;
	replace|reinstall|Replace|"") echo replace ;;
	*) echo replace ;;
	esac
}

ps4_slot_image_for() {
	case "$(ps4_slot_normalize_distro "$1")" in
	ubuntu) echo /ps4hdd/home/Ubuntu.img ;;
	*) echo /ps4hdd/home/Arch.img ;;
	esac
}

ps4_slot_archive_for() {
	case "$(ps4_slot_normalize_distro "$1")" in
	ubuntu) echo /ps4hdd/system/boot/ubuntu.tar.xz ;;
	*) echo /ps4hdd/system/boot/arch.tar.xz ;;
	esac
}

# Prefer system/boot; fall back to home / data (GoldHEN sometimes cannot STOR to system/boot).
ps4_slot_resolve_archive() {
	_name=
	case "$(ps4_slot_normalize_distro "$1")" in
	ubuntu) _name=ubuntu.tar.xz ;;
	*) _name=arch.tar.xz ;;
	esac
	for _p in \
		"/ps4hdd/system/boot/$_name" \
		"/ps4hdd/home/$_name" \
		"/data/linux/boot/$_name"
	do
		[ -f "$_p" ] || continue
		# Require a plausible archive size (> 8 MiB).
		_b=$(wc -c <"$_p" 2>/dev/null | tr -d ' \n\r\t')
		[ "${_b:-0}" -gt 8388608 ] || continue
		echo "$_p"
		return 0
	done
	# Default path (for error messages) even if missing.
	ps4_slot_archive_for "$1"
}

ps4_slot_meta_for() {
	case "$(ps4_slot_normalize_distro "$1")" in
	ubuntu) echo /ps4hdd/system/boot/ps4-linux-ubuntu.meta ;;
	*) echo /ps4hdd/system/boot/ps4-linux-installed.meta ;;
	esac
}

# Read markers written by the Orbis app / Mac sync.
ps4_slot_load_intent() {
	PS4_LAUNCH_INTENT=$(ps4_slot_read_file \
		/data/linux/boot/ps4-linux-launch-intent.txt \
		/ps4hdd/system/boot/ps4-linux-launch-intent.txt)
	PS4_DISTRO=$(ps4_slot_normalize_distro "$(ps4_slot_read_file \
		/data/linux/boot/ps4-linux-distro.txt \
		/ps4hdd/system/boot/ps4-linux-distro.txt)")
	PS4_INSTALL_MODE=$(ps4_slot_normalize_mode "$(ps4_slot_read_file \
		/data/linux/boot/ps4-linux-install-mode.txt \
		/ps4hdd/system/boot/ps4-linux-install-mode.txt)")
	PS4_ACTIVE_SLOT=$(ps4_slot_normalize_distro "$(ps4_slot_read_file \
		/data/linux/boot/ps4-linux-active-slot.txt \
		/ps4hdd/system/boot/ps4-linux-active-slot.txt)")
	# Legacy: no active-slot file → prefer existing Arch, else Ubuntu, else distro marker.
	if [ -z "$(ps4_slot_read_file /data/linux/boot/ps4-linux-active-slot.txt /ps4hdd/system/boot/ps4-linux-active-slot.txt)" ]; then
		if [ -f /ps4hdd/home/Arch.img ]; then
			PS4_ACTIVE_SLOT=psxitarch
		elif [ -f /ps4hdd/home/Ubuntu.img ]; then
			PS4_ACTIVE_SLOT=ubuntu
		else
			PS4_ACTIVE_SLOT=$PS4_DISTRO
		fi
	fi
	PS4_TARGET_IMG=$(ps4_slot_image_for "$PS4_DISTRO")
	PS4_ACTIVE_IMG=$(ps4_slot_image_for "$PS4_ACTIVE_SLOT")
	PS4_TARGET_ARCHIVE=$(ps4_slot_resolve_archive "$PS4_DISTRO")
	PS4_TARGET_META=$(ps4_slot_meta_for "$PS4_DISTRO")
}

ps4_slot_image_bytes() {
	_img=$1
	[ -f "$_img" ] || { echo 0; return 0; }
	wc -c <"$_img" 2>/dev/null | tr -d ' \n\r\t'
}

ps4_slot_meta_complete() {
	_meta=$1
	[ -f "$_meta" ] || return 1
	grep -q 'install_complete=1' "$_meta" 2>/dev/null
}

ps4_slot_write_active() {
	_slot=$(ps4_slot_normalize_distro "$1")
	for _d in /ps4hdd/system/boot /data/linux/boot; do
		[ -d "$_d" ] || continue
		printf '%s\n' "$_slot" >"$_d/ps4-linux-active-slot.txt" 2>/dev/null || true
	done
}

ps4_slot_any_image_exists() {
	[ -f /ps4hdd/home/Arch.img ] || [ -f /ps4hdd/home/Ubuntu.img ]
}

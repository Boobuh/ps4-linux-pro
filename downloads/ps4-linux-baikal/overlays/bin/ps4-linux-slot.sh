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
		# NEVER-AGAIN 2026-12-20: busybox `wc -c FILE` reads every byte — 53s cold on
		# the 1.8 GB arch.tar.xz, every boot (init + each e2fsck run). stat only.
		_b=$(ps4_slot_image_bytes "$_p")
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
	# NEVER `wc -c <"$img"` — that reads every byte. A 100 GiB Arch.img
	# then stalls Boot for many minutes with no HDMI progress (2026-12-19).
	_b=$(stat -c %s "$_img" 2>/dev/null || true)
	if [ -z "$_b" ] && [ -x /bin/busybox ]; then
		_b=$(/bin/busybox stat -c %s "$_img" 2>/dev/null || true)
	fi
	if [ -z "$_b" ]; then
		_b=$(wc -c "$_img" 2>/dev/null | tr -s ' \t' ' ')
		_b=${_b# }
		_b=${_b%% *}
	fi
	echo "${_b:-0}"
}

# Integer GB from a stamp (50–900). Empty / garbage → fail.
ps4_slot_read_gb_file() {
	_gf=$1
	[ -f "$_gf" ] || return 1
	_graw=$(tr -dc '0-9' <"$_gf" 2>/dev/null)
	[ -n "$_graw" ] || return 1
	[ "$_graw" -ge 50 ] 2>/dev/null || return 1
	[ "$_graw" -le 900 ] 2>/dev/null || return 1
	printf '%s\n' "$_graw"
	return 0
}

# NEVER-AGAIN 2026-12-19: Boot installer used UFS-first ps4-install-gb.txt (stale 100)
# while size SoT / launcher config was 160. Take MAX across /data then UFS.
# Never shrink below an existing image GB (160G root must not become 100G).
ps4_slot_resolve_size_gb() {
	_img=${1:-}
	_best=
	_src=
	for _sf in \
		/ps4hdd/data/linux/boot/ps4-arch-size-gb \
		/ps4hdd/data/linux/boot/ps4-install-gb.txt \
		/ps4hdd/data/linux/boot/ps4-arch-grow-gb \
		/data/linux/boot/ps4-arch-size-gb \
		/data/linux/boot/ps4-install-gb.txt \
		/data/linux/boot/ps4-arch-grow-gb \
		/ps4hdd/system/boot/ps4-arch-size-gb \
		/ps4hdd/system/boot/ps4-install-gb.txt \
		/ps4hdd/system/boot/ps4-arch-grow-gb \
		/user/system/boot/ps4-arch-size-gb \
		/user/system/boot/ps4-install-gb.txt \
		/user/system/boot/ps4-arch-grow-gb
	do
		_cand=$(ps4_slot_read_gb_file "$_sf") || continue
		if [ -z "$_best" ] || [ "$_cand" -gt "$_best" ] 2>/dev/null; then
			_best=$_cand
			_src=$_sf
		fi
	done
	if [ -n "$_img" ] && [ -f "$_img" ]; then
		_ib=$(ps4_slot_image_bytes "$_img")
		_ig=$((${_ib:-0} / 1073741824))
		if [ "${_ig:-0}" -ge 50 ] && { [ -z "$_best" ] || [ "$_ig" -gt "$_best" ]; }; then
			_best=$_ig
			_src="image:${_img}"
		fi
	fi
	[ -n "$_best" ] || _best=100
	PS4_SIZE_GB=$_best
	PS4_SIZE_GB_SRC=${_src:-default-100}
	printf '%s\n' "$_best"
}

ps4_slot_meta_complete() {
	_meta=$1
	[ -f "$_meta" ] || return 1
	grep -q 'install_complete=1' "$_meta" 2>/dev/null
}

# Fast superblock probe (1 KiB). Prints: missing | unreadable | ext | none
# NEVER-AGAIN 2026-12-19: a failed read must not look like zeros, or Boot can mkfs a real root.
ps4_slot_image_magic_state() {
	_img=$1
	[ -f "$_img" ] || { echo missing; return 0; }
	if [ -d /run ] && [ -w /run ]; then
		_sb=/run/ps4-slot-sb
		_got=/run/ps4-slot-magic
		_want=/run/ps4-ext-magic
	else
		# Private per-call dir: fixed /tmp names can belong to another user (shared Mac /tmp) → dd
		# cannot write → every image read as "unreadable" (lint 2026-12-23).
		_td=$(mktemp -d "${TMPDIR:-/tmp}/ps4-slot.XXXXXX" 2>/dev/null) || { echo unreadable; return 0; }
		_sb=$_td/sb
		_got=$_td/magic
		_want=$_td/want
		_st=$(_ps4_slot_magic_from "$_img" "$_sb" "$_got" "$_want")
		rm -rf "$_td"
		echo "$_st"
		return 0
	fi
	_ps4_slot_magic_from "$_img" "$_sb" "$_got" "$_want"
}

# $1 image  $2 superblock scratch  $3 magic scratch  $4 wanted-magic scratch → ext | none | unreadable
_ps4_slot_magic_from() {
	_img=$1
	_sb=$2
	_got=$3
	_want=$4
	dd if="$_img" of="$_sb" bs=1024 skip=1 count=1 >/dev/null 2>&1 || { echo unreadable; return 0; }
	_sz=$(wc -c <"$_sb" 2>/dev/null | tr -d ' \n\r\t')
	[ "${_sz:-0}" -ge 58 ] || { echo unreadable; return 0; }
	# ext magic 0xEF53 little-endian at superblock offset 56. cmp works without hexdump.
	printf '\123\357' >"$_want" 2>/dev/null || { echo unreadable; return 0; }
	dd if="$_sb" of="$_got" bs=1 skip=56 count=2 >/dev/null 2>&1 || { echo unreadable; return 0; }
	if command -v cmp >/dev/null 2>&1 && cmp -s "$_got" "$_want"; then
		echo ext
		return 0
	fi
	if [ -x /bin/busybox ] && /bin/busybox cmp -s "$_got" "$_want" 2>/dev/null; then
		echo ext
		return 0
	fi
	_magic=
	if [ -x /bin/busybox ]; then
		_magic=$(/bin/busybox hexdump -s 56 -n 2 -e '1/2 "%u"' "$_sb" 2>/dev/null | tr -cd '0-9')
	elif command -v hexdump >/dev/null 2>&1; then
		_magic=$(hexdump -s 56 -n 2 -e '1/2 "%u"' "$_sb" 2>/dev/null | tr -cd '0-9')
	fi
	if [ "$_magic" = "61267" ]; then
		echo ext
		return 0
	fi
	# Bytes were read. No magic means unfinished/zeros — not an I/O failure.
	echo none
}

# True only when the superblock is confirmed ext. Unreadable is not "no magic".
ps4_slot_image_has_ext_magic() {
	[ "$(ps4_slot_image_magic_state "$1")" = "ext" ]
}

# Size alone is not enough — meta install_complete=1 can lie after an aborted install.
ps4_slot_image_usable() {
	_img=$1
	_b=$(ps4_slot_image_bytes "$_img")
	[ "${_b:-0}" -ge 268435456 ] || return 1
	ps4_slot_image_has_ext_magic "$_img"
}

# UFS-safe grow of an existing image. Never shrinks. Never uses dd count=0.
# NEVER-AGAIN 2026-12-19: size SoT 160 + 100G zeros must become 160G on Boot.
ps4_slot_extend_image_gb() {
	_img=$1
	_gb=$2
	[ -n "$_img" ] && [ -f "$_img" ] || return 1
	[ -n "$_gb" ] && [ "$_gb" -ge 50 ] 2>/dev/null || return 1
	_need=$((_gb * 1073741824))
	_cur=$(ps4_slot_image_bytes "$_img")
	[ "${_cur:-0}" -ge "$_need" ] && return 0
	_ext_ok=0
	if command -v truncate >/dev/null 2>&1; then
		truncate -s "${_gb}G" "$_img" 2>/dev/null && _ext_ok=1
	elif [ -x /usr/bin/truncate ]; then
		/usr/bin/truncate -s "${_gb}G" "$_img" 2>/dev/null && _ext_ok=1
	elif [ -x /bin/truncate ]; then
		/bin/truncate -s "${_gb}G" "$_img" 2>/dev/null && _ext_ok=1
	fi
	if [ "$_ext_ok" != 1 ]; then
		_seek=$((_need - 1))
		dd if=/dev/zero of="$_img" bs=1 count=1 seek="$_seek" conv=notrunc >/dev/null 2>&1 && _ext_ok=1
	fi
	_new=$(ps4_slot_image_bytes "$_img")
	[ "$_ext_ok" = 1 ] && [ "${_new:-0}" -ge "$_need" ]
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

#!/bin/sh
. /bin/ps4-linux-ui.sh

# Bumped when install logic changes; must match InstallHddScriptGuard.scriptRevision (Mac guard).
INSTALL_HDD_SCRIPT_REV=17

# FULL permissions for every install/boot filesystem op.
umask 000

fail_safe_switch_root() {
	init_rel="/sbin/init"
	if [ ! -e "/newroot${init_rel}" ]; then
		ui_log "FAIL-SAFE: missing /newroot${init_rel} before switch_root"
		exit 1
	fi
	case "$init_rel" in
	*newroot*) ui_log "FAIL-SAFE: bad init path (must be relative to new root)"; exit 1 ;;
	esac
	ui_log "FAIL-SAFE: pivot /newroot init ${init_rel}"
	exec switch_root /newroot "$init_rel"
}

cryptsetup -d /key/eap_hdd_key.bin --cipher=aes-xts-plain64 -s 256 --offset=0 --skip=111669149696 create ps4hdd /dev/sd?27 2>/dev/null || true
if [ -f /bin/ps4-boot-paths.sh ]; then
	PS4_BOOT_PATHS_SOURCED=1
	# shellcheck disable=SC1091
	. /bin/ps4-boot-paths.sh
	ps4_ensure_dir /ps4hdd
else
	[ -e /ps4hdd ] || mkdir -p /ps4hdd >/dev/null 2>&1 || true
fi
mount -t ufs -o ufstype=ufs2 /dev/mapper/ps4hdd /ps4hdd 2>/dev/null || mountpoint -q /ps4hdd

# shellcheck disable=SC1091
. /bin/ps4-linux-slot.sh
# Unified boot handler — SoT log + health FAILED + STOPPED wrapper.
# shellcheck disable=SC1091
PS4_BOOT_HANDLER_SOURCED=1
[ -f /bin/ps4-boot-handler.sh ] && . /bin/ps4-boot-handler.sh
ps4_slot_load_intent

install_hdd_fail() {
	_code=${1:-install}
	shift
	ui_log "ERROR: $*"
	if command -v ps4_boot_catch >/dev/null 2>&1; then
		ps4_boot_catch "$_code" "$*" "${TARGET_IMG:-/ps4hdd/home/Arch.img}"
		return 0
	fi
	if command -v ps4_boot_fail_halt >/dev/null 2>&1; then
		ps4_boot_fail_halt "$_code" "$*"
	fi
	exit 1
}

ui_log "install-HDD: script rev ${INSTALL_HDD_SCRIPT_REV}"
ui_log "install-HDD: distro=${PS4_DISTRO} mode=${PS4_INSTALL_MODE} intent=${PS4_LAUNCH_INTENT:-boot} target=${PS4_TARGET_IMG}"

if [ -f /etc/ps4-linux-install-netdebug ] || [ -f /ps4hdd/system/boot/ps4-install-netdebug.enable ]; then
	ui_log "install-HDD: starting install netdebug (HTTP log tail)"
	/bin/ps4-linux-install-netdebug.sh &
fi

TARGET_IMG=$PS4_TARGET_IMG
TARGET_META=$PS4_TARGET_META
TARGET_ARCHIVE=$PS4_TARGET_ARCHIVE
IMG_BASENAME=${TARGET_IMG##*/}

# Size SoT: MAX(ps4-arch-size-gb, install-gb, grow-gb) across /data then UFS.
# NEVER-AGAIN 2026-12-19: UFS-first install-gb=100 rebuilt a 160G Boot as 100G zeros.
partsize=$(ps4_slot_resolve_size_gb "$TARGET_IMG")
[ -z "$partsize" ] && partsize=100
[ "$partsize" -lt 50 ] && partsize=50

ui_log "install-HDD: ps4hdd mounted, target partition ${partsize} GB from ${PS4_SIZE_GB_SRC:-unknown} (${PS4_DISTRO})"
if ps4_linux_sync_clock; then
	ui_log "install-HDD: clock set from Orbis UTC snapshot"
else
	ui_log "install-HDD: clock not set — log times use T+uptime (1970 avoided on lines)"
fi

# Per-slot completeness (do not confuse Arch meta with Ubuntu).
# Meta alone is not enough: aborted allocate leaves install_complete=1 + zeros image.
target_complete=0
ps4_slot_meta_complete "$TARGET_META" && target_complete=1
# Legacy single meta file: only treat as complete for psxitarch slot.
if [ "$target_complete" = "0" ] && [ "$PS4_DISTRO" = "psxitarch" ]; then
	if [ -f /ps4hdd/system/boot/ps4-linux-installed.meta ]; then
		grep -q 'install_complete=1' /ps4hdd/system/boot/ps4-linux-installed.meta 2>/dev/null && target_complete=1
	fi
fi

target_bytes=$(ps4_slot_image_bytes "$TARGET_IMG")
target_usable=0
if command -v ps4_slot_image_usable >/dev/null 2>&1; then
	ps4_slot_image_usable "$TARGET_IMG" && target_usable=1
elif [ "${target_bytes:-0}" -ge 268435456 ]; then
	target_usable=1
fi
sibling_img=/ps4hdd/home/Ubuntu.img
[ "$PS4_DISTRO" = "ubuntu" ] && sibling_img=/ps4hdd/home/Arch.img

# Long watchdog: default 300s kills allocate/mkfs and leaves a zeros image.
touch /run/ps4-install-active 2>/dev/null || true
for _wd in /ps4hdd/system/boot /data/linux/boot; do
	[ -d "$_wd" ] || continue
	printf '1\n' >"$_wd/ps4-install-active" 2>/dev/null || true
	printf '7200\n' >"$_wd/ps4-boot-watchdog-sec.txt" 2>/dev/null || true
done
unset _wd
if command -v ps4_watchdog_start_postufs >/dev/null 2>&1; then
	ps4_watchdog_start_postufs 7200
fi

# NEVER-AGAIN 2026-12-19: Boot picked on the launcher must never allocate,
# mkfs, or extract. Only explicit Install / Reinstall may start a fresh Linux.
case "${PS4_LAUNCH_INTENT:-boot}" in
install|reinstall) ;;
*)
	if [ "$target_usable" = "1" ]; then
		ui_log "install-HDD: finished install on target — preserving files/settings (reboot-safe; intent=${PS4_LAUNCH_INTENT:-boot})"
		ui_log "install-HDD: preserving target image (${target_bytes} B) ${IMG_BASENAME}"
		ps4_slot_write_active "$PS4_ACTIVE_SLOT"
		rm -f /run/ps4-install-active /ps4hdd/system/boot/ps4-install-active /data/linux/boot/ps4-install-active 2>/dev/null || true
		exit 0
	fi
	ui_log "install-HDD: Boot does not install — refusing installer (intent=${PS4_LAUNCH_INTENT:-boot} usable=${target_usable})"
	install_hdd_fail boot_no_install "Boot does not install — pick Install in the launcher"
	exit 1
	;;
esac

should_rebuild=0
case "$PS4_LAUNCH_INTENT" in
reinstall)
	should_rebuild=1
	;;
install)
	if [ "$PS4_INSTALL_MODE" = "new_slot" ]; then
		# Allocate/install into target only when missing or incomplete.
		if [ "$target_usable" != "1" ]; then
			should_rebuild=1
		fi
	else
		# replace (default): wipe target slot and reinstall
		should_rebuild=1
	fi
	;;
esac

if [ "$should_rebuild" = "0" ]; then
	if [ "$target_usable" = "1" ]; then
		ui_log "install-HDD: finished install on target — preserving files/settings (reboot-safe; intent=${PS4_LAUNCH_INTENT:-boot})"
		ui_log "install-HDD: preserving target image (${target_bytes} B) ${IMG_BASENAME}"
		ps4_slot_write_active "$PS4_ACTIVE_SLOT"
		rm -f /run/ps4-install-active /ps4hdd/system/boot/ps4-install-active /data/linux/boot/ps4-install-active 2>/dev/null || true
		exit 0
	fi
	if [ "$target_complete" = "1" ] && [ "$target_usable" = "1" ]; then
		ui_log "install-HDD: install_complete meta present — preserving existing Linux (no auto-wipe)"
		exit 0
	fi
	ui_log "install-HDD: install intent with unfinished root — continue allocate/mkfs"
fi

# new_slot: never delete sibling image
if [ "$PS4_INSTALL_MODE" = "new_slot" ]; then
	sib_b=$(ps4_slot_image_bytes "$sibling_img")
	ui_log "install-HDD: new_slot — sibling ${sibling_img##*/} kept (${sib_b:-0} B)"
fi

# Wipe ONLY an explicit install/reinstall of a usable image.
# NEVER-AGAIN 2026-12-19: boot intent + replace mode must not rm Arch.img.
# Boot intent — resume unfinished root (confirmed no ext superblock) — install path only; Boot never wipes.
# Unformatted/zeros target is resumed (mkfs), not deleted.
_wipe_ok=0
case "$PS4_LAUNCH_INTENT" in
install|reinstall) _wipe_ok=1 ;;
esac
if [ "$_wipe_ok" = "1" ] && [ "$target_usable" = "1" ] \
	&& { [ "$PS4_INSTALL_MODE" = "replace" ] || [ "$PS4_LAUNCH_INTENT" = "reinstall" ]; }; then
	ui_log "install-HDD: replace/reinstall — will rebuild ${IMG_BASENAME} (sibling untouched)"
	ui_log "install-HDD: removing previous ${IMG_BASENAME} for replace"
	rm -f "$TARGET_IMG" 2>/dev/null || true
	rm -f "$TARGET_META" 2>/dev/null || true
	target_bytes=0
	target_usable=0
	if [ "$PS4_DISTRO" = "psxitarch" ]; then
		# Only clear global meta when replacing the legacy Arch slot.
		rm -f /ps4hdd/system/boot/ps4-linux-installed.meta /data/linux/boot/ps4-linux-installed.meta 2>/dev/null || true
	fi
elif [ "$target_usable" != "1" ] && [ -f "$TARGET_IMG" ]; then
	ui_log "install-HDD: resume unfinished ${IMG_BASENAME} (${target_bytes:-0} B, no ext superblock) — keep file"
	rm -f "$TARGET_META" 2>/dev/null || true
elif [ "$PS4_INSTALL_MODE" = "new_slot" ] && [ -f "$TARGET_IMG" ] && [ "$target_usable" != "1" ]; then
	ui_log "install-HDD: new_slot incomplete target — reallocating ${IMG_BASENAME}"
	rm -f "$TARGET_IMG" 2>/dev/null || true
	target_bytes=0
fi
unset _wipe_ok

ui_begin "Step 1/3"

UI_STEP_NAME="Step 1/3: allocate ${IMG_BASENAME} (${partsize} GB sparse file)"
UI_STEP_HINT="Usually 1-10 min — dd may show 0 bytes copied (normal)."
ui_step_start "$UI_STEP_NAME" "$UI_STEP_HINT"
ui_step_watchdog_start 30 "allocating on internal HDD (not frozen if this line repeats)"

if command -v ps4_ensure_dir >/dev/null 2>&1; then
	ps4_ensure_dir /ps4hdd/home
else
	[ -e /ps4hdd/home ] || mkdir -p /ps4hdd/home >/dev/null 2>&1 || true
fi

_need_bytes=$((partsize * 1073741824))
_cur_bytes=$(ps4_slot_image_bytes "$TARGET_IMG")
if [ "${_cur_bytes:-0}" -ge "$_need_bytes" ] && [ "$target_usable" != "1" ]; then
	ui_log "install-HDD: ${IMG_BASENAME} already ${_cur_bytes} B and unformatted — skip allocate"
elif [ -f "$TARGET_IMG" ] && [ "${_cur_bytes:-0}" -gt 0 ] && [ "${_cur_bytes:-0}" -lt "$_need_bytes" ]; then
	ui_log "install-HDD: extend ${IMG_BASENAME} ${_cur_bytes} B → ${partsize} GB (size SoT, never shrink)"
	if command -v ps4_slot_extend_image_gb >/dev/null 2>&1; then
		ps4_slot_extend_image_gb "$TARGET_IMG" "$partsize" \
			|| dd if=/dev/null of="$TARGET_IMG" bs=1073741824 seek="$partsize"
	else
		dd if=/dev/null of="$TARGET_IMG" bs=1073741824 seek="$partsize"
	fi
else
	dd if=/dev/null of="$TARGET_IMG" bs=1073741824 seek="$partsize"
fi
arch_sz=$(ps4_slot_image_bytes "$TARGET_IMG")
ui_step_done
ui_log "Step 1/3: ${IMG_BASENAME} size ${arch_sz:-?} bytes"
ui_paint "Step 2/3"

# NEVER-AGAIN: mkfs only after the superblock is confirmed not ext.
# A failed probe used to look like zeros and could format a real root.
# Self-heal until mkfs is safe or the existing ext root can boot. Never format ext/unreadable.
case "${PS4_LAUNCH_INTENT:-boot}" in
install|reinstall) ;;
*)
	ui_log "REFUSE mkfs — Boot does not install (intent=${PS4_LAUNCH_INTENT:-boot})"
	install_hdd_fail boot_no_install "Boot does not install — pick Install in the launcher"
	exit 1
	;;
esac
while true; do
	_mst=unreadable
	if command -v ps4_slot_image_magic_state >/dev/null 2>&1; then
		_mst=$(ps4_slot_image_magic_state "$TARGET_IMG")
	fi
	if [ "$_mst" = "none" ] || [ "$_mst" = "missing" ]; then
		break
	fi
	if [ "$_mst" = "ext" ]; then
		ui_log "REFUSE mkfs — ${IMG_BASENAME} still has an ext superblock (intent=${PS4_LAUNCH_INTENT:-boot})"
		mount -o rw,loop,errors=continue "$TARGET_IMG" /newroot 2>/dev/null \
			|| mount -o rw,loop "$TARGET_IMG" /newroot 2>/dev/null || true
		if [ -e /newroot/sbin/init ] || [ -e /newroot/usr/lib/systemd/systemd ]; then
			ui_log "install-HDD: existing ext root is bootable — switch_root"
			fail_safe_switch_root
		fi
		install_hdd_fail refuse_mkfs "REFUSE mkfs — ext superblock present"
		continue
	fi
	ui_log "REFUSE mkfs — cannot confirm ${IMG_BASENAME} is unformatted (state=${_mst})"
	install_hdd_fail refuse_mkfs "REFUSE mkfs — unreadable superblock"
done
unset _mst

UI_STEP_NAME="Step 2/3: format ext2 on ${IMG_BASENAME}"
UI_STEP_HINT="Often 5-20 min — screen quiet while mkfs runs."
ui_step_start "$UI_STEP_NAME" "$UI_STEP_HINT"
ui_step_watchdog_start 45 "mkfs.ext2 in progress"

losetup /dev/loop5 "$TARGET_IMG"
mkfs.ext2 /dev/loop5
mount /dev/loop5 /newroot
ui_step_done
ui_paint "Step 3/3"

arch=$TARGET_ARCHIVE
while [ ! -f "$arch" ]; do
	ui_log "ERROR: missing $arch (FTP ${PS4_DISTRO} archive to /user/system/boot/)"
	install_hdd_fail missing_archive "missing $arch"
	if command -v ps4_boot_find_archive >/dev/null 2>&1; then
		_found=$(ps4_boot_find_archive 2>/dev/null || true)
		[ -n "$_found" ] && arch=$_found
	fi
	[ -f "$arch" ] && break
	sleep 5 2>/dev/null || true
done
unset _found

arch_bytes=$(wc -c "$arch" 2>/dev/null | tr -s ' \t' ' ')
arch_bytes=${arch_bytes# }
arch_bytes=${arch_bytes%% *}
UI_STEP_NAME="Step 3/3: extract ${arch##*/}"
UI_STEP_HINT="Longest step — heartbeats every 90s with file count."
ui_step_start "$UI_STEP_NAME" "archive ${arch_bytes:-?} bytes"
ui_step_watchdog_start 90 "still extracting"

cd /newroot || install_hdd_fail mount_root "cannot cd /newroot after format"
if command -v ps4_ensure_dir >/dev/null 2>&1; then
	ps4_ensure_dir /tmp
else
	[ -e /tmp ] || mkdir -p /tmp >/dev/null 2>&1 || true
fi
(
	while [ -f /tmp/ps4-linux-step3-active ]; do
		sleep 90
		[ -f /tmp/ps4-linux-step3-active ] || break
		paths=$(find /newroot -xdev 2>/dev/null | wc -l | tr -dc '0-9')
		used=$(du -sh /newroot 2>/dev/null | awk '{print $1}')
		ui_log "Step 3/3: extracting… ~${paths:-0} paths, du ${used:-?} (elapsed $(ui_format_elapsed))"
	done
) &
STEP3_HB=$!
touch /tmp/ps4-linux-step3-active
if ! tar -xJf "$arch"; then
	tar_ec=$?
	rm -f /tmp/ps4-linux-step3-active
	wait "$STEP3_HB" 2>/dev/null || true
	cd / || true
	ui_log "ERROR: tar extract failed (exit $tar_ec) — archive truncated or corrupt on HDD"
	ui_paint "Extract failed — self-heal retry"
	install_hdd_fail extract_failed "tar extract failed (exit $tar_ec)"
	cd /newroot || true
	tar -xJf "$arch" || install_hdd_fail extract_failed "tar extract retry failed"
fi
cd / || true
rm -f /tmp/ps4-linux-step3-active
wait "$STEP3_HB" 2>/dev/null || true

if [ ! -e /newroot/usr/lib/systemd/systemd ] && [ ! -e /newroot/usr/bin/init ] && [ ! -e /newroot/sbin/init ]; then
	ui_log "ERROR: extract finished but no systemd/init under /newroot (bad archive?)"
	install_hdd_fail empty_extract "extract finished but no systemd/init"
	if [ ! -e /newroot/usr/lib/systemd/systemd ] && [ ! -e /newroot/usr/bin/init ] && [ ! -e /newroot/sbin/init ]; then
		cd /newroot || true
		tar -xJf "$arch" || true
		cd / || true
	fi
fi

# Ubuntu / psxitarch: ensure /sbin/init for Nazky switch_root.
ensure_sbin_init() {
	if [ -x /newroot/sbin/init ]; then
		return 0
	fi
	if command -v ps4_ensure_dir >/dev/null 2>&1; then
		ps4_ensure_dir /newroot/sbin
	else
		[ -e /newroot/sbin ] || mkdir -p /newroot/sbin >/dev/null 2>&1 || true
	fi
	if [ -x /newroot/usr/lib/systemd/systemd ]; then
		ln -sf ../usr/lib/systemd/systemd /newroot/sbin/init
		ui_log "Linked /sbin/init -> usr/lib/systemd/systemd"
		return 0
	fi
	if [ -x /newroot/lib/systemd/systemd ]; then
		ln -sf ../lib/systemd/systemd /newroot/sbin/init
		ui_log "Linked /sbin/init -> lib/systemd/systemd"
		return 0
	fi
	if [ -x /newroot/usr/bin/init ]; then
		ln -sf ../usr/bin/init /newroot/sbin/init
		ui_log "Linked /sbin/init -> usr/bin/init"
		return 0
	fi
	ui_log "ERROR: no init found under /newroot (missing sbin/init and systemd)"
	return 1
}
ensure_sbin_init || exit 1

if [ ! -x /newroot/sbin/init ]; then
	ui_log "ERROR: /newroot/sbin/init not executable after ensure_sbin_init"
	exit 1
fi

# First-boot flag for Ubuntu postinstall (optional).
if [ "$PS4_DISTRO" = "ubuntu" ]; then
	if command -v ps4_ensure_dir >/dev/null 2>&1; then
		ps4_ensure_dir /newroot/etc/ps4-linux
	else
		[ -e /newroot/etc/ps4-linux ] || mkdir -p /newroot/etc/ps4-linux >/dev/null 2>&1 || true
	fi
	printf 'pending\n' >/newroot/etc/ps4-linux/first-boot 2>/dev/null || true
fi

ui_step_done
ui_log "Step 3/3 done: extract finished"
{
	echo "distro=$PS4_DISTRO"
	echo "slot=$PS4_DISTRO"
	echo "image=$TARGET_IMG"
	echo "arch_gb=$partsize"
	echo "install_complete=1"
} >"$TARGET_META"
# Keep legacy global meta in sync for psxitarch; for ubuntu also write global pointing at active.
cp "$TARGET_META" /ps4hdd/system/boot/ps4-linux-installed.meta 2>/dev/null || true
ps4_slot_write_active "$PS4_DISTRO"
if [ -d /data/linux/boot ]; then
	cp "$TARGET_META" /data/linux/boot/ps4-linux-installed.meta 2>/dev/null || true
	cp /ps4hdd/system/boot/install-status.txt /data/linux/boot/install-status.txt 2>/dev/null || true
	case "$PS4_DISTRO" in
	ubuntu) cp "$TARGET_META" /data/linux/boot/ps4-linux-ubuntu.meta 2>/dev/null || true ;;
	esac
fi
if mountpoint -q /dev; then
	mount --move /dev /newroot/dev 2>/dev/null || true
fi
if mountpoint -q /proc; then
	mount --move /proc /newroot/proc 2>/dev/null || true
fi
if mountpoint -q /sys; then
	mount --move /sys /newroot/sys 2>/dev/null || true
fi

ui_end
ui_paint "Booting ${PS4_DISTRO} — switch_root…"
rm -f /run/ps4-install-active /ps4hdd/system/boot/ps4-install-active /data/linux/boot/ps4-install-active 2>/dev/null || true
for _wd in /ps4hdd/system/boot /data/linux/boot; do
	[ -d "$_wd" ] || continue
	printf '300\n' >"$_wd/ps4-boot-watchdog-sec.txt" 2>/dev/null || true
done
unset _wd

fail_safe_switch_root

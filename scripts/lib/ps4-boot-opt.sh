#!/usr/bin/env bash
# Shared boot optimization helpers (timeline + enable stamps).
# Sourced by ps4-desktop-pre.sh / polish. Safe on busybox+bash.
# shellcheck shell=bash

PS4_BOOT_OPT_SOURCED=1
PS4_STAMP_DIR="${PS4_STAMP_DIR:-/ps4hdd/system/boot/ps4-enable-stamps}"
# Unified boot SoT (legacy timeline/desktop-start names → symlink via ps4_boot_log_aliases)
PS4_BOOT_LOG="${PS4_BOOT_LOG:-/ps4hdd/system/boot/ps4-boot.log}"
PS4_TIMELINE_LOG="${PS4_TIMELINE_LOG:-$PS4_BOOT_LOG}"
PS4_DESKTOP_START_LOG="${PS4_DESKTOP_START_LOG:-$PS4_BOOT_LOG}"

ps4_boot_mono() {
  # Monotonic seconds since boot (best-effort).
  if [[ -r /proc/uptime ]]; then
    awk '{printf "%.3f", $1}' /proc/uptime 2>/dev/null && return 0
  fi
  date +%s
}

ps4_boot_timeline_start() {
  mkdir -p "$(dirname "$PS4_BOOT_LOG")" "$PS4_STAMP_DIR" 2>/dev/null || true
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log timeline "===== boot timeline $(date -Is 2>/dev/null || date) mono=$(ps4_boot_mono) ====="
    ps4_boot_log timeline "cmdline=$(tr '\0' ' ' </proc/cmdline 2>/dev/null)"
  else
    {
      echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [timeline] ===== boot timeline mono=$(ps4_boot_mono) ====="
      echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [timeline] cmdline=$(tr '\0' ' ' </proc/cmdline 2>/dev/null)"
    } >>"$PS4_BOOT_LOG" 2>/dev/null || true
  fi
}

ps4_boot_step() {
  local msg=$*
  local line
  line="[mono=$(ps4_boot_mono)] desktop-pre: $msg"
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log desktop "$line"
  else
    echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] $line" >>"$PS4_BOOT_LOG" 2>/dev/null || true
  fi
}

# Stamp id from script path + sha256 of first 64k (cheap change detect).
ps4_stamp_path() {
  local id=$1
  echo "$PS4_STAMP_DIR/$id"
}

ps4_script_fp() {
  local f=$1
  if command -v sha256sum >/dev/null 2>&1 && [[ -f "$f" ]]; then
    head -c 65536 "$f" 2>/dev/null | sha256sum | awk '{print $1}'
    return 0
  fi
  # fallback: size+mtime
  stat -c '%s-%Y' "$f" 2>/dev/null || echo missing
}

# ps4_run_enable_once <stamp-id> <script> [args...]
# Skips when stamp matches script fingerprint (subsequent boots).
ps4_run_enable_once() {
  local id=$1
  shift
  local script=$1
  shift || true
  local stamp fp prev
  [[ -f "$script" ]] || return 1
  mkdir -p "$PS4_STAMP_DIR" 2>/dev/null || true
  stamp=$(ps4_stamp_path "$id")
  fp=$(ps4_script_fp "$script")
  if [[ -f "$stamp" ]]; then
    prev=$(cat "$stamp" 2>/dev/null || true)
    if [[ "$prev" == "$fp" ]]; then
      ps4_boot_step "skip enable $id (stamp ok)"
      return 0
    fi
  fi
  ps4_boot_step "run enable $id"
  if bash "$script" "$@" >/tmp/ps4-enable-"$id".log 2>&1; then
    echo "$fp" >"$stamp" 2>/dev/null || true
    ps4_boot_step "enable $id OK"
    return 0
  fi
  ps4_boot_step "enable $id FAILED (see /tmp/ps4-enable-$id.log)"
  return 1
}

# Force re-run next boot
ps4_stamp_clear() {
  local id=$1
  rm -f "$(ps4_stamp_path "$id")" 2>/dev/null || true
}

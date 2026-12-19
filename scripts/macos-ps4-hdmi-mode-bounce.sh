#!/usr/bin/env bash
# Mac: find Arch Linux over SSH and run the proven 720p → 1080p HDMI mode bounce.
# Same path as Space+Enter / ps4-hdmi-space-enter.service on the console.
#
# Usage:
#   bash scripts/macos-ps4-hdmi-mode-bounce.sh
#   bash scripts/macos-ps4-hdmi-mode-bounce.sh --host 10.0.1.11
#   PS4_SSH_SCAN=1 bash scripts/macos-ps4-hdmi-mode-bounce.sh   # scan LAN for sshd
#
# Env: PS4_HOST, PS4_SSH_HOST, PS4_SSH_HOSTS (comma-separated), PS4_SSH_USER, PS4_SSH_KEY
#      PS4_SSH_PASS (default changeit), PS4_SSH_PASSWORD_AUTH=0 to disable password fallback
#      PS4_HDMI_BOUNCE_QUIET=1  minimal output
# Auth: ~/.ssh/ps4_linux_ed25519 if installed on console, else psxitarch psxita/changeit via expect.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib/repo-path.sh
source "$REPO/scripts/lib/repo-path.sh"
# shellcheck source=scripts/lib/ps4-mac-ssh.sh
source "$REPO/scripts/lib/ps4-mac-ssh.sh"

KEY="$PS4_SSH_KEY"
PREFERRED_HOST="${PS4_HOST:-${PS4_SSH_HOST:-}}"
SCAN_LAN="${PS4_SSH_SCAN:-0}"
DISCOVER_ONLY=0
FORCE_HOST=""
QUIET="${PS4_HDMI_BOUNCE_QUIET:-0}"
VERBOSE="${PS4_HDMI_BOUNCE_VERBOSE:-0}"

log() {
  [[ "$QUIET" == "1" ]] && return 0
  echo "[$(date '+%H:%M:%S')] $*" >&2
}

vlog() {
  [[ "$QUIET" == "1" ]] && return 0
  [[ "$VERBOSE" == "1" ]] || return 0
  echo "[$(date '+%H:%M:%S')] (verbose) $*" >&2
}

usage() {
  cat <<EOF
Usage: $0 [--host IP] [--discover-only] [--scan-lan] [-v|--verbose] [-q|--quiet] [-h]

Finds PS4 Arch via SSH (Wi-Fi 10.0.1.11 or LAN 10.0.1.7 by default), then runs:
  PS4_BOUNCE_FORCE=1 ps4-hdmi-mode-bounce.sh  (720p then 1080p)

Logs (stderr): host list, port 22 checks, each SSH probe, full console bounce log.

Options:
  --host IP          Skip discovery; use this host (still tries psxita then root).
  --discover-only    Print user@host and exit.
  --scan-lan         Scan local /24 for port 22 (slow; off by default).
  -v, --verbose      Extra SSH error lines and pre-bounce xrandr on console.
  -q, --quiet        Only final OK / error lines.
  -h, --help         This text.

Examples:
  bash scripts/macos-ps4-hdmi-mode-bounce.sh
  bash scripts/macos-ps4-hdmi-mode-bounce.sh --host 10.0.1.11
  PS4_SSH_SCAN=1 bash scripts/macos-ps4-hdmi-mode-bounce.sh
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) FORCE_HOST=$2; shift 2 ;;
    --discover-only) DISCOVER_ONLY=1; shift ;;
    --scan-lan) SCAN_LAN=1; shift ;;
    -v | --verbose) VERBOSE=1; shift ;;
    -q | --quiet) QUIET=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ ! -f "$KEY" && "$PS4_SSH_PASSWORD_AUTH" != "1" ]]; then
  echo "Missing SSH key $KEY — set PS4_SSH_PASS or run: swift tools/ps4-linux-remote.swift setup" >&2
  exit 1
fi
if [[ "$PS4_SSH_PASSWORD_AUTH" == "1" ]] && ! command -v expect >/dev/null 2>&1; then
  echo "expect(1) required for password SSH (default psxita/changeit)" >&2
  exit 1
fi

log "repo=$REPO key=$KEY scan_lan=$SCAN_LAN auth_password=${PS4_SSH_PASSWORD_AUTH}"

host_role() {
  case "$1" in
    10.0.1.7) echo "LAN (Ethernet)" ;;
    10.0.1.11) echo "Wi‑Fi" ;;
    *) echo "host" ;;
  esac
}

ssh_probe() {
  local user=$1 host=$2
  if ps4_ssh_probe_target "$user" "$host"; then
    log "SSH OK ${user}@${host} ($(host_role "$host"), auth=$PS4_SSH_AUTH_MODE)"
    return 0
  fi
  local why=${PS4_SSH_LAST_FAIL:-key_and_password_failed}
  if [[ "$user" == "root" && "$why" == key_and_password_failed ]]; then
    why=root_key_only_or_disabled
  fi
  log "SSH fail ${user}@${host} ($(host_role "$host")): $why"
  return 1
}

port_open() {
  local host=$1 port=$2
  local pid tries=0
  _port_probe() {
    if nc -h 2>&1 | grep -q '\-G'; then
      nc -z -G 1 -w 1 "$host" "$port"
    else
      nc -z -w 1 "$host" "$port"
    fi
  }
  if ! command -v nc >/dev/null 2>&1; then
    return 1
  fi
  # macOS nc can block past -G on silent LAN hosts — cap wall time.
  _port_probe >/dev/null 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null && [[ $tries -lt 15 ]]; do
    sleep 0.2
    tries=$((tries + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    vlog "$host:$port tcp probe killed after timeout"
    return 1
  fi
  wait "$pid"
}

collect_hosts() {
  local -a list=()
  local h
  if [[ -n "$FORCE_HOST" ]]; then
    echo "$FORCE_HOST"
    return 0
  fi
  if [[ -n "$PREFERRED_HOST" ]]; then
    list+=("$PREFERRED_HOST")
  fi
  if [[ -n "${PS4_SSH_HOSTS:-}" ]]; then
    IFS=',' read -r -a _extra <<<"${PS4_SSH_HOSTS// /}"
    for h in "${_extra[@]}"; do
      [[ -n "$h" ]] && list+=("$h")
    done
  fi
  # LAN (eth) first, then Wi‑Fi — both are always tried when ports are open.
  list+=(10.0.1.7 10.0.1.11)
  if [[ "$SCAN_LAN" == "1" ]]; then
    local local_ip base i
    for iface in en0 en1 bridge0; do
      local_ip=$(ipconfig getifaddr "$iface" 2>/dev/null || true)
      [[ -n "$local_ip" ]] && break
    done
    if [[ -n "${local_ip:-}" ]]; then
      base=$(echo "$local_ip" | cut -d. -f1-3)
      log "LAN scan ${base}.0/24 (from $local_ip)"
      for i in $(seq 1 254); do
        list+=("${base}.${i}")
      done
    else
      log "WARN: --scan-lan but no local IP on en0/en1/bridge0"
    fi
  fi
  awk '!seen[$0]++' <<<"$(printf '%s\n' "${list[@]}")"
}

discover_ssh_target() {
  local host user
  local -a users=()
  local hosts_file n_hosts
  hosts_file=$(mktemp)
  collect_hosts >"$hosts_file"
  n_hosts=$(wc -l <"$hosts_file" | tr -d ' ')
  local mac_ip=""
  mac_ip=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)
  log "discovery: $n_hosts host(s) (Mac LAN IP: ${mac_ip:-unknown}; try LAN 10.0.1.7 + Wi‑Fi 10.0.1.11)"
  vlog "host list: $(tr '\n' ' ' <"$hosts_file" | head -c 200)"

  [[ -n "${PS4_SSH_USER:-}" ]] && users+=("$PS4_SSH_USER")
  users+=(psxita root)
  log "SSH users: ${users[*]}"

  while IFS= read -r host; do
    [[ -n "$host" ]] || continue
    log "check $host ..."
    if port_open "$host" 22; then
      log "$host:22 open — probing SSH..."
    else
      log "$host:22 closed — skip"
      continue
    fi
    for user in "${users[@]}"; do
      log "try ${user}@${host} ..."
      if ssh_probe "$user" "$host"; then
        log "found Arch: ${user}@${host} (auth=$PS4_SSH_AUTH_MODE)"
        rm -f "$hosts_file"
        PS4_SSH_TARGET="${user}@${host}"
        return 0
      fi
    done
  done <"$hosts_file"
  rm -f "$hosts_file"
  return 1
}

PS4_SSH_TARGET=""
if ! discover_ssh_target; then
  echo "No Arch SSH found on LAN 10.0.1.7 or Wi‑Fi 10.0.1.11 (need Linux boot + sshd; Orbis has no SSH)." >&2
  echo "Hints: PS4 on Wi‑Fi only → .11 must answer :22; on cable → .7. Wrong password? PS4_SSH_PASS=…" >&2
  echo "Retry: $0 --host 10.0.1.7  |  $0 --host 10.0.1.11  |  PS4_SSH_SCAN=1 $0" >&2
  exit 1
fi
TARGET=$PS4_SSH_TARGET

log "SSH target: $TARGET"
if [[ "$DISCOVER_ONLY" == "1" ]]; then
  log "auth mode: $PS4_SSH_AUTH_MODE"
  exit 0
fi

BOUNCE_SRC="$REPO/scripts/linux-postinstall/ps4-hdmi-mode-bounce.sh"
REMOTE_INLINE=$(cat <<'REMOTE'
set +e
export DISPLAY=:0
export PS4_BOUNCE_FORCE=1
echo "=== remote bounce env ==="
echo "user=$(id -un) uid=$(id -u) DISPLAY=$DISPLAY PS4_BOUNCE_FORCE=$PS4_BOUNCE_FORCE"
echo "XAUTHORITY=${XAUTHORITY:-<unset>}"
if [[ -n "${XAUTHORITY:-}" && ! -s "${XAUTHORITY}" ]]; then
  unset XAUTHORITY
fi
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in /home/psxita/.Xauthority /root/.Xauthority; do
    [[ -s "$a" ]] && export XAUTHORITY="$a" && echo "using XAUTHORITY=$a" && break
  done
fi
echo "=== xrandr (connected) before bounce ==="
timeout 6 xrandr 2>&1 | awk '/ connected/{print; getline; print}' | head -20
run_bounce() {
  local b=$1
  echo "=== running $b ==="
  if [[ "$(id -u)" -eq 0 ]]; then
    "$b"
  elif sudo -n true 2>/dev/null; then
    sudo -n "$b"
  else
    echo changeit | sudo -S "$b"
  fi
}
BOUNCE_RC=1
for b in /usr/local/sbin/ps4-hdmi-mode-bounce.sh /ps4hdd/system/boot/ps4-hdmi-mode-bounce.sh /tmp/ps4-hdmi-mode-bounce.sh; do
  if [[ -x "$b" ]]; then
    run_bounce "$b"
    BOUNCE_RC=$?
    break
  fi
  echo "skip missing $b"
done
if [[ ! -x /usr/local/sbin/ps4-hdmi-mode-bounce.sh && ! -x /ps4hdd/system/boot/ps4-hdmi-mode-bounce.sh && ! -x /tmp/ps4-hdmi-mode-bounce.sh ]]; then
  echo "ps4-hdmi-mode-bounce.sh not found on console" >&2
  exit 1
fi
echo "=== xrandr (connected) after bounce ==="
timeout 6 xrandr 2>&1 | awk '/ connected/{print; getline; print}' | head -20
echo "=== /tmp/ps4-hdmi-mode-bounce.log ==="
if [[ -f /tmp/ps4-hdmi-mode-bounce.log ]]; then
  cat /tmp/ps4-hdmi-mode-bounce.log
else
  echo "(no log file)"
fi
exit "$BOUNCE_RC"
REMOTE
)

# Ensure bounce script exists (push from repo if missing)
log "checking bounce script on console..."
if ps4_ssh_run "$TARGET" 'test -x /usr/local/sbin/ps4-hdmi-mode-bounce.sh || test -x /ps4hdd/system/boot/ps4-hdmi-mode-bounce.sh'; then
  log "bounce script present on console"
else
  log "installing bounce script to /tmp on console (from repo)..."
  ps4_scp_to "$BOUNCE_SRC" "$TARGET" "/tmp/ps4-hdmi-mode-bounce.sh"
  ps4_ssh_run "$TARGET" 'chmod 755 /tmp/ps4-hdmi-mode-bounce.sh'
  log "installed /tmp/ps4-hdmi-mode-bounce.sh"
fi

log "Running 720p → 1080p mode bounce on $TARGET (auth=$PS4_SSH_AUTH_MODE) ..."
echo "---------- console output ----------"
if ! ps4_ssh_bash_stdin "$TARGET" <<<"$REMOTE_INLINE"; then
  echo "---------- end console output ----------" >&2
  echo "Bounce failed (is X up? try again after desktop is visible on TV)." >&2
  exit 1
fi
echo "---------- end console output ----------"
log "OK — HDMI mode bounce finished on $TARGET"
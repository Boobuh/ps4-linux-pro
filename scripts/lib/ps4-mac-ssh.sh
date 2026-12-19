# shellcheck shell=bash
# Mac → PS4 Arch SSH: ed25519 key when installed, else psxitarch password (default changeit).
# Probes with a normal ssh first; then one ControlMaster login for the rest of the script.
#
# Env: PS4_SSH_KEY, PS4_SSH_PASS, PS4_SSH_PASSWORD_AUTH=0 to disable password fallback
PS4_SSH_KEY="${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}"
PS4_SSH_PASS="${PS4_SSH_PASS:-changeit}"
PS4_SSH_PASSWORD_AUTH="${PS4_SSH_PASSWORD_AUTH:-1}"
PS4_SSH_CONTROL_PERSIST="${PS4_SSH_CONTROL_PERSIST:-300}"
PS4_SSH_AUTH_MODE=""
PS4_SSH_LAST_FAIL=""

ps4_ssh_control_sock() {
  local user=$1 host=$2
  printf '%s/ps4-ssh-%s-%s-22.sock' "${TMPDIR:-/tmp}" "$user" "$host"
}

ps4_ssh_master_check() {
  local user=$1 host=$2 sock
  sock=$(ps4_ssh_control_sock "$user" "$host")
  ssh -S "$sock" -O check "${user}@${host}" &>/dev/null
}

ps4_ssh__key_opts() {
  PS4_SSH_KEY_OPTS=(
    -i "$PS4_SSH_KEY"
    -o IdentitiesOnly=yes
    -o BatchMode=yes
    -o StrictHostKeyChecking=no
    -o ConnectTimeout=8
  )
}

ps4_ssh__remote_ok() {
  local out=$1
  [[ "$out" =~ ^[0-9]+([.][0-9]+)?[[:space:]] ]]
}

ps4_ssh__parse_linux_uptime() {
  local out=$1
  grep -qi '^linux' <<<"$out" && ps4_ssh__remote_ok "$out"
}

# Direct ssh (no ControlMaster) — used only to pick key vs password.
ps4_ssh__test_key_direct() {
  local user=$1 host=$2
  [[ -f "$PS4_SSH_KEY" ]] || return 1
  ps4_ssh__key_opts
  local out errf
  errf=$(mktemp)
  out=$(ssh "${PS4_SSH_KEY_OPTS[@]}" "${user}@${host}" \
    'uname -s 2>/dev/null; head -1 /proc/uptime 2>/dev/null' 2>"$errf") || {
    PS4_SSH_LAST_FAIL=$(tail -1 "$errf" 2>/dev/null || echo key_denied)
    rm -f "$errf"
    return 1
  }
  rm -f "$errf"
  ps4_ssh__parse_linux_uptime "$out"
}

ps4_ssh__test_password_direct() {
  local user=$1 host=$2
  [[ "$PS4_SSH_PASSWORD_AUTH" == "1" ]] || return 1
  [[ -n "$PS4_SSH_PASS" ]] || return 1
  command -v expect >/dev/null 2>&1 || {
    PS4_SSH_LAST_FAIL=expect_missing
    return 1
  }
  local out rc
  out=$(PS4_SSH_PROBE_USER=$user PS4_SSH_PROBE_HOST=$host PS4_SSH_PASS=$PS4_SSH_PASS expect <<'EOF'
set timeout 30
log_user 0
set pass $env(PS4_SSH_PASS)
set user $env(PS4_SSH_PROBE_USER)
set host $env(PS4_SSH_PROBE_HOST)
eval spawn [list ssh -o StrictHostKeyChecking=no -o ConnectTimeout=12 -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o IdentitiesOnly=yes -o IdentityAgent=none -o NumberOfPasswordPrompts=1 $user@$host uname -s]
expect {
  -re "(?i)password" { send "$pass\r"; exp_continue }
  eof
}
set uname ""
foreach line [split $expect_out(buffer) \n] {
  if {[string trim $line] eq "Linux"} { set uname Linux }
  if {[regexp -nocase {permission denied} $line]} { exit 3 }
}
if {$uname ne "Linux"} {
  catch wait result
  exit [lindex $result 3]
}
eval spawn [list ssh -o StrictHostKeyChecking=no -o ConnectTimeout=12 -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o IdentitiesOnly=yes -o IdentityAgent=none -o NumberOfPasswordPrompts=1 $user@$host head -1 /proc/uptime]
expect {
  -re "(?i)password" { send "$pass\r"; exp_continue }
  eof
}
catch wait result
foreach line [split $expect_out(buffer) \n] {
  set t [string trim $line]
  if {[regexp {^([0-9]+\.[0-9]+)} $t -> _]} {
    puts $t
    exit 0
  }
}
exit [lindex $result 3]
EOF
  ) || true
  rc=$?
  if [[ $rc -eq 0 ]] && ps4_ssh__remote_ok "$out"; then
    PS4_SSH_LAST_FAIL=""
    return 0
  fi
  case "$rc" in
    3) PS4_SSH_LAST_FAIL=password_denied ;;
    *) PS4_SSH_LAST_FAIL=password_probe_rc_${rc} ;;
  esac
  return 1
}

ps4_ssh_master_ensure() {
  local user=$1 host=$2
  local sock persist
  sock=$(ps4_ssh_control_sock "$user" "$host")
  persist=$PS4_SSH_CONTROL_PERSIST
  ps4_ssh_master_check "$user" "$host" && return 0
  rm -f "$sock"

  if [[ "$PS4_SSH_AUTH_MODE" == key ]] && [[ -f "$PS4_SSH_KEY" ]]; then
    ps4_ssh__key_opts
    if ssh -f -N -M -S "$sock" -o "ControlPersist=$persist" \
      "${PS4_SSH_KEY_OPTS[@]}" "${user}@${host}" 2>/dev/null; then
      sleep 0.25
      ps4_ssh_master_check "$user" "$host" && return 0
    fi
    PS4_SSH_LAST_FAIL=key_master_failed
    return 1
  fi

  if [[ "$PS4_SSH_AUTH_MODE" != password ]]; then
    PS4_SSH_LAST_FAIL=no_auth_mode
    return 1
  fi

  PS4_SSH_PASS=$PS4_SSH_PASS PS4_SSH_PROBE_USER=$user PS4_SSH_PROBE_HOST=$host \
    PS4_SSH_MASTER_SOCK=$sock PS4_SSH_CONTROL_PERSIST=$persist expect <<'EOF' >/dev/null
set timeout 45
log_user 0
set pass $env(PS4_SSH_PASS)
set user $env(PS4_SSH_PROBE_USER)
set host $env(PS4_SSH_PROBE_HOST)
set sock $env(PS4_SSH_MASTER_SOCK)
set persist $env(PS4_SSH_CONTROL_PERSIST)
eval spawn [list ssh -f -N -M -S $sock -o ControlPersist=$persist -o StrictHostKeyChecking=no -o ConnectTimeout=12 -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o IdentitiesOnly=yes -o IdentityAgent=none -o NumberOfPasswordPrompts=1 $user@$host]
expect {
  -re "(?i)password" { send "$pass\r"; exp_continue }
  eof
}
catch wait result
EOF
  sleep 0.5
  if ps4_ssh_master_check "$user" "$host"; then
    return 0
  fi
  PS4_SSH_LAST_FAIL=password_master_failed
  return 1
}

ps4_ssh_probe_target() {
  local user=$1 host=$2
  PS4_SSH_AUTH_MODE=""
  PS4_SSH_LAST_FAIL=""

  if ps4_ssh__test_key_direct "$user" "$host"; then
    PS4_SSH_AUTH_MODE=key
    ps4_ssh_master_ensure "$user" "$host" || return 1
    return 0
  fi

  if [[ "$user" == "root" ]]; then
    PS4_SSH_LAST_FAIL=${PS4_SSH_LAST_FAIL:-root_key_only_or_disabled}
    return 1
  fi

  if ps4_ssh__test_password_direct "$user" "$host"; then
    PS4_SSH_AUTH_MODE=password
    ps4_ssh_master_ensure "$user" "$host" || return 1
    return 0
  fi
  return 1
}

ps4_ssh_run() {
  local target=$1
  shift
  local user=${target%@*}
  local host=${target#*@}
  local sock
  ps4_ssh_master_ensure "$user" "$host" || {
    echo "ps4_ssh_run: master failed for $target (${PS4_SSH_LAST_FAIL:-?})" >&2
    return 255
  }
  sock=$(ps4_ssh_control_sock "$user" "$host")
  ssh -S "$sock" -o ConnectTimeout=60 "${user}@${host}" "$@"
}

ps4_ssh_bash_stdin() {
  local target=$1
  local user=${target%@*}
  local host=${target#*@}
  local sock scriptf
  scriptf=$(mktemp)
  trap 'rm -f "$scriptf"' RETURN
  cat >"$scriptf"
  ps4_ssh_master_ensure "$user" "$host" || return 255
  sock=$(ps4_ssh_control_sock "$user" "$host")
  ssh -S "$sock" -o ConnectTimeout=120 "${user}@${host}" bash -s <"$scriptf"
}

ps4_scp_to() {
  local src=$1 target=$2 dest=$3
  local user=${target%@*}
  local host=${target#*@}
  local sock
  ps4_ssh_master_ensure "$user" "$host" || return 255
  sock=$(ps4_ssh_control_sock "$user" "$host")
  scp -o "ControlPath=$sock" -o ConnectTimeout=60 "$src" "${user}@${host}:${dest}"
}

ps4_ssh_master_close() {
  local user=$1 host=$2 sock
  sock=$(ps4_ssh_control_sock "$user" "$host")
  ssh -S "$sock" -O exit "${user}@${host}" 2>/dev/null || true
  rm -f "$sock"
}
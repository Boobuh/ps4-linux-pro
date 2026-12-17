#!/usr/bin/env bash
# Contract: unified Ps4Log SoT across Orbis C/C++ and Swift core.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
fail=0
bad() { echo "FAIL: $*"; fail=1; }

need() {
  local f=$1 pat=$2 msg=$3
  [[ -f "$f" ]] || { bad "missing $f"; return; }
  grep -qE "$pat" "$f" || bad "$msg ($f)"
}

H="$REPO/ps4-linux-launcher-app/linux-loader/include/Ps4Log.h"
C="$REPO/ps4-linux-launcher-app/linux-loader/src/Ps4Log.c"
SW="$REPO/tools/PS4LinuxTools/Sources/PS4LinuxCore/Ps4Log.swift"
BT="$REPO/ps4-linux-launcher-app/linux-loader/src/BootTrace.c"
AF="$REPO/ps4-linux-launcher-app/linux-loader/src/AppFileLog.cpp"
MK="$REPO/ps4-linux-launcher-app/linux-loader/Makefile"
DOC="$REPO/docs/PS4-UNIFIED-LOG.md"

need "$H" 'ps4_log_write' "Ps4Log.h must export ps4_log_write"
need "$H" 'APP_LOG_INFO' "Ps4Log.h must define APP_LOG_* compat"
need "$C" 'ps4-boot\.log' "Ps4Log.c must target boot SoT"
need "$C" 'ONE durable append' "Ps4Log.c must single-append"
need "$SW" 'Ps4Log' "Swift Ps4Log must exist"
need "$BT" 'ps4_log_write|ps4_log_run_start' "BootTrace must use Ps4Log"
need "$AF" 'ps4_log_write' "AppFileLog must use Ps4Log"
need "$MK" 'Ps4Log\.c' "Makefile must link Ps4Log.c"
need "$DOC" 'Not C#' "docs must record C ABI not C#"
need "$REPO/scripts/linux-postinstall/ps4-boot-paths.sh" 'ps4_boot_log\(\)' "shell SoT helper required"

if [[ "$fail" -ne 0 ]]; then
  echo "check-unified-log: FAILED"
  exit 1
fi
echo "check-unified-log: OK"
exit 0

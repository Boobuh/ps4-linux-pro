#!/usr/bin/env bash
# Gate: live/repo run-heavy must not pass OOMScoreAdjust to systemd-run (desktop click no-op).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HEAVY="$ROOT/scripts/linux-postinstall/ps4-run-heavy.sh"
HARDEN="$ROOT/scripts/linux-postinstall/harden-psxitarch-stability-ps4.sh"
SPOTIFY="$ROOT/scripts/linux-postinstall/install-spotify-native-ps4.sh"

grep -q 'OOMScoreAdjust' "$HEAVY" && {
  echo "ps4-run-heavy.sh must not set OOMScoreAdjust" >&2
  exit 1
}
grep -q 'OOMScoreAdjust=800' "$HARDEN" && {
  echo "harden-psxitarch-stability-ps4.sh must not rewrite run-heavy with OOMScoreAdjust=800" >&2
  exit 1
}
grep -q 'ps4-run-heavy.sh' "$HARDEN" || {
  echo "harden must install ps4-run-heavy.sh from repo" >&2
  exit 1
}
grep -E 'exec /usr/local/bin/ps4-run-heavy|ps4-run-heavy 1536' "$SPOTIFY" && {
  echo "spotify launcher should not wrap ps4-run-heavy (slow/fail on PS4)" >&2
  exit 1
}
echo "OK check-run-heavy-no-oomscore"

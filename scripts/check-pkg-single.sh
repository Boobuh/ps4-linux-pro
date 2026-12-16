#!/usr/bin/env bash
# NEVER leave a pile of obsolete PS4-Linux-v*.pkg in linux-loader — only the newest.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
DIR="$REPO/ps4-linux-launcher-app/linux-loader"
fail=0
shopt -s nullglob
pkgs=("$DIR"/PS4-Linux-v*.pkg)
n=${#pkgs[@]}
if ((n == 0)); then
  echo "WARN: no PS4-Linux-v*.pkg in linux-loader (build PKG before sync)"
elif ((n == 1)); then
  echo "OK single PKG: $(basename "${pkgs[0]}")"
else
  echo "FAIL: $n versioned PKGs in linux-loader — keep only newest:"
  ls -lt "$DIR"/PS4-Linux-v*.pkg
  fail=1
fi
# sync must call uploadCurrentPkgOnly
if ! grep -q 'uploadCurrentPkgOnly' "$REPO/tools/ps4-linux-sync.swift"; then
  echo "FAIL: sync.swift missing uploadCurrentPkgOnly (stale remote pkgs will accumulate)"
  fail=1
else
  echo "OK sync prunes /data/pkg to current PKG only"
fi
exit "$fail"

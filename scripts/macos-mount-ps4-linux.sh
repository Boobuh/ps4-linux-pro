#!/usr/bin/env bash
# Mount PS4 Linux root over SMB and open it in Finder (shows under Locations / Місця).
# Console: Samba share [ps4linux] → smb://10.0.1.11/ps4linux (user psxita).
# Password default: ps4linux (Keychain keeps it after first mount).
set -euo pipefail

HOST="${PS4_SMB_HOST:-10.0.1.11}"
SHARE="${PS4_SMB_SHARE:-ps4linux}"
USER="${PS4_SMB_USER:-psxita}"
PASS="${PS4_SMB_PASS:-ps4linux}"
URL="smb://${USER}:${PASS}@${HOST}/${SHARE}"

if mount | grep -q "${HOST}/${SHARE}"; then
  open /Volumes/ps4linux 2>/dev/null || open "smb://${USER}@${HOST}/${SHARE}"
  echo "Already mounted at /Volumes/ps4linux"
  exit 0
fi

# Finder/AppleScript mount → /Volumes/<share> and Locations sidebar.
osascript -e "mount volume \"${URL}\"" >/dev/null
sleep 1
open /Volumes/ps4linux
echo "Mounted /Volumes/ps4linux (Finder → Locations / Місця)"

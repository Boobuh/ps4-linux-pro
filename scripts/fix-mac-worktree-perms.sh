#!/usr/bin/env bash
# Shared Mac worktree perms — any staff user (oleh, Apple/Cursor agent, …) can
# sync/upload without "initramfs-work couldn’t be removed" permission errors.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ME="$(id -un)"
# Prefer staff so every local Mac account in staff can write
GRP=staff
ASSET="$REPO/downloads/ps4-linux-baikal"

echo "=== fix-mac-worktree-perms ==="
echo "repo=$REPO runner=$ME group=$GRP"

apply_shared() {
  local root=$1
  # Group-writable tree
  chgrp -R "$GRP" "$root" 2>/dev/null || true
  chmod -R u+rwX,g+rwX "$root" 2>/dev/null || true
  # ACL: staff can read/write/delete; inherit to new files (agent + human)
  chmod -R -N "$root" 2>/dev/null || true
  chmod -R +a "group:staff allow read,write,delete,add_file,add_subdirectory,delete_child,file_inherit,directory_inherit" "$root" 2>/dev/null || true
  # Work dirs must be disposable by whoever runs sync next
  rm -rf "$ASSET/initramfs-work" "$ASSET"/initramfs-work.stuck.* 2>/dev/null || true
  mkdir -p "$ASSET"
  chmod 0775 "$ASSET" 2>/dev/null || true
}

# Try without elevation first
if apply_shared "$REPO" 2>/dev/null \
  && [[ ! -e "$ASSET/initramfs-work" || -w "$ASSET/initramfs-work" ]]; then
  # Verify we can create+delete work dir
  if mkdir -p "$ASSET/initramfs-work/.perm-test" \
    && rm -rf "$ASSET/initramfs-work"; then
    echo "OK — shared staff perms (no elevation needed)"
    exit 0
  fi
fi

echo "Elevating (GUI password) — set staff ACL + clear stuck work dirs"
osascript <<APPLESCRIPT
do shell script "chgrp -R staff '${REPO}'; chmod -R u+rwX,g+rwX '${REPO}'; chmod -R -N '${REPO}' 2>/dev/null; chmod -R +a 'group:staff allow read,write,delete,add_file,add_subdirectory,delete_child,file_inherit,directory_inherit' '${REPO}'; rm -rf '${ASSET}/initramfs-work' '${ASSET}'/initramfs-work.stuck.* 2>/dev/null; mkdir -p '${ASSET}'; chmod 0775 '${ASSET}'; true" with administrator privileges
APPLESCRIPT

mkdir -p "$ASSET/initramfs-work/.perm-test"
rm -rf "$ASSET/initramfs-work"
echo "OK — repo group=staff + ACL inherit; any staff user can sync"

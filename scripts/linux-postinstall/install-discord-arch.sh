#!/bin/bash
# Deprecated entrypoint — Discord's live updater OOM'd psxitarch and triggered dm-0 I/O errors.
# Always use the memory-capped installer.
set -euo pipefail
SELF="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
echo "Redirecting to install-discord-safe-ps4.sh (memory-capped)." >&2
exec bash "$SELF/install-discord-safe-ps4.sh" "$@"

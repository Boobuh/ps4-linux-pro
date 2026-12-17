#!/bin/bash
# Push CurseForge AppImage + installer to live Arch PS4 and run install.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOST="${PS4_SSH_HOST:-ps4arch}"
USER_REMOTE="${PS4_SSH_USER:-}" # empty → use Host user from ssh config (root)
APP="$ROOT/downloads/curseforge/curseforge-latest-linux.AppImage"
INSTALL="$ROOT/scripts/linux-postinstall/install-curseforge-ps4.sh"

[[ -f "$APP" ]] || { echo "Missing $APP — download first" >&2; exit 1; }
[[ -x "$INSTALL" ]] || chmod +x "$INSTALL"

TARGET="${USER_REMOTE:+$USER_REMOTE@}$HOST"
# Install as psxita even if SSH is root
ssh -o ConnectTimeout=8 -o BatchMode=yes "$TARGET" 'echo SSH_OK; uname -a'

ssh "$TARGET" 'mkdir -p /home/psxita/Downloads /home/psxita/Games/curseforge'
scp "$APP" "$TARGET:/home/psxita/Downloads/curseforge-latest-linux.AppImage"
scp "$INSTALL" "$TARGET:/tmp/install-curseforge-ps4.sh"
ssh "$TARGET" 'chown psxita:psxita /home/psxita/Downloads/curseforge-latest-linux.AppImage /tmp/install-curseforge-ps4.sh; chmod +x /tmp/install-curseforge-ps4.sh; sudo -u psxita bash /tmp/install-curseforge-ps4.sh'
echo "Done. On the PS4 desktop: Desktop → CurseForge  (or: curseforge)"
echo "Point game path at WoW Forever if installed under Games/battlenet/…"

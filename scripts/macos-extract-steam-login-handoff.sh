#!/usr/bin/env bash
# Write Steam *account* login fields to a plain text file (no password — Steam never stores it in VDF).
#
# Usage:
#   bash scripts/macos-extract-steam-login-handoff.sh [out.txt]
#
# Default out: tmp/steam-login-handoff.txt (repo root). Mode 600 on the file.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/tmp/steam-login-handoff.txt}"
MAC_STEAM="${STEAM_MAC_DIR:-$HOME/Library/Application Support/Steam}"
LOGIN="$MAC_STEAM/config/loginusers.vdf"
REGISTRY="$MAC_STEAM/registry.vdf"

[[ -f "$LOGIN" ]] || { echo "Missing $LOGIN — sign in to Steam on Mac first" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
python3 - "$LOGIN" "$REGISTRY" "$OUT" <<'PY'
import re, sys
from datetime import datetime, timezone
from pathlib import Path

login_path, registry_path, out_path = sys.argv[1:4]
text = Path(login_path).read_text(encoding="utf-8", errors="replace")
auto_user = ""
if Path(registry_path).is_file():
    reg = Path(registry_path).read_text(encoding="utf-8", errors="replace")
    m = re.search(r'"AutoLoginUser"\s+"([^"]+)"', reg)
    if m:
        auto_user = m.group(1)

sid = re.search(r'"(\d{17})"', text)
block = sid.group(0) if sid else "?"

def field(name: str) -> str:
    m = re.search(rf'"{name}"\s+"([^"]*)"', text)
    return m.group(1) if m else ""

acct = field("AccountName")
persona = field("PersonaName")
steamid64 = sid.group(1) if sid else ""
account_id = str(int(steamid64) - 76561197960265728) if steamid64.isdigit() else ""

lines = [
    "# Steam login handoff — generated " + datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC"),
    "# Password is NOT in Steam config files (macOS Keychain / memory only). Type it yourself on Arch.",
    "",
    f"AccountName={acct}",
    f"PersonaName={persona}",
    f"SteamID64={steamid64}",
    f"SteamAccountID={account_id}",
    f"AutoLogin={field('AutoLogin')}",
    f"RememberPassword={field('RememberPassword')}",
    f"RegistryAutoLoginUser={auto_user}",
    "",
    "# Paste on PS4 Arch Steam sign-in window:",
    f"#   Account name: {acct}",
    "#   Password:     (your Steam password — not extractable from disk)",
    "",
    "# Linux paths after sync-steam-auth-from-mac.sh:",
    "#   ~/.local/share/Steam/config/loginusers.vdf",
    f"#   ~/.local/share/Steam/userdata/{account_id}/config/",
    "",
    "--- loginusers.vdf (copy/paste reference) ---",
    text.strip(),
    "",
]
Path(out_path).write_text("\n".join(lines), encoding="utf-8")
print(out_path)
PY

chmod 600 "$OUT"
echo "Wrote: $OUT"
wc -c "$OUT"
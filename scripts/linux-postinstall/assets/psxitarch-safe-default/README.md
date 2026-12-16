# psxitarch safe-default JWM UI

Canonical known-good `.jwmrc` for this console (start button, tray icons,
favorites, Ctrl+Alt+H HDMI recover).

Restore:
```bash
sudo bash scripts/linux-postinstall/restore-jwm-safe-default-ps4.sh
# or
sudo restore-jwm-safe-default-ps4.sh
```

Do not replace with truncated configs (< ~10KB or missing `</Tray>` / `</JWM>`).

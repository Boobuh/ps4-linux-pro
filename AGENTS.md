# PS4 Linux Pro — agent router

Use the knowledge base **before** wide grep or guessing.

```bash
export PATH="/Users/Shared/dev/ps4-linux-pro/tools/bin:$HOME/.local/bin:$PATH"
bash scripts/kb-query.sh "your words"
graphify query "symbol or file words"
graphify section "WORKS (keep forever)"
```

Refresh after doc or code edits: `bash scripts/kb-refresh.sh`.

## Where truth lives

| Need | Open |
|------|------|
| What works / breaks on hardware | `docs/PS4-BOOT-STATE.md` |
| Latest FTP/session result | `docs/PS4-SESSION-STATUS-2026-12-19.md` |
| Never-break boot/HDMI/net rules | `docs/PS4-AGENT-NEVER-BREAK.md` |
| Initramfs file / HDMI logger init | `docs/PS4-INITRAMFS.md`, `docs/PS4-BOOT-LOGS.md` |
| Agent hard rules | `.cursor/rules/*.mdc` |
| Code owner / callers | `graphify def` / `callers` / `outline` |
| Prior decisions | `docs/cursor-chats/PS4-LINUX-THREAD.md` |
| Shell lint/tests | `bash scripts/lint-all.sh --quick` |

## Always

- Graphify for code. `kb-query` for docs, rules, and scoreboard prose.
- Hardware claims need FTP (Orbis), SSH (Arch), Lightshot, or the TV. Indexes are not proof.
- Do not reboot unless the user explicitly allows it that turn.
- FTP `10.0.1.7:2121` is Orbis only. SSH is Arch only.

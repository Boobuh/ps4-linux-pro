#!/usr/bin/env bash
# Search the local knowledge base: SQLite FTS prose + Graphify symbols/sections.
# Usage: bash scripts/kb-query.sh "zeros Arch.img"
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
QUERY=${1:-}
if [[ -z "$QUERY" ]]; then
  echo "Usage: bash scripts/kb-query.sh \"search words\"" >&2
  exit 2
fi

DB="$REPO/graphify-out/kb.sqlite"
GRAPH="$REPO/graphify-out/graph.json"
need_index=0
[[ -f "$DB" && -f "$GRAPH" ]] || need_index=1
if [[ "$need_index" -eq 0 ]]; then
  # Rebuild when a tracked doc/rule is newer than the FTS db.
  if find "$REPO/docs" "$REPO/.cursor/rules" "$REPO/AGENTS.md" "$REPO/graphify-out/memory" \
      -type f \( -name '*.md' -o -name '*.mdc' \) -newer "$DB" 2>/dev/null | grep -q .; then
    need_index=1
  fi
fi
if [[ "$need_index" -eq 1 ]]; then
  bash "$REPO/scripts/kb-refresh.sh"
fi

echo "=== FTS: $QUERY ==="
python3 - "$DB" "$QUERY" <<'PY'
import sqlite3, sys
db, query = sys.argv[1], sys.argv[2]
con = sqlite3.connect(db)
# Prefix-friendly: quote tokens so punctuation does not break MATCH.
terms = [t for t in query.replace('"', " ").split() if t]
if not terms:
    sys.exit(0)
match = " ".join(f'"{t}"*' for t in terms)
try:
    rows = con.execute(
        "SELECT path, title, snippet(kb, 2, '[', ']', '…', 18) "
        "FROM kb WHERE kb MATCH ? ORDER BY rank LIMIT 8",
        (match,),
    ).fetchall()
except sqlite3.OperationalError:
    rows = con.execute(
        "SELECT path, title, snippet(kb, 2, '[', ']', '…', 18) "
        "FROM kb WHERE kb MATCH ? ORDER BY rank LIMIT 8",
        (query,),
    ).fetchall()
if not rows:
    print("(no FTS hits)")
for path, title, snip in rows:
    print(f"{path} — {title}")
    print(f"  {snip}")
PY

echo "=== graphify query ==="
if command -v graphify >/dev/null 2>&1 && [[ -f "$GRAPH" ]]; then
  graphify query "$QUERY" --budget 1200 || true
else
  echo "(graphify unavailable)"
fi

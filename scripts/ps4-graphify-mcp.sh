#!/usr/bin/env bash
# Cursor MCP entry: serve this repo's graphify-out/graph.json over stdio.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO"
GRAPH="$REPO/graphify-out/graph.json"
if [[ -x "$REPO/tools/bin/graphify-mcp" ]]; then
  exec "$REPO/tools/bin/graphify-mcp" --graph "$GRAPH"
fi
if command -v graphify-mcp >/dev/null 2>&1; then
  exec graphify-mcp --graph "$GRAPH"
fi
echo "graphify-mcp missing — uv tool install graphifyy" >&2
exit 1

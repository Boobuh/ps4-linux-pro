#!/usr/bin/env python3
"""Index repo docs into Graphify + SQLite FTS. No LLM key required.

Graphify's CLI semantic extract needs an API key. Markdown headings are local:
this script calls extract_markdown, merges those nodes into graph.json, and
rebuilds graphify-out/kb.sqlite for prose search.
"""
from __future__ import annotations

import json
import os
import sqlite3
import sys
from pathlib import Path

ORIGIN = "kb-markdown"
REPO = Path(__file__).resolve().parent.parent
GRAPH = REPO / "graphify-out" / "graph.json"
DB = REPO / "graphify-out" / "kb.sqlite"

GRAPHIFY_PY = Path.home() / ".local/share/uv/tools/graphifyy/bin/python"


def _ensure_graphify() -> None:
    try:
        import graphify  # noqa: F401
        return
    except ImportError:
        pass
    if GRAPHIFY_PY.is_file() and Path(sys.executable).resolve() != GRAPHIFY_PY.resolve():
        os.execv(str(GRAPHIFY_PY), [str(GRAPHIFY_PY), str(Path(__file__).resolve()), *sys.argv[1:]])
    sys.stderr.write("FAIL: graphify python module missing\n")
    sys.exit(1)


def _doc_paths() -> list[Path]:
    paths: list[Path] = []
    for pattern in (
        "AGENTS.md",
        "docs/*.md",
        "docs/cursor-chats/*.md",
        ".cursor/rules/*.mdc",
        "graphify-out/memory/*.md",
        "tmp/docs/*.md",
    ):
        paths.extend(sorted(REPO.glob(pattern)))
    # De-dupe, keep files only.
    seen: set[Path] = set()
    out: list[Path] = []
    for p in paths:
        rp = p.resolve()
        if rp in seen or not p.is_file():
            continue
        seen.add(rp)
        out.append(p)
    return out


def _rel(path: Path) -> str:
    return path.resolve().relative_to(REPO).as_posix()


def _title(text: str, fallback: str) -> str:
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("#"):
            return s.lstrip("#").strip() or fallback
    return fallback


def merge_markdown_graph() -> tuple[int, int]:
    from graphify.extractors.markdown import extract_markdown

    if not GRAPH.is_file():
        sys.stderr.write(f"FAIL: missing {GRAPH}\n")
        sys.exit(1)

    graph = json.loads(GRAPH.read_text(encoding="utf-8"))
    nodes = [n for n in graph.get("nodes", []) if n.get("_origin") != ORIGIN]
    links = [e for e in graph.get("links", []) if e.get("_origin") != ORIGIN]
    ids = {n.get("id") for n in nodes}

    added_nodes = 0
    added_links = 0
    os.chdir(REPO)
    for path in _doc_paths():
        rel = _rel(path)
        extracted = extract_markdown(Path(rel))
        if extracted.get("error"):
            sys.stderr.write(f"WARN: {rel}: {extracted['error']}\n")
            continue
        for node in extracted.get("nodes", []):
            node = dict(node)
            node["_origin"] = ORIGIN
            node["source_file"] = rel
            node.setdefault("file_type", "document")
            nid = node.get("id")
            if not nid or nid in ids:
                continue
            ids.add(nid)
            nodes.append(node)
            added_nodes += 1
        for edge in extracted.get("edges", []):
            edge = dict(edge)
            edge["_origin"] = ORIGIN
            edge["source_file"] = rel
            edge.setdefault("confidence", "EXTRACTED")
            edge.setdefault("weight", 1.0)
            if edge.get("source") in ids and edge.get("target") in ids:
                links.append(edge)
                added_links += 1

    graph["nodes"] = nodes
    graph["links"] = links
    GRAPH.write_text(json.dumps(graph, ensure_ascii=False), encoding="utf-8")
    return added_nodes, added_links


def rebuild_fts() -> int:
    DB.parent.mkdir(parents=True, exist_ok=True)
    if DB.exists():
        DB.unlink()
    con = sqlite3.connect(DB)
    con.execute(
        "CREATE VIRTUAL TABLE kb USING fts5(path, title, body, tokenize = 'porter unicode61')"
    )
    rows = 0
    for path in _doc_paths():
        rel = _rel(path)
        text = path.read_text(encoding="utf-8", errors="replace")
        con.execute(
            "INSERT INTO kb(path, title, body) VALUES (?, ?, ?)",
            (rel, _title(text, path.name), text),
        )
        rows += 1
    con.commit()
    con.close()
    return rows


def main() -> int:
    _ensure_graphify()
    nodes, links = merge_markdown_graph()
    rows = rebuild_fts()
    print(f"OK kb-index docs_nodes={nodes} doc_links={links} fts_files={rows}")
    print(f"  {GRAPH}")
    print(f"  {DB}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

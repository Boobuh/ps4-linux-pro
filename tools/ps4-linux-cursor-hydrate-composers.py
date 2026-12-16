#!/usr/bin/env python3
"""Rebuild composerConvHeaders + composerHeaders so Cursor shows thread history."""
from __future__ import annotations

import argparse
import copy
import json
import sqlite3
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

OLEH_GLOBAL = Path("/Users/Shared/AppProfiles/Cursor-oleh/User/globalStorage/state.vscdb")
DOT_CURSOR = Path("/Users/Shared/AppProfiles/dot-cursor-oleh/projects/Users-Shared-dev-ps4-linux-pro")
DEFAULT_TEMPLATE = "00558749-0ace-4ee2-a1a9-bb7144a7de8f"
HEADER_TEMPLATE_CID = "f94d70d5-b9a4-49a8-b868-6dbfcb6a27f3"
WORKSPACE_ID = "bd9e17b0d380c1dfae23258e91cead46"
PS4_FOLDER = "/Users/Shared/dev/ps4-linux-pro"
PS4_URI = "file:///Users/Shared/dev/ps4-linux-pro"
IMPORTED_COMPOSERS = (
    "0c7210df-503f-412a-bf5b-d986db64b793",
    "bc0c13b6-bead-4a8f-978b-45a231b3c41e",
    "a98e44e9-6539-4ecd-9635-10ae96c670ac",
)
CONV_PAGE_SIZE = 220


def connect(db: Path) -> sqlite3.Connection:
    conn = sqlite3.connect(db, timeout=60)
    conn.execute("PRAGMA busy_timeout=60000")
    return conn


def workspace_identifier() -> dict:
    return {
        "id": WORKSPACE_ID,
        "uri": {
            "$mid": 1,
            "fsPath": PS4_FOLDER,
            "external": PS4_URI,
            "path": PS4_FOLDER,
            "scheme": "file",
        },
    }


def load_bubble_templates(g: sqlite3.Connection, template_cid: str) -> tuple[dict, dict]:
    row = g.execute(
        "SELECT value FROM cursorDiskKV WHERE key=?",
        (f"composerData:{template_cid}",),
    ).fetchone()
    if not row:
        raise SystemExit(f"Template composer {template_cid} not found")
    doc = json.loads(row[0])
    user_t = asst_t = None
    for entry in doc.get("conversationMap", {}).values():
        if entry.get("type") == 1 and user_t is None:
            user_t = entry
        if entry.get("type") == 2 and user_t is not None and asst_t is None:
            asst_t = entry
        if user_t and asst_t:
            break
    if not user_t or not asst_t:
        raise SystemExit("Template missing user/assistant bubbles in conversationMap")
    return copy.deepcopy(user_t), copy.deepcopy(asst_t)


def load_head_template(g: sqlite3.Connection) -> dict:
    row = g.execute(
        "SELECT value FROM composerHeaders WHERE composerId=?",
        (HEADER_TEMPLATE_CID,),
    ).fetchone()
    if not row:
        raise SystemExit("composerHeaders template row missing — open ps4-linux-pro in Cursor once")
    return json.loads(row[-1])


def msg_text_from_jsonl(record: dict) -> tuple[int, str]:
    role = record.get("role")
    if role not in ("user", "assistant"):
        return 0, ""
    parts = record.get("message", {}).get("content") or []
    chunks: list[str] = []
    for part in parts:
        if part.get("type") == "text" and part.get("text"):
            chunks.append(part["text"])
    text = "\n".join(chunks).strip()
    if text in ("[REDACTED]", ""):
        return 0, ""
    return (1 if role == "user" else 2), text


def load_jsonl_messages(jsonl: Path) -> list[tuple[int, str]]:
    rows: list[tuple[int, str]] = []
    for line in jsonl.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rec = json.loads(line)
        except json.JSONDecodeError:
            continue
        t, text = msg_text_from_jsonl(rec)
        if text:
            rows.append((t, text))
    return rows


def bubble_has_display_text(b: dict) -> bool:
    return bool(((b.get("text") or "") + (b.get("richText") or "")).strip())


def collect_bubbles_from_kv(g: sqlite3.Connection, cid: str) -> list[tuple[str, dict]]:
    found: list[tuple[str, dict, str]] = []
    for key, value in g.execute(
        "SELECT key, value FROM cursorDiskKV WHERE key LIKE ?",
        (f"bubbleId:{cid}:%",),
    ):
        if "/s:" in key:
            continue
        bid = key.split(":")[-1]
        b = json.loads(value)
        t = b.get("type")
        if t not in (1, 2):
            continue
        if t == 2 and not bubble_has_display_text(b):
            continue
        ts = str(b.get("startedAtMs") or b.get("createdAt") or "")
        found.append((ts, b, bid))
    found.sort(key=lambda x: x[0])
    return [(bid, b) for _, b, bid in found]


def ms_from_bubble(b: dict, fallback: int) -> int:
    if b.get("startedAtMs"):
        return int(b["startedAtMs"])
    if b.get("completedAtMs"):
        return int(b["completedAtMs"])
    return fallback


def conv_header_entry(bid: str, bubble_type: int, text: str, started_ms: int, bubble: dict | None) -> dict:
    short = len(text) < 120 if text else False
    created = (
        bubble.get("createdAt")
        if bubble and bubble.get("createdAt")
        else datetime.fromtimestamp(started_ms / 1000, tz=timezone.utc)
        .isoformat()
        .replace("+00:00", "Z")
    )
    entry = {
        "bubbleId": bid,
        "type": bubble_type,
        "grouping": {
            "isRenderable": True,
            "hasText": bool(text.strip()),
            "toolDisplayComputed": True,
        },
        "createdAt": created,
        "startedAtMs": started_ms,
        "completedAtMs": int(
            bubble.get("completedAtMs") if bubble and bubble.get("completedAtMs") else started_ms
        ),
    }
    if bubble_type == 1 and short:
        entry["grouping"]["isShortPlainText"] = True
        entry["contentHeightHint"] = max(32, min(64, len(text) // 2 if text else 32))
    elif text:
        entry["contentHeightHint"] = min(120, max(42, len(text) // 8))
    return entry


def make_bubble_from_template(template: dict, bubble_type: int, text: str, started_ms: int) -> tuple[str, dict]:
    b = copy.deepcopy(template)
    bid = str(uuid.uuid4())
    b["bubbleId"] = bid
    b["type"] = bubble_type
    b["text"] = text
    b["richText"] = text
    b["startedAtMs"] = started_ms
    b["completedAtMs"] = started_ms
    b["createdAt"] = (
        datetime.fromtimestamp(started_ms / 1000, tz=timezone.utc).isoformat().replace("+00:00", "Z")
    )
    return bid, b


def write_conv_headers(g: sqlite3.Connection, cid: str, entries: list[dict]) -> int:
    g.execute("DELETE FROM cursorDiskKV WHERE key LIKE ?", (f"composerConvHeaders:{cid}:%",))
    pages = 0
    for i in range(0, len(entries), CONV_PAGE_SIZE):
        chunk = entries[i : i + CONV_PAGE_SIZE]
        key = f"composerConvHeaders:{cid}:{i // CONV_PAGE_SIZE:06d}"
        g.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (key, json.dumps(chunk, separators=(",", ":"))),
        )
        pages += 1
    return pages


def upsert_head_row(g: sqlite3.Connection, cid: str, doc: dict, head_template: dict) -> None:
    now = int(time.time() * 1000)
    head = copy.deepcopy(head_template)
    head["type"] = "head"
    head["composerId"] = cid
    head["name"] = doc.get("name") or head.get("name") or "Imported chat"
    head["unifiedMode"] = doc.get("unifiedMode") or head.get("unifiedMode") or "agent"
    head["workspaceIdentifier"] = workspace_identifier()
    head["createdAt"] = head.get("createdAt") or now
    head["lastUpdatedAt"] = now
    head["conversationCheckpointLastUpdatedAt"] = doc.get("conversationCheckpointLastUpdatedAt") or now
    head["subtitle"] = doc.get("subtitle") or head.get("subtitle") or ""
    head["hasUnreadMessages"] = False
    val = json.dumps(head, separators=(",", ":"))
    g.execute(
        """
        INSERT OR REPLACE INTO composerHeaders
        (composerId, workspaceId, createdAt, lastUpdatedAt, isArchived, isSubagent,
         recency, checkpointAt, subagentTypeName, value)
        VALUES (?, ?, ?, ?, 0, 0, ?, ?, '', ?)
        """,
        (cid, WORKSPACE_ID, head["createdAt"], now, now, head.get("conversationCheckpointLastUpdatedAt") or now, val),
    )


def patch_composer_data(g: sqlite3.Connection, cid: str) -> dict:
    row = g.execute(
        "SELECT value FROM cursorDiskKV WHERE key=?",
        (f"composerData:{cid}",),
    ).fetchone()
    if not row:
        raise SystemExit(f"composerData:{cid} missing")
    doc = json.loads(row[0])
    doc["workspaceIdentifier"] = workspace_identifier()
    doc["status"] = "completed"
    g.execute(
        "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
        (f"composerData:{cid}", json.dumps(doc, separators=(",", ":"))),
    )
    return doc


def build_thread(
    g: sqlite3.Connection,
    cid: str,
    jsonl: Path,
    user_t: dict,
    asst_t: dict,
    min_typed_assistants: int = 5,
) -> tuple[list[dict], str]:
    bubbles = collect_bubbles_from_kv(g, cid)
    asst_with_text = sum(1 for _, b in bubbles if b.get("type") == 2 and bubble_has_display_text(b))
    entries: list[dict] = []
    base_ms = int(time.time() * 1000) - 86_400_000

    if asst_with_text >= min_typed_assistants:
        for bid, b in bubbles:
            text = (b.get("text") or b.get("richText") or "").strip()
            t = int(b.get("type") or 1)
            ms = ms_from_bubble(b, base_ms)
            base_ms = ms + 1
            entries.append(conv_header_entry(bid, t, text, ms, b))
        return entries, "bubbles"

    if not jsonl.is_file():
        raise SystemExit(f"{cid}: no assistant text in bubbles and missing {jsonl}")
    msgs = load_jsonl_messages(jsonl)
    for i, (t, text) in enumerate(msgs):
        ms = base_ms + i * 1000
        tmpl = user_t if t == 1 else asst_t
        bid, b = make_bubble_from_template(tmpl, t, text, ms)
        g.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (f"bubbleId:{cid}:{bid}", json.dumps(b, separators=(",", ":"))),
        )
        entries.append(conv_header_entry(bid, t, text, ms, b))
    return entries, "jsonl"


def hydrate_composer(
    g: sqlite3.Connection,
    cid: str,
    jsonl: Path,
    user_t: dict,
    asst_t: dict,
    head_template: dict,
) -> dict:
    entries, source = build_thread(g, cid, jsonl, user_t, asst_t)
    pages = write_conv_headers(g, cid, entries)
    doc = patch_composer_data(g, cid)
    upsert_head_row(g, cid, doc, head_template)
    return {"composerId": cid, "source": source, "messages": len(entries), "convPages": pages}


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--composer", action="append", dest="composers")
    p.add_argument("--template", default=DEFAULT_TEMPLATE)
    p.add_argument("--global-db", type=Path, default=OLEH_GLOBAL)
    p.add_argument("--transcripts-root", type=Path, default=DOT_CURSOR / "agent-transcripts")
    p.add_argument("--dry-run", action="store_true")
    args = p.parse_args()

    composer_ids = args.composers or list(IMPORTED_COMPOSERS)
    g = connect(args.global_db)
    user_t, asst_t = load_bubble_templates(g, args.template)
    head_template = load_head_template(g)

    if args.dry_run:
        for cid in composer_ids:
            n = g.execute(
                "SELECT count(*) FROM cursorDiskKV WHERE key LIKE ?",
                (f"composerConvHeaders:{cid}:%",
            )).fetchone()[0]
            row = g.execute(
                "SELECT 1 FROM composerHeaders WHERE composerId=?", (cid,)
            ).fetchone()
            print(cid[:8], "convPages", n, "headRow", bool(row))
        return 0

    results = []
    for cid in composer_ids:
        jsonl = args.transcripts_root / cid / f"{cid}.jsonl"
        results.append(hydrate_composer(g, cid, jsonl, user_t, asst_t, head_template))
    g.commit()
    for r in results:
        print(
            f"{r['composerId'][:8]}… {r['messages']} conv entries ({r['source']}), "
            f"{r['convPages']} page(s)"
        )
    print("Cmd+Q Cursor fully, reopen ps4-linux-pro, open thread in Agent sidebar.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
#!/usr/bin/env python3
"""Rebuild Agent composer from agent-transcripts jsonl (Cursor 3.x Agents Window)."""
from __future__ import annotations

import argparse
import base64
import copy
import json
import re
import secrets
import shutil
import sqlite3
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
GLOBAL_DB = Path("/Users/Shared/AppProfiles/Cursor-oleh/User/globalStorage/state.vscdb")
WORKSPACE_DB = Path(
    "/Users/Shared/AppProfiles/Cursor-oleh/User/workspaceStorage"
    "/bd9e17b0d380c1dfae23258e91cead46/state.vscdb"
)
TRANSCRIPTS = Path(
    "/Users/Shared/AppProfiles/dot-cursor-oleh/projects"
    "/Users-Shared-dev-ps4-linux-pro/agent-transcripts"
)
TEMPLATE_CID = "f94d70d5-b9a4-49a8-b868-6dbfcb6a27f3"
ACTIVE_WS = "bd9e17b0d380c1dfae23258e91cead46"
MAC_REPO = "/Users/Shared/dev/ps4-linux-pro"
CONV_PAGE = 220
IMPORTED = (
    "0c7210df-503f-412a-bf5b-d986db64b793",
    "bc0c13b6-bead-4a8f-978b-45a231b3c41e",
    "a98e44e9-6539-4ecd-9635-10ae96c670ac",
)

TAG_RE = re.compile(r"</?[^>]+>")
USER_QUERY_RE = re.compile(r"<user_query>\s*([\s\S]*?)</user_query>", re.I)


def workspace_identifier() -> dict:
    return {
        "id": ACTIVE_WS,
        "uri": {
            "$mid": 1,
            "fsPath": MAC_REPO,
            "external": f"file://{MAC_REPO}",
            "path": MAC_REPO,
            "scheme": "file",
        },
    }


def b64_key() -> str:
    return base64.b64encode(secrets.token_bytes(32)).decode("ascii")


def extract_text(row: dict) -> str:
    parts = row.get("message", {}).get("content") or []
    texts = [p.get("text", "") for p in parts if p.get("type") == "text" and p.get("text")]
    text = "\n".join(texts).strip()
    if text in ("[REDACTED]", ""):
        return ""
    return text


def derive_title(jsonl: Path, fallback: str) -> str:
    for line in jsonl.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        if row.get("role") != "user":
            continue
        text = extract_text(row)
        m = USER_QUERY_RE.search(text)
        if m:
            text = m.group(1)
        text = TAG_RE.sub(" ", text)
        text = re.sub(r"\s+", " ", text).strip()
        if len(text) > 8:
            return text[:80]
    return fallback


def load_root_template(conn: sqlite3.Connection) -> dict:
    row = conn.execute(
        "SELECT value FROM cursorDiskKV WHERE key=?",
        (f"composerData:{TEMPLATE_CID}",),
    ).fetchone()
    if not row:
        raise SystemExit(f"Missing template composer {TEMPLATE_CID}")
    return json.loads(row[0])


def load_bubble_template(conn: sqlite3.Connection) -> dict:
    row = conn.execute(
        """
        SELECT value FROM cursorDiskKV
        WHERE key LIKE 'bubbleId:%' AND value LIKE '%"type":1%'
        LIMIT 1
        """
    ).fetchone()
    if not row:
        raise SystemExit("No type-1 bubble template in DB")
    tpl = json.loads(row[0])
    for key, val in list(tpl.items()):
        if key in ("text", "richText", "bubbleId", "type", "_v"):
            continue
        if isinstance(val, list):
            tpl[key] = []
        elif isinstance(val, dict) and key == "context":
            tpl[key] = {k: [] if isinstance(v, list) else {} for k, v in val.items()}
        elif isinstance(val, dict):
            tpl[key] = {}
    return tpl


def conv_header(bid: str, msg_type: int, ms: int) -> dict:
    created = datetime.fromtimestamp(ms / 1000, tz=timezone.utc).isoformat().replace("+00:00", "Z")
    return {
        "bubbleId": bid,
        "type": msg_type,
        "grouping": {"isRenderable": True, "hasText": True, "toolDisplayComputed": True},
        "createdAt": created,
        "startedAtMs": ms,
        "completedAtMs": ms,
    }


def write_conv_pages(conn: sqlite3.Connection, cid: str, headers: list[dict]) -> None:
    conn.execute("DELETE FROM cursorDiskKV WHERE key LIKE ?", (f"composerConvHeaders:{cid}:%",))
    for i in range(0, len(headers), CONV_PAGE):
        chunk = headers[i : i + CONV_PAGE]
        key = f"composerConvHeaders:{cid}:{i // CONV_PAGE:06d}"
        conn.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (key, json.dumps(chunk, separators=(",", ":"))),
        )


def rebuild_one(
    conn: sqlite3.Connection,
    root_tpl: dict,
    bubble_tpl: dict,
    cid: str,
    jsonl: Path,
    max_lines: int,
    keep_name: str | None,
) -> tuple[int, str]:
    title = keep_name or derive_title(jsonl, cid[:8])
    mtime_ms = int(jsonl.stat().st_mtime * 1000)
    headers: list[dict] = []
    conv_map: dict[str, dict] = {}
    count = 0
    lines = jsonl.read_text(encoding="utf-8", errors="replace").splitlines()
    if max_lines > 0:
        lines = lines[:max_lines]

    for i, line in enumerate(lines):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            continue
        role = row.get("role")
        text = extract_text(row)
        if not text or role not in ("user", "assistant"):
            continue
        bubble_id = str(uuid.uuid4())
        msg_type = 1 if role == "user" else 2
        ms = mtime_ms + i
        bubble = copy.deepcopy(bubble_tpl)
        bubble["_v"] = 3
        bubble["type"] = msg_type
        bubble["bubbleId"] = bubble_id
        bubble["text"] = text[:200_000]
        bubble["richText"] = text[:200_000]
        bubble["createdAt"] = datetime.fromtimestamp(ms / 1000, tz=timezone.utc).isoformat().replace("+00:00", "Z")
        bubble["startedAtMs"] = ms
        bubble["completedAtMs"] = ms
        bkey = f"bubbleId:{cid}:{bubble_id}"
        conn.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (bkey, json.dumps(bubble, separators=(",", ":"))),
        )
        conv_map[bubble_id] = bubble
        headers.append(conv_header(bubble_id, msg_type, ms))
        count += 1

    base = copy.deepcopy(root_tpl)
    for key in (
        "composerId",
        "name",
        "fullConversationHeadersOnly",
        "conversationMap",
        "conversationState",
        "createdAt",
        "lastUpdatedAt",
        "blobEncryptionKey",
        "speculativeSummarizationEncryptionKey",
        "unfinishedRunAt",
        "subtitle",
        "text",
        "richText",
    ):
        base.pop(key, None)

    composer = {
        **base,
        "_v": root_tpl.get("_v", 18),
        "composerId": cid,
        "name": title,
        "richText": "",
        "text": "",
        "hasLoaded": True,
        "fullConversationHeadersOnly": headers,
        "conversationMap": conv_map,
        "status": "completed",
        "unifiedMode": "agent",
        "forceMode": "edit",
        "createdAt": mtime_ms,
        "lastUpdatedAt": mtime_ms,
        "isAgentic": True,
        "workspaceIdentifier": workspace_identifier(),
        "blobEncryptionKey": b64_key(),
        "speculativeSummarizationEncryptionKey": b64_key(),
        "filesChangedCount": 0,
        "totalLinesAdded": 0,
        "totalLinesRemoved": 0,
        "newlyCreatedFiles": [],
        "newlyCreatedFolders": [],
        "originalFileStates": {},
        "generatingBubbleIds": [],
        "subComposerIds": [],
        "subagentComposerIds": [],
    }
    conn.execute(
        "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
        (f"composerData:{cid}", json.dumps(composer, separators=(",", ":"))),
    )
    write_conv_pages(conn, cid, headers)

    head = {
        "type": "head",
        "composerId": cid,
        "name": title,
        "createdAt": mtime_ms,
        "lastUpdatedAt": mtime_ms,
        "unifiedMode": "agent",
        "forceMode": "edit",
        "hasUnreadMessages": False,
        "workspaceIdentifier": workspace_identifier(),
    }
    recency = int(time.time() * 1000)
    conn.execute(
        """
        INSERT OR REPLACE INTO composerHeaders
        (composerId, workspaceId, createdAt, lastUpdatedAt, isArchived,
         isSubagent, recency, checkpointAt, subagentTypeName, value)
        VALUES (?, ?, ?, ?, 0, 0, ?, ?, NULL, ?)
        """,
        (
            cid,
            ACTIVE_WS,
            mtime_ms,
            mtime_ms,
            recency,
            mtime_ms,
            json.dumps(head, separators=(",", ":")),
        ),
    )
    return count, title


def sync_all_composers(conn: sqlite3.Connection) -> int:
    headers = conn.execute(
        "SELECT composerId, value FROM composerHeaders WHERE workspaceId=?",
        (ACTIVE_WS,),
    ).fetchall()
    all_c: list[dict] = []
    for composer_id, raw in headers:
        head = json.loads(raw)
        all_c.append(
            {
                "composerId": composer_id,
                "name": head.get("name", composer_id),
                "createdAt": head.get("createdAt"),
                "lastUpdatedAt": head.get("lastUpdatedAt"),
                "unifiedMode": head.get("unifiedMode", "agent"),
                "forceMode": head.get("forceMode", "edit"),
            }
        )
    wconn = sqlite3.connect(WORKSPACE_DB)
    row = wconn.execute(
        "SELECT value FROM ItemTable WHERE key='composer.composerData'"
    ).fetchone()
    data = json.loads(row[0]) if row else {}
    data["allComposers"] = all_c
    data["hasMigratedComposerData"] = True
    data["hasMigratedMultipleComposers"] = True
    ids = [c["composerId"] for c in all_c]
    data["selectedComposerIds"] = ids
    data["lastFocusedComposerIds"] = ids
    wconn.execute(
        "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)",
        ("composer.composerData", json.dumps(data, separators=(",", ":"))),
    )
    wconn.commit()
    wconn.close()
    return len(all_c)


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--apply", action="store_true")
    p.add_argument("--composer", action="append")
    p.add_argument("--max-lines", type=int, default=0, help="0 = all lines")
    args = p.parse_args()

    targets = args.composer or list(IMPORTED)
    print(f"Target composers: {len(targets)}")
    for cid in targets:
        jl = TRANSCRIPTS / cid / f"{cid}.jsonl"
        print(f"  {cid[:8]}… jsonl", jl.stat().st_size if jl.is_file() else "MISSING")

    if not args.apply:
        print("\nQuit Cursor (Cmd+Q), then re-run with --apply")
        return 0

    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    backup = REPO / f"tmp/backups/cursor-globalStorage-jsonl-rebuild-{stamp}"
    backup.mkdir(parents=True, exist_ok=True)
    for name in ("state.vscdb", "state.vscdb-wal", "state.vscdb-shm"):
        src = GLOBAL_DB.parent / name
        if src.is_file():
            shutil.copy2(src, backup / name)

    conn = sqlite3.connect(GLOBAL_DB)
    conn.execute("PRAGMA busy_timeout=60000")
    root_tpl = load_root_template(conn)
    bubble_tpl = load_bubble_template(conn)

    for cid in targets:
        jsonl = TRANSCRIPTS / cid / f"{cid}.jsonl"
        if not jsonl.is_file():
            print(f"skip {cid}: no jsonl", file=sys.stderr)
            continue
        old = conn.execute(
            "SELECT value FROM cursorDiskKV WHERE key=?", (f"composerData:{cid}",)
        ).fetchone()
        keep_name = json.loads(old[0]).get("name") if old else None
        n, title = rebuild_one(
            conn, root_tpl, bubble_tpl, cid, jsonl, args.max_lines, keep_name
        )
        print(f"rebuilt {cid[:8]}… \"{title}\" ({n} messages)")

    sync_all_composers(conn)
    conn.commit()
    conn.close()
    print(f"Backup: {backup}")
    print("Cmd+Q Cursor, reopen ps4-linux-pro, open thread in Agents sidebar.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
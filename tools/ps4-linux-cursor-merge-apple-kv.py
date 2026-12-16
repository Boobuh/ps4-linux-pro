#!/usr/bin/env python3
"""Export/import Cursor composer KV rows (Apple macOS user → oleh) for ps4-linux-pro."""
from __future__ import annotations

import argparse
import json
import re
import shutil
import sqlite3
import sys
from datetime import datetime, timezone
from pathlib import Path

APPLE_GLOBAL = Path("/Users/Shared/AppProfiles/Cursor-Apple/User/globalStorage/state.vscdb")
APPLE_WS_ROOT = Path("/Users/Shared/AppProfiles/Cursor-Apple/User/workspaceStorage")
OLEH_GLOBAL = Path("/Users/Shared/AppProfiles/Cursor-oleh/User/globalStorage/state.vscdb")
OLEH_WS_ROOT = Path("/Users/Shared/AppProfiles/Cursor-oleh/User/workspaceStorage")
PS4_FOLDER = "/Users/Shared/dev/ps4-linux-pro"
PS4_URI = "file:///Users/Shared/dev/ps4-linux-pro"


def connect(db: Path) -> sqlite3.Connection:
    conn = sqlite3.connect(db, timeout=60)
    conn.execute("PRAGMA busy_timeout=60000")
    return conn


def find_workspace_db(root: Path, folder_fragment: str) -> tuple[Path, str] | None:
    if not root.is_dir():
        return None
    for entry in root.iterdir():
        wj = entry / "workspace.json"
        if not wj.is_file():
            continue
        try:
            text = wj.read_text(encoding="utf-8")
        except OSError:
            continue
        if folder_fragment in text:
            return entry / "state.vscdb", entry.name
    return None


def composer_ids_from_transcripts(transcripts: Path) -> list[str]:
    if not transcripts.is_dir():
        return []
    ids = []
    for child in transcripts.iterdir():
        if child.is_dir() and re.match(r"^[0-9a-f-]{36}$", child.name):
            ids.append(child.name)
    return sorted(ids)


def discover_composer_ids(apple_ws: Path, transcripts: Path) -> list[str]:
    ids = set(composer_ids_from_transcripts(transcripts))
    if apple_ws.is_file():
        row = connect(apple_ws).execute(
            "SELECT value FROM ItemTable WHERE key='composer.composerData'"
        ).fetchone()
        if row:
            meta = json.loads(row[0])
            ids.update(meta.get("selectedComposerIds") or [])
            ids.update(meta.get("lastFocusedComposerIds") or [])
    return sorted(ids)


WORKSPACE_ITEM_KEYS = (
    "composer.composerData",
    "workbench.parts.embeddedAuxBarEditor.state",
    "workbench.backgroundComposer.workspacePersistentData",
    "workbench.backgroundComposer.persistentData",
)


def export_workspace_items(apple_ws: Path, out_json: Path) -> dict:
    conn = connect(apple_ws)
    items: list[dict] = []
    for key in WORKSPACE_ITEM_KEYS:
        row = conn.execute("SELECT value FROM ItemTable WHERE key=?", (key,)).fetchone()
        if row:
            items.append({"key": key, "value": row[0]})
    for row in conn.execute(
        "SELECT key, value FROM ItemTable WHERE value LIKE ?",
        (f"%{PS4_FOLDER}%",),
    ):
        key, val = row
        if any(i["key"] == key for i in items):
            continue
        if "composer" in key.lower() or "composer" in val[:500].lower():
            items.append({"key": key, "value": val})
    payload = {"itemTable": items}
    out_json.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    return payload


def import_workspace_items(manifest_path: Path, oleh_ws: Path, composer_ids: list[str]) -> None:
    if not manifest_path.is_file():
        return
    payload = json.loads(manifest_path.read_text(encoding="utf-8"))
    items = payload.get("itemTable") or []
    w = connect(oleh_ws)
    for item in items:
        key, value = item["key"], item["value"]
        if key == "composer.composerData":
            meta = json.loads(value)
            sel = list(meta.get("selectedComposerIds") or [])
            last = list(meta.get("lastFocusedComposerIds") or [])
            for cid in reversed(composer_ids):
                if cid not in sel:
                    sel.insert(0, cid)
                if cid not in last:
                    last.insert(0, cid)
            meta["selectedComposerIds"] = sel
            meta["lastFocusedComposerIds"] = last
            value = json.dumps(meta, separators=(",", ":"))
        w.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)",
            (key, value),
        )
    w.commit()
    print(f"merged workspace ItemTable keys: {len(items)}")


def export_kv(apple_global: Path, composer_ids: list[str], out_json: Path) -> dict:
    conn = connect(apple_global)
    disk_kv: list[dict] = []
    for cid in composer_ids:
        prefix_rows = conn.execute(
            "SELECT key, value FROM cursorDiskKV WHERE "
            "(key = ? OR key = ? OR key LIKE ? OR key LIKE ?)",
            (
                f"composerData:{cid}",
                f"composerHeader:{cid}",
                f"bubbleId:{cid}:%",
                f"checkpointId:{cid}:%",
            ),
        ).fetchall()
        disk_kv.extend({"key": k, "value": v} for k, v in prefix_rows)
    # workspace-scoped header blobs
    for row in conn.execute(
        "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'composerHeaders:%'"
    ):
        key, val = row
        if any(cid in val for cid in composer_ids) or PS4_FOLDER in val:
            disk_kv.append({"key": key, "value": val})
    manifest = {
        "exportedAt": datetime.now(timezone.utc).isoformat(),
        "composerIds": composer_ids,
        "cursorDiskKV": disk_kv,
    }
    out_json.parent.mkdir(parents=True, exist_ok=True)
    out_json.write_text(json.dumps(manifest, ensure_ascii=False), encoding="utf-8")
    return manifest


def patch_workspace_identifier(value: str, storage_id: str) -> str:
    try:
        doc = json.loads(value)
    except json.JSONDecodeError:
        return value
    doc["workspaceIdentifier"] = {
        "id": storage_id,
        "uri": {
            "$mid": 1,
            "fsPath": PS4_FOLDER,
            "external": PS4_URI,
            "path": PS4_FOLDER,
            "scheme": "file",
        },
    }
    return json.dumps(doc, separators=(",", ":"))


def import_kv(
    manifest_path: Path,
    oleh_global: Path,
    oleh_ws: Path,
    storage_id: str,
) -> None:
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    composer_ids = manifest.get("composerIds") or []
    items = manifest.get("cursorDiskKV") or []
    g = connect(oleh_global)
    merged = 0
    for item in items:
        key = item["key"]
        value = item["value"]
        if key.startswith("composerData:") or key.startswith("composerHeader:"):
            value = patch_workspace_identifier(value, storage_id)
        g.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (key, value),
        )
        merged += 1
    g.commit()

    w = connect(oleh_ws)
    row = w.execute(
        "SELECT value FROM ItemTable WHERE key='composer.composerData'"
    ).fetchone()
    if row:
        meta = json.loads(row[0])
    else:
        meta = {}
    sel = list(meta.get("selectedComposerIds") or [])
    last = list(meta.get("lastFocusedComposerIds") or [])
    for cid in reversed(composer_ids):
        if cid not in sel:
            sel.insert(0, cid)
        if cid not in last:
            last.insert(0, cid)
    meta["selectedComposerIds"] = sel
    meta["lastFocusedComposerIds"] = last
    meta["hasMigratedComposerData"] = True
    meta["hasMigratedMultipleComposers"] = True
    w.execute(
        "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)",
        ("composer.composerData", json.dumps(meta, separators=(",", ":"))),
    )
    w.commit()
    print(f"merged cursorDiskKV rows: {merged}")
    print(f"workspace composers: {len(sel)}")


def cmd_export(staging: Path) -> int:
    transcripts = staging / "agent-transcripts"
    apple_ws = find_workspace_db(APPLE_WS_ROOT, PS4_FOLDER)
    if not apple_ws:
        print("Apple ps4-linux-pro workspace DB not found", file=sys.stderr)
        return 1
    ws_db, ws_id = apple_ws
    ids = discover_composer_ids(ws_db, transcripts)
    if not ids:
        print("No composer ids (open repo in Cursor as Apple?)", file=sys.stderr)
        return 1
    if not APPLE_GLOBAL.is_file():
        print(f"Missing {APPLE_GLOBAL}", file=sys.stderr)
        return 1
    manifest = export_kv(APPLE_GLOBAL, ids, staging / "cursor-disk-kv.json")
    export_workspace_items(ws_db, staging / "cursor-workspace-items.json")
    print(f"exported {len(manifest['cursorDiskKV'])} KV rows for {len(ids)} composers")
    for cid in ids:
        print(" ", cid)
    print(f"apple workspace id: {ws_id}")
    return 0


def cmd_import(staging: Path) -> int:
    manifest_path = staging / "cursor-disk-kv.json"
    if not manifest_path.is_file():
        print(f"Missing {manifest_path} — run export-sqlite-from-apple first", file=sys.stderr)
        return 1
    oleh_ws = find_workspace_db(OLEH_WS_ROOT, PS4_FOLDER)
    if not oleh_ws:
        print("oleh ps4-linux-pro workspace not found — open repo in Cursor once", file=sys.stderr)
        return 1
    _, storage_id = oleh_ws
    if not OLEH_GLOBAL.is_file():
        print(f"Missing {OLEH_GLOBAL}", file=sys.stderr)
        return 1
    backup = OLEH_GLOBAL.with_name(
        f"state.vscdb.bak-ps4-apple-{datetime.now().strftime('%Y%m%d-%H%M%S')}"
    )
    shutil.copy2(OLEH_GLOBAL, backup)
    print(f"backup: {backup}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    composer_ids = manifest.get("composerIds") or []
    import_kv(manifest_path, OLEH_GLOBAL, oleh_ws[0], storage_id)
    import_workspace_items(
        staging / "cursor-workspace-items.json", oleh_ws[0], composer_ids
    )
    print("Quit Cursor if open, then Developer: Reload Window")
    return 0


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("command", choices=["export", "import"])
    p.add_argument(
        "--staging",
        type=Path,
        default=Path(__file__).resolve().parents[1]
        / "docs/cursor-chats/staging/from-Apple",
    )
    args = p.parse_args()
    if args.command == "export":
        return cmd_export(args.staging)
    return cmd_import(args.staging)


if __name__ == "__main__":
    raise SystemExit(main())
#!/usr/bin/env python3
"""Export/import Cursor login (cursorAuth/*) Mac → Linux.

macOS stores tokens as cursor-safe-storage (Keychain). Linux on PS4 uses the basic
store (password "peanuts"). Export decrypts on Mac and re-encrypts for Linux.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import shutil
import sqlite3
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

DEFAULT_MAC_GLOBAL = Path.home() / "Library/Application Support/Cursor/User/globalStorage"
DEFAULT_LINUX_GLOBAL = Path.home() / ".config/Cursor/User/globalStorage"

ITEM_KEY_SQL = """
SELECT key, value FROM ItemTable
WHERE key LIKE 'cursorAuth/%'
   OR key LIKE 'secret://cursorAuth/%'
   OR key LIKE 'cursor.storage.%'
   OR key LIKE 'cursorai/%'
   OR key = 'anysphere.cursor-always-local'
   OR key = 'adminSettings.cached'
   OR key = 'adminSettings.cachedAuthId'
   OR key = 'storage.serviceMachineId'
   OR key = 'cursor.update.sendAuthHeaders'
   OR key = 'src.vs.platform.reactivestorage.browser.reactiveStorageServiceImpl.persistentStorage.applicationUser'
"""

GIT_SECRET = "vscode.git"
MAC_KEYCHAIN_SERVICE = "Cursor Safe Storage"
LINUX_PW = b"peanuts"
LINUX_ITER = 1
MAC_ITER = 1003


def _mac_keychain_password() -> str:
    try:
        return subprocess.check_output(
            ["security", "find-generic-password", "-s", MAC_KEYCHAIN_SERVICE, "-w"],
            text=True,
        ).strip()
    except (OSError, subprocess.CalledProcessError) as e:
        raise SystemExit(f"Mac Keychain '{MAC_KEYCHAIN_SERVICE}' required: {e}") from e


def _aes_cbc_decrypt_v10(blob: bytes, key: bytes) -> str:
    from Crypto.Cipher import AES

    if not blob.startswith(b"v10"):
        raise ValueError(f"expected v10 ciphertext, got {blob[:8]!r}")
    iv = b" " * 16
    pt = AES.new(key, AES.MODE_CBC, iv).decrypt(blob[3:])
    pad = pt[-1]
    if pad < 1 or pad > 16:
        raise ValueError("bad pkcs7 padding")
    return pt[:-pad].decode("utf-8")


def _aes_cbc_encrypt_v10(plaintext: str, password: bytes, iterations: int) -> bytes:
    from Crypto.Cipher import AES

    key = hashlib.pbkdf2_hmac("sha1", password, b"saltysalt", iterations, 16)
    iv = b" " * 16
    data = plaintext.encode("utf-8")
    pad = 16 - (len(data) % 16)
    data += bytes([pad]) * pad
    return b"v10" + AES.new(key, AES.MODE_CBC, iv).encrypt(data)


def _decode_mac_safe_storage(stored: str, mac_password: str) -> str:
    if not stored.startswith("cursor-safe-storage:"):
        return stored
    parts = stored.split(":", 2)
    if len(parts) < 3:
        raise ValueError("bad cursor-safe-storage shape")
    blob = base64.b64decode(parts[2])
    mac_key = hashlib.pbkdf2_hmac(
        "sha1", mac_password.encode(), b"saltysalt", MAC_ITER, 16
    )
    return _aes_cbc_decrypt_v10(blob, mac_key)


def _encode_linux_safe_storage(plaintext: str) -> str:
    if plaintext.startswith("cursor-safe-storage:"):
        return plaintext
    blob = _aes_cbc_encrypt_v10(plaintext, LINUX_PW, LINUX_ITER)
    return "cursor-safe-storage:v1:" + base64.b64encode(blob).decode("ascii")


def _portable_value(value: str, mac_password: str) -> str:
    if not value or not value.startswith("cursor-safe-storage:"):
        return value
    plain = _decode_mac_safe_storage(value, mac_password)
    return _encode_linux_safe_storage(plain)


def connect(db: Path, ro: bool = False) -> sqlite3.Connection:
    uri = f"file:{db}?mode={'ro' if ro else 'rwc'}"
    conn = sqlite3.connect(uri, uri=True, timeout=120)
    conn.execute("PRAGMA busy_timeout=120000")
    return conn


def export_auth(mac_global: Path, out: Path) -> dict:
    db = mac_global / "state.vscdb"
    if not db.is_file():
        raise SystemExit(f"Missing Mac state DB: {db}")
    mac_password = _mac_keychain_password()
    conn = connect(db, ro=True)
    items: list[dict[str, str]] = []
    for key, value in conn.execute(ITEM_KEY_SQL):
        if GIT_SECRET in key:
            continue
        if isinstance(value, str) and "cursor-safe-storage:" in value:
            try:
                value = _portable_value(value, mac_password)
            except Exception as e:
                print(f"warn: skip {key}: {e}", file=sys.stderr)
                continue
        items.append({"key": key, "value": value})
    storage = mac_global / "storage.json"
    storage_text = storage.read_text(encoding="utf-8") if storage.is_file() else None
    machine = mac_global.parent.parent / "machineid"
    machine_text = machine.read_text(encoding="utf-8").strip() if machine.is_file() else None
    payload = {
        "exportedAt": datetime.now(timezone.utc).isoformat(),
        "itemTable": items,
        "storageJson": storage_text,
        "machineId": machine_text,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    print(f"exported {len(items)} ItemTable auth keys → {out}")
    return payload


def import_auth(manifest: Path, linux_global: Path) -> None:
    payload = json.loads(manifest.read_text(encoding="utf-8"))
    items = payload.get("itemTable") or []
    linux_global.mkdir(parents=True, exist_ok=True)
    db = linux_global / "state.vscdb"
    if db.is_file():
        ts = datetime.now().strftime("%Y%m%d-%H%M%S")
        shutil.copy2(db, linux_global / f"state.vscdb.bak-before-auth-{ts}")
    conn = connect(db, ro=False)
    conn.execute(
        "CREATE TABLE IF NOT EXISTS ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)"
    )
    for item in items:
        conn.execute(
            "INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)",
            (item["key"], item["value"]),
        )
    conn.commit()
    try:
        conn.execute("PRAGMA wal_checkpoint(FULL)")
    except sqlite3.Error:
        pass
    n = conn.execute("SELECT count(*) FROM ItemTable WHERE key LIKE 'cursorAuth/%'").fetchone()[0]
    conn.close()
    if n < 1:
        raise SystemExit("import failed: no cursorAuth rows in ItemTable after merge")
    print(f"verified cursorAuth rows: {n}")
    print(f"merged {len(items)} keys into {db}")
    st = payload.get("storageJson")
    if st:
        (linux_global / "storage.json").write_text(st, encoding="utf-8")
        print("wrote storage.json")
    mid = payload.get("machineId")
    if mid:
        machine = linux_global.parent.parent / "machineid"
        machine.parent.mkdir(parents=True, exist_ok=True)
        machine.write_text(mid + "\n", encoding="utf-8")
        print(f"wrote {machine}")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="cmd", required=True)
    e = sub.add_parser("export", help="Mac → JSON manifest")
    e.add_argument("--mac-global", type=Path, default=DEFAULT_MAC_GLOBAL)
    e.add_argument("-o", "--out", type=Path, required=True)
    i = sub.add_parser("import", help="JSON manifest → Linux globalStorage")
    i.add_argument("manifest", type=Path)
    i.add_argument("--linux-global", type=Path, default=DEFAULT_LINUX_GLOBAL)
    args = p.parse_args()
    if args.cmd == "export":
        export_auth(args.mac_global, args.out)
        return 0
    if args.cmd == "import":
        import_auth(args.manifest, args.linux_global)
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
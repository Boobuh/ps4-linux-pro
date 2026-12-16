#!/usr/bin/env swift
// Links archived Cursor chats to the ps4-linux-pro workspace and refreshes repo exports.
import Foundation

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()

let rawTranscript = repoRoot
    .appendingPathComponent("docs/cursor-chats/raw/bc0c13b6-cursor-setup-thread.jsonl")
let composerID = "bc0c13b6-bead-4a8f-978b-45a231b3c41e"
let cursorProjectSlug = "Users-Shared-dev-ps4-linux-pro"
let workspaceFolder = "file:///Users/Shared/dev/ps4-linux-pro"
let workspaceFolderPath = "/Users/Shared/dev/ps4-linux-pro"
let setupWorkspaceFolder = "file:///Users/Shared/dev/cursor-setup"
let setupCursorProjectSlug = "Users-Shared-dev-cursor-setup"
let appleDotCursor = URL(fileURLWithPath: "/Users/Shared/AppProfiles/dot-cursor-Apple")
let stagingFromApple = repoRoot.appendingPathComponent(
    "docs/cursor-chats/staging/from-Apple",
    isDirectory: true
)

struct ComposerMeta: Codable {
    var selectedComposerIds: [String]
    var lastFocusedComposerIds: [String]
    var hasMigratedComposerData: Bool?
    var hasMigratedMultipleComposers: Bool?
}

func usage() -> Never {
    let me = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "ps4-linux-cursor-chats-migrate.swift"
    fputs(
        """
        Usage:
          swift tools/\(me) install-local
            Copy agent transcript into ~/.cursor/projects/\(cursorProjectSlug)/
            and register composer \(composerID) on the ps4-linux-pro workspace (open folder once first).

          swift tools/\(me) status
            Show whether local Cursor project + workspace DB are wired.

          swift tools/\(me) copy-workspace-from-setup
            Copy composer sidebar state from the cursor-setup workspace into ps4-linux-pro
            (workspaceStorage composer keys + agent-transcripts, re-home composer ids).

          swift tools/\(me) export-from-apple [--sudo]
            Copy ps4-linux-pro agent-transcripts from macOS user Apple into staging.
            Log in as Apple, or pass --sudo (admin password) when running as oleh.

          swift tools/\(me) import-from-apple-staging
            Run as oleh after export-from-apple. Merges staged jsonl into your .cursor project
            and registers composer ids on this workspace (then install-local if needed).

          swift tools/\(me) export-sqlite-from-apple [--sudo]
            Export Apple global composerData/headers/bubbles (sidebar needs this, not jsonl alone).

          swift tools/\(me) import-sqlite-from-apple-staging
            Merge staged SQLite KV into oleh Cursor (quit Cursor first).

          swift tools/\(me) hydrate-composers
            Rebuild conversationMap from jsonl/bubbles (run after import; quit Cursor first).

          python3 tools/ps4-linux-cursor-rebuild-from-jsonl.py --apply
            Full Agent-host rebuild from jsonl (use if UI history still empty after hydrate).

        Archived chats live under docs/cursor-chats/ (also in git).
        Cursor does not import sidebar history from git alone — run install-local after opening this repo.

        """,
        stderr
    )
    exit(1)
}

func homeCursorProjects() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cursor/projects/\(cursorProjectSlug)", isDirectory: true)
}

func copyTranscript(to projectDir: URL) throws {
    let destDir = projectDir
        .appendingPathComponent("agent-transcripts/\(composerID)", isDirectory: true)
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
    let destFile = destDir.appendingPathComponent("\(composerID).jsonl")
    if FileManager.default.fileExists(atPath: destFile.path) {
        try FileManager.default.removeItem(at: destFile)
    }
    try FileManager.default.copyItem(at: rawTranscript, to: destFile)
}

func workspaceStorageRoot() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Cursor/User/workspaceStorage", isDirectory: true)
}

func globalStorageDB() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
}

func findWorkspaceDB(for folderURI: String) -> (db: URL, storageId: String)? {
    guard let entries = try? FileManager.default.contentsOfDirectory(
        at: workspaceStorageRoot(),
        includingPropertiesForKeys: nil
    ) else { return nil }
    for entry in entries {
        let ws = entry.appendingPathComponent("workspace.json")
        guard let data = try? Data(contentsOf: ws),
              let text = String(data: data, encoding: .utf8),
              text.contains(folderURI)
        else { continue }
        return (entry.appendingPathComponent("state.vscdb"), entry.lastPathComponent)
    }
    return nil
}

/// Cursor lists chats per workspace; archived threads from cursor-setup must be re-homed here.
func patchGlobalComposerWorkspace(storageId: String) -> Bool {
    let db = globalStorageDB()
    guard FileManager.default.fileExists(atPath: db.path) else { return false }

    // composerData JSON is large; sqlite3 CLI quoting can hang — use Python + busy_timeout.
    let py = """
    import json, sqlite3, sys
    db, cid, sid, folder, uri = sys.argv[1:6]
    conn = sqlite3.connect(db, timeout=30)
    conn.execute("PRAGMA busy_timeout=30000")
    key = f"composerData:{cid}"
    row = conn.execute("SELECT value FROM cursorDiskKV WHERE key=?", (key,)).fetchone()
    if not row:
        sys.exit(1)
    doc = json.loads(row[0])
    doc["workspaceIdentifier"] = {
        "id": sid,
        "uri": {"$mid": 1, "fsPath": folder, "external": uri, "path": folder, "scheme": "file"},
    }
    conn.execute(
        "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
        (key, json.dumps(doc, separators=(",", ":"))),
    )
    conn.commit()
    """
    let (status, _) = runShell(
        "/usr/bin/python3",
        ["-c", py, db.path, composerID, storageId, workspaceFolderPath, workspaceFolder]
    )
    return status == 0
}

func promptMacOSAdminPassword() -> String? {
    let script =
        "display dialog \"Enter your Mac login password (admin).\" "
        + "with title \"ps4-linux: read Apple Cursor chats\" "
        + "default answer \"\" with hidden answer "
        + "buttons {\"Cancel\", \"OK\"} default button \"OK\" "
        + "giving up after 300"
    let (status, out) = runShell("/usr/bin/osascript", ["-e", script, "-e", "text returned of result"])
    let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
    guard status == 0, !trimmed.isEmpty else { return nil }
    return trimmed
}

func runSudoDitto(from src: URL, to dest: URL, password: String) -> (status: Int32, out: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
    task.arguments = ["-S", "/usr/bin/ditto", src.path, dest.path]
    let inPipe = Pipe()
    task.standardInput = inPipe
    let outPipe = Pipe()
    task.standardOutput = outPipe
    task.standardError = outPipe
    do {
        try task.run()
        let line = (password + "\n").data(using: .utf8)!
        inPipe.fileHandleForWriting.write(line)
        try inPipe.fileHandleForWriting.close()
        task.waitUntilExit()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return (task.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    } catch {
        return (127, "\(error)")
    }
}

func runSudoChmod(_ path: String, password: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
    task.arguments = ["-S", "/bin/chmod", "-R", "g+rwX", path]
    let inPipe = Pipe()
    task.standardInput = inPipe
    let outPipe = Pipe()
    task.standardError = outPipe
    task.standardOutput = outPipe
    try? task.run()
    let line = (password + "\n").data(using: .utf8)!
    inPipe.fileHandleForWriting.write(line)
    try? inPipe.fileHandleForWriting.close()
    task.waitUntilExit()
}

@discardableResult
func runShell(_ launchPath: String, _ args: [String]) -> (status: Int32, out: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: launchPath)
    task.arguments = args
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe
    do {
        try task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        return (task.terminationStatus, text)
    } catch {
        return (127, "\(error)")
    }
}

func patchComposerData(db: URL, addIds: [String] = [composerID]) -> Bool {
    let (readStatus, existing) = runShell("/usr/bin/sqlite3", [db.path, "SELECT value FROM ItemTable WHERE key='composer.composerData';"])
    guard readStatus == 0 else { return false }

    let meta: ComposerMeta
    if existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        meta = ComposerMeta(
            selectedComposerIds: addIds,
            lastFocusedComposerIds: addIds,
            hasMigratedComposerData: true,
            hasMigratedMultipleComposers: true
        )
    } else if let data = existing.data(using: .utf8),
              var decoded = try? JSONDecoder().decode(ComposerMeta.self, from: data) {
        for cid in addIds.reversed() {
            if !decoded.selectedComposerIds.contains(cid) {
                decoded.selectedComposerIds.insert(cid, at: 0)
            }
            if !decoded.lastFocusedComposerIds.contains(cid) {
                decoded.lastFocusedComposerIds.insert(cid, at: 0)
            }
        }
        decoded.hasMigratedComposerData = true
        decoded.hasMigratedMultipleComposers = true
        meta = decoded
    } else {
        meta = ComposerMeta(
            selectedComposerIds: addIds,
            lastFocusedComposerIds: addIds,
            hasMigratedComposerData: true,
            hasMigratedMultipleComposers: true
        )
    }

    guard let encoded = try? JSONEncoder().encode(meta),
          let json = String(data: encoded, encoding: .utf8)
    else { return false }

    let sql = "INSERT OR REPLACE INTO ItemTable (key, value) VALUES ('composer.composerData', '\(json.replacingOccurrences(of: "'", with: "''"))');"
    let (writeStatus, _) = runShell("/usr/bin/sqlite3", [db.path, sql])
    return writeStatus == 0
}

func cmdStatus() {
    let projectDir = homeCursorProjects()
    let transcript = projectDir
        .appendingPathComponent("agent-transcripts/\(composerID)/\(composerID).jsonl")
    print("repo raw transcript:", rawTranscript.path, FileManager.default.fileExists(atPath: rawTranscript.path) ? "ok" : "MISSING")
    print("local agent transcript:", transcript.path, FileManager.default.fileExists(atPath: transcript.path) ? "ok" : "missing")
    if let ws = findWorkspaceDB(for: workspaceFolder) {
        print("workspace state.vscdb:", ws.db.path, "found (id \(ws.storageId))")
        let (_, value) = runShell("/usr/bin/sqlite3", [ws.db.path, "SELECT value FROM ItemTable WHERE key='composer.composerData';"])
        print("composer.composerData:", value.trimmingCharacters(in: .whitespacesAndNewlines))
    } else {
        print("workspace state.vscdb: not found — open \(repoRoot.path) in Cursor once, then re-run install-local")
    }

    let globalDB = globalStorageDB()
    let py = """
    import json, sqlite3, sys
    db, cid = sys.argv[1], sys.argv[2]
    conn = sqlite3.connect(db, timeout=5)
    row = conn.execute("SELECT value FROM cursorDiskKV WHERE key=?", (f"composerData:{cid}",)).fetchone()
    if not row:
        print("missing")
    else:
        wid = json.loads(row[0]).get("workspaceIdentifier") or {}
        print(wid.get("id", "nil"))
    """
    let (_, widOut) = runShell("/usr/bin/python3", ["-c", py, globalDB.path, composerID])
    print("global workspaceIdentifier.id:", widOut.trimmingCharacters(in: .whitespacesAndNewlines))
}

func cmdCopyWorkspaceFromSetup() throws {
    guard let setupWS = findWorkspaceDB(for: setupWorkspaceFolder),
          let ps4WS = findWorkspaceDB(for: workspaceFolder)
    else {
        fputs("Open cursor-setup and ps4-linux-pro in Cursor once so both workspace DBs exist.\n", stderr)
        exit(1)
    }

    let py = """
    import json, sqlite3, shutil, sys
    from pathlib import Path

    setup_db, ps4_db, global_db = map(Path, sys.argv[1:4])
    ps4_id, ps4_folder, ps4_uri = sys.argv[4:7]
    setup_transcripts, ps4_transcripts = map(Path, sys.argv[7:9])

    force_keys = [
        "composer.composerData",
        "workbench.parts.embeddedAuxBarEditor.state",
        "workbench.backgroundComposer.workspacePersistentData",
    ]

    def connect(path):
        conn = sqlite3.connect(path, timeout=30)
        conn.execute("PRAGMA busy_timeout=30000")
        return conn

    setup_c = connect(setup_db)
    ps4_c = connect(ps4_db)
    copied = []
    for key in force_keys:
        row = setup_c.execute("SELECT value FROM ItemTable WHERE key=?", (key,)).fetchone()
        if not row:
            continue
        val = row[0]
        if key == "workbench.backgroundComposer.workspacePersistentData":
            val = val.replace("/Users/Shared/dev/cursor-setup", ps4_folder)
        ps4_c.execute("INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)", (key, val))
        copied.append(key)

    for row in setup_c.execute(
        "SELECT key, value FROM ItemTable WHERE value LIKE ? OR value LIKE ?",
        ("%bc0c13b6-bead-4a8f-978b-45a231b3c41e%", "%a98e44e9-6539-4ecd-9635-10ae96c670ac%"),
    ):
        key, val = row
        if key in copied:
            continue
        val = val.replace("/Users/Shared/dev/cursor-setup", ps4_folder)
        ps4_c.execute("INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)", (key, val))
        copied.append(key)
    ps4_c.commit()

    meta = json.loads(
        ps4_c.execute("SELECT value FROM ItemTable WHERE key='composer.composerData'").fetchone()[0]
    )
    composer_ids = list(
        dict.fromkeys(meta.get("selectedComposerIds", []) + meta.get("lastFocusedComposerIds", []))
    )
    g = connect(global_db)
    wid = {
        "id": ps4_id,
        "uri": {
            "$mid": 1,
            "fsPath": ps4_folder,
            "external": ps4_uri,
            "path": ps4_folder,
            "scheme": "file",
        },
    }
    for cid in composer_ids:
        key = f"composerData:{cid}"
        row = g.execute("SELECT value FROM cursorDiskKV WHERE key=?", (key,)).fetchone()
        if not row:
            continue
        doc = json.loads(row[0])
        doc["workspaceIdentifier"] = wid
        g.execute(
            "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
            (key, json.dumps(doc, separators=(",", ":"))),
        )
    g.commit()
    print("copied", len(copied), "workspace keys; re-homed", len(composer_ids), "composers")

    if setup_transcripts.is_dir():
        ps4_transcripts.mkdir(parents=True, exist_ok=True)
        for child in setup_transcripts.iterdir():
            dest = ps4_transcripts / child.name
            if child.is_dir():
                shutil.copytree(child, dest, dirs_exist_ok=True)
            else:
                shutil.copy2(child, dest)
    """
    let setupTranscripts = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cursor/projects/\(setupCursorProjectSlug)/agent-transcripts", isDirectory: true)
    let ps4Transcripts = homeCursorProjects().appendingPathComponent("agent-transcripts", isDirectory: true)

    let (status, out) = runShell(
        "/usr/bin/python3",
        [
            "-c", py,
            setupWS.db.path,
            ps4WS.db.path,
            globalStorageDB().path,
            ps4WS.storageId,
            workspaceFolderPath,
            workspaceFolder,
            setupTranscripts.path,
            ps4Transcripts.path,
        ]
    )
    print(out.trimmingCharacters(in: .whitespacesAndNewlines))
    guard status == 0 else {
        fputs("copy-workspace-from-setup failed\n", stderr)
        exit(1)
    }
    print("Reload Cursor window (Developer: Reload Window). Quit Cursor first if the list still ignores the copy.")
}

func appleProjectTranscripts() -> URL {
    appleDotCursor
        .appendingPathComponent("projects/\(cursorProjectSlug)/agent-transcripts", isDirectory: true)
}

func listComposerIds(in transcriptsRoot: URL) -> [String] {
    guard let kids = try? FileManager.default.contentsOfDirectory(
        at: transcriptsRoot,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: [.skipsHiddenFiles]
    ) else { return [] }
    return kids.compactMap { url -> String? in
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let name = url.lastPathComponent
        guard name.contains("-") else { return nil }
        return name
    }.sorted()
}

func copyTranscriptsTree(from source: URL, to dest: URL) throws -> [String] {
    let fm = FileManager.default
    try fm.createDirectory(at: dest, withIntermediateDirectories: true)
    var copied: [String] = []
    for cid in listComposerIds(in: source) {
        let srcDir = source.appendingPathComponent(cid, isDirectory: true)
        let srcFile = srcDir.appendingPathComponent("\(cid).jsonl")
        guard fm.fileExists(atPath: srcFile.path) else { continue }
        let dstDir = dest.appendingPathComponent(cid, isDirectory: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        let dstFile = dstDir.appendingPathComponent("\(cid).jsonl")
        if fm.fileExists(atPath: dstFile.path) {
            try fm.removeItem(at: dstFile)
        }
        try fm.copyItem(at: srcFile, to: dstFile)
        copied.append(cid)
    }
    return copied
}

func syncRawExports(stagingTranscripts: URL) throws {
    let rawDir = repoRoot.appendingPathComponent("docs/cursor-chats/raw", isDirectory: true)
    try FileManager.default.createDirectory(at: rawDir, withIntermediateDirectories: true)
    let fm = FileManager.default
    for cid in listComposerIds(in: stagingTranscripts) {
        let src = stagingTranscripts.appendingPathComponent("\(cid)/\(cid).jsonl")
        let dest = rawDir.appendingPathComponent("\(cid)-thread.jsonl")
        let srcSize = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.int64Value ?? 0
        let destSize: Int64
        if fm.fileExists(atPath: dest.path) {
            destSize = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
        } else {
            destSize = 0
        }
        if srcSize > destSize {
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: src, to: dest)
            print("raw export:", dest.lastPathComponent, "←", cid, "(\(srcSize) bytes)")
        }
    }
}

func canReadAppleTranscripts() -> Bool {
    FileManager.default.isReadableFile(atPath: appleProjectTranscripts().path)
}

func cmdExportFromApple(useSudo: Bool) throws {
    let user = NSUserName()
    let src = appleProjectTranscripts()
    if !canReadAppleTranscripts() {
        if useSudo {
            guard let password = promptMacOSAdminPassword() else {
                fputs("Password prompt cancelled.\n", stderr)
                exit(1)
            }
            let dest = stagingFromApple.appendingPathComponent("agent-transcripts", isDirectory: true)
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            let (status, out) = runSudoDitto(from: src, to: dest, password: password)
            guard status == 0 else {
                fputs("sudo ditto failed (wrong password or no access):\n\(out)\n", stderr)
                exit(1)
            }
            runSudoChmod(stagingFromApple.path, password: password)
            guard canReadAppleTranscripts() || FileManager.default.fileExists(atPath: dest.path) else {
                fputs("After sudo, still no transcripts at \(dest.path)\n", stderr)
                exit(1)
            }
            let ids = listComposerIds(in: dest)
            guard !ids.isEmpty else {
                fputs("Apple has no ps4-linux-pro jsonl at \(src.path)\n", stderr)
                exit(1)
            }
            let manifest: [String: Any] = [
                "exportedAt": ISO8601DateFormatter().string(from: Date()),
                "macOSUser": "Apple",
                "exportedBy": user,
                "viaSudo": true,
                "composerIds": ids,
                "source": src.path,
            ]
            let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            try manifestData.write(to: stagingFromApple.appendingPathComponent("manifest.json"))
            print("Exported (sudo)", ids.count, "composer transcript(s) →", stagingFromApple.path)
            for cid in ids { print(" ", cid) }
            print("Run: swift tools/ps4-linux-cursor-chats-migrate.swift import-from-apple-staging")
            return
        }
        fputs(
            """
            Cannot read Apple's Cursor data as '\(user)' (\(appleDotCursor.path) is mode 700).

            Either fast user switch to **Apple** and run export-from-apple, or as oleh:
              swift tools/ps4-linux-cursor-chats-migrate.swift export-from-apple --sudo

            """,
            stderr
        )
        exit(1)
    }
    guard FileManager.default.fileExists(atPath: src.path) else {
        fputs("No agent-transcripts at \(src.path) — open ps4-linux-pro in Cursor as Apple first.\n", stderr)
        exit(1)
    }
    let dest = stagingFromApple.appendingPathComponent("agent-transcripts", isDirectory: true)
    let ids = try copyTranscriptsTree(from: src, to: dest)
    guard !ids.isEmpty else {
        fputs("No *.jsonl transcripts found under \(src.path)\n", stderr)
        exit(1)
    }
    let manifest: [String: Any] = [
        "exportedAt": ISO8601DateFormatter().string(from: Date()),
        "macOSUser": user,
        "composerIds": ids,
        "source": src.path,
    ]
    let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
    let manifestURL = stagingFromApple.appendingPathComponent("manifest.json")
    try manifestData.write(to: manifestURL)
    _ = runShell("/bin/chmod", ["-R", "g+rwX", stagingFromApple.path])
    print("Exported", ids.count, "composer transcript(s) →", stagingFromApple.path)
    for cid in ids { print(" ", cid) }
    print("On user oleh: swift tools/ps4-linux-cursor-chats-migrate.swift import-from-apple-staging")
}

func cmdImportFromAppleStaging() throws {
    let src = stagingFromApple.appendingPathComponent("agent-transcripts", isDirectory: true)
    guard FileManager.default.fileExists(atPath: src.path) else {
        fputs(
            "Missing \(src.path). Run export-from-apple while logged in as Apple first.\n",
            stderr
        )
        exit(1)
    }
    let dest = homeCursorProjects().appendingPathComponent("agent-transcripts", isDirectory: true)
    let ids = try copyTranscriptsTree(from: src, to: dest)
    guard !ids.isEmpty else {
        fputs("Staging folder has no transcripts.\n", stderr)
        exit(1)
    }
    print("Copied", ids.count, "transcript(s) →", dest.path)
    try syncRawExports(stagingTranscripts: src)

    if let ws = findWorkspaceDB(for: workspaceFolder) {
        if patchComposerData(db: ws.db, addIds: ids) {
            print("Updated composer.composerData with", ids.count, "id(s)")
        } else {
            fputs("Could not update composer.composerData\n", stderr)
            exit(1)
        }
        var homed = 0
        for cid in ids {
            let py = """
            import json, sqlite3, sys
            db, cid, sid, folder, uri = sys.argv[1:6]
            conn = sqlite3.connect(db, timeout=30)
            conn.execute("PRAGMA busy_timeout=30000")
            key = f"composerData:{cid}"
            row = conn.execute("SELECT value FROM cursorDiskKV WHERE key=?", (key,)).fetchone()
            if not row:
                sys.exit(1)
            doc = json.loads(row[0])
            doc["workspaceIdentifier"] = {
                "id": sid,
                "uri": {"$mid": 1, "fsPath": folder, "external": uri, "path": folder, "scheme": "file"},
            }
            conn.execute(
                "INSERT OR REPLACE INTO cursorDiskKV (key, value) VALUES (?, ?)",
                (key, json.dumps(doc, separators=(",", ":"))),
            )
            conn.commit()
            """
            let (status, _) = runShell(
                "/usr/bin/python3",
                ["-c", py, globalStorageDB().path, cid, ws.storageId, workspaceFolderPath, workspaceFolder]
            )
            if status == 0 { homed += 1 }
        }
        print("Re-homed global composerData for", homed, "of", ids.count, "composer(s)")
    } else {
        print("Open ps4-linux-pro in Cursor, then re-run import-from-apple-staging or install-local.")
    }
    print("Developer: Reload Window when Cursor is open.")
}

let mergeAppleKVPy = repoRoot.appendingPathComponent("tools/ps4-linux-cursor-merge-apple-kv.py")

func runSudoShell(_ args: [String], password: String) -> (status: Int32, out: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
    task.arguments = ["-S"] + args
    let inPipe = Pipe()
    task.standardInput = inPipe
    let outPipe = Pipe()
    task.standardOutput = outPipe
    task.standardError = outPipe
    do {
        try task.run()
        inPipe.fileHandleForWriting.write((password + "\n").data(using: .utf8)!)
        try inPipe.fileHandleForWriting.close()
        task.waitUntilExit()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return (task.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    } catch {
        return (127, "\(error)")
    }
}

func cmdExportSqliteFromApple(useSudo: Bool) {
    guard FileManager.default.isReadableFile(atPath: "/Users/Shared/AppProfiles/Cursor-Apple/User/globalStorage/state.vscdb")
        || useSudo
    else {
        fputs("Pass --sudo to read Apple state.vscdb, or run as user Apple.\n", stderr)
        exit(1)
    }
    let args = ["/usr/bin/python3", mergeAppleKVPy.path, "export", "--staging", stagingFromApple.path]
    if useSudo {
        guard let password = promptMacOSAdminPassword() else {
            fputs("Password prompt cancelled.\n", stderr)
            exit(1)
        }
        let (status, out) = runSudoShell(args, password: password)
        print(out.trimmingCharacters(in: .whitespacesAndNewlines))
        guard status == 0 else { exit(1) }
        runSudoChmod(stagingFromApple.path, password: password)
    } else {
        let (status, out) = runShell("/usr/bin/python3", Array(args.dropFirst()))
        print(out.trimmingCharacters(in: .whitespacesAndNewlines))
        guard status == 0 else { exit(1) }
    }
    print("Next: quit Cursor, then: swift tools/ps4-linux-cursor-chats-migrate.swift import-sqlite-from-apple-staging")
}

func cmdImportSqliteFromAppleStaging() {
    fputs("Quit Cursor (Cmd+Q) before import so state.vscdb is not locked.\n", stderr)
    let (status, out) = runShell(
        "/usr/bin/python3",
        [mergeAppleKVPy.path, "import", "--staging", stagingFromApple.path]
    )
    print(out.trimmingCharacters(in: .whitespacesAndNewlines))
    guard status == 0 else { exit(1) }
}

func cmdHydrateComposers() {
    fputs("Quit Cursor (Cmd+Q) before hydrate.\n", stderr)
    let py = repoRoot.appendingPathComponent("tools/ps4-linux-cursor-hydrate-composers.py")
    let (status, out) = runShell(
        "/usr/bin/python3",
        [py.path]
    )
    print(out.trimmingCharacters(in: .whitespacesAndNewlines))
    guard status == 0 else { exit(1) }
}

func cmdInstallLocal() throws {
    guard FileManager.default.fileExists(atPath: rawTranscript.path) else {
        fputs("Missing \(rawTranscript.path)\n", stderr)
        exit(1)
    }
    let projectDir = homeCursorProjects()
    try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
    try copyTranscript(to: projectDir)
    print("Copied agent transcript → \(projectDir.path)")

    if let ws = findWorkspaceDB(for: workspaceFolder) {
        if patchGlobalComposerWorkspace(storageId: ws.storageId) {
            print("Re-homed global composerData workspaceIdentifier → \(ws.storageId) (\(workspaceFolderPath))")
        } else {
            fputs("Warning: could not update global composerData workspaceIdentifier (chat may stay on cursor-setup)\n", stderr)
        }
        if patchComposerData(db: ws.db) {
            print("Updated composer.composerData in \(ws.db.path)")
        } else {
            fputs("Could not update composer.composerData\n", stderr)
            exit(1)
        }
        print("Reload Cursor window (Developer: Reload Window) if the chat list is still empty.")
        print("If a thread appears but will not open, read docs/cursor-chats/README.md (Cursor 3.x composer hydration).")
    } else {
        print("Workspace DB not created yet. Open this repo in Cursor, then run install-local again.")
    }
}

guard CommandLine.arguments.count >= 2 else { usage() }
switch CommandLine.arguments[1] {
case "install-local":
    do { try cmdInstallLocal() } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
case "status":
    cmdStatus()
case "copy-workspace-from-setup":
    do { try cmdCopyWorkspaceFromSetup() } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
case "export-from-apple":
    let sudo = CommandLine.arguments.contains("--sudo")
    do { try cmdExportFromApple(useSudo: sudo) } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
case "import-from-apple-staging":
    do { try cmdImportFromAppleStaging() } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
case "export-sqlite-from-apple":
    cmdExportSqliteFromApple(useSudo: CommandLine.arguments.contains("--sudo"))
case "import-sqlite-from-apple-staging":
    cmdImportSqliteFromAppleStaging()
case "hydrate-composers":
    cmdHydrateComposers()
default:
    usage()
}

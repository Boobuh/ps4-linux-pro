import Foundation

public struct ParamSfoFields: Equatable {
    public var appVer: String?
    public var version: String?
    public var titleID: String?
    public var category: String?

    public init(appVer: String? = nil, version: String? = nil, titleID: String? = nil, category: String? = nil) {
        self.appVer = appVer
        self.version = version
        self.titleID = titleID
        self.category = category
    }
}

public enum PkgInspector {
    public static func parseSfoListentries(_ output: String) -> ParamSfoFields {
        var fields = ParamSfoFields()
        for line in output.split(separator: "\n") {
            let s = String(line)
            if s.contains("APP_VER :") {
                fields.appVer = sfoValue(s)
            } else if s.contains("VERSION :"), !s.contains("APP_VER") {
                fields.version = sfoValue(s)
            } else if s.contains("TITLE_ID :") {
                fields.titleID = sfoValue(s)
            } else if s.contains("CATEGORY :") {
                fields.category = sfoValue(s)
            }
        }
        return fields
    }

    private static func sfoValue(_ line: String) -> String? {
        guard let eq = line.range(of: " = ") else { return nil }
        return String(line[eq.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    public static func validateParam(
        fields: ParamSfoFields,
        expectedAppVer: String,
        expectedMaster: String
    ) -> [String] {
        var errors: [String] = []
        guard fields.appVer != nil else {
            errors.append("APP_VER missing from param.sfo")
            return errors
        }
        if fields.appVer != expectedAppVer {
            errors.append("APP_VER mismatch: got \(fields.appVer ?? "nil"), want \(expectedAppVer)")
        }
        if fields.version != expectedMaster {
            errors.append("VERSION mismatch: got \(fields.version ?? "nil"), want \(expectedMaster)")
        }
        if fields.titleID != TitleConstants.titleID {
            errors.append("TITLE_ID mismatch: got \(fields.titleID ?? "nil")")
        }
        if let app = fields.appVer, let ver = fields.version, app != ver {
            errors.append("APP_VER and VERSION should match for GoldHEN homebrew (got APP \(app), VERSION \(ver))")
        }
        if let app = fields.appVer, !PkgVersioning.appVerFitsParamSfo(app) {
            errors.append("APP_VER too long for param.sfo: \(app)")
        }
        return errors
    }

    /// PkgTool.Core is a .NET single-file bundle that extracts itself to a cache dir. The default
    /// ($TMPDIR/.net) gets emptied by the macOS temp cleaner while the dir name stays, and .NET then
    /// fails with "The application to execute does not exist" (lint 2026-12-23). Use a stable cache
    /// under ~/Library/Caches and, if an extract was still lost, wipe it and retry once.
    public static func dotnetExtractDir() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("ps4-linux-pro/dotnet-bundle", isDirectory: true)
    }

    public static func isLostDotnetExtract(_ output: String) -> Bool {
        output.contains("The application to execute does not exist")
    }

    public static func runPkgTool(_ tool: URL, args: [String]) throws -> String {
        let extract = dotnetExtractDir()
        try? FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
        var (status, out) = try runOnce(tool, args: args, extractDir: extract)
        if status != 0, isLostDotnetExtract(out) {
            try? FileManager.default.removeItem(at: extract)
            try? FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
            (status, out) = try runOnce(tool, args: args, extractDir: extract)
        }
        if status != 0 {
            throw NSError(
                domain: "PkgInspector", code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: out.isEmpty ? "PkgTool failed" : out]
            )
        }
        return out
    }

    private static func runOnce(_ tool: URL, args: [String], extractDir: URL) throws -> (Int32, String) {
        let task = Process()
        task.executableURL = tool
        task.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["DOTNET_BUNDLE_EXTRACT_BASE_DIR"] = extractDir.path
        task.environment = env
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        // Read before waiting: a full pipe would block the tool and deadlock waitUntilExit.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    public static func extractParamSfo(from pkg: URL, pkgTool: URL, workDir: URL) throws -> URL {
        let tmpSfo = workDir.appendingPathComponent("param.sfo")
        _ = try runPkgTool(pkgTool, args: ["pkg_extractentry", pkg.path, "9", tmpSfo.path])
        return tmpSfo
    }
}

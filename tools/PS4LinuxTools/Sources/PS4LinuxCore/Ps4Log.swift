import Foundation

/// Unified PS4 Linux log format — matches Orbis `Ps4Log.c` and shell `ps4_boot_log`.
///
/// Line: `[YYYY-MM-DD HH:MM:SS] [stage] message`
///
/// Mac tools write to stderr by default; set `PS4_LOG_FILE` to also append to a file
/// (use the console SoT path only when mounting/copying that file intentionally).
public enum Ps4LogLevel: String {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
}

public enum Ps4Log {
    /// Default stage for tool/sync scripts.
    public static var defaultStage = "tool"

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    public static func sotPathHint() -> String {
        "/ps4hdd/system/boot/ps4-boot.log"
    }

    public static func write(
        _ message: String,
        stage: String? = nil,
        level: Ps4LogLevel = .info,
        file: String? = nil,
        line: Int? = nil
    ) {
        let st = (stage?.isEmpty == false) ? stage! : defaultStage
        let ts = stampFormatter.string(from: Date())
        var body = message
        switch level {
        case .info:
            break
        case .warn, .error:
            if let file, let line, line > 0 {
                body = "\(level.rawValue) \(file):\(line): \(message)"
            } else {
                body = "\(level.rawValue) \(message)"
            }
        }
        if level == .info, let file, let line, line > 0 {
            body = "\(file):\(line): \(message)"
        }
        let lineOut = "[\(ts)] [\(st)] \(body)"
        fputs(lineOut + "\n", stderr)
        if let path = ProcessInfo.processInfo.environment["PS4_LOG_FILE"], !path.isEmpty {
            append(lineOut, to: path)
        }
    }

    public static func info(_ message: String, stage: String? = nil) {
        write(message, stage: stage, level: .info)
    }

    public static func warn(_ message: String, stage: String? = nil, file: String = #fileID, line: Int = #line) {
        write(message, stage: stage, level: .warn, file: file, line: line)
    }

    public static func error(_ message: String, stage: String? = nil, file: String = #fileID, line: Int = #line) {
        write(message, stage: stage, level: .error, file: file, line: line)
    }

    private static func append(_ line: String, to path: String) {
        let url = URL(fileURLWithPath: path)
        let data = (line + "\n").data(using: .utf8) ?? Data()
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: data)
            return
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}

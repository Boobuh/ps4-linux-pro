import Foundation

/// Mac sync must not stomp a console size SoT (e.g. 160) with the default 100.
public enum SyncInstallGbLogic {
    public static let fallbackGB = 100
    public static let minGB = 50
    public static let maxGB = 900

    public static func parseGB(_ text: String) -> Int? {
        let digits = text.filter(\.isNumber)
        guard let n = Int(digits), n >= minGB, n <= maxGB else { return nil }
        return n
    }

    /// Explicit `--install-gb` wins. Otherwise take MAX of console stamps, then local file, then 100.
    public static func resolve(explicitGB: Int?, consoleTexts: [String], localText: String?) -> Int {
        if let explicitGB, explicitGB >= minGB {
            return min(explicitGB, maxGB)
        }
        var best = 0
        for text in consoleTexts {
            if let n = parseGB(text) {
                best = max(best, n)
            }
        }
        if best >= minGB {
            return best
        }
        if let localText, let n = parseGB(localText) {
            return n
        }
        return fallbackGB
    }
}

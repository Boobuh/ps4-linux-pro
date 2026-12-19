import Foundation

/// Mirrors app `InitramfsSelect::RequiredIdFor` / sovereignty gates.
public enum InitramfsSovereigntyLogic {
    public static let baikalId = "baikal-multislot"
    public static let aeoliaId = "aeolia-belize"

    public static let baikalKernels: Set<String> = [
        "neocine-1.1-mts-cec",
        "neocine-1.1-mts",
        "feernt-5.4.247-neocine",
        "feernt-5.4.247-baikal-mt76",
        "feernt-5.4.247-baikal-dfaus",
    ]

    public static let aeoliaKernels: Set<String> = [
        "feernt-6.15.4-crashnt-4.8.3",
        "feernt-5.15.15-obsidianx-4.0",
    ]

    public static func requiredId(southbridgeBaikal: Bool, kernelId: String, mappedId: String?) -> String {
        if let mappedId, !mappedId.isEmpty, compatible(id: mappedId, southbridgeBaikal: southbridgeBaikal, kernelId: kernelId) {
            return mappedId
        }
        if southbridgeBaikal {
            return baikalId
        }
        if aeoliaKernels.contains(kernelId) || !southbridgeBaikal {
            return aeoliaId
        }
        return baikalId
    }

    public static func compatible(id: String, southbridgeBaikal: Bool, kernelId: String) -> Bool {
        if id == baikalId {
            return southbridgeBaikal && (kernelId.isEmpty || baikalKernels.contains(kernelId))
        }
        if id == aeoliaId {
            return !southbridgeBaikal && (kernelId.isEmpty || aeoliaKernels.contains(kernelId))
        }
        return false
    }

    public static func bytesMatch(active: String, namedVariant: String?) -> Bool {
        guard let namedVariant, !namedVariant.isEmpty else { return true }
        return active == namedVariant
    }

    /// `/user` blocks launch only when the title can read that mirror and the bytes differ.
    /// An unreadable `/user/system/boot` slot is the Orbis sandbox, not a mismatch.
    public static func userSlotBlocksLaunch(userReadable: Bool, bytesMatch: Bool) -> Bool {
        userReadable && !bytesMatch
    }

    public static func displayToken(verboseBoot: Bool) -> String {
        verboseBoot ? "logs" : "animation"
    }
}

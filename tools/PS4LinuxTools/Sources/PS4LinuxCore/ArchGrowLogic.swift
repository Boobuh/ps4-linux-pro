import Foundation

/// Pure decisions for offline Arch.img grow (100→150 etc.).
/// Mirrors `LinuxBootConfig::WriteGrowPartitionFlag` + `ps4-e2fsck-arch.sh` math.
public enum ArchGrowLogic {
    /// Durable desired size (GB) — NEVER unlink on grow success.
    /// `/data` first: Orbis title sandbox often cannot open `/user/system/boot`.
    public static let orbisSizeSoTPaths: [String] = [
        "/data/linux/boot/ps4-arch-size-gb",
        "/user/system/boot/ps4-arch-size-gb",
    ]

    /// Legacy one-shot grow flag (cleared after verified grow).
    public static let orbisGrowFlagPaths: [String] = [
        "/data/linux/boot/ps4-arch-grow-gb",
        "/user/system/boot/ps4-arch-grow-gb",
    ]

    /// Durable grow verdict — `/data` first (Orbis sandbox).
    public static let orbisGrowStatusPaths: [String] = [
        "/data/linux/boot/ps4-arch-grow-status",
        "/user/system/boot/ps4-arch-grow-status",
    ]

    /// Initramfs read order: Orbis-writable /ps4hdd/data/linux/boot/* FIRST, then /data, then /ps4hdd/system/boot.
    /// Initramfs scans all and takes max GB (never early-break on stale smaller size SoT).
    public static let initramfsGrowFlagPaths: [String] = [
        "/ps4hdd/data/linux/boot/ps4-arch-grow-gb",
        "/ps4hdd/data/linux/boot/ps4-arch-size-gb",
        "/ps4hdd/data/linux/boot/ps4-install-gb.txt",
        "/data/linux/boot/ps4-arch-grow-gb",
        "/data/linux/boot/ps4-arch-size-gb",
        "/data/linux/boot/ps4-install-gb.txt",
        "/ps4hdd/system/boot/ps4-arch-grow-gb",
        "/ps4hdd/system/boot/ps4-arch-size-gb",
        "/ps4hdd/system/boot/ps4-install-gb.txt",
    ]

    public enum GrowState: Equatable {
        case unknown
        case done
        case needed
        case failed
        case running
        case skipAlready
    }

    public struct GrowStatusInfo: Equatable {
        public var state: GrowState = .unknown
        public var imgGb: Int = 0
        public var targetGb: Int = 0

        public init(state: GrowState = .unknown, imgGb: Int = 0, targetGb: Int = 0) {
            self.state = state
            self.imgGb = imgGb
            self.targetGb = targetGb
        }

        public var isComplete: Bool {
            state == .done || state == .skipAlready
        }
    }

    /// Extra free space required beyond the sparse add (matches e2fsck-arch).
    public static let freeSpaceHeadroomMb = 10 * 1024

    /// Default post-UFS watchdog; grow boots need a longer budget.
    public static let watchdogSecDefault = 300
    public static let watchdogSecWhenGrowArmed = 900

    public enum FlagAction: Equatable {
        case unlink
        case write(gb: Int)
    }

    /// Same rules as C++ `WriteGrowPartitionFlag`.
    public static func growFlagAction(currentGb: Int, targetGb: Int) -> FlagAction {
        if currentGb <= 0 || targetGb <= currentGb {
            return .unlink
        }
        let clamped = LinuxBootConfigLogic.clampArchGb(targetGb)
        if clamped <= currentGb {
            return .unlink
        }
        return .write(gb: clamped)
    }

    public static func shouldArmGrow(currentGb: Int, targetGb: Int) -> Bool {
        if case .write = growFlagAction(currentGb: currentGb, targetGb: targetGb) {
            return true
        }
        return false
    }

    /// Size SoT GB to dual-write. 0 = leave existing SoT untouched (clear via 0,0).
    public static func sizeSoTGbToWrite(currentGb: Int, targetGb: Int, action: FlagAction) -> Int {
        switch action {
        case .write(let gb):
            return gb
        case .unlink:
            if targetGb > 0 {
                return LinuxBootConfigLogic.clampArchGb(targetGb)
            }
            if currentGb > 0 {
                return LinuxBootConfigLogic.clampArchGb(currentGb)
            }
            return 0
        }
    }

    public static func parseGrowStatusText(_ text: String) -> GrowStatusInfo {
        var out = GrowStatusInfo()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("STATE=") {
                let tok = String(line.dropFirst(6))
                switch tok {
                case "DONE": out.state = .done
                case "SKIP_ALREADY": out.state = .skipAlready
                case "NEEDED": out.state = .needed
                case "FAILED": out.state = .failed
                case "RUNNING": out.state = .running
                default: out.state = .unknown
                }
            } else if line.hasPrefix("IMG_GB=") {
                out.imgGb = Int(line.dropFirst(7)) ?? 0
            } else if line.hasPrefix("TARGET_GB=") {
                out.targetGb = Int(line.dropFirst(10)) ?? 0
            }
        }
        return out
    }

    /// Orbis sandbox/meta under-report + DONE stamp → trust status (unless stale vs size SoT).
    public static func effectiveCurrentGb(
        probedGb: Int,
        statusImgGb: Int,
        statusComplete: Bool,
        sizeSoTGb: Int,
        growFlagPresent: Bool = true
    ) -> Int {
        let cur = probedGb > 0 ? probedGb : 0
        if statusComplete, statusImgGb > 0 {
            if sizeSoTGb > 0, statusImgGb > sizeSoTGb {
                return cur > 0 ? cur : sizeSoTGb
            }
            if statusImgGb >= cur {
                return statusImgGb
            }
            return cur
        }
        if !growFlagPresent, sizeSoTGb > cur {
            return sizeSoTGb
        }
        return cur
    }

    public static func bytesForGb(_ gb: Int) -> Int64 {
        Int64(gb) * 1024 * 1024 * 1024
    }

    public static func imageSizeGb(bytes: Int64) -> Int {
        guard bytes > 0 else { return 0 }
        return Int(bytes / (1024 * 1024 * 1024))
    }

    /// `add_mb` as computed in `ps4-e2fsck-arch.sh` (MiB, 1024-based).
    public static func addMb(currentBytes: Int64, targetGb: Int) -> Int {
        let curMb = Int(currentBytes / (1024 * 1024))
        let targetMb = targetGb * 1024
        return targetMb - curMb
    }

    public static func needsExtend(currentBytes: Int64, targetGb: Int) -> Bool {
        addMb(currentBytes: currentBytes, targetGb: targetGb) > 0
    }

    public static func hasEnoughFreeSpace(availMb: Int, addMb: Int, headroomMb: Int = freeSpaceHeadroomMb) -> Bool {
        availMb >= (addMb + headroomMb)
    }

    /// UFS-safe one-byte-at-EOF seek (`dd bs=1 count=1 seek=N`) — NOT count=0.
    public static func ufsExtendSeekOffset(targetGb: Int) -> Int64 {
        max(0, bytesForGb(targetGb) - 1)
    }

    public static func recommendedWatchdogSec(growArmed: Bool) -> Int {
        growArmed ? watchdogSecWhenGrowArmed : watchdogSecDefault
    }

    /// Detect the historical no-op extend failure from grow logs.
    public static func extendLogIndicatesNoOp(_ logSnippet: String) -> Bool {
        let s = logSnippet.lowercased()
        if s.contains("0 bytes") && (s.contains("copied") || s.contains("0+0 records")) {
            return true
        }
        if s.contains("sparse-extend") && s.contains("0 bytes") {
            return true
        }
        return false
    }

    /// resize2fs claiming old block count without a real file extend.
    public static func resizeLogIndicatesStuckAtOldSize(_ logSnippet: String, oldBlocks: Int) -> Bool {
        logSnippet.contains("The filesystem is already \(oldBlocks)")
            || logSnippet.contains("already \(oldBlocks) (4k) blocks")
    }

    public static func oldBlocks(forCurrentBytes bytes: Int64, blockSize: Int = 4096) -> Int {
        guard blockSize > 0 else { return 0 }
        return Int(bytes / Int64(blockSize))
    }
}

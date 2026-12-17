import Foundation

/// Pure decisions for offline Arch.img grow (100→150 etc.).
/// Mirrors `LinuxBootConfig::WriteGrowPartitionFlag` + `ps4-e2fsck-arch.sh` math.
public enum ArchGrowLogic {
    /// Durable desired size (GB) — NEVER unlink on grow success.
    public static let orbisSizeSoTPaths: [String] = [
        "/user/system/boot/ps4-arch-size-gb",
        "/data/linux/boot/ps4-arch-size-gb",
    ]

    /// Legacy one-shot grow flag (cleared after verified grow).
    public static let orbisGrowFlagPaths: [String] = [
        "/user/system/boot/ps4-arch-grow-gb",
        "/data/linux/boot/ps4-arch-grow-gb",
    ]

    /// Initramfs read order: size SoT → install-gb → grow-gb (UFS first).
    public static let initramfsGrowFlagPaths: [String] = [
        "/ps4hdd/system/boot/ps4-arch-size-gb",
        "/data/linux/boot/ps4-arch-size-gb",
        "/ps4hdd/system/boot/ps4-install-gb.txt",
        "/data/linux/boot/ps4-install-gb.txt",
        "/ps4hdd/system/boot/ps4-arch-grow-gb",
        "/data/linux/boot/ps4-arch-grow-gb",
    ]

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

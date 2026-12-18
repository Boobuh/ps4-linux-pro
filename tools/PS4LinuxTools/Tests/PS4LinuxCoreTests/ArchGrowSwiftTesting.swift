#if canImport(Testing)
import PS4LinuxCore
import Testing

/// Swift Testing (Apple) — same cases as XCTest ArchGrowLogicTests / C++ doctest.
@Suite("ArchGrow Swift Testing")
struct ArchGrowSwiftTesting {
    @Test("arms 100→150")
    func armGrow() {
        #expect(ArchGrowLogic.growFlagAction(currentGb: 100, targetGb: 150) == .write(gb: 150))
    }

    @Test("unlinks when not increasing")
    func unlink() {
        #expect(ArchGrowLogic.growFlagAction(currentGb: 150, targetGb: 100) == .unlink)
    }

    @Test("UFS seek is last byte")
    func ufsSeek() {
        #expect(ArchGrowLogic.ufsExtendSeekOffset(targetGb: 150) == ArchGrowLogic.bytesForGb(150) - 1)
    }

    @Test("watchdog 900 when grow armed")
    func watchdog() {
        #expect(ArchGrowLogic.recommendedWatchdogSec(growArmed: true) == 900)
    }

    @Test("DONE status beats sparse Orbis probe")
    func effectiveCurrent() {
        #expect(
            ArchGrowLogic.effectiveCurrentGb(
                probedGb: 100, statusImgGb: 150, statusComplete: true, sizeSoTGb: 150
            ) == 150
        )
        #expect(ArchGrowLogic.sizeSoTGbToWrite(currentGb: 0, targetGb: 0, action: .unlink) == 0)
    }
}
#endif

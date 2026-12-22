import PS4LinuxCore
import XCTest

final class LinuxBootStackLogicTests: XCTestCase {
    func testValidateSizesReady() {
        let c = LinuxBootStackLogic.validateSizes(kernelBytes: 9_872_896, initramfsBytes: 4_086_408)
        XCTAssertTrue(c.readyForLaunch)
        XCTAssertTrue(c.kernelSizeOk)
        XCTAssertTrue(c.initramfsSizeOk)
    }

    func testValidateSizesMissingKernel() {
        let c = LinuxBootStackLogic.validateSizes(kernelBytes: nil, initramfsBytes: 4_000_000)
        XCTAssertFalse(c.readyForLaunch)
        XCTAssertTrue(c.statusLines().joined().contains("missing"))
    }

    func testValidateSizesTinyKernel() {
        let c = LinuxBootStackLogic.validateSizes(kernelBytes: 4096, initramfsBytes: 4_000_000)
        XCTAssertFalse(c.readyForLaunch)
        XCTAssertFalse(c.kernelSizeOk)
    }
}

final class ArchGrowLogicTests: XCTestCase {
    private let oneHundredGiB: Int64 = 100 * 1024 * 1024 * 1024

    func testGrowFlagArm100To150() {
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 100, targetGb: 150), .write(gb: 150))
        XCTAssertTrue(ArchGrowLogic.shouldArmGrow(currentGb: 100, targetGb: 150))
    }

    func testGrowFlagUnlinkWhenNotIncreasing() {
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 150, targetGb: 150), .unlink)
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 150, targetGb: 100), .unlink)
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 0, targetGb: 150), .unlink)
        XCTAssertFalse(ArchGrowLogic.shouldArmGrow(currentGb: 100, targetGb: 100))
    }

    func testSizeSoTGbToWriteLeavesSoTOnClear00() {
        XCTAssertEqual(ArchGrowLogic.sizeSoTGbToWrite(currentGb: 0, targetGb: 0, action: .unlink), 0)
        XCTAssertEqual(ArchGrowLogic.sizeSoTGbToWrite(currentGb: 150, targetGb: 150, action: .unlink), 150)
        XCTAssertEqual(ArchGrowLogic.sizeSoTGbToWrite(currentGb: 100, targetGb: 150, action: .write(gb: 150)), 150)
    }

    func testEffectiveCurrentGbTrustsDoneOverSparseProbe() {
        XCTAssertEqual(
            ArchGrowLogic.effectiveCurrentGb(probedGb: 100, statusImgGb: 150, statusComplete: true, sizeSoTGb: 150),
            150
        )
        XCTAssertFalse(ArchGrowLogic.shouldArmGrow(currentGb: 150, targetGb: 150))
        // Stale DONE vs lowered size SoT (reinstall)
        XCTAssertEqual(
            ArchGrowLogic.effectiveCurrentGb(probedGb: 100, statusImgGb: 150, statusComplete: true, sizeSoTGb: 100),
            100
        )
        let st = ArchGrowLogic.parseGrowStatusText(
            """
            STATE=DONE
            IMG_GB=150
            TARGET_GB=150
            """
        )
        XCTAssertEqual(st.state, .done)
        XCTAssertEqual(st.imgGb, 150)
        XCTAssertTrue(st.isComplete)
        XCTAssertTrue(ArchGrowLogic.orbisGrowStatusPaths.contains("/user/system/boot/ps4-arch-grow-status"))
    }

    func testGrowFlagClampsTargetBeforeCompare() {
        // 999 clamps to 512; still > 100 → write 512
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 100, targetGb: 999), .write(gb: 512))
        // target clamps to 50 which is not > current 100 → unlink
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 100, targetGb: 10), .unlink)
    }

    func testDualOrbisAndInitramfsFlagPaths() {
        XCTAssertEqual(ArchGrowLogic.orbisGrowFlagPaths.count, 2)
        XCTAssertEqual(ArchGrowLogic.orbisGrowFlagPaths.first, "/data/linux/boot/ps4-arch-grow-gb")
        XCTAssertTrue(ArchGrowLogic.orbisGrowFlagPaths.contains("/user/system/boot/ps4-arch-grow-gb"))
        XCTAssertEqual(ArchGrowLogic.orbisGrowStatusPaths.first, "/data/linux/boot/ps4-arch-grow-status")
        // Initramfs: Orbis-writable /ps4hdd/data/linux/boot/* FIRST (max-GB scan)
        XCTAssertEqual(ArchGrowLogic.initramfsGrowFlagPaths.first, "/ps4hdd/data/linux/boot/ps4-arch-grow-gb")
        XCTAssertEqual(ArchGrowLogic.initramfsGrowFlagPaths.count, 9)
        XCTAssertTrue(ArchGrowLogic.initramfsGrowFlagPaths.contains("/ps4hdd/data/linux/boot/ps4-arch-size-gb"))
        XCTAssertTrue(ArchGrowLogic.initramfsGrowFlagPaths.contains("/ps4hdd/system/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(ArchGrowLogic.initramfsGrowFlagPaths.contains("/data/linux/boot/ps4-arch-grow-gb"))
    }

    func testGrowFlagArm150To160Rerun() {
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 150, targetGb: 160), .write(gb: 160))
        XCTAssertEqual(ArchGrowLogic.effectiveCurrentGb(probedGb: 150, statusImgGb: 150, statusComplete: true, sizeSoTGb: 160), 150)
        XCTAssertEqual(ArchGrowLogic.growFlagAction(currentGb: 150, targetGb: 160), .write(gb: 160))
    }

    func testAddMbAndSpaceCheck100To150() {
        let add = ArchGrowLogic.addMb(currentBytes: oneHundredGiB, targetGb: 150)
        XCTAssertEqual(add, 51200) // 50 GiB in MiB
        XCTAssertTrue(ArchGrowLogic.needsExtend(currentBytes: oneHundredGiB, targetGb: 150))
        XCTAssertFalse(ArchGrowLogic.needsExtend(currentBytes: oneHundredGiB, targetGb: 100))
        // need add+10G headroom = 61440 MiB
        XCTAssertTrue(ArchGrowLogic.hasEnoughFreeSpace(availMb: 127_499, addMb: add))
        XCTAssertFalse(ArchGrowLogic.hasEnoughFreeSpace(availMb: 50_000, addMb: add))
        XCTAssertEqual(ArchGrowLogic.freeSpaceHeadroomMb, 10 * 1024)
    }

    func testUfsExtendSeekIsLastByteNotCountZero() {
        let seek = ArchGrowLogic.ufsExtendSeekOffset(targetGb: 150)
        XCTAssertEqual(seek, ArchGrowLogic.bytesForGb(150) - 1)
        XCTAssertGreaterThan(seek, 0)
    }

    func testImageSizeGbAndWatchdog() {
        XCTAssertEqual(ArchGrowLogic.imageSizeGb(bytes: oneHundredGiB), 100)
        XCTAssertEqual(ArchGrowLogic.recommendedWatchdogSec(growArmed: false), 300)
        XCTAssertEqual(ArchGrowLogic.recommendedWatchdogSec(growArmed: true), 900)
    }

    func testParseGrowStatusAndEffectiveCurrentEdgeCases() {
        XCTAssertEqual(ArchGrowLogic.parseGrowStatusText("").state, .unknown)
        let skip = ArchGrowLogic.parseGrowStatusText("STATE=SKIP_ALREADY\r\nIMG_GB=100\r\nTARGET_GB=100\r\n")
        XCTAssertEqual(skip.state, .skipAlready)
        XCTAssertEqual(skip.imgGb, 100)
        XCTAssertTrue(skip.isComplete)
        let failed = ArchGrowLogic.parseGrowStatusText("STATE=FAILED\nIMG_GB=100\nTARGET_GB=150\n")
        XCTAssertEqual(failed.state, .failed)
        XCTAssertFalse(failed.isComplete)
        XCTAssertEqual(
            ArchGrowLogic.effectiveCurrentGb(
                probedGb: 0, statusImgGb: 150, statusComplete: true, sizeSoTGb: 150
            ),
            150
        )
        XCTAssertEqual(
            ArchGrowLogic.effectiveCurrentGb(
                probedGb: 0, statusImgGb: 0, statusComplete: false, sizeSoTGb: 150, growFlagPresent: true
            ),
            0
        )
        XCTAssertEqual(
            ArchGrowLogic.effectiveCurrentGb(
                probedGb: 0, statusImgGb: 0, statusComplete: false, sizeSoTGb: 150, growFlagPresent: false
            ),
            150
        )
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(49), 50)
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(513), 512)
        XCTAssertEqual(ArchGrowLogic.ufsExtendSeekOffset(targetGb: 0), 0)
        XCTAssertEqual(ArchGrowLogic.imageSizeGb(bytes: 0), 0)
        XCTAssertFalse(ArchGrowLogic.hasEnoughFreeSpace(availMb: 0, addMb: 1))
    }

    func testExtendLogNoOpDetection() {
        XCTAssertTrue(ArchGrowLogic.extendLogIndicatesNoOp("0+0 records in\n0 bytes (0B) copied"))
        XCTAssertTrue(ArchGrowLogic.extendLogIndicatesNoOp("step2: sparse-extend\n0 bytes copied"))
        XCTAssertFalse(ArchGrowLogic.extendLogIndicatesNoOp("after extend: 161061273600 bytes"))
    }

    func testResizeStuckAtOldBlocks() {
        let old = ArchGrowLogic.oldBlocks(forCurrentBytes: oneHundredGiB)
        XCTAssertEqual(old, 26_214_400)
        XCTAssertTrue(
            ArchGrowLogic.resizeLogIndicatesStuckAtOldSize(
                "The filesystem is already 26214400 (4k) blocks long.  Nothing to do!",
                oldBlocks: old
            )
        )
        XCTAssertFalse(
            ArchGrowLogic.resizeLogIndicatesStuckAtOldSize("resize2fs OK blocks=39321600", oldBlocks: old)
        )
    }

    func testCppWriteGrowPartitionFlagDualPaths() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let header = try String(
            contentsOf: repo.appendingPathComponent(
                "ps4-linux-launcher-app/linux-loader/include/ArchGrowLogic.h"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(header.contains("/user/system/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(header.contains("/data/linux/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(header.contains("/ps4hdd/system/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(header.contains("GrowFlagAction"))
        for rel in [
            "ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp",
            "ps4-linux-launcher-app/linux-loader/src/LinuxBootConfigLite.cpp",
        ] {
            let text = try String(contentsOf: repo.appendingPathComponent(rel), encoding: .utf8)
            XCTAssertTrue(text.contains("ArchGrowLogic.h"), rel)
            XCTAssertTrue(text.contains("ArchGrow::GrowFlagAction"), rel)
            XCTAssertTrue(text.contains("WriteGrowPartitionFlag"), rel)
        }
    }

    func testE2fsckArchScriptContractsOnDisk() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let script = repo.appendingPathComponent("scripts/linux-postinstall/ps4-e2fsck-arch.sh")
        let text = try String(contentsOf: script, encoding: .utf8)
        XCTAssertTrue(text.contains("UFS-safe"))
        XCTAssertTrue(text.contains("truncate -s"))
        XCTAssertTrue(text.contains("count=1 seek="))
        XCTAssertTrue(text.contains("grow_flag_clear"))
        XCTAssertTrue(text.contains("/ps4hdd/system/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(text.contains("/data/linux/boot/ps4-arch-grow-gb"))
        XCTAssertTrue(text.contains("ps4-boot-watchdog-cancel"))
        XCTAssertTrue(text.contains("900"))
        // Forbidden: active sparse-extend / dd count=0 (comments may mention NEVER-AGAIN)
        let badSparse = text.split(separator: "\n").contains { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") { return false }
            return t.contains("sparse-extend") && !t.contains("NEVER") && !t.contains("NOT")
        }
        XCTAssertFalse(badSparse, "active sparse-extend must not remain")
        let badDd = text.split(separator: "\n").contains { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#") { return false }
            return t.range(of: #"^\s*(if\s+)?dd\s+.*count=0"#, options: .regularExpression) != nil
        }
        XCTAssertFalse(badDd, "active dd count=0 command must not remain")
        XCTAssertTrue(text.contains("VERDICT:") || text.contains("grow_status_write"))
        XCTAssertTrue(text.contains("journal_only"), "unclean shutdown must replay the journal, not walk the disk")
        XCTAssertTrue(text.contains("e2fsck_decide"))
        XCTAssertFalse(text.contains("e2fsck preen"), "must not preen on every boot that lacks a done stamp")
    }

    /// ac534e4 (deliberate): prefer the packed /bin e2fsck over stale FTP/HDD copies; /data then
    /// /ps4hdd remain fallbacks. (Old rule "HDD first" was retired — this test followed it until 2026-12-23.)
    func testInitSnippetPrefersPackedBinE2fsck() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let snip = repo.appendingPathComponent("downloads/ps4-linux-baikal/overlays/init-auto-install.snippet")
        let text = try String(contentsOf: snip, encoding: .utf8)
        let pick = try XCTUnwrap(text.range(of: "_e2=\nif [ -x /bin/ps4-e2fsck-arch.sh ]; then"))
        let tail = String(text[pick.lowerBound...])
        let bin = try XCTUnwrap(tail.range(of: "_e2=/bin/ps4-e2fsck-arch.sh"))
        let data = try XCTUnwrap(tail.range(of: "_e2=/data/linux/boot/ps4-e2fsck-arch.sh"))
        let hdd = try XCTUnwrap(tail.range(of: "_e2=/ps4hdd/system/boot/ps4-e2fsck-arch.sh"))
        XCTAssertLessThan(bin.lowerBound, data.lowerBound)
        XCTAssertLessThan(data.lowerBound, hdd.lowerBound)
    }
}

final class LinuxBootConfigLogicTests: XCTestCase {
    func testArchGbClampMinMaxDefault() {
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(10), 50)
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(50), 50)
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(100), 100)
        XCTAssertEqual(LinuxBootConfigLogic.clampArchGb(999), 512)
        XCTAssertEqual(LinuxBootConfigLogic.archGbDefault, 100)
    }

    func testNormalizeSnapsVram() {
        var v = LinuxBootConfigLogic.Values(vramMb: 999, archGb: 40)
        LinuxBootConfigLogic.normalize(&v)
        XCTAssertEqual(v.archGb, 50)
        XCTAssertEqual(v.vramMb, 1024)

        var v2 = LinuxBootConfigLogic.Values(vramMb: 600, archGb: 100)
        LinuxBootConfigLogic.normalize(&v2)
        XCTAssertEqual(v2.vramMb, 512)
    }

    func testParseLiteJSONRoundTrip() {
        let json = """
        {
          "vram_mb": 1024,
          "arch_gb": 100,
          "verbose_boot": true,
          "payload": "pro_baikal_1gb",
          "install_target": "internal_hdd"
        }
        """
        guard let parsed = LinuxBootConfigLogic.parseLiteJSON(json) else {
            XCTFail("parse failed")
            return
        }
        XCTAssertEqual(parsed.vramMb, 1024)
        XCTAssertEqual(parsed.archGb, 100)
        XCTAssertTrue(parsed.verboseBoot)
        XCTAssertEqual(parsed.payload, "pro_baikal_1gb")
        let out = LinuxBootConfigLogic.serializeLiteJSON(parsed)
        guard let again = LinuxBootConfigLogic.parseLiteJSON(out) else {
            XCTFail("re-parse failed")
            return
        }
        XCTAssertEqual(again, parsed)
    }

    func testParseLiteJSONClampsArchGb() {
        let json = """
        { "vram_mb": 512, "arch_gb": 12, "verbose_boot": false }
        """
        let parsed = LinuxBootConfigLogic.parseLiteJSON(json)
        XCTAssertEqual(parsed?.archGb, 50)
    }

    func testSyncInstallGbDefaultAndClamp() {
        XCTAssertEqual(LinuxBootConfigLogic.syncInstallGbDefault(), 100)
        XCTAssertEqual(LinuxBootConfigLogic.syncInstallGbClamped(50), 50)
        XCTAssertEqual(LinuxBootConfigLogic.syncInstallGbClamped(30), 50)
        XCTAssertEqual(LinuxBootConfigLogic.syncInstallGbClamped(200), 200)
    }

    func testCppHeaderConstantsMatchSwift() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let header = repo
            .appendingPathComponent("ps4-linux-launcher-app/linux-loader/include/LinuxBootConfig.h")
        let text = try String(contentsOf: header, encoding: .utf8)
        XCTAssertTrue(text.contains("kArchGbMin = 50"))
        XCTAssertTrue(text.contains("kArchGbDefault = 100"))
        XCTAssertTrue(text.contains("kArchGbMax = 512"))
    }
}

final class SyncArchPreserveLogicTests: XCTestCase {
    private let minPartial: Int64 = 256 * 1024 * 1024

    func testPreserveInstalledArchUnlessExplicitWipe() {
        let gb50: Int64 = 50 * 1024 * 1024 * 1024
        XCTAssertFalse(SyncArchPreserveLogic.shouldDeleteArchOnSync(archBytes: gb50, wipeRequested: false))
        XCTAssertEqual(
            SyncArchPreserveLogic.decide(archBytes: gb50, wipeRequested: false),
            .preserveInstalled(archBytes: gb50)
        )
        XCTAssertTrue(SyncArchPreserveLogic.shouldDeleteArchOnSync(archBytes: gb50, wipeRequested: true))
    }

    func testRemoveOnlyTinyPartial() {
        XCTAssertTrue(SyncArchPreserveLogic.shouldDeleteArchOnSync(archBytes: 1024, wipeRequested: false))
        XCTAssertFalse(SyncArchPreserveLogic.shouldDeleteArchOnSync(archBytes: minPartial, wipeRequested: false))
    }
}

final class LinuxInstallDetectLogicTests: XCTestCase {
    private let oneGb: Int64 = 1024 * 1024 * 1024

    func testMissingArchImg() {
        let s = LinuxInstallDetectLogic.detect(inputs: LinuxInstallInputs())
        XCTAssertEqual(s.level, LinuxInstallLevel.none)
        XCTAssertTrue(s.summaryLine.contains("Linux partition") || s.summaryLine.contains("missing"))
    }

    func testTinyArchImgPartial() {
        let s = LinuxInstallDetectLogic.detect(inputs: LinuxInstallInputs(archImgBytes: 1024))
        XCTAssertEqual(s.level, LinuxInstallLevel.partial)
        XCTAssertTrue(s.summaryLine.contains("too small"))
    }

    func testReadyViaInstallMeta() {
        let meta = """
        distro=psxitarch
        arch_gb=100
        install_complete=1
        """
        let s = LinuxInstallDetectLogic.detect(
            inputs: LinuxInstallInputs(archImgBytes: Int64(300 * 1024 * 1024), installMeta: meta)
        )
        XCTAssertEqual(s.level, LinuxInstallLevel.ready)
        XCTAssertEqual(s.metaArchGb, 100)
        XCTAssertEqual(s.distro, "psxitarch")
        XCTAssertTrue(s.summaryLine.contains("100 GB"))
    }

    func testReadyViaInstallStatus() {
        let status = "2026-11-05T12:00:00 Step 3/3 done: extract finished"
        let s = LinuxInstallDetectLogic.detect(
            inputs: LinuxInstallInputs(archImgBytes: Int64(512 * 1024 * 1024), installStatus: status)
        )
        XCTAssertEqual(s.level, LinuxInstallLevel.ready)
    }

    func testReadyViaArchImgSizeHeuristic50Gb() {
        let bytes = 50 * oneGb
        let s = LinuxInstallDetectLogic.detect(
            inputs: LinuxInstallInputs(archImgBytes: bytes, archHasExt2: true)
        )
        XCTAssertEqual(s.level, LinuxInstallLevel.ready)
        XCTAssertEqual(s.archImgSizeGb, 50)
        XCTAssertTrue(s.summaryLine.contains("psxitarch"))
        XCTAssertTrue(s.summaryLine.contains("ext2"))
    }

    func testLargeSparseWithoutExt2StaysPartial() {
        let bytes = 50 * oneGb
        let s = LinuxInstallDetectLogic.detect(inputs: LinuxInstallInputs(archImgBytes: bytes, archHasExt2: false))
        XCTAssertEqual(s.level, LinuxInstallLevel.partial)
        XCTAssertTrue(s.summaryLine.contains("allocated"))
    }

    func testReadyFromDataBootMetaWhenArchImgNotVisibleToApp() {
        let meta = "distro=psxitarch\narch_gb=100\ninstall_complete=1\n"
        let s = LinuxInstallDetectLogic.detect(
            inputs: LinuxInstallInputs(archImgBytes: nil, installMeta: meta, installStatus: nil)
        )
        XCTAssertEqual(s.level, .ready)
        XCTAssertTrue(s.summaryLine.contains("boot OK"))
    }

    func testLargeArchWithoutMetaStillPartialIfUnder50GbNominal() {
        let bytes = Int64(512 * 1024 * 1024)
        let s = LinuxInstallDetectLogic.detect(inputs: LinuxInstallInputs(archImgBytes: bytes))
        XCTAssertEqual(s.level, LinuxInstallLevel.partial)
    }

    func testInstallStatusCompleteMarkers() {
        XCTAssertTrue(LinuxInstallDetectLogic.installStatusIndicatesComplete("Step 3/3 done"))
        XCTAssertTrue(LinuxInstallDetectLogic.installStatusIndicatesComplete("extract finished"))
        XCTAssertTrue(LinuxInstallDetectLogic.installStatusIndicatesComplete("switch_root /newroot"))
        XCTAssertFalse(LinuxInstallDetectLogic.installStatusIndicatesComplete("Step 1/3"))
    }

    func testReadMetaField() {
        let raw = "distro=psxitarch\narch_gb=50\ninstall_complete=1\n"
        XCTAssertEqual(LinuxInstallDetectLogic.readMetaField(raw, key: "arch_gb"), "50")
        XCTAssertEqual(LinuxInstallDetectLogic.readMetaField(raw, key: "install_complete"), "1")
        XCTAssertNil(LinuxInstallDetectLogic.readMetaField(raw, key: "missing"))
    }

    func testDetectAndWipeOnFilesystem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = LinuxInstallPaths(
            archImg: root.appendingPathComponent("Arch.img"),
            installMeta: root.appendingPathComponent("installed.meta"),
            installStatus: root.appendingPathComponent("status.txt")
        )
        let archData = Data(repeating: 0, count: 300 * 1024 * 1024)
        try archData.write(to: paths.archImg)
        try "Step 3/3 done\n".write(to: paths.installStatus, atomically: true, encoding: .utf8)

        let before = LinuxInstallDetectLogic.detect(paths: paths)
        XCTAssertEqual(before.level, .ready)

        let wiped = try LinuxInstallDetectLogic.wipe(paths: paths)
        XCTAssertTrue(wiped)
        let after = LinuxInstallDetectLogic.detect(paths: paths)
        XCTAssertEqual(after.level, .none)
    }

    func testWipeNothingIsOk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = LinuxInstallPaths(
            archImg: root.appendingPathComponent("Arch.img"),
            installMeta: root.appendingPathComponent("meta"),
            installStatus: root.appendingPathComponent("status")
        )
        let wiped = try LinuxInstallDetectLogic.wipe(paths: paths)
        XCTAssertFalse(wiped)
    }
}

final class LinuxMenuLogicTests: XCTestCase {
    func testMenuCountAndActionsWhenInstalled() {
        XCTAssertEqual(LinuxMenuLogic.mainMenuCount(installReady: true), 6)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 0), .primaryLaunch)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 1), .newInstallWipe)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 2), .distro)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 3), .installGb)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 4), .vram)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 5), .advanced)
        XCTAssertNil(LinuxMenuLogic.action(installReady: true, index: 6))
        XCTAssertEqual(LinuxMenuLogic.mainMenuCount(installReady: true, hasBothSlots: true), 7)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 3, hasBothSlots: true), .bootSlot)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: true, index: 6, hasBothSlots: true), .advanced)
    }

    func testMenuCountAndActionsWhenNotInstalled() {
        XCTAssertEqual(LinuxMenuLogic.mainMenuCount(installReady: false), 6)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: false, index: 0), .primaryLaunch)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: false, index: 1), .distro)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: false, index: 2), .installMode)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: false, index: 3), .installGb)
        XCTAssertEqual(LinuxMenuLogic.action(installReady: false, index: 5), .advanced)
        XCTAssertNil(LinuxMenuLogic.action(installReady: false, index: 6))
    }

    func testPrimaryTitlesAndWipePartial() {
        XCTAssertEqual(LinuxMenuLogic.primaryMenuTitle(level: LinuxInstallLevel.ready), "Boot Linux")
        XCTAssertEqual(LinuxMenuLogic.primaryMenuTitle(level: LinuxInstallLevel.none), "Install Linux on HDD")
        XCTAssertTrue(LinuxMenuLogic.primaryLaunchWipesArch(level: LinuxInstallLevel.partial))
        XCTAssertFalse(LinuxMenuLogic.primaryLaunchWipesArch(level: LinuxInstallLevel.ready))
        XCTAssertFalse(LinuxMenuLogic.primaryLaunchWipesArch(level: LinuxInstallLevel.none))
    }

    func testArchAndVramPresetsMatchApp() {
        XCTAssertEqual(LinuxMenuLogic.archPresetGigabytes(), [50, 75, 100, 125, 150, 200])
        XCTAssertEqual(LinuxMenuLogic.vramMegabytesOptions(), [512, 1024, 2048, 4096])
        XCTAssertEqual(LinuxMenuLogic.archPresetGigabytes()[2], LinuxBootConfigLogic.archGbDefault)
    }
}

final class KexecLoaderBinLogicTests: XCTestCase {
    func testRejectsElfMagic() {
        let elf = Data([0x7f, 0x45, 0x4c, 0x46, 0x00])
        XCTAssertTrue(KexecLoaderBinLogic.isElfMagic(elf))
        XCTAssertFalse(KexecLoaderBinLogic.isKexecLoaderBin(fileSize: 329_088, header: elf))
    }

    func testAcceptsKexecSizedBin() {
        let kexec = Data([0xe9, 0xb9, 0xd8, 0x04])
        XCTAssertTrue(KexecLoaderBinLogic.isKexecLoaderBin(fileSize: KexecLoaderBinLogic.referenceKexecSize, header: kexec))
    }

    func testRejectsTooSmallOrHuge() {
        let h = Data([0xe9, 0x00, 0x00, 0x00])
        XCTAssertFalse(KexecLoaderBinLogic.isKexecLoaderBin(fileSize: 100, header: h))
        XCTAssertFalse(KexecLoaderBinLogic.isKexecLoaderBin(fileSize: 3 * 1024 * 1024, header: h))
    }

    func testRealLoaderBinFromRepoIfPresent() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let bin = repo.appendingPathComponent("downloads/ps4-linux-baikal/linux-1024mb.bin")
        guard FileManager.default.fileExists(atPath: bin.path) else {
            throw XCTSkip("linux-1024mb.bin not extracted locally")
        }
        let data = try Data(contentsOf: bin)
        let size = data.count
        let head = data.prefix(4)
        XCTAssertFalse(KexecLoaderBinLogic.isElfMagic(head))
        XCTAssertTrue(KexecLoaderBinLogic.isKexecLoaderBin(fileSize: size, header: head))
        XCTAssertEqual(size, KexecLoaderBinLogic.referenceKexecSize)
    }
}

final class InstallHddOverlayTests: XCTestCase {
    func testInstallHddScriptWritesMetaBlock() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let script = repo.appendingPathComponent("downloads/ps4-linux-baikal/overlays/bin/install-HDD.sh")
        let errors = InstallHddScriptGuard.validateOverlay(at: script)
        XCTAssertEqual(errors, [], errors.joined(separator: "; "))
    }

    func testInstallHddScriptRejectsBrokenSwitchRootExample() {
        let broken = """
        exec switch_root /newroot /newroot/sbin/init
        ensure_sbin_init || exit 1
        """
        let errors = InstallHddScriptGuard.validateScriptContent(broken)
        XCTAssertFalse(errors.isEmpty)
    }

    func testInitSnippetRunsInstallWhenNoArchImg() throws {
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let snippet = repo.appendingPathComponent("downloads/ps4-linux-baikal/overlays/init-auto-install.snippet")
        let text = try String(contentsOf: snippet, encoding: .utf8)
        XCTAssertTrue(text.contains("/ps4hdd/home/Arch.img"))
        XCTAssertTrue(text.contains("install-HDD.sh"))
        XCTAssertTrue(text.contains("ps4_slot_image_usable"))
        XCTAssertTrue(text.contains("ps4_slot_image_magic_state"))
        XCTAssertTrue(text.contains("root image unfinished"))
        XCTAssertTrue(text.contains("resume installer"))
        XCTAssertTrue(text.contains("ps4_boot_catch"))
        XCTAssertTrue(text.contains("cannot read root image"))
        XCTAssertTrue(text.contains("ps4_start_installer"))
    }
}

final class InitramfsSovereigntyLogicTests: XCTestCase {
    func testBaikalKernelRequiresMultislot() {
        XCTAssertEqual(
            InitramfsSovereigntyLogic.requiredId(
                southbridgeBaikal: true,
                kernelId: "neocine-1.1-mts-cec",
                mappedId: nil
            ),
            "baikal-multislot"
        )
    }

    func testMappedIdWinsWhenCompatible() {
        XCTAssertEqual(
            InitramfsSovereigntyLogic.requiredId(
                southbridgeBaikal: true,
                kernelId: "neocine-1.1-mts",
                mappedId: "baikal-multislot"
            ),
            "baikal-multislot"
        )
    }

    func testAeoliaInitramfsRejectedOnBaikal() {
        XCTAssertFalse(
            InitramfsSovereigntyLogic.compatible(
                id: "aeolia-belize",
                southbridgeBaikal: true,
                kernelId: "neocine-1.1-mts-cec"
            )
        )
    }

    func testByteMismatchFailsSovereignty() {
        XCTAssertFalse(InitramfsSovereigntyLogic.bytesMatch(active: "aaa", namedVariant: "bbb"))
        XCTAssertTrue(InitramfsSovereigntyLogic.bytesMatch(active: "aaa", namedVariant: "aaa"))
    }

    func testUnreadableUserSlotDoesNotBlockLaunch() {
        XCTAssertFalse(
            InitramfsSovereigntyLogic.userSlotBlocksLaunch(userReadable: false, bytesMatch: false)
        )
        XCTAssertTrue(
            InitramfsSovereigntyLogic.userSlotBlocksLaunch(userReadable: true, bytesMatch: false)
        )
        XCTAssertFalse(
            InitramfsSovereigntyLogic.userSlotBlocksLaunch(userReadable: true, bytesMatch: true)
        )
    }

    func testDisplayTokenMatchesFileSoT() {
        XCTAssertEqual(InitramfsSovereigntyLogic.displayToken(verboseBoot: false), "animation")
        XCTAssertEqual(InitramfsSovereigntyLogic.displayToken(verboseBoot: true), "logs")
    }
}

final class SyncInstallGbLogicTests: XCTestCase {
    func testPreserveConsole160OverDefault100() {
        let gb = SyncInstallGbLogic.resolve(
            explicitGB: nil,
            consoleTexts: ["100\n", "160\n", ""],
            localText: "100\n"
        )
        XCTAssertEqual(gb, 160)
    }

    func testExplicitOverrideWins() {
        let gb = SyncInstallGbLogic.resolve(
            explicitGB: 100,
            consoleTexts: ["160\n"],
            localText: "160\n"
        )
        XCTAssertEqual(gb, 100)
    }

    func testFallbackWhenNoStamps() {
        let gb = SyncInstallGbLogic.resolve(explicitGB: nil, consoleTexts: [], localText: nil)
        XCTAssertEqual(gb, 100)
    }
}

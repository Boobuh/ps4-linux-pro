import Foundation
import PS4LinuxCore

@main
struct PS4LinuxTestRunner {
    static func main() {
        var failed = 0
        let repo = RepoPaths.repoRoot(fromFile: #filePath)
        let loader = RepoPaths.loaderDir(repo: repo)

        print("=== PS4 Linux test runner ===\n")

        print("--- Unit (PS4LinuxCore via swift test) ---")
        let unit = runSwiftTest(packageDir: repo.appendingPathComponent("tools/PS4LinuxTools"))
        if unit != 0 { failed += 1 }

        print("\n--- Integration (repo + built PKG metadata) ---")
        failed += runIntegration(repo: repo, loader: loader)

        print("\n--- End-to-end (GoldHEN FTP smoke, optional) ---")
        failed += runE2E(repo: repo)

        if failed > 0 {
            fputs("\n\(failed) test stage(s) failed.\n", stderr)
            exit(1)
        }
        print("\nAll stages passed.")
    }

    static func runSwiftTest(packageDir: URL) -> Int32 {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        task.arguments = ["test", "--package-path", packageDir.path]
        task.currentDirectoryURL = packageDir
        task.standardOutput = FileHandle.standardOutput
        task.standardError = FileHandle.standardError
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus
        } catch {
            fputs("swift test failed: \(error)\n", stderr)
            return 1
        }
    }

    static func runIntegration(repo: URL, loader: URL) -> Int {
        var errors: [String] = []

        let assets = loader.appendingPathComponent("assets")
        errors.append(contentsOf: LanguageAssetPaths.validateBundledAssets(in: assets))

        let makefile = loader.appendingPathComponent("Makefile")
        if let mk = try? String(contentsOf: makefile, encoding: .utf8) {
            for needle in ["CSTP00003", "eboot.bin", "$(MENU_OBJS)", "verify-layout", "unified eboot", "PS4LINUX_EBOOT_MIN_BYTES"] {
                if !mk.contains(needle) {
                    errors.append("Makefile missing \(needle)")
                }
            }
            for forbidden in ["guestPlainLoaderRun", "chain_launcher.o", "GUEST_OELF", "guest_plain_loader"] {
                if mk.contains(forbidden) {
                    errors.append("Makefile contains forbidden split pattern: \(forbidden)")
                }
            }
        } else {
            errors.append("Missing linux-loader/Makefile")
        }

        errors.append(contentsOf: PkgLayoutGuard.validateBuildTree(loaderDir: loader))

        let apollo = FselfShipGate.referenceApolloEboot(repo: repo)
        let one = FselfShipGate.referenceOneFamilyEboot(repo: repo)
        if FileManager.default.fileExists(atPath: apollo.path) {
            let refErrors = FselfShipGate.validateWorkingReference(eboot: apollo)
            if !refErrors.isEmpty {
                errors.append("Apollo reference eboot corrupt: \(refErrors.joined(separator: "; "))")
            }
        }
        if FileManager.default.fileExists(atPath: one.path) {
            let refErrors = FselfShipGate.validateWorkingReference(eboot: one)
            if !refErrors.isEmpty {
                errors.append("OneFamily reference eboot corrupt: \(refErrors.joined(separator: "; "))")
            }
        }

        for src in ["src/BootTrace.c", "src/main.cpp", "include/BootTrace.h"] {
            if !FileManager.default.fileExists(atPath: loader.appendingPathComponent(src).path) {
                errors.append("Missing \(src)")
            }
        }

        let pkgTool = RepoPaths.pkgTool(repo: repo)
        let versioned = (try? FileManager.default.contentsOfDirectory(at: loader, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasPrefix("PS4-Linux-v") && $0.pathExtension == "pkg" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .first

        if let versioned, FileManager.default.fileExists(atPath: versioned.path) {
            let eboot = loader.appendingPathComponent("eboot.bin")
            if FileManager.default.fileExists(atPath: eboot.path) {
                let size = (try? eboot.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size <= PkgLayoutGuard.splitChainMaxBytes {
                    errors.append("Built eboot.bin \(size) B — split-chain / CE-34878 regression")
                }
                if size < PkgLayoutGuard.ebootMinUnifiedBytes {
                    errors.append("Built eboot.bin \(size) B — below unified minimum")
                }
            }
        }

        if let versioned, FileManager.default.fileExists(atPath: pkgTool.path) {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("ps4linux-pkg-test", isDirectory: true)
            try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            do {
                let sfo = try PkgInspector.extractParamSfo(from: versioned, pkgTool: pkgTool, workDir: work)
                let out = try PkgInspector.runPkgTool(pkgTool, args: ["sfo_listentries", sfo.path])
                let fields = PkgInspector.parseSfoListentries(out)
                if let buildFile = try? String(contentsOf: loader.appendingPathComponent("PKG_BUILD_NUM"), encoding: .utf8),
                   let buildNum = Int(buildFile.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    let expectedApp = PkgVersioning.sonyAppVer(buildNum: buildNum)
                    let expectedMaster = PkgVersioning.masterVersion(buildNum: buildNum)
                    errors.append(contentsOf: PkgInspector.validateParam(
                        fields: fields, expectedAppVer: expectedApp, expectedMaster: expectedMaster
                    ))
                }
            } catch {
                errors.append("PKG param inspect: \(error.localizedDescription)")
            }
        } else {
            print("  (skip PKG param test — build PS4-Linux-v*.pkg first or install toolchain)")
        }

        for e in errors {
            fputs("  FAIL: \(e)\n", stderr)
        }
        if errors.isEmpty {
            print("  Integration OK")
        }
        return errors.isEmpty ? 0 : 1
    }

    static func runE2E(repo: URL) -> Int {
        let host = ProcessInfo.processInfo.environment["PS4_HOST"] ?? "10.0.1.7"
        let port = ProcessInfo.processInfo.environment["PS4_PORT"] ?? "2121"
        let loader = RepoPaths.loaderDir(repo: repo)
        var errors: [String] = []

        guard ftpReachable(host: host, port: port) else {
            print("  (skip E2E — FTP \(host):\(port) unreachable; set PS4_HOST to run)")
            return 0
        }

        let list = ftpList(host: host, port: port, path: "/data/pkg/") ?? ""
        if !list.contains("PS4-Linux-v") {
            errors.append("/data/pkg/ has no PS4-Linux-v*.pkg")
        }

        let logPaths = [
            "/data/linux/boot/ps4-boot.log",
            "/data/linux/boot/ps4-linux-last-run.txt",
            "/data/linux/boot/ps4-linux-app.log",
            "/data/pkg/ps4-linux-app.log",
        ]
        var logBody = ""
        for logPath in logPaths {
            if ftpFileExists(host: host, port: port, path: logPath) {
                print("  E2E: found log at \(logPath)")
                if let body = ftpDownload(host: host, port: port, path: logPath) {
                    logBody += body
                }
            }
        }
        for logPath in ConsoleLaunchE2E.defaultLogPaths where !logPaths.contains(logPath) {
            if ftpFileExists(host: host, port: port, path: logPath),
               let body = ftpDownload(host: host, port: port, path: logPath) {
                logBody += body
            }
        }

        let macLatest = (try? FileManager.default.contentsOfDirectory(at: loader, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasPrefix("PS4-Linux-v") && $0.pathExtension == "pkg" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .first?.lastPathComponent

        let installed = ftpDownload(host: host, port: port, path: "/user/app/CSTP00003/app.json")
            .flatMap { json -> String? in
                guard let range = json.range(of: "PS4-Linux-v") else { return nil }
                let tail = json[range.lowerBound...]
                guard let end = tail.firstIndex(of: "\"") else { return nil }
                return String(tail[..<end])
            }

        let launchErrors = ConsoleLaunchE2E.validateLaunchAfterInstall(
            macLatestPkgFileName: macLatest,
            consoleInstalledPkgFileName: installed,
            combinedBootLog: logBody
        )
        for e in launchErrors {
            errors.append(e)
        }

        if logBody.isEmpty, launchErrors.isEmpty {
            print("  E2E: no boot log yet — install latest PKG and launch once (strict mode off or not installed yet)")
        } else if !logBody.isEmpty {
            let buildNum = (try? String(contentsOf: loader.appendingPathComponent("PKG_VERSION"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let verPrefix = buildNum.map { "v\($0)" }
            let logErrors = PkgLayoutGuard.validateBootLogContent(logBody, expectedVersionPrefix: verPrefix)
            for e in logErrors {
                errors.append("E2E boot log: \(e)")
            }
            if logErrors.isEmpty {
                print("  E2E: boot log OK (\(logBody.count) bytes)")
            }
        }

        for logPath in TitleConstants.bootLogPaths {
            if ftpFileExists(host: host, port: port, path: logPath) {
                print("  E2E: also \(logPath)")
            }
        }

        for e in errors {
            fputs("  FAIL: \(e)\n", stderr)
        }
        return errors.isEmpty ? 0 : 1
    }

    /// Curl FTP can ignore `-m` when PASV hangs; always hard-kill after wall timeout.
    static func runCurl(_ args: [String], wallTimeoutSeconds: Double) -> (status: Int32, stdout: Data) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        task.arguments = args
        let out = Pipe()
        let err = Pipe()
        task.standardOutput = out
        task.standardError = err
        do {
            try task.run()
        } catch {
            return (1, Data())
        }
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            task.waitUntilExit()
            group.leave()
        }
        if group.wait(timeout: .now() + wallTimeoutSeconds) == .timedOut {
            task.terminate()
            _ = group.wait(timeout: .now() + 2)
            if task.isRunning {
                kill(task.processIdentifier, SIGKILL)
            }
            return (124, Data())
        }
        return (task.terminationStatus, out.fileHandleForReading.readDataToEndOfFile())
    }

    static func ftpReachable(host: String, port: String) -> Bool {
        let (status, _) = runCurl(
            ["-s", "--connect-timeout", "3", "-m", "5", "ftp://\(host):\(port)/"],
            wallTimeoutSeconds: 8
        )
        return status == 0
    }

    static func ftpList(host: String, port: String, path: String) -> String? {
        let (status, data) = runCurl(
            ["-s", "--connect-timeout", "5", "-m", "15", "ftp://\(host):\(port)\(path)"],
            wallTimeoutSeconds: 20
        )
        guard status == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func ftpFileExists(host: String, port: String, path: String) -> Bool {
        // HEAD-ish: size only — avoid downloading large logs for existence checks.
        let (status, _) = runCurl(
            ["-s", "--connect-timeout", "5", "-m", "15", "-I", "ftp://\(host):\(port)\(path)"],
            wallTimeoutSeconds: 20
        )
        return status == 0
    }

    static func ftpDownload(host: String, port: String, path: String) -> String? {
        let (status, data) = runCurl(
            ["-s", "--connect-timeout", "5", "-m", "30", "ftp://\(host):\(port)\(path)"],
            wallTimeoutSeconds: 35
        )
        guard status == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

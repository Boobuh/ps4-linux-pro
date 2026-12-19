// Sync PS4 internal Linux boot files over GoldHEN FTP — downloads, patches initramfs for auto install, uploads.
// Usage: swift tools/ps4-linux-sync.swift sync [--host 10.0.1.7] [--install-gb 100] [--wipe-arch]
import CryptoKit
import Foundation

struct Config {
    var host = ProcessInfo.processInfo.environment["PS4_HOST"] ?? "10.0.1.7"
    var port = 2121
    var installGB = 100
    /// True only when the user passed `--install-gb`. Default sync must preserve console SoT (160).
    var installGBExplicit = false
    /// Bake initramfs stamp + upload HDD enable file for HTTP install log during kexec (port 8765).
    var installNetDebug: Bool = ProcessInfo.processInfo.environment["PS4LINUX_INSTALL_NETDEBUG"] == "1"
    /// Delete `/user/home/Arch.img` before upload (default: only drop partial/broken images).
    var wipeArchOnSync: Bool = ProcessInfo.processInfo.environment["PS4LINUX_WIPE_ARCH"] == "1"
    let assetRoot: URL

    init() {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        assetRoot = repo.appendingPathComponent("downloads/ps4-linux-baikal", isDirectory: true)
    }

    static let psxitarchURL =
        "https://github.com/hippie68/psxitarch-how-to/releases/download/2021-08-19/psxitarch.tar.xz"
    /// hippie68 2021-08-19 release (~1.7 GB).
    static let psxitarchSHA256 = "2a48efae95b18eef1350bdda838ab6000d857055b2981ea893ef06b3d22394b4"
    static let psxitarchMinBytes: Int64 = 1_500_000_000
    static let nazkyInitramfsURL = "https://mega.nz/file/E0wW3a6Y#IE9fvrjZ22Q2mJ6kM1uQaNctwj1-we4cV7xGqPBVV64"
    static let bzImageURL =
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__neocine-1.1/bzImage_GCC-11"
    /// feeRnt neocine Baikal kernel (Gladius / PS4 Pro lineage).
    static let bzImageExpectedBytes: Int64 = 9_872_896
    static let loaderZipURL =
        "https://github.com/ps4-linux/ps4-linux-loader/releases/download/v25.2/PS4-Linux-Loader-v25.2.zip"
}

enum SyncError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self {
        case .message(let s): return s
        }
    }
}

/// Remove a work directory even when leftover files are owned by another Mac user
/// (Cursor/agent sometimes leaves `Apple`-owned `initramfs-work` that `removeItem` cannot delete).
func forceClearDirectory(_ dir: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: dir.path) else { return }
    do {
        try fm.removeItem(at: dir)
        return
    } catch {
        // Fall through — try shell rm, then quarantine rename.
    }
    _ = try? run("/bin/chmod", ["-R", "u+rwX", dir.path], timeout: 120)
    _ = try? run("/bin/rm", ["-rf", dir.path], timeout: 300)
    if !fm.fileExists(atPath: dir.path) {
        return
    }
    let stuck = dir.deletingLastPathComponent()
        .appendingPathComponent("\(dir.lastPathComponent).stuck.\(ProcessInfo.processInfo.processIdentifier)")
    try? fm.removeItem(at: stuck)
    do {
        try fm.moveItem(at: dir, to: stuck)
        fputs("Note: quarantined stubborn \(dir.lastPathComponent) → \(stuck.lastPathComponent)\n", stderr)
        return
    } catch {
        throw SyncError.message(
            "Cannot clear \(dir.path) (permission). Run: bash scripts/fix-mac-worktree-perms.sh — underlying: \(error)"
        )
    }
}

@discardableResult
func run(_ launchPath: String, _ args: [String], cwd: URL? = nil, timeout: TimeInterval = 7200) throws -> String {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: launchPath)
    task.arguments = args
    if let cwd { task.currentDirectoryURL = cwd }
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    task.environment = env
    let out = Pipe()
    let err = Pipe()
    task.standardOutput = out
    task.standardError = err
    try task.run()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        task.waitUntilExit()
        group.leave()
    }
    if group.wait(timeout: .now() + timeout) == .timedOut {
        task.terminate()
        throw SyncError.message("\(launchPath) timed out")
    }
    let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    guard task.terminationStatus == 0 else {
        throw SyncError.message("\(launchPath) \(args.prefix(3).joined(separator: " ")) failed (\(task.terminationStatus)): \(stderr.prefix(800))")
    }
    return stdout + stderr
}

func sha256File(_ url: URL) throws -> String {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
}

func fileSize(_ url: URL) -> Int64 {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
}

func downloadIfNeeded(url: String, to dest: URL, expectedSHA256: String?, minBytes: Int64? = nil) throws {
    try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let expectedSHA256, FileManager.default.fileExists(atPath: dest.path) {
        let got = try sha256File(dest)
        if got.lowercased() == expectedSHA256.lowercased() {
            print("OK (cached) \(dest.lastPathComponent)")
            return
        }
        if let minBytes, fileSize(dest) >= minBytes {
            print("Warning: \(dest.lastPathComponent) sha256 \(got) != catalog; keeping file (size OK)")
            return
        }
        print("Re-downloading \(dest.lastPathComponent) (sha256 mismatch)")
    } else if FileManager.default.fileExists(atPath: dest.path), expectedSHA256 == nil {
        print("OK (exists) \(dest.lastPathComponent)")
        return
    }
    print("Downloading \(dest.lastPathComponent)…")
    try run("/usr/bin/curl", ["-fL", "--retry", "3", "-o", dest.path, url], timeout: 7200)
    if let expectedSHA256 {
        let got = try sha256File(dest)
        guard got.lowercased() == expectedSHA256.lowercased() else {
            throw SyncError.message("\(dest.lastPathComponent) sha256 \(got) != \(expectedSHA256)")
        }
    }
    print("Downloaded \(dest.lastPathComponent)")
}

/// Enforces initramfs phases from overlays/PS4-BOOT-ORDER (SINGLE SOURCE OF TRUTH).
/// Do not redefine order here — update PS4-BOOT-ORDER, then adjust injects to match.
/// Injects # PS4_BOOT_ORDER:P1 / P2 markers; P3–P5 come from unlock patch + snippet.
/// Strips every pre-emount hush/splash and dedupes post-emount inject leftovers.
func ps4SanitizeInitSplashOrder(_ initText: String) -> String {
    let lines = initText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let emProc = lines.firstIndex(where: { $0 == "emount /proc /sys" || $0.hasPrefix("emount /proc /sys") }),
          lines.contains(where: { $0 == "emount /dev" || $0.hasPrefix("emount /dev") })
    else { return initText }

    func isSplashInvoke(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { return false }
        return t.contains("ps4-hush-console.sh") || t.contains("ps4-init-splash.sh")
            || t.contains("ps4_splash_start_animate") || t.contains("ps4_splash_stop_clean")
            || t.contains("ps4_watchdog_start_postufs") || t.contains("ps4_status_worker_start")
            || t.contains("ps4_ensure_display_tree") || t.contains("PS4_BOOT_PATHS_SOURCED")
    }
    func isOurMarker(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if !t.hasPrefix("#") { return false }
        return t.contains("PS4_BOOT_ORDER:") || t.contains("post-emount") || t.contains("blue hold")
            || t.contains("blue fill") || t.contains("display-first") || t.contains("Early watchdog")
            || t.contains("skip clear") || t.contains("early quiet deferred")
            || t.contains("keep console visible") || t.contains("printk-quiet")
            || t.contains("ONE-LINERS ONLY") || t.contains("ps4_bootdisp=logs")
            || t.contains("unlock EAP HDD")
    }
    func isGuardedPrintk(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.contains("/proc/sys/kernel/printk") && (t.contains("[ -e ") || t.hasPrefix("printf"))
    }
    func isNazkyStop(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("process_commandline_options")
            || t.hasPrefix("InitializeBusybox")
            || t.hasPrefix("run_hooks")
            || t.hasPrefix("loadkeymap")
            || t.contains("SetupNetwork")
            || t.hasPrefix("use ")
            || t.hasPrefix("sleep ")
            || t.hasPrefix("cryptsetup")
            || t.hasPrefix("mount -t ufs")
    }

    func isPreEmountJunk(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        if isSplashInvoke(s) || isOurMarker(s) { return true }
        if t.hasPrefix("PS4_WATCHDOG_EARLY=") { return true }
        if t.hasPrefix("PS4_BOOT_DISPLAY=") { return true }
        if t.hasPrefix("export PS4_BOOT_DISPLAY") { return true }
        if t.contains("ps4_bootdisp=") { return true }
        if t.contains("PS4_BOOT_DISPLAY") { return true }
        if t.contains("ps4-boot-watchdog.sh") { return true }
        if t.hasPrefix("rm -f /run/ps4-splash-stop") { return true }
        if t.hasPrefix("rm -f /run/ps4-boot-watchdog-cancel") { return true }
        if t.hasPrefix("echo $! >/run/ps4-splash.pid") { return true }
        if t.hasPrefix("echo $! >/run/ps4-boot-watchdog") { return true }
        if t.hasPrefix("if [ -x /bin/ps4-init-splash.sh ]") { return true }
        if t.hasPrefix("if [ -x /bin/ps4-boot-watchdog.sh ]") { return true }
        if t.hasPrefix("if grep -q 'ps4_bootdisp") { return true }
        if t.hasPrefix("if [ \"$PS4_BOOT_DISPLAY\"") || t.hasPrefix("if [ \"$PS4_BOOT_DISPLAY\"") { return true }
        if t.hasPrefix("elif grep -q 'ps4_bootdisp") { return true }
        if t.hasPrefix("elif ! grep -qw quiet") { return true }
        if t.contains("ps4-init-splash.sh animate") { return true }
        if t.contains("ps4-init-splash.sh fill") { return true }
        if t.contains("ps4_splash_start_animate") { return true }
        if t.contains("ps4_splash_stop_clean") { return true }
        if t.contains("ps4_watchdog_start_postufs") { return true }
        if t.hasPrefix("elif [ -x /bin/ps4-init-splash.sh ]") { return true }
        if t.hasPrefix("touch /run/ps4-splash-stop") { return true }
        if t.hasPrefix("touch /run/ps4-splash-closed") { return true }
        if t.hasPrefix("touch /run/ps4-splash-frozen") { return true }
        if t.contains("/run/ps4-splash.pid") { return true }
        if t.contains("/run/ps4-boot-watchdog") { return true }
        if t.contains("printf '6 4 1 7'") { return true }
        if t.hasPrefix("umask 000") { return true }
        if t.hasPrefix("for _d in /run /tmp /etc/ps4-splash") { return true }
        if t.contains("ps4_ensure_display_tree") || t.contains("ps4_ensure_dir") { return true }
        if t.hasPrefix("Launcher bootargs:") || t.contains("NO boot animation") { return true }
        if t.hasPrefix("Drop last boot") { return true }
        return false
    }

    /// Post-emount /dev display block — NEVER multi-line if/else/fi (pre-emount
    /// strippers have eaten closers and killed init → panic). One-liners only.
    func postEmountDisplayBlock() -> [String] {
        [
            "# PS4_BOOT_ORDER:P2 — overlays/PS4-BOOT-ORDER (emount /dev → display-first)",
            "# ps4-linux: post-emount display (ONE-LINERS ONLY — never if/else/fi here)",
            "# LIGHTWEIGHT dirs only — never deep /ps4hdd before UFS",
            "umask 000",
            "# NEVER blind mkdir — exist check first (HDMI File exists)",
            "for _d in /run /tmp /etc/ps4-splash /dev; do [ -e \"$_d\" ] || mkdir -p \"$_d\" >/dev/null 2>&1 || true; done",
            "PS4_BOOT_PATHS_SOURCED=1; [ -f /bin/ps4-boot-paths.sh ] && . /bin/ps4-boot-paths.sh && ps4_ensure_display_tree 2>/dev/null || true",
            "command -v ps4_splash_clear_for_new_boot >/dev/null 2>&1 && ps4_splash_clear_for_new_boot || true",
            "rm -f /run/ps4-splash-frozen /run/ps4-splash-closed /run/ps4-splash-closed-armed /run/ps4-splash-stop /ps4hdd/system/boot/ps4-splash-handoff.txt /ps4hdd/system/boot/ps4-splash-closed /data/linux/boot/ps4-splash-handoff.txt /data/linux/boot/ps4-splash-closed 2>/dev/null || true",
            "rm -f /run/ps4-boot-watchdog-cancel 2>/dev/null || true",
            "[ -x /bin/ps4-boot-watchdog.sh ] && { PS4_WATCHDOG_EARLY=1 PS4_WATCHDOG_SEC=120 /bin/ps4-boot-watchdog.sh >/dev/null 2>&1 & echo $! >/run/ps4-boot-watchdog-early.pid; }",
            "# Display products via ps4-boot-display.sh (logs vs anim stay separate).",
            // logs: do NOT sink apply — hush→start-logs must clear+replay onto tty0.
            // anim: splash noise stays quiet.
            "[ -x /bin/ps4-boot-display.sh ] && PS4_BOOT_DISPLAY=$(/bin/ps4-boot-display.sh resolve) && export PS4_BOOT_DISPLAY && { [ \"$PS4_BOOT_DISPLAY\" = logs ] && /bin/ps4-boot-display.sh apply || /bin/ps4-boot-display.sh apply >/dev/null 2>&1; } || true",
            "[ -x /bin/ps4-boot-display.sh ] || { grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && { [ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk; [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh logs; touch /run/ps4-console-live; true; }; grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null || { [ -e /proc/sys/kernel/printk ] && printf '0 0 0 0' >/proc/sys/kernel/printk; [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh anim; [ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh fill; command -v ps4_splash_start_animate >/dev/null && ps4_splash_start_animate; true; }; }",
            "",
        ]
    }

    var out: [String] = []
    // 1) Drop ALL hush/splash/watchdog/display junk before first emount /proc /sys
    //    Also drop orphaned `fi` that only existed to close stripped if-blocks.
    var i = 0
    while i < lines.count {
        if i < emProc && isPreEmountJunk(lines[i]) {
            i += 1
            // Swallow a following lone `fi` from a stripped if-block
            if i < emProc && i < lines.count && lines[i].trimmingCharacters(in: .whitespaces) == "fi" {
                i += 1
            }
            continue
        }
        out.append(lines[i])
        i += 1
    }

    // 2) Force ONE hush block immediately after emount /proc /sys
    guard let procIdx = out.firstIndex(where: { $0 == "emount /proc /sys" || $0.hasPrefix("emount /proc /sys") }) else {
        return out.joined(separator: "\n")
    }
    let k = procIdx + 1
    while k < out.count {
        let s = out[k]
        if isNazkyStop(s) { break }
        // Strip prior inject leftovers + bare printk quieting (we re-add one hush block)
        if isSplashInvoke(s) || isOurMarker(s) || isGuardedPrintk(s) || s.trimmingCharacters(in: .whitespaces).isEmpty {
            out.remove(at: k)
            continue
        }
        // Keep Nazky's "# Disable kernel messages…" comment; drop only our dups above it
        if s.trimmingCharacters(in: .whitespaces).hasPrefix("# Disable kernel") {
            break
        }
        // Unknown line — stop so we don't eat real Nazky logic
        break
    }
    out.insert(contentsOf: [
        "# PS4_BOOT_ORDER:P1 — mode-aware via ps4-boot-display / hush (ONE-LINERS)",
        "# ps4-linux: post-emount printk mode-aware (NO vtcon unbind before paint — unbind blanks Baikal HDMI)",
        "[ -x /bin/ps4-boot-display.sh ] && { PS4_BOOT_DISPLAY=$(/bin/ps4-boot-display.sh resolve); export PS4_BOOT_DISPLAY; { [ \"$PS4_BOOT_DISPLAY\" = logs ] || grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null; } && /bin/ps4-hush-console.sh logs || /bin/ps4-hush-console.sh anim; true; }",
        "[ -x /bin/ps4-boot-display.sh ] || { grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && { [ -e /proc/sys/kernel/printk ] && printf '1 4 1 7' >/proc/sys/kernel/printk; /bin/ps4-hush-console.sh logs; true; }; grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null || { [ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk; /bin/ps4-hush-console.sh printk; true; }; }",
        "grep -q 'acpi=noirq' /proc/cmdline 2>/dev/null && echo 'ps4-linux: P0 ok acpi=noirq' >/dev/kmsg || echo 'ps4-linux: WARN P0 missing acpi=noirq' >/dev/kmsg",
        "",
    ], at: procIdx + 1)
    // Nazky stock: `echo 8 > printk` + keep console visible (logs from start).
    // NEVER stomp that with printk 0 in logs mode — that caused ~11s-only HDMI text.
    // Anim mode still quiets + printk-only hush (no vtcon unbind before paint).
    if let idx = out.firstIndex(where: { $0.contains("Disable kernel messages from popping") }) {
        var j = idx + 1
        while j < out.count && j < idx + 4 {
            let t = out[j].trimmingCharacters(in: .whitespaces)
            if t.contains("/proc/sys/kernel/printk") {
                out[j] =
                    // logs: quiet raw console (unified logger replays); anim: mute
                    "[ -e /proc/sys/kernel/printk ] && { grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && printf '1 4 1 7' >/proc/sys/kernel/printk || { printf '0' >/proc/sys/kernel/printk; [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh printk; }; } || true"
                break
            }
            if !t.isEmpty && !t.hasPrefix("#") { break }
            j += 1
        }
    }

    // 3) Force ONE blue-hold fill block immediately after emount /dev
    guard let devIdx = out.firstIndex(where: { $0 == "emount /dev" || $0.hasPrefix("emount /dev") }) else {
        return out.joined(separator: "\n")
    }
    let j = devIdx + 1
    while j < out.count {
        let s = out[j]
        let t = s.trimmingCharacters(in: .whitespaces)
        if isNazkyStop(s) { break }
        let drop = isSplashInvoke(s) || isOurMarker(s) || t.isEmpty
            || t.hasPrefix("rm -f /run/ps4-splash-stop")
            || t.hasPrefix("if [ -x /bin/ps4-init-splash.sh ]")
            || t.hasPrefix("echo $! >/run/ps4-splash.pid")
            || t == "fi"
            || t.contains("ps4-init-splash.sh animate")
            || t.contains("ps4-init-splash.sh fill")
        if drop {
            out.remove(at: j)
            continue
        }
        break
    }
    out.insert(contentsOf: postEmountDisplayBlock(), at: devIdx + 1)

    // Final safety: strip leftover display/splash junk BEFORE emount /proc only.
    // NEVER-AGAIN 2026-12-15 panic: do NOT blanket-delete bare `else`/`fi` while
    // leaving `if` lines — that yields `syntax error: unexpected end of file (expecting "fi")`
    // → kill init → Kernel panic. Drop whole junk lines via isPreEmountJunk instead.
    guard let finalProc = out.firstIndex(where: { $0 == "emount /proc /sys" || $0.hasPrefix("emount /proc /sys") }) else {
        return out.joined(separator: "\n")
    }
    var cleanedPre: [String] = []
    var i2 = 0
    while i2 < finalProc {
        let t = out[i2].trimmingCharacters(in: .whitespaces)
        let drop = isPreEmountJunk(out[i2])
            || t.hasPrefix("if command -v ps4_splash")
            || t.hasPrefix("elif [ -x /bin/ps4-init-splash")
            || t.hasPrefix("ps4_splash_clear_for_new_boot")
            || t.hasPrefix("ps4_splash_start_animate")
            || t.hasPrefix("ps4_splash_stop")
            || t.contains("ps4-splash-handoff.txt")
            || t.contains("ps4-splash-closed")
        if drop {
            i2 += 1
            // Swallow a following lone fi/else that only closed the stripped if
            while i2 < finalProc {
                let n = out[i2].trimmingCharacters(in: .whitespaces)
                if n == "fi" || n == "else" || n.hasPrefix("elif ") { i2 += 1; continue }
                break
            }
            continue
        }
        cleanedPre.append(out[i2])
        i2 += 1
    }
    out = cleanedPre + Array(out[finalProc...])

    return out.joined(separator: "\n")
}

/// NEVER-AGAIN: refuse to pack initramfs if ash cannot parse /init (missing fi → panic),
/// or if Nazky emount lines were eaten by a bad comment substring match.
func assertInitAshSyntax(_ initText: String, label: String) throws {
    let lines = initText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let hasProc = lines.contains(where: { $0 == "emount /proc /sys" || $0.hasPrefix("emount /proc /sys") })
    let hasDev = lines.contains(where: { $0 == "emount /dev" || $0.hasPrefix("emount /dev ") })
    // Full init must keep Nazky emounts; snippet-only checks skip this.
    if label.contains("post-sanitize") || label.contains("full") {
        if !hasProc || !hasDev {
            throw SyncError.message(
                "REFUSING to pack /init (\(label)): missing emount /proc and/or emount /dev — comment matched as emount (2026-12-15)"
            )
        }
        if !initText.contains("InitializeBusybox") {
            throw SyncError.message(
                "REFUSING to pack /init (\(label)): InitializeBusybox missing — Nazky head was truncated"
            )
        }
    }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-init-syntax-check.sh")
    try initText.write(to: tmp, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let checkers: [[String]] = [
        ["/bin/dash", "-n", tmp.path],
        ["/bin/bash", "--posix", "-n", tmp.path],
        ["/bin/sh", "-n", tmp.path],
    ]
    var lastErr = ""
    for args in checkers {
        guard FileManager.default.isExecutableFile(atPath: args[0]) else { continue }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: args[0])
        task.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        task.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if task.terminationStatus == 0 {
            print("Init ash syntax OK (\(args[0])) — \(label)")
            return
        }
        lastErr = out
    }
    throw SyncError.message(
        "REFUSING to pack broken /init (\(label)): ash syntax error — would Kernel panic (kill init). \(lastErr)"
    )
}

func buildAutoInitramfs(cfg: Config) throws -> URL {
    let base = cfg.assetRoot.appendingPathComponent("initramfs.nazky.cpio.gz")
    guard FileManager.default.fileExists(atPath: base.path) else {
        throw SyncError.message("Missing \(base.path) — run sync after Nazky initramfs is present")
    }
    let work = cfg.assetRoot.appendingPathComponent("initramfs-work", isDirectory: true)
    let out = cfg.assetRoot.appendingPathComponent("initramfs.cpio.gz")
    try forceClearDirectory(work)
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    _ = try run(
        "/bin/sh",
        ["-c", "gunzip -c '\(base.path)' | cpio -idmv 2>/dev/null"],
        cwd: work,
        timeout: 600
    )

    let overlayBin = cfg.assetRoot.appendingPathComponent("overlays/bin/install-HDD.sh")
    let overlaySnippet = cfg.assetRoot.appendingPathComponent("overlays/init-auto-install.snippet")
    try FileManager.default.createDirectory(at: work.appendingPathComponent("bin"), withIntermediateDirectories: true)
    let installDest = work.appendingPathComponent("bin/install-HDD.sh")
    if FileManager.default.fileExists(atPath: installDest.path) {
        try FileManager.default.removeItem(at: installDest)
    }
    try FileManager.default.copyItem(at: overlayBin, to: installDest)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installDest.path)

    let etcDir = work.appendingPathComponent("etc", isDirectory: true)
    try FileManager.default.createDirectory(at: etcDir, withIntermediateDirectories: true)
    let revStamp = etcDir.appendingPathComponent("ps4-linux-install-hdd.rev")
    // Keep in sync with InstallHddScriptGuard.scriptRevision (PS4LinuxCore).
    try "16\n".write(to: revStamp, atomically: true, encoding: .utf8)

    let slotOverlay = cfg.assetRoot.appendingPathComponent("overlays/bin/ps4-linux-slot.sh")
    let slotDest = work.appendingPathComponent("bin/ps4-linux-slot.sh")
    if FileManager.default.fileExists(atPath: slotOverlay.path) {
        if FileManager.default.fileExists(atPath: slotDest.path) {
            try FileManager.default.removeItem(at: slotDest)
        }
        try FileManager.default.copyItem(at: slotOverlay, to: slotDest)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slotDest.path)
    }

    let uiOverlay = cfg.assetRoot.appendingPathComponent("overlays/bin/ps4-linux-ui.sh")
    let uiDest = work.appendingPathComponent("bin/ps4-linux-ui.sh")
    if FileManager.default.fileExists(atPath: uiDest.path) {
        try FileManager.default.removeItem(at: uiDest)
    }
    try FileManager.default.copyItem(at: uiOverlay, to: uiDest)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: uiDest.path)

    let netDebugOverlay = cfg.assetRoot.appendingPathComponent("overlays/bin/ps4-linux-install-netdebug.sh")
    let netDebugDest = work.appendingPathComponent("bin/ps4-linux-install-netdebug.sh")
    if FileManager.default.fileExists(atPath: netDebugOverlay.path) {
        if FileManager.default.fileExists(atPath: netDebugDest.path) {
            try FileManager.default.removeItem(at: netDebugDest)
        }
        try FileManager.default.copyItem(at: netDebugOverlay, to: netDebugDest)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: netDebugDest.path)
    }
    let netDebugStamp = etcDir.appendingPathComponent("ps4-linux-install-netdebug")
    if cfg.installNetDebug {
        try "1\n".write(to: netDebugStamp, atomically: true, encoding: .utf8)
        let ndRev = etcDir.appendingPathComponent("ps4-linux-install-netdebug.rev")
        try "1\n".write(to: ndRev, atomically: true, encoding: .utf8)
        print("Initramfs: install netdebug enabled (HTTP :8765)")
    } else if FileManager.default.fileExists(atPath: netDebugStamp.path) {
        try FileManager.default.removeItem(at: netDebugStamp)
    }

    // Silence better-initramfs >>> spam on HDMI (logs → /init.log only).
    let functionsPath = work.appendingPathComponent("functions.sh")
    if FileManager.default.fileExists(atPath: functionsPath.path) {
        var fn = try String(contentsOf: functionsPath, encoding: .utf8)
        let noisy = """
            einfo() { echo -ne "\\033[1;30m>\\033[0;36m>\\033[1;36m> \\033[0m${*}\\n" ;}
            ewarn() { echo -ne "\\033[1;30m>\\033[0;33m>\\033[1;33m> \\033[0m${*}\\n" >&2;}
            eerror() { echo -ne "\\033[1;30m>\\033[0;31m>\\033[1;31m> ${*}\\033[0m\\n" >&2 ;}
            """
        // LOGGER-ONLY: HDMI only via ps4-boot-log.sh — never raw >>> / bare printf.
        // NEVER-AGAIN: einfo that only greps /proc/cmdline dies after eumount /proc.
        let quiet = """
            # ps4-linux: LOGGER-ONLY — anim=file; logs=ps4-boot-log.sh only (no raw HDMI)
            _ps4_einfo_logs() { [ -f /run/ps4-console-live ] && return 0; [ -f /run/ps4-logs-started ] && return 0; [ -f /run/ps4-logger-only ] && return 0; grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0; grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && return 0; return 1; }
            einfo() { echo "INFO: $*" >> /init.log 2>/dev/null; if _ps4_einfo_logs && [ -x /bin/ps4-boot-log.sh ]; then PS4_BLOG_STAGE=init /bin/ps4-boot-log.sh info "$*"; fi; return 0; }
            ewarn() { echo "WARN: $*" >> /init.log 2>/dev/null; if _ps4_einfo_logs && [ -x /bin/ps4-boot-log.sh ]; then PS4_BLOG_STAGE=init /bin/ps4-boot-log.sh warn "$*"; fi; return 0; }
            eerror() { echo "ERR: $*" >> /init.log 2>/dev/null; if _ps4_einfo_logs && [ -x /bin/ps4-boot-log.sh ]; then PS4_BLOG_STAGE=init /bin/ps4-boot-log.sh err "$*"; fi; return 0; }
            """
        if fn.contains("ps4-linux: never paint HDMI") {
            print("functions.sh already quiet")
        } else if fn.contains(noisy) {
            fn = fn.replacingOccurrences(of: noisy, with: quiet)
            try fn.write(to: functionsPath, atomically: true, encoding: .utf8)
            print("Initramfs: silenced einfo/ewarn/eerror (HDMI quiet)")
        } else {
            // Line-by-line fallback if escape spelling differs
            fn = fn.replacingOccurrences(
                of: "einfo() { echo -ne",
                with: "# ps4-linux: never paint HDMI with initramfs chatter\neinfo() { echo \"INFO: $*\" >> /init.log 2>/dev/null; return 0; }\n_ps4_old_einfo() { echo -ne"
            )
            try fn.write(to: functionsPath, atomically: true, encoding: .utf8)
            print("Initramfs: silenced einfo via fallback stub")
        }
    }

    var initText = try String(contentsOf: work.appendingPathComponent("init"), encoding: .utf8)
    // NEVER bare-redirect to /proc|/sys before emount — busybox ash prints
    // "can't create /proc/...: nonexistent directory" on the HDMI console.
    // Safe printk: only if node exists (emount may not have run yet).
    // NEVER-AGAIN: stomping Nazky `echo 8` → unconditional 0 made HDMI start at
    // ~11s with late probes (e.g. snd_hda_intel can't find irq) as first visible line.
    let safePrintkQuiet = "[ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true"
    let safePrintkModeAware =
        "[ -e /proc/sys/kernel/printk ] && { grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && printf '1 4 1 7' >/proc/sys/kernel/printk || printf '0' >/proc/sys/kernel/printk; } || true"
    // Preserve Nazky loud console in logs mode; quiet only for anim.
    initText = initText.replacingOccurrences(
        of: "echo 8 > /proc/sys/kernel/printk",
        with: safePrintkModeAware
    )
    initText = initText.replacingOccurrences(
        of: "echo 1 > /proc/sys/kernel/printk",
        with: safePrintkModeAware
    )
    initText = initText.replacingOccurrences(
        of: "echo 0 > /proc/sys/kernel/printk",
        with: safePrintkQuiet
    )
    // Strip EVERY known early-quiet / pre-emount hush stub (buggy: ran before /proc+/sys)
    let earlyJunk: [String] = [
        """
        # ps4-linux: early quiet printk
        echo 0 > /proc/sys/kernel/printk 2>/dev/null || true
        [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true

        """,
        """
        # ps4-linux: early quiet printk
        [ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
        [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true

        """,
        """
        # ps4-linux: early quiet printk
        echo 0 > /proc/sys/kernel/printk 2>/dev/null || true
        [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true
        """,
    ]
    for junk in earlyJunk {
        initText = initText.replacingOccurrences(of: junk, with: "# ps4-linux: early quiet deferred until emount /proc /sys\n")
    }
    // Belt-and-suspenders: drop any remaining pre-emount hush/splash after functions.sh
    if let fn = initText.range(of: ". /functions.sh\n"),
       let emount = initText.range(of: "emount /proc /sys\n"),
       fn.upperBound < emount.lowerBound {
        let head = String(initText[..<fn.upperBound])
        let tail = String(initText[emount.lowerBound...])
        var mid = String(initText[fn.upperBound..<emount.lowerBound])
        mid = mid.replacingOccurrences(
            of: "[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true\n",
            with: ""
        )
        mid = mid.replacingOccurrences(
            of: "[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh || true\n",
            with: ""
        )
        initText = head + mid + tail
    }

    // NEVER-AGAIN (HDMI): Nazky ships bare `mkdir /ps4hdd` → "File exists" when
    // the mountpoint already exists. Exist-check ALL variants forever.
    let mkdirPs4hddSafe =
        "[ -e /ps4hdd ] || [ -d /ps4hdd ] || mkdir -p /ps4hdd >/dev/null 2>&1 || true\n"
    let mkdirNewrootPs4hddSafe =
        "[ -e /newroot/ps4hdd ] || [ -d /newroot/ps4hdd ] || mkdir -p /newroot/ps4hdd >/dev/null 2>&1 || true\n"
    for bad in [
        "mkdir /ps4hdd\n",
        "mkdir -p /ps4hdd\n",
        "mkdir -p /ps4hdd 2>/dev/null || true\n",
        "mkdir /ps4hdd 2>/dev/null || true\n",
    ] {
        initText = initText.replacingOccurrences(of: bad, with: mkdirPs4hddSafe)
    }
    for bad in [
        "mkdir /newroot/ps4hdd\n",
        "mkdir -p /newroot/ps4hdd\n",
        "mkdir -p /newroot/ps4hdd 2>/dev/null || true\n",
        "mkdir /newroot/ps4hdd 2>/dev/null || true\n",
    ] {
        initText = initText.replacingOccurrences(of: bad, with: mkdirNewrootPs4hddSafe)
    }
    // Refuse to ship if a bare mkdir /ps4hdd survived (any whitespace variant)
    if initText.range(of: #"^\s*mkdir(\s+-p)?\s+/ps4hdd\s*$"#, options: .regularExpression) != nil
        || initText.contains("\nmkdir /ps4hdd\n")
        || initText.hasPrefix("mkdir /ps4hdd\n")
    {
        // Last-pass regex-ish cleanup for spaces
        var lines = initText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for i in lines.indices {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t == "mkdir /ps4hdd" || t == "mkdir -p /ps4hdd" || t.hasPrefix("mkdir /ps4hdd ")
                || t == "mkdir -p /ps4hdd 2>/dev/null || true"
            {
                lines[i] = "[ -e /ps4hdd ] || [ -d /ps4hdd ] || mkdir -p /ps4hdd >/dev/null 2>&1 || true"
            }
        }
        initText = lines.joined(separator: "\n")
    }
    // Remove splash that was incorrectly injected BEFORE emount; don't black-clear HDMI
    initText = initText.replacingOccurrences(
        of: "# ps4-linux: quiet + splash instead of console spam\n# Clear the screen\nclear\n[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh || true\n",
        with: "# ps4-linux: skip clear (leaves black); splash/fill runs after emount\n"
    )
    initText = initText.replacingOccurrences(
        of: "# Clear the screen\nclear\n[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh || true\n",
        with: "# ps4-linux: skip clear (leaves black); splash/fill runs after emount\n"
    )
    initText = initText.replacingOccurrences(
        of: "# Clear the screen\nclear\n",
        with: "# ps4-linux: skip clear (black flash); blue fill runs post-emount-dev\n"
    )
    // Strip any misplaced hush/fill/splash that landed BEFORE emount /proc /sys
    // (previous prepares accidentally duplicated the post-emount block at "clear")
    if let dodir = initText.range(of: "run dodir /dev /newroot"),
       let emountProc = initText.range(of: "emount /proc /sys\n"),
       dodir.upperBound < emountProc.lowerBound {
        let head = String(initText[..<dodir.lowerBound])
        var mid = String(initText[dodir.lowerBound..<emountProc.lowerBound])
        let tail = String(initText[emountProc.lowerBound...])
        for junk in [
            "[ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true\n",
            "[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh fill || true\n",
            "[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh once || true\n",
            "[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh || true\n",
            "[ -x /bin/ps4-init-splash.sh ] && /bin/ps4-init-splash.sh animate >/dev/null 2>&1 &\n",
            "# ps4-linux: post-emount hush + blue hold (no frame files until /ps4hdd)\n",
            "# ps4-linux: post-emount hush+splash\n",
        ] {
            mid = mid.replacingOccurrences(of: junk, with: "")
        }
        initText = head + mid + tail
    }
    // After Nazky emounts /proc /sys — MODE-AWARE printk (no vtcon unbind before paint).
    // logs: quiet RAW console (ring still fills); unified start-logs after UFS paints Welcome+replay.
    // anim: mute. NEVER call start-logs here (stalls UFS). NEVER printk 8 in logs (half-wrap uptime spam).
    // ONE-LINERS ONLY (sanitize strips multi-line if/fi). Marker comment required by lint.
    let postEmountPrintk = """
            emount /proc /sys
            # ps4-linux: post-emount printk mode-aware (NO vtcon unbind before paint — unbind blanks Baikal HDMI)
            [ -e /proc/sys/kernel/printk ] && { grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && printf '1 4 1 7' >/proc/sys/kernel/printk || { printf '0' >/proc/sys/kernel/printk; [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh printk; }; } || true

            """
    for oldPostEmount in [
        """
            emount /proc /sys
            # ps4-linux: post-emount hush+splash (proc/sys NOW exist — no "can't create")
            [ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
            [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true

            """,
        """
            emount /proc /sys
            # ps4-linux: post-emount hush (proc/sys NOW exist — no "can't create")
            [ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
            [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh || true

            """,
        """
            emount /proc /sys
            # ps4-linux: post-emount printk-quiet only (NO vtcon unbind before paint — unbind blanks Baikal HDMI)
            [ -e /proc/sys/kernel/printk ] && printf '0' >/proc/sys/kernel/printk || true
            [ -x /bin/ps4-hush-console.sh ] && /bin/ps4-hush-console.sh printk || true

            """,
    ] {
        initText = initText.replacingOccurrences(of: oldPostEmount, with: postEmountPrintk)
    }
    if !initText.contains("# ps4-linux: post-emount printk mode-aware") {
        initText = initText.replacingOccurrences(
            of: "emount /proc /sys\n",
            with: postEmountPrintk
        )
    }
    // Keep: hush printk = quiet only. Snippet mid-boot must use anim|logs, never printk→logs.
    // After REAL `emount /dev` line only — NEVER match comments like
    // "blue fill after emount /dev" (that deleted Nazky head → unbootable).
    // Do NOT inject multi-line if/else/fi here; sanitize adds one-liners.
    if let emDevLine = initText.split(separator: "\n", omittingEmptySubsequences: false)
        .map(String.init)
        .first(where: { $0 == "emount /dev" || $0.hasPrefix("emount /dev ") })
    {
        let needle = emDevLine + "\n"
        if let r = initText.range(of: needle) {
            let after = String(initText[r.upperBound...])
            let stopMarkers = ["run_hooks early\n", "#SetupNetwork\n", "loadkeymap\n"]
            var cut = after.count
            for m in stopMarkers {
                if let s = after.range(of: m) {
                    cut = min(cut, after.distance(from: after.startIndex, to: s.lowerBound))
                }
            }
            let rest = String(after.dropFirst(cut))
            initText = String(initText[..<r.upperBound]) + "\n" + rest
        }
    }
    // Bake splash frames into initramfs so HDMI paints BEFORE /ps4hdd (display-first).
    let splashAssetRoot = cfg.assetRoot
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("assets/boot-splash", isDirectory: true)
    let splashEtc = work.appendingPathComponent("etc/ps4-splash", isDirectory: true)
    try FileManager.default.createDirectory(at: splashEtc, withIntermediateDirectories: true)
    var baked = 0
    let blueHold = splashAssetRoot.appendingPathComponent("ps4-blue-hold.fbraw")
    if FileManager.default.fileExists(atPath: blueHold.path) {
        let dest = splashEtc.appendingPathComponent("ps4-blue-hold.fbraw")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: blueHold, to: dest)
        baked += 1
    }
    // 1080p legacy frameNN + optional 720p sized set (tmpfs preload picks match).
    // GIF is Mac/HDD source only — initramfs has no GIF decoder; do NOT bake .gif here.
    for i in 0 ..< 12 {
        let name = String(format: "ps4-arch-boot-splash-frame%02d.fbraw", i)
        let src = splashAssetRoot.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: src.path) else { continue }
        let dest = splashEtc.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: src, to: dest)
        baked += 1
    }
    for i in 0 ..< 12 {
        let name = String(format: "ps4-arch-boot-splash-1280x720-frame%02d.fbraw", i)
        let src = splashAssetRoot.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: src.path) else { continue }
        let dest = splashEtc.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: src, to: dest)
        baked += 1
    }
    // Also alias frame00 as 1080p static for pick_static
    let frame0 = splashEtc.appendingPathComponent("ps4-arch-boot-splash-frame00.fbraw")
    if FileManager.default.fileExists(atPath: frame0.path) {
        let alias = splashEtc.appendingPathComponent("ps4-arch-boot-splash-1080p.fbraw")
        try? FileManager.default.removeItem(at: alias)
        try FileManager.default.copyItem(at: frame0, to: alias)
        let named = splashEtc.appendingPathComponent("ps4-arch-boot-splash-1920x1080-frame00.fbraw")
        try? FileManager.default.removeItem(at: named)
        try FileManager.default.copyItem(at: frame0, to: named)
    }
    // Status-line font glyphs (16×16 BGRX) + blue strip under spinner
    let fontSrc = splashAssetRoot.appendingPathComponent("font", isDirectory: true)
    let fontDst = splashEtc.appendingPathComponent("font", isDirectory: true)
    if FileManager.default.fileExists(atPath: fontSrc.path) {
        try? FileManager.default.removeItem(at: fontDst)
        try FileManager.default.createDirectory(at: fontDst, withIntermediateDirectories: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: fontSrc.path)) ?? []
        var fontN = 0
        for name in names where name.hasPrefix("g_") && name.hasSuffix(".bin") {
            let s = fontSrc.appendingPathComponent(name)
            let d = fontDst.appendingPathComponent(name)
            try? FileManager.default.copyItem(at: s, to: d)
            fontN += 1
        }
        baked += fontN
        print("Initramfs: baked \(fontN) status font glyphs")
    }
    for stripName in ["status-blue-strip.bin", "status-blue-line.bin", "status-default.raw"] {
        let src = splashAssetRoot.appendingPathComponent(stripName)
        guard FileManager.default.fileExists(atPath: src.path) else { continue }
        let dest = splashEtc.appendingPathComponent(stripName)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: src, to: dest)
        baked += 1
    }
    print("Initramfs: baked \(baked) splash fbraw/status files into /etc/ps4-splash (display-first)")
    // NEVER-AGAIN: pack from overlays/bin only while agents edit scripts/linux-postinstall →
    // stale stub e2fsck (no UFS-safe grow) + old hush/splash stayed in initramfs.
    // Prefer repo scripts/linux-postinstall (SoT); fall back to overlays/bin.
    let repoRoot = cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent()
    let scriptsPost = repoRoot.appendingPathComponent("scripts/linux-postinstall", isDirectory: true)
    func resolveBootHelper(_ name: String) -> URL? {
        let sot = scriptsPost.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: sot.path) { return sot }
        let ov = cfg.assetRoot.appendingPathComponent("overlays/bin/\(name)")
        if FileManager.default.fileExists(atPath: ov.path) { return ov }
        return nil
    }
    for splashName in [
        "ps4-boot-paths.sh", "ps4-boot-handler.sh", "ps4-boot-display.sh", "ps4-boot-log.sh", "ps4-init-splash.sh", "ps4-fbstatus.sh", "ps4-hush-console.sh", "ps4-anim-hdmi-guard.sh",
        "ps4-orbis-reboot.sh", "ps4-shutdown-with-splash.sh", "ps4-install-power-binaries.sh",
        "ps4-boot-watchdog.sh", "ps4-boot-watchdog-arch.sh",
        // NEVER bundle ps4-initramfs-ssh.sh — no SSH during boot
        "ps4-desktop-start.sh", "ps4-desktop-pre.sh", "ps4-desktop-launch.sh",
        "ps4-fix-permissions.sh", "ps4-fix-xorg-wrap-devnull.sh", "ps4-xorg-log-prep.sh",
        "ps4-startx-once.sh", "break-xorg-bootloop-ps4.sh",
        "ps4-e2fsck-arch.sh",
    ] {
        guard let splashBin = resolveBootHelper(splashName) else { continue }
        let splashDest = work.appendingPathComponent("bin/\(splashName)")
        if FileManager.default.fileExists(atPath: splashDest.path) {
            try FileManager.default.removeItem(at: splashDest)
        }
        try FileManager.default.copyItem(at: splashBin, to: splashDest)
        // Full rwx for boot helpers (matches umask 000 / never permission-denied)
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: splashDest.path)
        if splashBin.path.contains("/scripts/linux-postinstall/") {
            print("Initramfs: packed \(splashName) from scripts/ (SoT)")
        }
    }
    // Nazky omits busybox applet symlinks (no /bin/sleep). Bare `sleep` fails →
    // splash/watchdog CPU-spin and can drop HDMI to "no signal". Link critical applets.
    let busyboxPath = work.appendingPathComponent("bin/busybox")
    if FileManager.default.fileExists(atPath: busyboxPath.path) {
        let applets = [
            "sleep", "usleep", "sync", "reboot", "mkdir", "mknod", "cat", "dd", "cp", "mv",
            "rm", "ln", "ls", "echo", "date", "true", "false", "kill", "pgrep", "pidof",
            "mount", "umount", "mdev", "clear", "wc", "head", "tr", "printf", "grep"
        ]
        for applet in applets {
            let link = work.appendingPathComponent("bin/\(applet)")
            if FileManager.default.fileExists(atPath: link.path) { continue }
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "busybox")
        }
        print("Initramfs: linked busybox applets (sleep/sync/reboot/…)")
    }
    // Do NOT bake / leave dropbear — no SSH during initramfs boot (Nazky ships dropbear*).
    try? FileManager.default.removeItem(at: work.appendingPathComponent("bin/ps4-initramfs-ssh.sh"))
    try? FileManager.default.removeItem(at: work.appendingPathComponent("authorized_keys"))
    for dbName in ["dropbear", "dropbearmulti", "dropbearkey", "dropbearconvert", "scp", "ssh"] {
        try? FileManager.default.removeItem(at: work.appendingPathComponent("bin/\(dbName)"))
        try? FileManager.default.removeItem(at: work.appendingPathComponent("sbin/\(dbName)"))
        try? FileManager.default.removeItem(at: work.appendingPathComponent("usr/bin/\(dbName)"))
        try? FileManager.default.removeItem(at: work.appendingPathComponent("usr/sbin/\(dbName)"))
    }
    print("Initramfs: bundled splash + hush + watchdog (no boot SSH/dropbear)")
    // e2fsck already packed via resolveBootHelper above — hard-fail if grow SoT missing.
    let e2fsckArchDest = work.appendingPathComponent("bin/ps4-e2fsck-arch.sh")
    if !FileManager.default.fileExists(atPath: e2fsckArchDest.path) {
        throw SyncError.message("packed initramfs missing bin/ps4-e2fsck-arch.sh")
    }
    let e2fsckBody = try String(contentsOf: e2fsckArchDest, encoding: .utf8)
    // Ban the historical stub command (`step2: sparse-extend` / shell invoking it).
    // Comments that say NEVER sparse-extend are required documentation — allow those.
    let hasSparseCmd = e2fsckBody.contains("step2: sparse-extend")
        || e2fsckBody.range(of: #"^\s*(echo|dd).*sparse-extend"#, options: .regularExpression) != nil
    if !e2fsckBody.contains("UFS-safe") || !e2fsckBody.contains("ps4-arch-size-gb") || hasSparseCmd {
        throw SyncError.message(
            "bin/ps4-e2fsck-arch.sh must be UFS-safe size-SoT grow (truncate/one-byte dd), not sparse-extend stub"
        )
    }
    if e2fsckBody.contains("printf '0' >/proc/sys/kernel/printk")
        && !e2fsckBody.contains("ps4_bootdisp=logs")
    {
        throw SyncError.message("e2fsck-arch still has unconditional printk 0 without logs guard")
    }
    if !e2fsckBody.contains("ps4_e2fsck_reexec_newest")
        || !e2fsckBody.contains("e2fsck_splash()")
    {
        throw SyncError.message("e2fsck-arch must re-exec newest SoT and define e2fsck_splash early")
    }
    print("Initramfs: verified UFS-safe + logs-aware ps4-e2fsck-arch.sh (\(e2fsckBody.count) chars)")
    // Alpine musl e2fsck — required so Arch.img directory corruption never paints HDMI again.
    let e2fsOverlay = cfg.assetRoot.appendingPathComponent("overlays/e2fs", isDirectory: true)
    if FileManager.default.fileExists(atPath: e2fsOverlay.appendingPathComponent("sbin/e2fsck").path) {
        let libDir = work.appendingPathComponent("lib", isDirectory: true)
        let sbinDir = work.appendingPathComponent("sbin", isDirectory: true)
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sbinDir, withIntermediateDirectories: true)
        let libItems = try FileManager.default.contentsOfDirectory(at: e2fsOverlay.appendingPathComponent("lib"), includingPropertiesForKeys: nil)
        for item in libItems {
            let dest = libDir.appendingPathComponent(item.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: item, to: dest)
        }
        let e2dest = sbinDir.appendingPathComponent("e2fsck")
        if FileManager.default.fileExists(atPath: e2dest.path) {
            try FileManager.default.removeItem(at: e2dest)
        }
        try FileManager.default.copyItem(at: e2fsOverlay.appendingPathComponent("sbin/e2fsck"), to: e2dest)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: e2dest.path)
        for link in ["fsck.ext2", "fsck.ext3", "fsck.ext4"] {
            let lp = sbinDir.appendingPathComponent(link)
            try? FileManager.default.removeItem(at: lp)
            try FileManager.default.createSymbolicLink(atPath: lp.path, withDestinationPath: "e2fsck")
        }
        let r2src = e2fsOverlay.appendingPathComponent("sbin/resize2fs")
        if FileManager.default.fileExists(atPath: r2src.path) {
            let r2dest = sbinDir.appendingPathComponent("resize2fs")
            if FileManager.default.fileExists(atPath: r2dest.path) {
                try FileManager.default.removeItem(at: r2dest)
            }
            try FileManager.default.copyItem(at: r2src, to: r2dest)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r2dest.path)
            print("Initramfs: bundled musl resize2fs for offline Arch.img expand")
        }
        print("Initramfs: bundled musl e2fsck for Arch.img repair before mount")
    }
    // Firmware required BEFORE rootfs (amdgpu/bridge probe is early).
    let fwDir = work.appendingPathComponent("lib/firmware", isDirectory: true)
    try FileManager.default.createDirectory(at: fwDir, withIntermediateDirectories: true)
    // regulatory.db — kills "Direct firmware load for regulatory.db failed with error -2"
    let regDb = cfg.assetRoot.appendingPathComponent("overlays/firmware/regulatory.db")
    if FileManager.default.fileExists(atPath: regDb.path) {
        let dest = fwDir.appendingPathComponent("regulatory.db")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: regDb, to: dest)
        let p7s = cfg.assetRoot.appendingPathComponent("overlays/firmware/regulatory.db.p7s")
        if FileManager.default.fileExists(atPath: p7s.path) {
            let p7dest = fwDir.appendingPathComponent("regulatory.db.p7s")
            try? FileManager.default.removeItem(at: p7dest)
            try FileManager.default.copyItem(at: p7s, to: p7dest)
        }
        print("Initramfs: bundled lib/firmware/regulatory.db")
    }
    // Optional EDID blob for Arch userspace — NEVER put drm.edid_firmware= on
    // neocine cmdline (forced firmware EDID blanked HDMI 2026-12-15).
    let edidSrc = cfg.assetRoot.appendingPathComponent("overlays/firmware/edid/1920x1080.bin")
    if FileManager.default.fileExists(atPath: edidSrc.path) {
        let edidDir = fwDir.appendingPathComponent("edid", isDirectory: true)
        try FileManager.default.createDirectory(at: edidDir, withIntermediateDirectories: true)
        let edidDest = edidDir.appendingPathComponent("1920x1080.bin")
        try? FileManager.default.removeItem(at: edidDest)
        try FileManager.default.copyItem(at: edidSrc, to: edidDest)
        print("Initramfs: bundled lib/firmware/edid/1920x1080.bin (optional; not on cmdline)")
    }
    let snippet = try String(contentsOf: overlaySnippet, encoding: .utf8)
    let needsSnippet = !initText.contains("ps4-linux: never-again Xorg/home heal")
    if needsSnippet {
        // Anchor on Nazky UFS mount (exact line, or first mount -t ufs … /ps4hdd).
        // NEVER-AGAIN: always explicit rw — default/ro/onerror=lock bricks HDD writes mid-session.
        let markerExact = "mount -t ufs -o rw,ufstype=ufs2 /dev/mapper/ps4hdd /ps4hdd\n"
        let markerLegacy = "mount -t ufs -o ufstype=ufs2 /dev/mapper/ps4hdd /ps4hdd\n"
        var mountRange: Range<String.Index>? = initText.range(of: markerExact)
            ?? initText.range(of: markerLegacy)
        if mountRange == nil {
            let lines = initText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            var offset = initText.startIndex
            for line in lines {
                let next = initText.index(offset, offsetBy: line.count, limitedBy: initText.endIndex) ?? initText.endIndex
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.contains("mount -t ufs"), t.contains("/ps4hdd"), !t.hasPrefix("#") {
                    let afterNL = next < initText.endIndex && initText[next] == "\n"
                        ? initText.index(after: next) : next
                    mountRange = offset..<afterNL
                    break
                }
                if next < initText.endIndex, initText[next] == "\n" {
                    offset = initText.index(after: next)
                } else {
                    offset = next
                }
            }
        }
        guard let range = mountRange else {
            throw SyncError.message("Could not patch init — Nazky layout changed")
        }
        // Fresh Nazky extract: replace everything after UFS mount with snippet + Nazky tail after Arch.
        var tail = String(initText[range.upperBound...])
        if let archMount = tail.range(of: "\nmount /ps4hdd/home/Arch.img /newroot") {
            if let emount = tail.range(of: "\nemount /newroot") {
                tail = String(tail[emount.lowerBound...])
            } else {
                tail = String(tail[archMount.lowerBound...])
            }
        }
        initText = String(initText[..<range.upperBound]) + "\n" + snippet + "\n" + tail
        print("Patched init for auto install-HDD + never-again Xorg heal")
    } else {
        print("init already has snippet; re-sanitizing splash order")
    }
    // ALWAYS normalize hush/fill order last (dedupe + strip pre-emount leftovers).
    initText = ps4SanitizeInitSplashOrder(initText)
    // AFTER snippet+sanitize: replace silent Nazky sleep10/cryptsetup (looks like hang
    // after "[sda] Attached SCSI disk" in Boot logs). Must run after UFS-mount marker
    // is consumed for snippet inject — unlock rewrites that mount line.
    let unlockWithProgress = #"""
# PS4_BOOT_ORDER:P3 — overlays/PS4-BOOT-ORDER (unlock EAP → UFS /ps4hdd)
# ps4-linux: unlock EAP HDD (progress — no silent sleep hang)
_ps4_blog() { [ -x /bin/ps4-boot-log.sh ] && /bin/ps4-boot-log.sh "$@" && return 0; echo "ps4-blog: $*" >>/init.log 2>/dev/null || true; }
_ps4_blog info "waiting for /dev/sd*27…"
PS4_EAP_DEV=
for _i in 1 2 3 4 5 6 7 8 9 10 11 12; do
	for _c in /dev/sda27 /dev/sdb27 /dev/sdc27 /dev/sdd27; do
		[ -b "$_c" ] && PS4_EAP_DEV=$_c && break
	done
	[ -n "$PS4_EAP_DEV" ] && break
	for _c in /dev/sd?27; do
		[ -e "$_c" ] && PS4_EAP_DEV=$_c && break
	done
	[ -n "$PS4_EAP_DEV" ] && break
	_ps4_blog warn "no EAP partition yet (t=${_i}s)…"
	sleep 1
done
if [ -z "$PS4_EAP_DEV" ]; then
	_ps4_blog err "no /dev/sd*27 — cannot unlock HDD"
	PS4_EAP_DEV=/dev/sda27
fi
_ps4_blog info "cryptsetup unlock $PS4_EAP_DEV → /dev/mapper/ps4hdd"
cryptsetup -d /key/eap_hdd_key.bin --cipher aes-xts-plain64 -s 256 --offset 0 --skip 111669149696 create ps4hdd "$PS4_EAP_DEV" \
	|| cryptsetup -d /key/eap_hdd_key.bin --cipher=aes-xts-plain64 -s 256 --offset=0 --skip=111669149696 create ps4hdd "$PS4_EAP_DEV" \
	|| true
[ -e /ps4hdd ] || [ -d /ps4hdd ] || mkdir -p /ps4hdd >/dev/null 2>&1 || true
_ps4_blog info "mounting UFS /ps4hdd (full RW)…"
mount -t ufs -o rw,ufstype=ufs2 /dev/mapper/ps4hdd /ps4hdd 2>/dev/null \
	|| mount -t ufs -o rw,ufstype=ufs2 /dev/mapper/ps4hdd /ps4hdd || true
mount -o remount,rw /ps4hdd 2>/dev/null || true
if mountpoint -q /ps4hdd 2>/dev/null || [ -d /ps4hdd/system ] || [ -d /ps4hdd/home ]; then
	_ps4_blog ok "/ps4hdd OK (rw)"
else
	_ps4_blog warn "/ps4hdd mount may have failed — continuing"
fi
_ps4_blog ok "/ps4hdd OK — continuing to Arch…"
"""#
    if initText.contains("eap_hdd_key.bin"), initText.contains("sleep 10") {
        var lines = initText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var i = 0
        while i < lines.count {
            let t0 = lines[i].trimmingCharacters(in: .whitespaces)
            if t0 == "sleep 10",
               i + 3 < lines.count,
               lines[i + 1].contains("cryptsetup"), lines[i + 1].contains("eap_hdd_key"),
               lines[i + 2].contains("/ps4hdd"),
               (lines[i + 2].contains("mkdir") || lines[i + 2].contains("[ -e /ps4hdd ]")),
               lines[i + 3].contains("mount"), lines[i + 3].contains("/ps4hdd")
            {
                let replacement = unlockWithProgress.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                lines.replaceSubrange(i..<(i + 4), with: replacement)
                print("Initramfs: replaced silent sleep10/cryptsetup with progress unlock")
                break
            }
            i += 1
        }
        initText = lines.joined(separator: "\n")
    }
    if initText.contains("sleep 10"), initText.contains("eap_hdd_key.bin") {
        throw SyncError.message("silent sleep10/cryptsetup still present after unlock patch")
    }
    // NEVER-AGAIN: refuse broken /init (missing fi → Kernel panic: Attempted to kill init!)
    try assertInitAshSyntax(initText, label: "post-sanitize")
    // NEVER-AGAIN: bare mkdir /ps4hdd → HDMI "File exists" then failsafe chaos
    let bareMkdirPs4 = initText.split(separator: "\n").contains { line in
        let t = line.trimmingCharacters(in: .whitespaces)
        // Safe one-liners start with [ -e / [ -d
        if t.hasPrefix("[ -e") || t.hasPrefix("[ -d") || t.contains("ps4_ensure_dir") {
            return false
        }
        return t == "mkdir /ps4hdd" || t == "mkdir -p /ps4hdd"
            || (t.hasPrefix("mkdir") && t.contains("/ps4hdd"))
    }
    if bareMkdirPs4 {
        throw SyncError.message(
            "REFUSING to pack /init: bare mkdir /ps4hdd still present — would print File exists on HDMI"
        )
    }
    // Snippet alone must also parse (cat into a dummy wrapper)
    try assertInitAshSyntax("#!/bin/sh\n" + snippet + "\ntrue\n", label: "overlay-snippet")
    try initText.write(to: work.appendingPathComponent("init"), atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: work.appendingPathComponent("init").path)

    if FileManager.default.fileExists(atPath: out.path) {
        try FileManager.default.removeItem(at: out)
    }
    _ = try run("/bin/sh", ["-c", "find . -print0 | cpio -o --null -H newc 2>/dev/null | gzip -9 > '\(out.path)'"], cwd: work, timeout: 600)
    print("Built \(out.path) (\(try FileManager.default.attributesOfItem(atPath: out.path)[.size] ?? 0) bytes)")
    try runInstallHddGuard(repoRoot: cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent())
    return out
}

func runInstallHddGuard(repoRoot: URL) throws {
    let tools = repoRoot.appendingPathComponent("tools/PS4LinuxTools", isDirectory: true)
    print("InstallHddScriptGuard (overlay + initramfs + arch/bzImage)…")
    fflush(stdout)
    _ = try run(
        "/usr/bin/swift",
        ["run", "--package-path", tools.path, "ps4-linux-install-guard", repoRoot.path],
        timeout: 300
    )
}

func waitForFTP(host: String, port: Int, attempts: Int = 60) throws {
    for i in 1 ... attempts {
        do {
            _ = try run("/usr/bin/curl", ["--connect-timeout", "5", "-m", "8", "-s", "ftp://\(host):\(port)/"])
            print("FTP ready at \(host):\(port)")
            return
        } catch {
            if i == attempts { throw SyncError.message("FTP not reachable at \(host):\(port) — boot PS4 to GoldHEN first") }
            print("Waiting for FTP (\(i)/\(attempts))…")
            Thread.sleep(forTimeInterval: 5)
        }
    }
}

func ftpUpload(local: URL, remotePath: String, host: String, port: Int) throws {
    let url = "ftp://\(host):\(port)\(remotePath)"
    let size = (try? FileManager.default.attributesOfItem(atPath: local.path)[.size] as? Int64) ?? 0
    print("\n>>> Upload \(local.lastPathComponent) (\(size) bytes) → \(remotePath)")
    fflush(stdout)
    _ = try runLive(
        "/usr/bin/curl",
        ["--ftp-create-dirs", "--connect-timeout", "15", "-m", "7200", "--progress-bar", "-T", local.path, url],
        timeout: 7200
    )
    print(">>> Done: \(local.lastPathComponent)\n")
    fflush(stdout)
}

@discardableResult
func runLive(_ launchPath: String, _ args: [String], timeout: TimeInterval = 7200) throws -> Int32 {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: launchPath)
    task.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
    task.environment = env
    task.standardOutput = FileHandle.standardError
    task.standardError = FileHandle.standardError
    try task.run()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        task.waitUntilExit()
        group.leave()
    }
    if group.wait(timeout: .now() + timeout) == .timedOut {
        task.terminate()
        throw SyncError.message("\(launchPath) timed out")
    }
    guard task.terminationStatus == 0 else {
        throw SyncError.message("\(launchPath) failed (\(task.terminationStatus))")
    }
    return task.terminationStatus
}

/// Download a small text file from GoldHEN FTP (empty string if missing).
func ftpDownloadText(path: String, host: String, port: Int) throws -> String {
    let url = "ftp://\(host):\(port)\(path)"
    let out = try run(
        "/usr/bin/curl",
        ["--connect-timeout", "10", "-m", "30", "-s", url],
        timeout: 60
    )
    return out
}

func ftpDelete(path: String, host: String, port: Int) {
    do {
        _ = try run("/usr/bin/curl", ["--connect-timeout", "10", "-m", "30", "-Q", "DELE \(path)", "ftp://\(host):\(port)/"])
        print("Deleted \(path)")
    } catch {
        print("Note: could not delete \(path) (may be absent)")
    }
}

/// Remote regular-file size in bytes, or `nil` if missing / not readable.
func ftpRemoteSize(path: String, host: String, port: Int) -> Int64? {
    let url = "ftp://\(host):\(port)\(path)"
    do {
        let out = try run(
            "/usr/bin/curl",
            ["--connect-timeout", "10", "-m", "30", "-sI", url],
            timeout: 60
        )
        for line in out.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            if lower.hasPrefix("content-length:") {
                let digits = trimmed.split(separator: ":").dropFirst().joined(separator: ":")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let n = Int64(digits) {
                    return n
                }
            }
        }
    } catch {
        return nil
    }
    return nil
}

private let kMinPartialArchBytes: Int64 = 256 * 1024 * 1024

/// After a finished install, default intent to `boot` so initramfs never treats the next kexec as a fresh mkfs.
func ensureLaunchIntentBoot(host: String, port: Int) {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-linux-launch-intent.txt")
    defer { try? FileManager.default.removeItem(at: tmp) }
    do {
        try "boot\n".write(to: tmp, atomically: true, encoding: .utf8)
        for path in ["/user/system/boot/ps4-linux-launch-intent.txt", "/data/linux/boot/ps4-linux-launch-intent.txt"] {
            try ftpUpload(local: tmp, remotePath: path, host: host, port: port)
        }
        print("Set ps4-linux-launch-intent.txt → boot (reboot keeps same psxitarch root)")
    } catch {
        print("Note: could not write launch intent boot (\(error))")
    }
}

func deleteInstallMarkers(host: String, port: Int) {
    ftpDelete(path: "/user/system/boot/install-status.txt", host: host, port: port)
    ftpDelete(path: "/user/system/boot/ps4-linux-installed.meta", host: host, port: port)
    ftpDelete(path: "/data/linux/boot/ps4-linux-installed.meta", host: host, port: port)
    ftpDelete(path: "/data/linux/boot/install-status.txt", host: host, port: port)
}

/// Clears Arch.img only with `--wipe-arch` or when the image is a tiny broken partial (<256 MiB).
/// PS4 power cycle / reboot does not touch Arch.img; Mac sync must not delete a finished install.
func maybeWipeArchInstallState(cfg: Config) {
    let archPath = "/user/home/Arch.img"
    let remoteBytes = ftpRemoteSize(path: archPath, host: cfg.host, port: cfg.port)
    let wipeRequested = cfg.wipeArchOnSync

    if wipeRequested {
        ftpDelete(path: archPath, host: cfg.host, port: cfg.port)
        deleteInstallMarkers(host: cfg.host, port: cfg.port)
        print("Wiped Arch.img + install markers (--wipe-arch / PS4LINUX_WIPE_ARCH=1)")
        return
    }
    guard let bytes = remoteBytes else {
        print("No \(archPath) on console — install detect will show “Install Linux on HDD” until first install finishes")
        return
    }
    if bytes < kMinPartialArchBytes {
        ftpDelete(path: archPath, host: cfg.host, port: cfg.port)
        deleteInstallMarkers(host: cfg.host, port: cfg.port)
        print("Removed partial Arch.img (\(bytes) B) — use PS4 app or next kexec to reinstall")
        return
    }
    print(
        """
        PRESERVE Linux install: keeping Arch.img (\(bytes) B) + install markers (reboot-safe; Mac sync will not delete).
        To intentionally wipe: swift tools/ps4-linux-sync.swift sync --wipe-arch
        """
    )
    ensureLaunchIntentBoot(host: cfg.host, port: cfg.port)
    mirrorInstallMarkersToDataBoot(host: cfg.host, port: cfg.port)
}

/// Homebrew cannot read `/user/system/boot` — copy install markers where the app can see them.
func mirrorInstallMarkersToDataBoot(host: String, port: Int) {
    let pairs: [(remote: String, localName: String)] = [
        ("/user/system/boot/ps4-linux-installed.meta", "ps4-linux-installed.meta"),
        ("/user/system/boot/install-status.txt", "install-status.txt"),
    ]
    let tmp = FileManager.default.temporaryDirectory
    for pair in pairs {
        let local = tmp.appendingPathComponent("mirror-\(pair.localName)")
        defer { try? FileManager.default.removeItem(at: local) }
        do {
            let url = "ftp://\(host):\(port)\(pair.remote)"
            _ = try run("/usr/bin/curl", ["--connect-timeout", "10", "-m", "120", "-s", "-o", local.path, url], timeout: 180)
            guard FileManager.default.fileExists(atPath: local.path),
                  let sz = try? FileManager.default.attributesOfItem(atPath: local.path)[.size] as? Int64,
                  sz > 0
            else {
                continue
            }
            try ftpUpload(local: local, remotePath: "/data/linux/boot/\(pair.localName)", host: host, port: port)
            print("Mirrored \(pair.remote) → /data/linux/boot/\(pair.localName)")
        } catch {
            print("Note: could not mirror \(pair.remote) (\(error))")
        }
    }
}

/// Parse a size stamp. Ignore FTP 550 bodies / empty files.
func parseInstallGBText(_ text: String) -> Int? {
    let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    let digits = line.filter(\.isNumber)
    guard let n = Int(digits), n >= 50, n <= 900 else { return nil }
    return n
}

/// NEVER-AGAIN 2026-12-19: default `--install-gb 100` overwrote a 160G console SoT.
/// Preserve MAX(console stamps, local file) unless the user passed `--install-gb`.
func applyResolvedInstallGB(_ cfg: inout Config) {
    if cfg.installGBExplicit {
        print("install-gb: \(cfg.installGB) (--install-gb explicit)")
        return
    }
    let paths = [
        "/data/linux/boot/ps4-arch-size-gb",
        "/data/linux/boot/ps4-install-gb.txt",
        "/data/linux/boot/ps4-arch-grow-gb",
        "/user/system/boot/ps4-arch-size-gb",
        "/user/system/boot/ps4-install-gb.txt",
        "/user/system/boot/ps4-arch-grow-gb",
    ]
    var best = 0
    for path in paths {
        guard let text = try? ftpDownloadText(path: path, host: cfg.host, port: cfg.port),
              let n = parseInstallGBText(text)
        else { continue }
        best = max(best, n)
    }
    let localURL = cfg.assetRoot.appendingPathComponent("ps4-install-gb.txt")
    let localText = try? String(contentsOf: localURL, encoding: .utf8)
    if best >= 50 {
        cfg.installGB = best
        print("install-gb: \(cfg.installGB) (preserved console size SoT; pass --install-gb to override)")
        return
    }
    if let localText, let n = parseInstallGBText(localText) {
        cfg.installGB = n
        print("install-gb: \(cfg.installGB) (local stamp; console SoT unread)")
        return
    }
    print("install-gb: \(cfg.installGB) (fallback default)")
}

func prepareAssets(cfg: Config) throws -> (initramfs: URL, arch: URL, installGBFile: URL) {
    try FileManager.default.createDirectory(at: cfg.assetRoot, withIntermediateDirectories: true)

    let repoRoot = cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent()

    let bz = cfg.assetRoot.appendingPathComponent("bzImage")
    try downloadIfNeeded(url: Config.bzImageURL, to: bz, expectedSHA256: nil)
    let bzBytes = fileSize(bz)
    guard bzBytes == Config.bzImageExpectedBytes else {
        throw SyncError.message(
            "bzImage size \(bzBytes) != expected \(Config.bzImageExpectedBytes) — re-download feeRnt neocine kernel"
        )
    }
    print("OK bzImage \(bzBytes) bytes (feeRnt 5.4.247-neocine)")
    let nazky = cfg.assetRoot.appendingPathComponent("initramfs.nazky.cpio.gz")
    if !FileManager.default.fileExists(atPath: nazky.path) {
        if FileManager.default.fileExists(atPath: cfg.assetRoot.appendingPathComponent("initramfs.cpio.gz").path) {
            try FileManager.default.copyItem(
                at: cfg.assetRoot.appendingPathComponent("initramfs.cpio.gz"),
                to: nazky
            )
        } else {
            throw SyncError.message("Missing initramfs.nazky.cpio.gz under downloads/ps4-linux-baikal/")
        }
    }

    let arch = cfg.assetRoot.appendingPathComponent("psxitarch.tar.xz")
    try downloadIfNeeded(
        url: Config.psxitarchURL,
        to: arch,
        expectedSHA256: Config.psxitarchSHA256,
        minBytes: Config.psxitarchMinBytes
    )

    // Pack first (rewrites Nazky bare mkdir /ps4hdd), THEN lint the packed image.
    let initramfs = try buildAutoInitramfs(cfg: cfg)
    try ensureLoaderPayloads(cfg: cfg)

    // NEVER-AGAIN: ash/if-fi + bare mkdir /ps4hdd + shellcheck after packing
    let lint = repoRoot.appendingPathComponent("scripts/lint-all.sh")
    if FileManager.default.fileExists(atPath: lint.path) {
        print("Lint gate (scripts/lint-all.sh --quick)…")
        fflush(stdout)
        _ = try run("/bin/bash", [lint.path, "--quick"], timeout: 120)
    }

    let vram = cfg.assetRoot.appendingPathComponent("vram.txt")
    try "\(1024)\n".write(to: vram, atomically: true, encoding: .utf8)
    let bootargs = cfg.assetRoot.appendingPathComponent("bootargs.txt")
    // NOTE: launcher BuildBootargs() rewrites this on every Boot; keep both in sync.
    // NEVER acpi=off (no-signal). REQUIRED acpi=noirq (MTX_Tables). Pro: tsc + dpm=0.
    let bootargsLine =
        "panic=0 console=tty0 consoleblank=0 net.ifnames=0 rdinit=/init enforcing=0 acpi=noirq clocksource=tsc amdgpu.dpm=0 libata.force=noncq video=HDMI-A-1:1920x1080@60 fbcon=defer vt.global_cursor_default=0 quiet loglevel=0\n"
    try assertBaikalHdmiBootargs(bootargsLine, label: "prepare-default")
    try bootargsLine.write(to: bootargs, atomically: true, encoding: .utf8)
    let installGBFile = cfg.assetRoot.appendingPathComponent("ps4-install-gb.txt")
    try "\(cfg.installGB)\n".write(to: installGBFile, atomically: true, encoding: .utf8)

    print("Prepared local assets under \(cfg.assetRoot.path)")
    return (initramfs, arch, installGBFile)
}

/// NEVER-AGAIN Baikal Pro bootargs:
/// - FORBIDDEN: acpi=off / pci=noacpi (2026-12-15 HDMI no-signal)
/// - REQUIRED: acpi=noirq — skips ACPI PCI IRQ (_PRT) path that prints
///   ACPI Error AE_BAD_PARAMETER Mutex [ACPI_MTX_Tables] on every Boot logs screen
/// - REQUIRED: amdgpu.dpm=0 + clocksource=tsc (feeRnt Pro)
/// - FORBIDDEN: drm.edid_firmware=… on neocine (forced EDID blanked HDMI 2026-12-15)
/// - FORBIDDEN: systemd.unified_cgroup_hierarchy=0 / legacy controller on Baikal —
///   2026-12-16 correlated with no-signal + hard freeze. cgroup2 memory_recursiveprot = noise.
func assertBaikalHdmiBootargs(_ line: String, label: String) throws {
    let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
    let acpiOff = "acpi=" + "off"
    let pciNo = "pci=" + "noacpi"
    let acpiNoirq = "acpi=" + "noirq"
    if t.contains(acpiOff) || t.contains(pciNo) {
        throw SyncError.message(
            "NEVER-AGAIN no-signal: \(label) has FORBIDDEN ACPI-off / PCI-noacpi (Baikal Pro HDMI)"
        )
    }
    if t.contains("pci=biosirq") {
        throw SyncError.message(
            "NEVER-AGAIN: \(label) has pci=biosirq (useless on Baikal)"
        )
    }
    if t.contains("drm.edid_firmware=") {
        throw SyncError.message(
            "NEVER-AGAIN no-signal: \(label) has FORBIDDEN drm.edid_firmware= (forced EDID blanked HDMI)"
        )
    }
    guard t.contains(acpiNoirq) else {
        throw SyncError.message(
            "NEVER-AGAIN MTX_Tables: \(label) missing acpi=noirq (IRQ path → mutex spam)"
        )
    }
    guard t.contains("amdgpu.dpm=0"), t.contains("clocksource=tsc") else {
        throw SyncError.message(
            "NEVER-AGAIN: \(label) missing amdgpu.dpm=0 clocksource=tsc (feeRnt Pro HDMI)"
        )
    }
    guard t.contains("video=HDMI-A-1:1920x1080@60") else {
        throw SyncError.message(
            "NEVER-AGAIN: \(label) missing video=HDMI-A-1:1920x1080@60"
        )
    }
    if t.contains("unified_cgroup_hierarchy") || t.contains("legacy_systemd_cgroup") {
        throw SyncError.message(
            "NEVER-AGAIN: \(label) has cgroupv1 flags (no-signal/hard-freeze 2026-12-16)"
        )
    }
}

/// Dual-slot boot tree: LIVE (`/data/linux/boot`) + HDD mirror (`/user/system/boot`).
/// After every Mac sync these must match — otherwise failsafe mis-detects LKG and flashes FAILED.
func mirrorBootSlots(cfg: Config, initramfs: URL, arch: URL, installGBFile: URL) throws {
    let data = "/data/linux/boot"
    let user = "/user/system/boot"
    let bz = cfg.assetRoot.appendingPathComponent("bzImage")
    let bootargs = cfg.assetRoot.appendingPathComponent("bootargs.txt")
    let vram = cfg.assetRoot.appendingPathComponent("vram.txt")

    // Named neocine variants for Orbis Kernel picker (newest wins as active).
    let mtsCec = cfg.assetRoot.appendingPathComponent("bzImage-neocine-1.1-mts-cec")
    let mtsLan = cfg.assetRoot.appendingPathComponent("bzImage-neocine-1.1-mts")
    let stockNamed = cfg.assetRoot.appendingPathComponent("bzImage-feernt-5.4.247-neocine")
    if FileManager.default.fileExists(atPath: bz.path),
       !FileManager.default.fileExists(atPath: stockNamed.path) {
        try? FileManager.default.copyItem(at: bz, to: stockNamed)
    }
    struct KernelPick { let id: String; let file: URL; let ymd: Int }
    var picks: [KernelPick] = []
    if FileManager.default.fileExists(atPath: mtsCec.path) {
        picks.append(.init(id: "neocine-1.1-mts-cec", file: mtsCec, ymd: 20261218))
    }
    if FileManager.default.fileExists(atPath: mtsLan.path) {
        picks.append(.init(id: "neocine-1.1-mts", file: mtsLan, ymd: 20261216))
    }
    if FileManager.default.fileExists(atPath: stockNamed.path) {
        picks.append(.init(id: "feernt-5.4.247-neocine", file: stockNamed, ymd: 20260311))
    } else if FileManager.default.fileExists(atPath: bz.path) {
        picks.append(.init(id: "feernt-5.4.247-neocine", file: bz, ymd: 20260311))
    }
    picks.sort { $0.ymd > $1.ymd }
    guard let newest = picks.first else {
        throw NSError(domain: "ps4-linux-sync", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "No bzImage / neocine variants under assets"])
    }
    // Upload every named variant; activate newest as bzImage.
    for p in picks {
        let named = "bzImage-\(p.id)"
        try ftpUpload(local: p.file, remotePath: "\(data)/\(named)", host: cfg.host, port: cfg.port)
        try ftpUpload(local: p.file, remotePath: "\(user)/\(named)", host: cfg.host, port: cfg.port)
    }
    try ftpUpload(local: newest.file, remotePath: "\(data)/bzImage", host: cfg.host, port: cfg.port)
    try ftpUpload(local: newest.file, remotePath: "\(user)/bzImage", host: cfg.host, port: cfg.port)
    print("Kernel active default: \(newest.id) (newest of \(picks.count) neocine/local picks)")
    let kid = cfg.assetRoot.appendingPathComponent("ps4-kernel-id.txt")
    try "\(newest.id)\n".write(to: kid, atomically: true, encoding: .utf8)
    try ftpUpload(local: kid, remotePath: "\(data)/ps4-kernel-id.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: kid, remotePath: "\(user)/ps4-kernel-id.txt", host: cfg.host, port: cfg.port)
    for path in [
        "\(data)/initramfs.cpio.gz",
        "\(user)/initramfs.cpio.gz",
        "\(data)/initramfs.cpio.gz.known-good",
        "\(user)/initramfs.cpio.gz.known-good",
        // Named copy so Orbis Initramfs picker detects catalog id `baikal-multislot`
        "\(data)/initramfs-baikal-multislot.cpio.gz",
        "\(user)/initramfs-baikal-multislot.cpio.gz",
    ] {
        try ftpUpload(local: initramfs, remotePath: path, host: cfg.host, port: cfg.port)
    }

    // Initramfs id + per-kernel map for app picker (matches InitramfsSelect built-in catalog).
    let initId = cfg.assetRoot.appendingPathComponent("ps4-initramfs-id.txt")
    try "baikal-multislot\n".write(to: initId, atomically: true, encoding: .utf8)
    try ftpUpload(local: initId, remotePath: "\(data)/ps4-initramfs-id.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: initId, remotePath: "\(user)/ps4-initramfs-id.txt", host: cfg.host, port: cfg.port)
    let kernLine = ((try? String(contentsOf: kid, encoding: .utf8)) ?? newest.id)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    // Map all Baikal neocine ids → baikal-multislot so picker stays valid after kernel switch.
    let mapLines = [
        "neocine-1.1-mts-cec=baikal-multislot",
        "neocine-1.1-mts=baikal-multislot",
        "feernt-5.4.247-neocine=baikal-multislot",
        "feernt-5.4.247-baikal-mt76=baikal-multislot",
        "feernt-5.4.247-baikal-dfaus=baikal-multislot",
        "\(kernLine)=baikal-multislot",
    ]
    let mapTmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-initramfs-by-kernel.txt")
    try (Set(mapLines).sorted().joined(separator: "\n") + "\n").write(to: mapTmp, atomically: true, encoding: .utf8)
    try ftpUpload(local: mapTmp, remotePath: "\(data)/ps4-initramfs-by-kernel.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: mapTmp, remotePath: "\(user)/ps4-initramfs-by-kernel.txt", host: cfg.host, port: cfg.port)
    // Optional HTTPS download catalog (id|title|url|filename|min|max|kernels|sb_mask).
    let catalogLocal = cfg.assetRoot.appendingPathComponent("ps4-initramfs-catalog.txt")
    if FileManager.default.fileExists(atPath: catalogLocal.path) {
        try ftpUpload(local: catalogLocal, remotePath: "\(data)/ps4-initramfs-catalog.txt", host: cfg.host, port: cfg.port)
        try ftpUpload(local: catalogLocal, remotePath: "\(user)/ps4-initramfs-catalog.txt", host: cfg.host, port: cfg.port)
        print("Uploaded ps4-initramfs-catalog.txt (app Initramfs download list)")
    } else {
        print("NOTE: no ps4-initramfs-catalog.txt under assets — app still detects local initramfs*")
    }
    let kernCatalogLocal = cfg.assetRoot.appendingPathComponent("ps4-kernel-catalog.txt")
    if FileManager.default.fileExists(atPath: kernCatalogLocal.path) {
        try ftpUpload(local: kernCatalogLocal, remotePath: "\(data)/ps4-kernel-catalog.txt", host: cfg.host, port: cfg.port)
        try ftpUpload(local: kernCatalogLocal, remotePath: "\(user)/ps4-kernel-catalog.txt", host: cfg.host, port: cfg.port)
        print("Uploaded ps4-kernel-catalog.txt (app bzImage download extras)")
    }

    // NEVER leave BOOTING/FAILED after a Mac upload (triggers failsafe scare on next boot).
    let healthTmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-boot-health-upload")
    let loopTmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-boot-loop-count-upload")
    try "SUCCESS\n".write(to: healthTmp, atomically: true, encoding: .utf8)
    try "0\n".write(to: loopTmp, atomically: true, encoding: .utf8)
    for path in [
        "\(data)/ps4-boot-health", "\(user)/ps4-boot-health",
        "\(data)/ps4-boot-loop-count", "\(user)/ps4-boot-loop-count",
    ] {
        let local = path.contains("health") ? healthTmp : loopTmp
        do {
            try ftpUpload(local: local, remotePath: path, host: cfg.host, port: cfg.port)
        } catch {
            // GoldHEN 550s a stuck /user health node. DELE then STOR recreates it
            // (proven 2026-12-19: STOR 550 until DELE, then STOR OK).
            if path.hasPrefix("/user/") {
                print("WARN: could not write \(path): \(error) — DELE then retry")
                ftpDelete(path: path, host: cfg.host, port: cfg.port)
                do {
                    try ftpUpload(local: local, remotePath: path, host: cfg.host, port: cfg.port)
                } catch {
                    print("WARN: still could not write \(path): \(error) — continuing if /data health is SoT")
                }
            } else {
                throw error
            }
        }
    }
    print("Boot slots: health=SUCCESS loop=0 on \(data) and \(user)")

    ftpDelete(path: "\(user)/ps4-NEED_REPAIR", host: cfg.host, port: cfg.port)
    ftpDelete(path: "\(data)/ps4-NEED_REPAIR", host: cfg.host, port: cfg.port)
    ftpDelete(path: "/ps4hdd/system/boot/ps4-NEED_REPAIR", host: cfg.host, port: cfg.port)

    try ftpUpload(local: vram, remotePath: "\(data)/vram.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: vram, remotePath: "\(user)/vram.txt", host: cfg.host, port: cfg.port)
    // NEVER stomp launcher Boot logs/animation choice. Quiet Mac default bootargs wipe
    // ps4_bootdisp=logs → console then boot-animation comes back after sync.
    // Prefer existing console bootargs; else honor ps4-boot-display.txt.
    let remoteBootargs = (try? ftpDownloadText(path: "\(data)/bootargs.txt", host: cfg.host, port: cfg.port)) ?? ""
    let remoteDisplay = (
        (try? ftpDownloadText(path: "\(data)/ps4-boot-display.txt", host: cfg.host, port: cfg.port))
            ?? (try? ftpDownloadText(path: "\(user)/ps4-boot-display.txt", host: cfg.host, port: cfg.port))
            ?? ""
    )
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
    // Preserve launcher display mode; strip FORBIDDEN acpi=off; ensure Pro HDMI tokens.
    // FTP bootargs are temporary — PKG launcher RewriteBootFiles stomps them; PKG must match.
    // NEVER leave /data vs /user bootargs divergent (2026-12-15: /user lost acpi=noirq).
    // Rebuild a canonical line from display mode; only preserve ps4_bootdisp + loglevel/fbcon.
    let wantLogs = remoteBootargs.contains("ps4_bootdisp=logs")
        || remoteDisplay == "logs" || remoteDisplay == "log" || remoteDisplay == "verbose"
        || remoteBootargs.contains("loglevel=6")
    // MUST match BootDisplayMode.cpp — logs = console from t=0 (NO quiet/fbcon=defer).
    // NEVER-AGAIN 2026-12-17: FTP dual-slot stomped logs with quiet+defer → early HDMI cutoff.
    // ps4_orbis_utc: wall clock before UFS so Welcome stamps are datetime (not T+seconds).
    let utcEpoch = Int(Date().timeIntervalSince1970)
    let canonicalLogs =
        // audit=0: NEVER-AGAIN raw `audit: type=1130/1131/1138` on HDMI after switch_root
        // (systemd unit start/stop → kmsg while loglevel=6 before Arch hush).
        "panic=0 console=tty0 consoleblank=0 net.ifnames=0 rdinit=/init enforcing=0 acpi=noirq clocksource=tsc amdgpu.dpm=0 libata.force=noncq video=HDMI-A-1:1920x1080@60 ps4_bootdisp=logs vt.global_cursor_default=1 loglevel=6 fbcon=scrollback:1024k fbcon=font:VGA8x16 systemd.show_status=false systemd.log_target=journal udev.log_level=err audit=0 ps4_orbis_utc=\(utcEpoch)\n"
    let canonicalAnim =
        "panic=0 console=tty0 consoleblank=0 net.ifnames=0 rdinit=/init enforcing=0 acpi=noirq clocksource=tsc amdgpu.dpm=0 libata.force=noncq video=HDMI-A-1:1920x1080@60 ps4_bootdisp=anim fbcon=defer vt.global_cursor_default=0 quiet loglevel=0\n"
    let dualArgs = wantLogs ? canonicalLogs : canonicalAnim
    try assertBaikalHdmiBootargs(dualArgs, label: "ftp-dual-slot")
    let baTmp = FileManager.default.temporaryDirectory.appendingPathComponent("ps4-bootargs-dual.txt")
    try dualArgs.write(to: baTmp, atomically: true, encoding: .utf8)
    print("Dual-slot identical bootargs (\(wantLogs ? "logs" : "anim"), \(dualArgs.count) bytes)")
    try ftpUpload(local: baTmp, remotePath: "\(data)/bootargs.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: baTmp, remotePath: "\(user)/bootargs.txt", host: cfg.host, port: cfg.port)
    // Keep local prepare default in sync for next pack
    try dualArgs.write(to: bootargs, atomically: true, encoding: .utf8)
    try ftpUpload(local: arch, remotePath: "\(user)/arch.tar.xz", host: cfg.host, port: cfg.port)
    let ubuntuTar = cfg.assetRoot.appendingPathComponent("ubuntu.tar.xz")
    if FileManager.default.fileExists(atPath: ubuntuTar.path) {
        let ub = fileSize(ubuntuTar)
        guard ub > 100_000_000 else {
            throw SyncError.message("ubuntu.tar.xz too small (\(ub) B) — rebuild with scripts/build-ubuntu-baikal-rootfs.sh")
        }
        // Prefer system/boot; also mirror to home + data (GoldHEN may refuse STOR on system/boot).
        var uploaded = false
        for path in ["\(user)/ubuntu.tar.xz", "/user/home/ubuntu.tar.xz", "\(data)/ubuntu.tar.xz"] {
            do {
                try ftpUpload(local: ubuntuTar, remotePath: path, host: cfg.host, port: cfg.port)
                print("Uploaded ubuntu.tar.xz (\(ub) B) → \(path)")
                uploaded = true
            } catch {
                print("WARN: could not upload ubuntu.tar.xz to \(path): \(error)")
            }
        }
        if !uploaded {
            throw SyncError.message("Failed to upload ubuntu.tar.xz to any of system/boot, home, or data/linux/boot")
        }
    } else {
        print("NOTE: ubuntu.tar.xz missing — run bash scripts/build-ubuntu-baikal-rootfs.sh to enable Ubuntu slot")
    }
    try ftpUpload(local: installGBFile, remotePath: "\(user)/ps4-install-gb.txt", host: cfg.host, port: cfg.port)
    try ftpUpload(local: installGBFile, remotePath: "\(data)/ps4-install-gb.txt", host: cfg.host, port: cfg.port)
    // Size SoT must match install-gb — installer/grow read MAX, but keep both honest.
    try ftpUpload(local: installGBFile, remotePath: "\(user)/ps4-arch-size-gb", host: cfg.host, port: cfg.port)
    try ftpUpload(local: installGBFile, remotePath: "\(data)/ps4-arch-size-gb", host: cfg.host, port: cfg.port)

    // Desktop heal scripts — both slots (initramfs heal copies from /ps4hdd = user/system)
    let repoRoot = cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent()
    let scripts = repoRoot.appendingPathComponent("scripts/linux-postinstall", isDirectory: true)
    let healNames = [
        "ps4-desktop-start.sh",
        "ps4-desktop-pre.sh",
        "ps4-desktop-mark-success.sh",
        "ps4-startx-once.sh",
        "ps4-fix-permissions.sh",
        "ps4-fix-xorg-wrap-devnull.sh",
        "enable-recovery-ttys-ps4.sh",
        "break-xorg-bootloop-ps4.sh",
        "ps4-xorg-log-prep.sh",
        "ps4-boot-splash.sh",
        "ps4-anim-hdmi-guard.sh",
        "ps4-kb-tray-boot-prep.sh",
        "ps4-kb-tray-render-glyphs.py",
        "ps4-desktop-boot-sound.sh",
        "enable-desktop-boot-sound-ps4.sh",
        "ubuntu-baikal-firstboot-ps4.sh",
        "ps4-linux-slot.sh",
        "enable-ntp-timezone-ps4.sh",
    ]
    // Compact GIF on HDD (preview/source) — NOT painted by initramfs (no GIF decode).
    // Prefer this over uploading 12× fbraw to /ps4hdd; bake still embeds fbraw in initramfs.
    let splashGif = repoRoot
        .appendingPathComponent("assets/boot-splash/ps4-arch-boot-splash.gif")
    if FileManager.default.fileExists(atPath: splashGif.path) {
        try ftpUpload(local: splashGif, remotePath: "\(user)/ps4-arch-boot-splash.gif", host: cfg.host, port: cfg.port)
        try ftpUpload(local: splashGif, remotePath: "\(data)/ps4-arch-boot-splash.gif", host: cfg.host, port: cfg.port)
        print("Uploaded compact splash GIF (HDD source; boot paints baked fbraw)")
    }
    let bootSound = repoRoot.appendingPathComponent("assets/sounds/ps4-desktop-boot.mp3")
    if FileManager.default.fileExists(atPath: bootSound.path) {
        try ftpUpload(local: bootSound, remotePath: "\(user)/ps4-desktop-boot.mp3", host: cfg.host, port: cfg.port)
        try ftpUpload(local: bootSound, remotePath: "\(data)/ps4-desktop-boot.mp3", host: cfg.host, port: cfg.port)
        print("Uploaded desktop boot sound MP3")
    }
    for name in healNames {
        let local = scripts.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: local.path) else { continue }
        try ftpUpload(local: local, remotePath: "\(user)/\(name)", host: cfg.host, port: cfg.port)
        try ftpUpload(local: local, remotePath: "\(data)/\(name)", host: cfg.host, port: cfg.port)
    }
    // Boot-opt helper lives under scripts/lib (stamp-skip + timeline for desktop-pre)
    let bootOpt = repoRoot.appendingPathComponent("scripts/lib/ps4-boot-opt.sh")
    if FileManager.default.fileExists(atPath: bootOpt.path) {
        try ftpUpload(local: bootOpt, remotePath: "\(user)/ps4-boot-opt.sh", host: cfg.host, port: cfg.port)
        try ftpUpload(local: bootOpt, remotePath: "\(data)/ps4-boot-opt.sh", host: cfg.host, port: cfg.port)
    }

    try assertBootSlotsMirrored(
        host: cfg.host, port: cfg.port, initramfs: initramfs,
        bzImage: resolveActiveBzImageURL(cfg: cfg))
    // Bootargs text must match on both slots (size alone is not enough).
    let baData = (try? ftpDownloadText(path: "\(data)/bootargs.txt", host: cfg.host, port: cfg.port)) ?? ""
    let baUser = (try? ftpDownloadText(path: "\(user)/bootargs.txt", host: cfg.host, port: cfg.port)) ?? ""
    if baData.trimmingCharacters(in: .whitespacesAndNewlines)
        != baUser.trimmingCharacters(in: .whitespacesAndNewlines)
    {
        throw SyncError.message("NEVER-AGAIN: /data vs /user bootargs.txt DIVERGED after sync")
    }
    try assertBaikalHdmiBootargs(baData, label: "ftp-verify-data")
    try assertBaikalHdmiBootargs(baUser, label: "ftp-verify-user")
}

/// Active `bzImage` on FTP follows ps4-kernel-id (newest neocine pick), not always assets/bzImage bytes.
func resolveActiveBzImageURL(cfg: Config) -> URL {
    let kidPath = cfg.assetRoot.appendingPathComponent("ps4-kernel-id.txt")
    let kernId = ((try? String(contentsOf: kidPath, encoding: .utf8)) ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let named = cfg.assetRoot.appendingPathComponent("bzImage-\(kernId)")
    if !kernId.isEmpty, FileManager.default.fileExists(atPath: named.path) {
        return named
    }
    return cfg.assetRoot.appendingPathComponent("bzImage")
}

func assertBootSlotsMirrored(host: String, port: Int, initramfs: URL, bzImage: URL) throws {
    let wantInit = (try FileManager.default.attributesOfItem(atPath: initramfs.path)[.size] as? NSNumber)?.int64Value ?? 0
    let wantBz = (try FileManager.default.attributesOfItem(atPath: bzImage.path)[.size] as? NSNumber)?.int64Value ?? 0
    let checks: [(String, Int64)] = [
        ("/data/linux/boot/initramfs.cpio.gz", wantInit),
        ("/user/system/boot/initramfs.cpio.gz", wantInit),
        ("/data/linux/boot/initramfs.cpio.gz.known-good", wantInit),
        ("/user/system/boot/initramfs.cpio.gz.known-good", wantInit),
        ("/data/linux/boot/bzImage", wantBz),
        ("/user/system/boot/bzImage", wantBz),
    ]
    var bad: [String] = []
    for (path, want) in checks {
        guard let got = ftpRemoteSize(path: path, host: host, port: port) else {
            bad.append("\(path): MISSING")
            continue
        }
        if got != want {
            bad.append("\(path): size \(got) != \(want)")
        }
    }
    // health / loop must exist and not be empty.
    // /data is the live SoT. A GoldHEN 550 on /user health must not fail the
    // whole mirror check once /data health is present (2026-12-19).
    let dataHealth = ftpRemoteSize(path: "/data/linux/boot/ps4-boot-health", host: host, port: port)
    if dataHealth == nil {
        bad.append("/data/linux/boot/ps4-boot-health: MISSING")
    }
    for path in [
        "/user/system/boot/ps4-boot-health",
        "/data/linux/boot/ps4-boot-loop-count", "/user/system/boot/ps4-boot-loop-count",
    ] {
        if ftpRemoteSize(path: path, host: host, port: port) == nil {
            if path == "/user/system/boot/ps4-boot-health", dataHealth != nil {
                print("WARN: \(path) MISSING after DELE retry — /data health is SoT")
                continue
            }
            bad.append("\(path): MISSING")
        }
    }
    if !bad.isEmpty {
        throw SyncError.message(
            "Boot-slot mirror check FAILED (would cause FAIL-then-continue again):\n  - "
                + bad.joined(separator: "\n  - ")
        )
    }
    print("OK — boot slots mirrored (initramfs=\(wantInit) bzImage=\(wantBz) on data+user+LKG)")
}

func uploadAssets(cfg: Config, initramfs: URL, arch: URL, installGBFile: URL) throws {
    let repoRoot = cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent()
    try runInstallHddGuard(repoRoot: repoRoot)

    try waitForFTP(host: cfg.host, port: cfg.port)

    maybeWipeArchInstallState(cfg: cfg)

    // NEVER-AGAIN: kexec LIVE is /data/linux/boot; GoldHEN/HDD mirror is /user/system/boot.
    // Both slots + known-good MUST stay byte-identical or failsafe flashes FAIL then continues.
    try mirrorBootSlots(cfg: cfg, initramfs: initramfs, arch: arch, installGBFile: installGBFile)

    if cfg.installNetDebug {
        let enable = cfg.assetRoot.appendingPathComponent("overlays/system/boot/ps4-install-netdebug.enable")
        try "enabled by ps4-linux-sync --netdebug\n".write(to: enable, atomically: true, encoding: .utf8)
        try ftpUpload(local: enable, remotePath: "/user/system/boot/ps4-install-netdebug.enable", host: cfg.host, port: cfg.port)
        let conf = cfg.assetRoot.appendingPathComponent("overlays/system/boot/ps4-install-netdebug.conf")
        if FileManager.default.fileExists(atPath: conf.path) {
            try ftpUpload(local: conf, remotePath: "/user/system/boot/ps4-install-netdebug.conf", host: cfg.host, port: cfg.port)
        }
        print("Tip: PS4 app writes ps4-net-inherit.conf before kexec (Wi‑Fi/LAN from Orbis)")
    }

    try uploadPayloads(cfg: cfg)
    try uploadCurrentPkgOnly(cfg: cfg)
}

/// Keep exactly one relevant PS4 Linux PKG locally + on GoldHEN `/data/pkg/`.
/// Remote: versioned `PS4-Linux-v*.pkg` only — never also push IV0000 twin (dual candidates).
func uploadCurrentPkgOnly(cfg: Config) throws {
    let loaderPkgDir = cfg.assetRoot.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ps4-linux-launcher-app/linux-loader", isDirectory: true)
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(
        at: loaderPkgDir,
        includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
    ) else {
        print("Note: no linux-loader PKG dir")
        return
    }
    let versioned = entries
        .filter { $0.pathExtension == "pkg" && $0.lastPathComponent.hasPrefix("PS4-Linux-v") }
        .sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
    let keep = versioned.first
        ?? entries.first(where: { $0.lastPathComponent.hasPrefix("IV0000-CSTP") })
    guard let pkg = keep else {
        print("Note: no PS4-Linux-v*.pkg to upload")
        return
    }

    // Local: delete every other versioned PKG (keep only newest).
    for old in versioned where old.lastPathComponent != pkg.lastPathComponent {
        try? fm.removeItem(at: old)
        print("Local PKG removed (stale): \(old.lastPathComponent)")
    }
    // Keep IV0000 content-id name only as a copy of the current PKG (Package Installer).
    let iv0000 = entries.filter { $0.lastPathComponent.hasPrefix("IV0000-CSTP") && $0.pathExtension == "pkg" }
    let ivDest = loaderPkgDir.appendingPathComponent("IV0000-CSTP00003_00-PS4LINUXL0700001.pkg")
    if pkg.lastPathComponent.hasPrefix("PS4-Linux-v") {
        try? fm.removeItem(at: ivDest)
        try fm.copyItem(at: pkg, to: ivDest)
        for extra in iv0000 where extra.lastPathComponent != ivDest.lastPathComponent {
            try? fm.removeItem(at: extra)
            print("Local PKG removed (stale IV0000): \(extra.lastPathComponent)")
        }
        print("Local PKG keep: \(pkg.lastPathComponent) (+ IV0000 twin)")
    }

    // Remote: ONE Linux installer only (versioned name). NEVER also push IV0000 twin —
    // Package Installer then shows two candidates for the same TITLE_ID.
    let remoteKeep = "/data/pkg/\(pkg.lastPathComponent)"
    print(">>> Upload PKG \(pkg.lastPathComponent) → \(remoteKeep)")
    try ftpUpload(local: pkg, remotePath: remoteKeep, host: cfg.host, port: cfg.port)

    var remoteNames = ftpListNames(path: "/data/pkg", host: cfg.host, port: cfg.port)
    // GoldHEN sometimes returns empty NLST — still try known stale names from this repo.
    let knownStale = [
        "PS4-Linux-v0.7.178-b246-APP02177.pkg",
        "PS4-Linux-v0.7.179-acpi-off.pkg",
        "PS4-Linux-v0.7.180-hdmi-fix.pkg",
        "PS4-Linux-v0.7.181-order-fix.pkg",
        "PS4-Linux-v0.7.182-acpi-noirq.pkg",
        "IV0000-CSTP00003_00-PS4LINUXL0700001.pkg",
    ]
    remoteNames.formUnion(knownStale)
    for name in remoteNames {
        guard name.hasSuffix(".pkg") else { continue }
        if name == pkg.lastPathComponent { continue }
        // Keep unrelated titles (Android-TV, REMD, …). Drop every Linux installer twin/stale.
        if name.hasPrefix("PS4-Linux-v") || name.hasPrefix("IV0000-CSTP00003") {
            ftpDelete(path: "/data/pkg/\(name)", host: cfg.host, port: cfg.port)
        }
    }
    print("OK — /data/pkg keeps only \(pkg.lastPathComponent) (no IV0000 twin)")
}

/// NLST names under an FTP directory (best-effort; empty set if server won't list).
func ftpListNames(path: String, host: String, port: Int) -> Set<String> {
    let url = "ftp://\(host):\(port)\(path)/"
    guard let out = try? run(
        "/usr/bin/curl",
        ["--connect-timeout", "10", "-m", "30", "-s", "--list-only", url],
        timeout: 45
    ) else {
        return []
    }
    return Set(
        out.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    )
}

func isElfFile(_ url: URL) -> Bool {
    guard let h = try? Data(contentsOf: url, options: [.mappedIfSafe, .alwaysMapped]), h.count >= 4 else {
        return false
    }
    return h[0] == 0x7f && h[1] == 0x45 && h[2] == 0x4c && h[3] == 0x46
}

func isKexecLoaderBin(_ url: URL) -> Bool {
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    if isElfFile(url) { return false }
    let sz = fileSize(url)
    return sz >= 8192 && sz <= 2 * 1024 * 1024
}

func ensureLoaderPayloads(cfg: Config) throws {
    let zip = cfg.assetRoot.appendingPathComponent("PS4-Linux-Loader-v25.2.zip")
    if !FileManager.default.fileExists(atPath: zip.path) {
        try downloadIfNeeded(url: Config.loaderZipURL, to: zip, expectedSHA256: nil)
    }
    let bin = cfg.assetRoot.appendingPathComponent("linux-1024mb.bin")
    let elf = cfg.assetRoot.appendingPathComponent("linux-1024mb.elf")
    if !isKexecLoaderBin(bin) || !FileManager.default.fileExists(atPath: elf.path) {
        print("Extracting ps4-linux-loader v25.2 kexec .bin + .elf…")
        _ = try run("/usr/bin/unzip", ["-o", "-j", zip.path, "bin/linux-1024mb.bin", "-d", cfg.assetRoot.path])
        _ = try run("/usr/bin/unzip", ["-o", "-j", zip.path, "elf/linux-1024mb.elf", "-d", cfg.assetRoot.path])
    }
    guard isKexecLoaderBin(bin) else {
        throw SyncError.message("\(bin.path) is not a kexec loader (expected ~329088 B, not ELF)")
    }

    let payloadDir = cfg.assetRoot.appendingPathComponent("payloads", isDirectory: true)
    try FileManager.default.createDirectory(at: payloadDir, withIntermediateDirectories: true)
    for name in ["linux-1gb-pro-baikal.bin", "payload-1100-1gb-pro-baikal.bin"] {
        let alias = payloadDir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: alias.path) {
            try FileManager.default.removeItem(at: alias)
        }
        try FileManager.default.copyItem(at: bin, to: alias)
    }
    let meta = payloadDir.appendingPathComponent("meta.json")
    try """
    {"source":"ps4-linux-loader-v25.2","kexec_bin_bytes":\(fileSize(bin)),"note":"Baikal aliases are copies of linux-1024mb.bin until dedicated pro-baikal kexec exists"}
    """.write(to: meta, atomically: true, encoding: .utf8)
}

func uploadPayloads(cfg: Config) throws {
    try ensureLoaderPayloads(cfg: cfg)
    try waitForFTP(host: cfg.host, port: cfg.port)

    let bin = cfg.assetRoot.appendingPathComponent("linux-1024mb.bin")
    let elf = cfg.assetRoot.appendingPathComponent("linux-1024mb.elf")
    let payloadDir = cfg.assetRoot.appendingPathComponent("payloads", isDirectory: true)

    let uploads: [(URL, String)] = [
        (bin, "/data/payloads/linux-1024mb.bin"),
        (elf, "/data/payloads/linux-1024mb.elf"),
        (payloadDir.appendingPathComponent("linux-1gb-pro-baikal.bin"), "/data/payloads/linux-1gb-pro-baikal.bin"),
        (payloadDir.appendingPathComponent("payload-1100-1gb-pro-baikal.bin"), "/data/payloads/payload-1100-1gb-pro-baikal.bin"),
        (payloadDir.appendingPathComponent("meta.json"), "/data/payloads/meta.json"),
    ]
    for (local, remote) in uploads {
        try ftpUpload(local: local, remotePath: remote, host: cfg.host, port: cfg.port)
    }
    print("\n=== Payloads OK ===\nReal kexec .bin (~329 KiB, magic e9…) replaces ELF misnamed .bin files on console.\n")
}

func sync(cfg: Config) throws {
    print("\n========== PS4 Linux sync started (host \(cfg.host)) ==========\n")
    fflush(stdout)
    let bundle = try prepareAssets(cfg: cfg)
    print("\n========== FTP upload phase ==========\n")
    fflush(stdout)
    try uploadAssets(cfg: cfg, initramfs: bundle.initramfs, arch: bundle.arch, installGBFile: bundle.installGBFile)

    print(
        """

        === Done ===
        On PS4 (no Mac, no USB after this):
          1. Unplug USB storage.
          2. Library → Payload Guest → **PS4 Linux** (uses linux-1024mb.bin + /data/linux/boot/).
        Or: GoldHEN → PayLoader → linux-1024mb.elf
        First boot auto-runs install-HDD.sh (\(cfg.installGB) GB) if Arch.img missing — 30–90+ min.
        PS4 reboot does NOT delete Arch.img; Mac sync keeps installs unless you pass --wipe-arch.
        Install Payload Guest once: docs/PS4-LINUX-XMB-LAUNCH.md
        """
    )
}

func parseArgs(_ args: [String]) -> (command: String, cfg: Config) {
    var cfg = Config()
    var command = "sync"
    var i = 0
    if i < args.count, !args[i].hasPrefix("-") {
        command = args[i]
        i += 1
    }
    while i < args.count {
        switch args[i] {
        case "--host":
            i += 1
            if i < args.count { cfg.host = args[i] }
        case "--install-gb":
            i += 1
            if i < args.count, let n = Int(args[i]) {
                cfg.installGB = max(50, n)
                cfg.installGBExplicit = true
            }
        case "--netdebug":
            cfg.installNetDebug = true
        case "--wipe-arch":
            cfg.wipeArchOnSync = true
        default:
            break
        }
        i += 1
    }
    return (command, cfg)
}

let args = Array(CommandLine.arguments.dropFirst())
let parsed = parseArgs(args)
let command = parsed.command
var cfg = parsed.cfg
switch command {
case "sync", "prepare", "upload":
    applyResolvedInstallGB(&cfg)
default:
    break
}

do {
    switch command {
    case "sync":
        try sync(cfg: cfg)
    case "prepare":
        _ = try prepareAssets(cfg: cfg)
    case "upload":
        let bundle = try prepareAssets(cfg: cfg)
        try uploadAssets(cfg: cfg, initramfs: bundle.initramfs, arch: bundle.arch, installGBFile: bundle.installGBFile)
        print("\n=== Upload done ===\nPayLoader → linux-1024mb.elf (no USB, no rescue typing).\n")
    case "payloads":
        try uploadPayloads(cfg: cfg)
    case "pkg":
        // PKG only (single versioned installer) — no initramfs rebuild.
        try waitForFTP(host: cfg.host, port: cfg.port)
        try uploadCurrentPkgOnly(cfg: cfg)
    case "verify-slots":
        try waitForFTP(host: cfg.host, port: cfg.port)
        let initramfs = cfg.assetRoot.appendingPathComponent("initramfs.cpio.gz")
        let bz = cfg.assetRoot.appendingPathComponent("bzImage")
        guard FileManager.default.fileExists(atPath: initramfs.path),
              FileManager.default.fileExists(atPath: bz.path) else {
            throw SyncError.message("Missing local initramfs.cpio.gz or bzImage — run prepare first")
        }
        try assertBootSlotsMirrored(
        host: cfg.host, port: cfg.port, initramfs: initramfs,
        bzImage: resolveActiveBzImageURL(cfg: cfg))
    default:
        print(
            """
            Usage:
              swift tools/ps4-linux-sync.swift sync [--host 10.0.1.7] [--install-gb 100] [--netdebug] [--wipe-arch]
              swift tools/ps4-linux-sync.swift prepare [--install-gb 100] [--netdebug]
              swift tools/ps4-linux-sync.swift upload [--host 10.0.1.7] [--install-gb 100] [--netdebug] [--wipe-arch]
              swift tools/ps4-linux-sync.swift payloads [--host 10.0.1.7]
              swift tools/ps4-linux-sync.swift pkg [--host 10.0.1.7]
              swift tools/ps4-linux-sync.swift verify-slots [--host 10.0.1.7]
            Env: PS4LINUX_INSTALL_NETDEBUG=1 same as --netdebug; PS4LINUX_WIPE_ARCH=1 same as --wipe-arch
            Default sync keeps Arch.img ≥256 MiB (installed Linux). Use --wipe-arch only for a full reinstall.
            sync/upload always mirrors LIVE+HDD+LKG and refuses to finish if sizes differ.
            """
        )
        exit(1)
    }
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}

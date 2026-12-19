#!/usr/bin/env swift
// Remote control PS4: GoldHEN FTP (PS4 OS) or SSH (Arch Linux).
// Usage:
//   swift tools/ps4-linux-remote.swift probe [--host 10.0.1.7]
//   swift tools/ps4-linux-remote.swift setup [--host 10.0.1.7]     # SSH key + bootstrap instructions
//   swift tools/ps4-linux-remote.swift serve [--port 8766]       # HTTP scripts + pubkey for curl|bash
//   swift tools/ps4-linux-remote.swift exec --host 10.0.1.7 -- uname -a
//   swift tools/ps4-linux-remote.swift push --host 10.0.1.7 local.txt /tmp/remote.txt
//   swift tools/ps4-linux-remote.swift pull --host 10.0.1.7 /etc/hostname ./hostname
//   swift tools/ps4-linux-remote.swift screenshot [--host 10.0.1.7] [out.png]
import Foundation

struct Cfg {
    var host = ProcessInfo.processInfo.environment["PS4_HOST"] ?? "10.0.1.7"
    var ftpPort = 2121
    var httpPort = 8766
    var sshUser = ProcessInfo.processInfo.environment["PS4_SSH_USER"] ?? "psxita"
    var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    var sshKey: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh/ps4_linux_ed25519")
    }
    var scriptsDir: URL { repoRoot.appendingPathComponent("scripts/linux-postinstall", isDirectory: true) }
}

@discardableResult
func sh(_ launch: String, _ args: [String], timeout: Int = 120) throws -> (String, Int32) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: launch)
    task.arguments = args
    let out = Pipe()
    let err = Pipe()
    task.standardOutput = out
    task.standardError = err
    try task.run()
    task.waitUntilExit()
    let s = (String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
        + (String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
    return (s, task.terminationStatus)
}

func lanIP() -> String {
    let ipconfig = "/usr/sbin/ipconfig"
    for iface in ["en0", "en1", "bridge0"] {
        if let (raw, st) = try? sh(ipconfig, ["getifaddr", iface], timeout: 5), st == 0 {
            let ip = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ip.isEmpty { return ip }
        }
    }
    return "127.0.0.1"
}

func ensureSSHKey(_ cfg: Cfg) throws -> URL {
    let pub = cfg.sshKey.appendingPathExtension("pub")
    if FileManager.default.fileExists(atPath: cfg.sshKey.path) {
        return cfg.sshKey
    }
  let sshDir = cfg.sshKey.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true)
    let (_, st) = try sh("/usr/bin/ssh-keygen", ["-t", "ed25519", "-f", cfg.sshKey.path, "-N", "", "-C", "ps4-linux-remote"])
    guard st == 0, FileManager.default.fileExists(atPath: pub.path) else {
        throw NSError(domain: "remote", code: 1, userInfo: [NSLocalizedDescriptionKey: "ssh-keygen failed"])
    }
    print("Created \(cfg.sshKey.path)")
    return cfg.sshKey
}

enum OsMode { case goldhenFTP, archSSH, offline }

func probe(_ host: String, ftpPort: Int, key: URL) -> OsMode {
    if FileManager.default.fileExists(atPath: key.path) {
        for user in ["psxita", "root"] {
            if let (_, st) = try? sh("/usr/bin/ssh", [
                "-o", "BatchMode=yes", "-o", "ConnectTimeout=4", "-o", "StrictHostKeyChecking=no",
                "-i", key.path, "\(user)@\(host)", "true",
            ], timeout: 8), st == 0 {
                return .archSSH
            }
        }
    }
    if let (_, st) = try? sh("/usr/bin/curl", ["--connect-timeout", "3", "-m", "5", "ftp://\(host):\(ftpPort)/"], timeout: 8),
       st == 0
    {
        return .goldhenFTP
    }
    return .offline
}

func sshBase(_ cfg: Cfg) -> [String] {
    let a = [
        "-o", "StrictHostKeyChecking=no", "-o", "ConnectTimeout=10",
        "-i", cfg.sshKey.path, "\(cfg.sshUser)@\(cfg.host)",
    ]
    if FileManager.default.fileExists(atPath: cfg.sshKey.path) {
        return ["-o", "BatchMode=yes"] + a
    }
    return a
}

func runSetup(_ cfg: Cfg) throws {
    _ = try ensureSSHKey(cfg)
    let pub = try String(contentsOf: cfg.sshKey.appendingPathExtension("pub"), encoding: .utf8)
    let staging = cfg.repoRoot.appendingPathComponent("tmp/ps4-linux-pubkey", isDirectory: true)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    let pubFile = staging.appendingPathComponent("ps4-linux.pub")
    try pub.write(to: pubFile, atomically: true, encoding: .utf8)

    let mac = lanIP().trimmingCharacters(in: .whitespacesAndNewlines)
    print("""
    === PS4 Linux remote setup ===
    SSH key: \(cfg.sshKey.path)

    1) Leave this running in another terminal (serves scripts + pubkey):
         swift tools/ps4-linux-remote.swift serve

    2) On PS4 Linux (one-time, in Terminal):
         curl -fsSL "http://\(mac):\(cfg.httpPort)/enable-mac-control.sh" | sudo bash -s -- "http://\(mac):\(cfg.httpPort)/ps4-linux.pub"

    3) From Mac then:
         swift tools/ps4-linux-remote.swift exec --host \(cfg.host) -- uname -a
         swift tools/ps4-linux-remote.swift exec --host \(cfg.host) -- pacman -Syu

    On PS4 OS (GoldHEN), pubkey is also uploaded to /data/linux/boot/ps4-linux.pub when you run:
         swift tools/ps4-linux-remote.swift upload-bootstrap --host \(cfg.host)
    """)
    switch probe(cfg.host, ftpPort: cfg.ftpPort, key: cfg.sshKey) {
    case .goldhenFTP:
        print("\n(probe: GoldHEN FTP up — run upload-bootstrap now if Linux is not running)")
    case .archSSH:
        print("\n(probe: SSH already works — try exec)")
    case .offline:
        print("\n(probe: host not reachable on FTP or SSH)")
    }
}

func uploadBootstrap(_ cfg: Cfg) throws {
    _ = try ensureSSHKey(cfg)
    let pub = cfg.sshKey.appendingPathExtension("pub")
    let enable = cfg.scriptsDir.appendingPathComponent("enable-mac-control.sh")
    guard let (_, st) = try? sh("/usr/bin/curl", ["--connect-timeout", "5", "-m", "10", "ftp://\(cfg.host):\(cfg.ftpPort)/"], timeout: 15),
          st == 0
    else {
        throw NSError(domain: "remote", code: 2, userInfo: [NSLocalizedDescriptionKey: "GoldHEN FTP not up"])
    }
    let (out1, s1) = try sh("/usr/bin/curl", [
        "--ftp-create-dirs", "-T", pub.path,
        "ftp://\(cfg.host):\(cfg.ftpPort)/data/linux/boot/ps4-linux.pub",
    ], timeout: 120)
    let (out2, s2) = try sh("/usr/bin/curl", [
        "--ftp-create-dirs", "-T", enable.path,
        "ftp://\(cfg.host):\(cfg.ftpPort)/data/linux/boot/enable-mac-control.sh",
    ], timeout: 120)
    guard s1 == 0, s2 == 0 else {
        throw NSError(domain: "remote", code: 3, userInfo: [NSLocalizedDescriptionKey: out1 + out2])
    }
    print("Uploaded /data/linux/boot/ps4-linux.pub + enable-mac-control.sh")
}

func serveHTTP(_ cfg: Cfg, port: Int) throws {
    _ = try ensureSSHKey(cfg)
    let staging = cfg.repoRoot.appendingPathComponent("tmp/ps4-linux-pubkey", isDirectory: true)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    let linkPub = staging.appendingPathComponent("ps4-linux.pub")
    if !FileManager.default.fileExists(atPath: linkPub.path) {
        try FileManager.default.copyItem(at: cfg.sshKey.appendingPathExtension("pub"), to: linkPub)
    }
    for name in ["enable-mac-control.sh", "ubuntu-look-arch.sh", "ubuntu-look-one-liner.sh"] {
        let src = cfg.scriptsDir.appendingPathComponent(name)
        let dst = staging.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: src.path) {
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.copyItem(at: src, to: dst)
        }
    }
    let mac = lanIP()
    print("Serving \(staging.path) at http://\(mac):\(port)/")
    print("Bootstrap: curl -fsSL \"http://\(mac):\(port)/enable-mac-control.sh\" | sudo bash -s -- \"http://\(mac):\(port)/ps4-linux.pub\"")
    fflush(stdout)
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    task.arguments = ["-m", "http.server", "\(port)", "--bind", "0.0.0.0", "--directory", staging.path]
    try task.run()
    task.waitUntilExit()
}

func execSSH(_ cfg: Cfg, command: [String]) throws {
    _ = try ensureSSHKey(cfg)
    guard !command.isEmpty else {
        throw NSError(domain: "remote", code: 4, userInfo: [NSLocalizedDescriptionKey: "missing command after --"])
    }
    let (out, st) = try sh("/usr/bin/ssh", sshBase(cfg) + command, timeout: 3600)
    print(out, terminator: "")
    guard st == 0 else {
        throw NSError(domain: "remote", code: Int(st), userInfo: [NSLocalizedDescriptionKey: "ssh exit \(st)"])
    }
}

func scpArgs(_ cfg: Cfg) -> [String] {
    [
        "-o", "StrictHostKeyChecking=no",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=15",
        "-i", cfg.sshKey.path,
    ]
}

/// Retry scp a few times (sick Arch.img / high iowait often flakes once).
func scpPush(_ cfg: Cfg, local: String, remote: String, attempts: Int = 3) throws {
    _ = try ensureSSHKey(cfg)
    var last = ""
    for n in 1...max(1, attempts) {
        let (out, st) = try sh(
            "/usr/bin/scp",
            scpArgs(cfg) + [local, "\(cfg.sshUser)@\(cfg.host):\(remote)"],
            timeout: 90
        )
        if st == 0 { return }
        last = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if n < attempts { Thread.sleep(forTimeInterval: Double(n) * 0.6) }
    }
    let detail = last.isEmpty ? "scp push \(local) → \(remote) failed after \(attempts) tries" : last
    throw NSError(domain: "remote", code: 5, userInfo: [NSLocalizedDescriptionKey: detail])
}

func scpPull(_ cfg: Cfg, remote: String, local: String, attempts: Int = 3) throws {
    _ = try ensureSSHKey(cfg)
    var last = ""
    for n in 1...max(1, attempts) {
        let (out, st) = try sh(
            "/usr/bin/scp",
            scpArgs(cfg) + ["\(cfg.sshUser)@\(cfg.host):\(remote)", local],
            timeout: 90
        )
        if st == 0 { return }
        last = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if n < attempts { Thread.sleep(forTimeInterval: Double(n) * 0.6) }
    }
    let detail = last.isEmpty ? "scp pull \(remote) failed after \(attempts) tries" : last
    throw NSError(domain: "remote", code: 6, userInfo: [NSLocalizedDescriptionKey: detail])
}

/// Run remote bash with local script on stdin (no scp of the helper — survives sick rootfs).
func sshBashStdin(_ cfg: Cfg, localScript: URL, remoteCmd: String, timeout: Int = 60) throws -> (String, Int32) {
    _ = try ensureSSHKey(cfg)
    guard let fh = FileHandle(forReadingAtPath: localScript.path) else {
        throw NSError(domain: "remote", code: 8, userInfo: [NSLocalizedDescriptionKey: "cannot read \(localScript.path)"])
    }
    defer { try? fh.close() }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    task.arguments = sshBase(cfg) + [remoteCmd]
    task.standardInput = fh
    let out = Pipe()
    let err = Pipe()
    task.standardOutput = out
    task.standardError = err
    try task.run()
    task.waitUntilExit()
    let s = (String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
        + (String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
    return (s, task.terminationStatus)
}

func localOutURL(_ output: String) -> URL {
    var outURL = URL(fileURLWithPath: output)
    if !outURL.path.hasPrefix("/") {
        outURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(output)
    }
    return outURL
}

func pullScreenshotPNG(_ cfg: Cfg, to outURL: URL) throws -> Bool {
    try? FileManager.default.removeItem(at: outURL)
    // Prefer Lightshot/X11 PNG (fb0 is often black on PS4 amdgpudrmfb).
    for remote in ["/tmp/lightshot-now.png", "/tmp/ps4-x11.png", "/tmp/ps4-hdmi.png"] {
        if (try? scpPull(cfg, remote: remote, local: outURL.path)) != nil,
           FileManager.default.fileExists(atPath: outURL.path),
           ((try? outURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 8_000 {
            return true
        }
        try? FileManager.default.removeItem(at: outURL)
    }
    return false
}

func captureScreenshot(_ cfg: Cfg, output: String) throws {
    _ = try ensureSSHKey(cfg)
    let outURL = localOutURL(output)
    try FileManager.default.createDirectory(
        at: outURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )

    // 1) Inline capture → /tmp only (no scp push; works when Arch.img EIO blocks home/root writes).
    let inline = #"""
    set +e
    OUT=/tmp/lightshot-now.png
    export DISPLAY=:0
    export HOME="${HOME:-/home/psxita}"
    if [[ -z "${XAUTHORITY:-}" ]]; then
      for a in /home/psxita/.Xauthority "$HOME/.Xauthority"; do
        [[ -f "$a" ]] && export XAUTHORITY="$a" && break
      done
    fi
    if [[ -z "${XAUTHORITY:-}" ]]; then
      AUTH=$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)
      [[ -n "${AUTH:-}" ]] && export XAUTHORITY="$AUTH"
    fi
    if [[ -x /usr/local/bin/ps4-hdmi-screenshot-user.sh ]]; then
      if /usr/local/bin/ps4-hdmi-screenshot-user.sh "$OUT"; then
        echo "inline-ok $(wc -c <"$OUT")"
        exit 0
      fi
    fi
    run_x() {
      if [[ "$(id -u)" -eq 0 ]]; then
        runuser -u psxita -- env DISPLAY=:0 ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} HOME=/home/psxita "$@"
      else
        env DISPLAY=:0 ${XAUTHORITY:+XAUTHORITY="$XAUTHORITY"} HOME="${HOME:-/home/psxita}" "$@"
      fi
    }
    ok=0
    if command -v lightshot >/dev/null 2>&1; then
      run_x lightshot "$OUT" >/dev/null 2>&1 && ok=1
    fi
    if [[ "$ok" -eq 0 ]] && command -v import >/dev/null 2>&1; then
      run_x timeout 20 import -window root "$OUT" >/dev/null 2>&1 && ok=1
    fi
    if [[ "$ok" -eq 0 ]] && command -v scrot >/dev/null 2>&1; then
      run_x scrot -z -o "$OUT" >/dev/null 2>&1 && ok=1
    fi
    if [[ "$ok" -eq 1 && -s "$OUT" ]]; then
      cp -f "$OUT" /tmp/ps4-x11.png /tmp/ps4-hdmi.png 2>/dev/null || true
      chmod a+r "$OUT" /tmp/ps4-x11.png /tmp/ps4-hdmi.png 2>/dev/null || true
      echo "inline-ok $(wc -c <"$OUT")"
      exit 0
    fi
    echo "inline-miss (install: sudo /usr/local/sbin/install-hdmi-screenshot-deps-ps4.sh)" >&2
    exit 1
    """#

    _ = try? sh("/usr/bin/ssh", sshBase(cfg) + ["bash", "-lc", inline], timeout: 45)

    if try pullScreenshotPNG(cfg, to: outURL) {
        print(outURL.path)
        return
    }

    // 2) Pipe repo helper on stdin (still no scp of the .sh onto the console).
    let script = cfg.scriptsDir.appendingPathComponent("ps4-hdmi-screenshot.sh")
    if FileManager.default.fileExists(atPath: script.path) {
        let remoteRun = cfg.sshUser == "root" ? "bash -s" : "sudo bash -s"
        _ = try? sshBashStdin(cfg, localScript: script, remoteCmd: remoteRun, timeout: 60)
        if try pullScreenshotPNG(cfg, to: outURL) {
            print(outURL.path)
            return
        }
    }

    // 3) Last resort: fb0 raw → PNG on Mac (still tmpfs on console).
    let rawURL = outURL.deletingPathExtension().appendingPathExtension("raw")
    try? FileManager.default.removeItem(at: rawURL)
    do {
        try scpPull(cfg, remote: "/tmp/ps4-fb.raw", local: rawURL.path)
    } catch {
        throw NSError(
            domain: "remote",
            code: 7,
            userInfo: [NSLocalizedDescriptionKey: "screenshot failed (no X11 PNG in /tmp and no fb raw)"]
        )
    }
    let py = cfg.repoRoot.appendingPathComponent("tools/ps4-linux-fb-to-png.py")
    let (conv, st) = try sh("/usr/bin/python3", [py.path, rawURL.path, "-o", outURL.path], timeout: 30)
    guard st == 0 else {
        throw NSError(domain: "remote", code: 7, userInfo: [NSLocalizedDescriptionKey: "fb→png: \(conv)"])
    }
    print(outURL.path)
}

var cfg = Cfg()
var cmd = "probe"
var execArgs: [String] = []
var i = 0
let argv = Array(CommandLine.arguments.dropFirst())
while i < argv.count {
    switch argv[i] {
    case "--host":
        i += 1
        if i < argv.count { cfg.host = argv[i] }
    case "--port":
        i += 1
        if i < argv.count, let p = Int(argv[i]) { cfg.httpPort = p }
    case "probe", "setup", "serve", "exec", "push", "pull", "upload-bootstrap", "screenshot":
        cmd = argv[i]
    case "--":
        execArgs = Array(argv[(i + 1)...])
        i = argv.count
    default:
        if ["exec", "push", "pull", "screenshot"].contains(cmd), !argv[i].hasPrefix("-") {
            execArgs.append(argv[i])
        }
        break
    }
    i += 1
}

do {
    switch cmd {
    case "probe":
        let m = probe(cfg.host, ftpPort: cfg.ftpPort, key: cfg.sshKey)
        switch m {
        case .goldhenFTP: print("\(cfg.host): GoldHEN FTP (PS4 OS)")
        case .archSSH: print("\(cfg.host): Arch SSH (Linux)")
        case .offline: print("\(cfg.host): offline (no FTP:2121 / SSH)")
        }
    case "setup":
        try runSetup(cfg)
    case "upload-bootstrap":
        try uploadBootstrap(cfg)
    case "serve":
        try serveHTTP(cfg, port: cfg.httpPort)
    case "exec":
        try execSSH(cfg, command: execArgs)
    case "push":
        guard execArgs.count >= 2 else { fatalError("push local remote") }
        try scpPush(cfg, local: execArgs[0], remote: execArgs[1])
    case "pull":
        guard execArgs.count >= 2 else { fatalError("pull remote local") }
        try scpPull(cfg, remote: execArgs[0], local: execArgs[1])
    case "screenshot":
        let out = execArgs.first ?? "tmp/ps4-hdmi-screenshot.png"
        try captureScreenshot(cfg, output: out)
    default:
        print("""
        Usage:
          swift tools/ps4-linux-remote.swift setup [--host 10.0.1.7]
          swift tools/ps4-linux-remote.swift serve [--port 8766]
          swift tools/ps4-linux-remote.swift upload-bootstrap [--host 10.0.1.7]
          swift tools/ps4-linux-remote.swift probe | exec | push | pull
        Env: PS4_HOST, PS4_SSH_USER (default psxita)
        """)
    }
} catch {
    fputs("ERROR: \(error.localizedDescription)\n", stderr)
    exit(1)
}
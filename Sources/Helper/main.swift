import Foundation
import Darwin

let helperVersion = "1.0.0"
let fm = FileManager.default
let logPath = anchorSupportDir + "/helper.log"

func hlog(_ s: String) {
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(s)\n"
    if let h = FileHandle(forWritingAtPath: logPath) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.data(using: .utf8)?.write(to: URL(fileURLWithPath: logPath))
    }
    if let attrs = try? fm.attributesOfItem(atPath: logPath),
       let size = attrs[.size] as? Int, size > 256_000 {
        try? fm.removeItem(atPath: logPath)
    }
}

func ok(_ extra: [String: Any] = [:]) -> String {
    var d: [String: Any] = ["ok": true]; extra.forEach { d[$0] = $1 }; return anchorJSON(d)
}
func fail(_ msg: String) -> String { anchorJSON(["ok": false, "error": msg]) }

func hasFullDiskAccess() -> Bool {
    guard let h = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") else { return false }
    let d = h.readData(ofLength: 16); try? h.close()
    return d.count == 16
}

func peerUID(_ conn: NSXPCConnection) -> uid_t? {
    let pid = conn.processIdentifier
    guard pid > 0 else { return nil }
    var info = proc_bsdinfo()
    let sz = Int32(MemoryLayout<proc_bsdinfo>.stride)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, sz) == sz else { return nil }
    return info.pbi_uid
}

func run(_ launchPath: String, _ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launchPath)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe; p.standardError = pipe
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

let fstabPath = "/etc/fstab"

func readFstabRaw() -> String { (try? String(contentsOfFile: fstabPath, encoding: .utf8)) ?? "" }

func backupFstab() {
    let cur = readFstabRaw()
    guard !cur.isEmpty else { return }
    let bak = "/etc/fstab.anchor.bak"
    if !fm.fileExists(atPath: bak) { try? cur.write(toFile: bak, atomically: false, encoding: .utf8) }
}

/// Rewrites /etc/fstab in place. rename(2)-based staging into /etc is rejected on
/// recent macOS even for root, so the existing inode is truncated and rewritten.
func writeFstabInPlace(_ content: String) -> String? {
    let fd = open(fstabPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    if fd < 0 { return "无法写入 /etc/fstab (errno \(errno))" }
    defer { close(fd) }
    let bytes = Array(content.utf8)
    var written = 0
    while written < bytes.count {
        let n = bytes[written...].withUnsafeBufferPointer { write(fd, $0.baseAddress, $0.count) }
        if n <= 0 { return "写入中断 (errno \(errno))" }
        written += n
    }
    fchmod(fd, 0o644); fchown(fd, 0, 0)
    return nil
}

func stripAnchorLines(_ content: String, uuid: String) -> [String] {
    content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { line in
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix(anchorFstabMarker) { return false }
        if t.uppercased().contains("UUID=\(uuid.uppercased())") { return false }
        return true
    }
}

final class Helper: NSObject, AnchorHelperProtocol, NSXPCListenerDelegate {

    func ping(_ reply: @escaping (String) -> Void) {
        reply(ok(["version": helperVersion, "uid": getuid(), "pid": getpid()]))
    }

    func capabilities(_ reply: @escaping (String) -> Void) {
        reply(ok([
            "version": helperVersion,
            "uid": getuid(),
            "fda": hasFullDiskAccess(),
            "fstabExists": fm.fileExists(atPath: fstabPath),
            "fstab": readFstabRaw()
        ]))
    }

    func readFstab(_ reply: @escaping (String) -> Void) {
        reply(ok(["content": readFstabRaw()]))
    }

    func applyFstab(_ request: String, reply: @escaping (String) -> Void) {
        let r = anchorParse(request)
        guard let uuid = r["uuid"] as? String, !uuid.isEmpty else { reply(fail("缺少卷 UUID")); return }
        let enabled = r["enabled"] as? Bool ?? true
        let mountPoint = r["mountPoint"] as? String ?? ""
        let hide = r["hide"] as? Bool ?? true

        guard hasFullDiskAccess() else {
            reply(fail("后台服务尚未获得「完全磁盘访问权限」"))
            return
        }
        backupFstab()
        var lines = stripAnchorLines(readFstabRaw(), uuid: uuid)
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        if enabled {
            guard !mountPoint.isEmpty else { reply(fail("缺少挂载点")); return }
            lines.append("\(anchorFstabMarker) \(uuid)")
            lines.append(anchorFstabRule(uuid: uuid, mountPoint: mountPoint, hide: hide))
        }
        let content = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
        if content.isEmpty {
            if fm.fileExists(atPath: fstabPath) { try? fm.removeItem(atPath: fstabPath) }
            hlog("applyFstab removed fstab (no rules left)")
            reply(ok(["content": ""]))
            return
        }
        if let err = writeFstabInPlace(content) { hlog("applyFstab failed: \(err)"); reply(fail(err)); return }
        hlog("applyFstab enabled=\(enabled) uuid=\(uuid) path=\(mountPoint) hide=\(hide)")
        reply(ok(["content": content]))
    }

    func privilegedMount(_ request: String, reply: @escaping (String) -> Void) {
        let r = anchorParse(request)
        guard let device = r["device"] as? String, let path = r["path"] as? String else {
            reply(fail("参数不完整")); return
        }
        let nobrowse = r["nobrowse"] as? Bool ?? true
        try? fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        let opts = nobrowse ? "nobrowse,rw" : "rw"
        let (code, out) = run("/System/Library/Filesystems/apfs.fs/Contents/Resources/mount_apfs",
                              ["-o", opts, device, path])
        hlog("mount_apfs \(device) -> \(path) code=\(code) \(out.trimmingCharacters(in: .whitespacesAndNewlines))")
        reply(code == 0 ? ok(["mountPoint": path]) : fail(out.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    func privilegedUnmount(_ path: String, reply: @escaping (String) -> Void) {
        let (code, out) = run("/sbin/umount", ["-f", path])
        hlog("umount \(path) code=\(code)")
        reply(code == 0 ? ok() : fail(out.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    // MARK: - listener

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection conn: NSXPCConnection) -> Bool {
        guard let euid = peerUID(conn) else { hlog("rejected unidentified peer"); return false }
        let owner = (try? String(contentsOfFile: anchorSupportDir + "/owner.uid", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let owner, let ownerUID = uid_t(owner), euid != ownerUID && euid != 0 {
            hlog("rejected connection from uid \(euid)")
            return false
        }
        conn.exportedInterface = NSXPCInterface(with: AnchorHelperProtocol.self)
        conn.exportedObject = self
        conn.resume()
        noteActivity()
        return true
    }
}

// MARK: - idle exit

var lastActivity = Date()
func noteActivity() { lastActivity = Date() }

let helper = Helper()
let listener = NSXPCListener(machServiceName: anchorHelperServiceName)
listener.delegate = helper
listener.resume()
hlog("helper \(helperVersion) started uid=\(getuid()) fda=\(hasFullDiskAccess())")

let idleTimer = Timer(timeInterval: 20, repeats: true) { _ in
    if Date().timeIntervalSince(lastActivity) > 90 { hlog("idle exit"); exit(0) }
}
RunLoop.main.add(idleTimer, forMode: .default)
RunLoop.main.run()
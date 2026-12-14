import Foundation

struct MountInfo {
    var path: String
    var device: String
    var nobrowse: Bool
    var readOnly: Bool
    var totalBytes: Int64
    var availBytes: Int64
    var usedBytes: Int64 { max(0, totalBytes - availBytes) }
}

private typealias StatFS = statfs

// getfsstat is imported as an overload set (statfs / statfs64); pin the statfs one.
private let getfsstatStatfs: @convention(c) (UnsafeMutablePointer<statfs>?, Int32, Int32) -> Int32 = getfsstat

private func swiftString(_ ptr: UnsafeMutablePointer<CChar>) -> String {
    String(cString: ptr)
}

func allMounts() -> [MountInfo] {
    let n = getfsstatStatfs(nil, 0, MNT_NOWAIT)
    guard n > 0 else { return [] }
    var buf = [StatFS](repeating: StatFS(), count: Int(n))
    let got = buf.withUnsafeMutableBufferPointer {
        getfsstatStatfs($0.baseAddress, Int32($0.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
    }
    guard got > 0 else { return [] }
    return buf.prefix(Int(got)).map { fs in
        var f = fs
        let path = withUnsafeMutablePointer(to: &f.f_mntonname) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1024) { swiftString($0) }
        }
        let from = withUnsafeMutablePointer(to: &f.f_mntfromname) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1024) { swiftString($0) }
        }
        let flags = Int(f.f_flags)
        let bs = Int64(f.f_bsize)
        return MountInfo(path: path, device: from,
                         nobrowse: flags & 0x00100000 != 0,
                         readOnly: flags & 0x1 != 0,
                         totalBytes: Int64(f.f_blocks) * bs,
                         availBytes: Int64(f.f_bavail) * bs)
    }
}

func mountFor(device: String) -> MountInfo? {
    allMounts().first { $0.device == device }
}

func mountAt(path: String) -> MountInfo? {
    allMounts().first { $0.path == path }
}

@discardableResult
func shell(_ launch: String, _ args: [String], timeout: TimeInterval = 20) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launch)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    // A wedged device can block diskutil in the kernel forever; never wait unbounded.
    let handle = pipe.fileHandleForReading
    let lock = NSLock()
    var data = Data()
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        let d = handle.readDataToEndOfFile()
        lock.lock(); data = d; lock.unlock()
        done.signal()
    }
    if done.wait(timeout: .now() + timeout) == .timedOut {
        p.terminate()
        _ = done.wait(timeout: .now() + 2)
        lock.lock(); let d = data; lock.unlock()
        return (-1, L.t("sys.timeout", ["\(Int(timeout))"]) + (String(data: d, encoding: .utf8) ?? ""))
    }
    p.waitUntilExit()
    lock.lock(); let d = data; lock.unlock()
    return (p.terminationStatus, String(data: d, encoding: .utf8) ?? "")
}

func diskutilInfo(_ ref: String) -> [String: Any]? {
    let (code, out) = shell("/usr/sbin/diskutil", ["info", "-plist", ref], timeout: 8)
    guard code == 0, let d = out.data(using: .utf8) else { return nil }
    return try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any]
}

struct Volume: Identifiable, Equatable {
    var uuid: String
    var name: String
    var deviceNode: String
    var mediaName: String
    var busProtocol: String
    var fileSystem: String
    var totalBytes: Int64
    var isSSD: Bool
    var isExternal: Bool
    /// Whole-disk BSD units carrying this volume: synthesized container first,
    /// then the physical store. Finder ejects the physical unit, not the volume.
    var wholeDisks: [String]
    var id: String { uuid }

    init?(info d: [String: Any]) {
        guard let uuid = d["VolumeUUID"] as? String,
              let node = d["DeviceNode"] as? String else { return nil }
        self.uuid = uuid
        self.name = (d["VolumeName"] as? String) ?? L.t("vol.unnamed")
        self.deviceNode = node
        let ssd = (d["SolidState"] as? Bool) ?? false
        let container = d["APFSContainerReference"] as? String
        var media = ((d["MediaName"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        if media.isEmpty, let container, let cd = diskutilInfo(container) {
            media = ((cd["MediaName"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
        }
        self.mediaName = media.isEmpty ? (ssd ? L.t("vol.ssd") : L.t("vol.hdd")) : media
        self.busProtocol = (d["BusProtocol"] as? String) ?? L.t("vol.unknown")
        self.fileSystem = (d["FilesystemName"] as? String) ?? "APFS"
        self.totalBytes = (d["TotalSize"] as? Int64) ?? ((d["TotalSize"] as? NSNumber)?.int64Value ?? 0)
        self.isSSD = ssd
        self.isExternal = (d["RemovableMediaOrExternalDevice"] as? Bool) ?? false

        var wholes: [String] = []
        if let parent = d["ParentWholeDisk"] as? String { wholes.append(parent) }
        for store in (d["APFSPhysicalStores"] as? [[String: Any]]) ?? [] {
            guard let id = store["APFSPhysicalStore"] as? String else { continue }
            let whole = id.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
            if !wholes.contains(whole) { wholes.append(whole) }
        }
        self.wholeDisks = wholes
    }

    static func byUUID(_ uuid: String) -> Volume? {
        guard let d = diskutilInfo(uuid) else { return nil }
        return Volume(info: d)
    }

    /// External, non-internal APFS/HFS data volumes offered in the picker.
    static func externalCandidates() -> [Volume] {
        let (code, out) = shell("/usr/sbin/diskutil", ["list", "-plist"])
        guard code == 0, let d = out.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let all = plist["AllDisksAndPartitions"] as? [[String: Any]] else { return [] }
        var ids: [String] = []
        // diskutil list nests APFS volumes under APFSVolumes (no Content key);
        // HFS/other filesystems appear under Partitions with a Content type.
        func walk(_ entries: [[String: Any]], external: Bool) {
            for e in entries {
                let ext = external && !((e["OSInternal"] as? Bool) ?? false)
                if ext, let id = e["DeviceIdentifier"] as? String {
                    let content = (e["Content"] as? String) ?? ""
                    let isSnapshot = id.range(of: #"s\d+s\d+$"#, options: .regularExpression) != nil
                    let isDataVolume = e["VolumeUUID"] is String && content != "EFI"
                    if !isSnapshot, isDataVolume || content == "Apple_HFS" { ids.append(id) }
                }
                for key in ["Partitions", "Volumes", "APFSVolumes"] {
                    if let sub = e[key] as? [[String: Any]] { walk(sub, external: ext) }
                }
            }
        }
        walk(all, external: true)
        var seen = Set<String>()
        var result: [Volume] = []
        for id in ids {
            guard let info = diskutilInfo(id), let v = Volume(info: info) else { continue }
            guard v.isExternal, !seen.contains(v.uuid) else { continue }
            seen.insert(v.uuid)
            result.append(v)
        }
        return result.sorted { $0.totalBytes > $1.totalBytes }
    }
}

func formatBytes(_ b: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .decimal
    f.allowedUnits = b >= 1_000_000_000 ? [.useGB, .useTB] : [.useMB, .useGB]
    return f.string(fromByteCount: b)
}

func shortPath(_ p: String) -> String {
    let home = NSHomeDirectory()
    return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
}
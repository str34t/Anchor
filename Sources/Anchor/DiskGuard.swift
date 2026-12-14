import Foundation
import DiskArbitration

/// Owns the Disk Arbitration session: veto callbacks that refuse accidental
/// eject/unmount, and event callbacks that drive recovery without polling.
final class DiskGuard {
    private let queue = DispatchQueue(label: "com.anchor.guard")
    private var session: DASession?
    private let lock = NSLock()

    private var _targetUUID = ""
    private var _targetNode = ""
    private var _targetWholes: Set<String> = []
    private var _protect = true
    private var _allowUntil: Date?
    private var _selfBusy = false

    var onEvent: (EventKind, String, String?, [String]) -> Void = { _, _, _, _ in }
    /// Fired (debounced) whenever the kernel's view of the disk changes.
    var onChange: (String) -> Void = { _ in }

    private var pending: DispatchWorkItem?

    var allowWindowActive: Bool {
        lock.lock(); defer { lock.unlock() }
        if let d = _allowUntil { return d > Date() }
        return false
    }

    var allowWindowRemaining: Int {
        lock.lock(); defer { lock.unlock() }
        guard let d = _allowUntil else { return 0 }
        return max(0, Int(d.timeIntervalSinceNow.rounded(.up)))
    }

    func configure(uuid: String, node: String, wholes: [String], protect: Bool) {
        lock.lock()
        _targetUUID = uuid; _targetNode = node; _targetWholes = Set(wholes); _protect = protect
        lock.unlock()
    }

    func allowEject(seconds: TimeInterval) {
        lock.lock(); _allowUntil = Date().addingTimeInterval(seconds); lock.unlock()
    }

    func revokeAllowance() {
        lock.lock(); _allowUntil = nil; lock.unlock()
    }

    /// Lifts the veto for our own deliberate unmount so we never deadlock ourselves.
    func beginSelfOperation() { lock.lock(); _selfBusy = true; lock.unlock() }
    func endSelfOperation() { lock.lock(); _selfBusy = false; lock.unlock() }

    private func snapshot() -> (uuid: String, node: String, wholes: Set<String>, protect: Bool, allow: Bool, busy: Bool) {
        lock.lock(); defer { lock.unlock() }
        let allow = _allowUntil.map { $0 > Date() } ?? false
        return (_targetUUID, _targetNode, _targetWholes, _protect, allow, _selfBusy)
    }

    // MARK: - lifecycle

    func start() {
        queue.async { [weak self] in
            guard let self, self.session == nil else { return }
            guard let s = DASessionCreate(kCFAllocatorDefault) else { return }
            self.session = s
            DASessionSetDispatchQueue(s, self.queue)
            let ctx = Unmanaged.passUnretained(self).toOpaque()

            DARegisterDiskEjectApprovalCallback(s, nil, { disk, ctx in
                guard let ctx else { return nil }
                return Unmanaged<DiskGuard>.fromOpaque(ctx).takeUnretainedValue().decide(disk, verb: "verb.eject")
            }, ctx)

            DARegisterDiskUnmountApprovalCallback(s, nil, { disk, ctx in
                guard let ctx else { return nil }
                return Unmanaged<DiskGuard>.fromOpaque(ctx).takeUnretainedValue().decide(disk, verb: "verb.unmount")
            }, ctx)

            DARegisterDiskAppearedCallback(s, nil, { _, ctx in
                guard let ctx else { return }
                Unmanaged<DiskGuard>.fromOpaque(ctx).takeUnretainedValue().schedule("设备出现")
            }, ctx)

            DARegisterDiskDisappearedCallback(s, nil, { _, ctx in
                guard let ctx else { return }
                Unmanaged<DiskGuard>.fromOpaque(ctx).takeUnretainedValue().schedule("设备消失")
            }, ctx)

            DARegisterDiskDescriptionChangedCallback(s, nil, nil, { _, _, ctx in
                guard let ctx else { return }
                Unmanaged<DiskGuard>.fromOpaque(ctx).takeUnretainedValue().schedule("挂载状态变化")
            }, ctx)
        }
    }

    /// Teardown must never block the caller's thread: the session queue can be
    /// inside a Disk Arbitration callback that is waiting on us.
    func stop() {
        queue.async { [weak self] in
            guard let self, let s = self.session else { return }
            DASessionSetDispatchQueue(s, nil)
            self.session = nil
        }
    }

    // MARK: - decision

    private func description(_ disk: DADisk) -> [String: Any] {
        (DADiskCopyDescription(disk) as? [String: Any]) ?? [:]
    }

    private func matchesTarget(_ disk: DADisk) -> Bool {
        let s = snapshot()
        guard !s.uuid.isEmpty else { return false }
        let d = description(disk)
        if let ref = d[kDADiskDescriptionVolumeUUIDKey as String] {
            let cf = ref as CFTypeRef
            if CFGetTypeID(cf) == CFUUIDGetTypeID(),
               (CFUUIDCreateString(nil, (cf as! CFUUID)) as String) == s.uuid { return true }
        }
        // Ejecting a whole disk carries no volume UUID: match the synthesized
        // container and the physical store behind it.
        let isWhole = (d[kDADiskDescriptionMediaWholeKey as String] as? Bool) ?? false
        if isWhole, let bsd = d[kDADiskDescriptionMediaBSDNameKey as String] as? String {
            if s.wholes.contains(bsd) { return true }
            if !s.node.isEmpty, s.node.hasPrefix("/dev/\(bsd)s") { return true }
        }
        return false
    }

    private func decide(_ disk: DADisk, verb: String) -> Unmanaged<DADissenter>? {
        guard matchesTarget(disk) else { return nil }
        let s = snapshot()
        if s.busy { return nil }
        if s.allow {
            onEvent(.info, "ev.guard.allowed", "ev.guard.allowed.detail", [verb])
            return nil
        }
        guard s.protect else { return nil }
        onEvent(.blocked, "ev.guard.blocked", "ev.guard.blocked.detail", [verb])
        let reason = L.t("ev.guard.reason") as CFString
        return Unmanaged.passRetained(DADissenterCreate(kCFAllocatorDefault, DAReturn(kDAReturnNotPermitted), reason))
    }

    private func schedule(_ reason: String) {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.onChange(reason) }
        pending = item
        queue.asyncAfter(deadline: .now() + 1.2, execute: item)
    }
}
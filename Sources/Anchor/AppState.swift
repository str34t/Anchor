import Foundation
import AppKit
import Combine

struct AnchorConfig: Codable, Equatable {
    var uuid: String = ""
    var mountPoint: String = NSHomeDirectory() + "/Data"
    var protect: Bool = true
    var hide: Bool = true
    var autoMount: Bool = true
    var autoRecover: Bool = true
    var didSetup: Bool = false
}

enum AnchorHealth {
    case unconfigured, offline, anchored, visible, misplaced, busy

    var label: String {
        switch self {
        case .unconfigured: return L.t("health.unconfigured")
        case .offline: return L.t("health.offline")
        case .anchored: return L.t("health.anchored")
        case .visible: return L.t("health.visible")
        case .misplaced: return L.t("health.misplaced")
        case .busy: return L.t("health.busy")
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var config = AnchorConfig()
    @Published private(set) var volume: Volume?
    @Published private(set) var mount: MountInfo?
    @Published private(set) var helperInstalled = false
    @Published private(set) var helperFDA = false
    @Published private(set) var loginItem = false
    @Published private(set) var working = false
    @Published private(set) var userRemoved = false
    @Published var banner: String?
    @Published var candidates: [Volume] = []
    @Published private(set) var scanning = false
    @Published private(set) var installingHelper = false
    @Published var installMessage: String?
    @Published private(set) var ringWarm = false
    /// A failed uninstall restore keeps the config and pauses anchoring until retried.
    @Published private(set) var restorePending = false
    private var previewMode = false
    private var lastHideAttempt: String?
    /// The popover's hosting view stays alive while closed; only animate when shown.
    var panelVisible = false

    let events = EventStore()
    let guard_ = DiskGuard()

    private let defaultsKey = "AnchorConfig.v1"
    private var watchdog: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var allowanceTimer: Timer?
    @Published private(set) var allowanceRemaining = 0
    private var probing = false
    private var probeWaiters: [() -> Void] = []

    init() {
        if let d = UserDefaults.standard.data(forKey: defaultsKey),
           let c = try? JSONDecoder().decode(AnchorConfig.self, from: d) {
            config = c
        }
        if Preview.active {
            previewMode = true
            events.persistEnabled = false
            return
        }
        guard_.onEvent = { [weak self] kind, titleKey, detailKey, args in
            self?.events.add(kind, titleKey, detailKey, args)
        }
        guard_.onChange = { [weak self] reason in
            Task { @MainActor in
                guard let self else { return }
                if reason == "设备出现" { self.userRemoved = false; self.lastHideAttempt = nil }
                if self.config.autoRecover { self.reconcile(reason: reason) }
                else { self.probe() }
            }
        }
        guard_.start()
        probe()
        refreshHelper()
        loginItem = Installer.loginItemEnabled
        events.add(.info, "ev.launch", "ev.launch.detail", [Installer.loginItemState.key])

        watchdog = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.working, !self.userRemoved, !self.restorePending,
                      self.config.didSetup else { return }
                self.reconcile(reason: "常驻巡检")
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.events.add(.info, "ev.wake", "ev.wake.detail")
                self?.reconcile(reason: "唤醒")
            }
        }
    }

    // MARK: - derived state

    var health: AnchorHealth {
        if working { return .busy }
        if config.uuid.isEmpty || !config.didSetup { return .unconfigured }
        if volume == nil { return .offline }
        guard let m = mount else { return .offline }
        if m.path != config.mountPoint { return .misplaced }
        if config.hide && !m.nobrowse { return .visible }
        return .anchored
    }

    var isMounted: Bool { mount != nil }
    var helperReady: Bool { helperInstalled && helperFDA }
    var usedFraction: Double {
        guard let m = mount, m.totalBytes > 0 else { return 0 }
        return min(1, Double(m.usedBytes) / Double(m.totalBytes))
    }

    // MARK: - persistence

    private func persist() {
        guard !previewMode else { return }
        if let d = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(d, forKey: defaultsKey)
        }
    }

    func setLang(_ l: AnchorLang) {
        L.set(l)
        objectWillChange.send()
    }

    // MARK: - refresh

    /// Cheap and safe on the main thread: only getfsstat, no disk I/O.
    func refresh() {
        if config.uuid.isEmpty { volume = nil }
        mount = volume.flatMap { mountFor(device: $0.deviceNode) }
        guard_.configure(uuid: config.uuid, node: volume?.deviceNode ?? "",
                         wholes: volume?.wholeDisks ?? [], protect: config.protect && config.didSetup)
        allowanceRemaining = guard_.allowWindowRemaining
    }

    /// `diskutil info` can block for seconds on a wedged device, so it never runs
    /// on the main thread. Callers continue through the waiter queue once the
    /// volume is known; concurrent probes share one flight.
    func probe(_ then: (() -> Void)? = nil) {
        if let then { probeWaiters.append(then) }
        guard !probing else { return }
        probing = true
        let uuid = config.uuid
        DispatchQueue.global().async { [weak self] in
            let v = uuid.isEmpty ? nil : Volume.byUUID(uuid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.probing = false
                self.volume = v
                self.refresh()
                let waiters = self.probeWaiters
                self.probeWaiters = []
                waiters.forEach { $0() }
            }
        }
    }

    func refreshHelper() {
        helperInstalled = HelperClient.shared.isInstalled
        loginItem = Installer.loginItemEnabled
        guard helperInstalled else { helperFDA = false; return }
        HelperClient.shared.capabilities { [weak self] r in
            guard let self else { return }
            self.helperFDA = (r["fda"] as? Bool) ?? false
            guard self.helperFDA else { return }
            self.lastHideAttempt = nil
            // FDA is often granted after setup, so the boot rule may still be missing.
            let want = anchorFstabRule(uuid: self.config.uuid, mountPoint: self.config.mountPoint,
                                       hide: self.config.hide)
            let have = (r["fstab"] as? String) ?? ""
            if self.config.didSetup, !self.restorePending, !self.config.uuid.isEmpty, !have.contains(want) {
                self.applyFstabThenReconcile()
            }
        }
    }

    func loadCandidates() {
        scanning = true
        DispatchQueue.global().async {
            let list = Volume.externalCandidates()
            DispatchQueue.main.async {
                self.candidates = list
                self.scanning = false
                if self.config.uuid.isEmpty, let first = list.first { self.select(uuid: first.uuid) }
            }
        }
    }

    // MARK: - configuration actions

    func select(uuid: String) {
        config.uuid = uuid
        persist()
        probe { [weak self] in
            guard let self else { return }
            self.events.add(.info, "ev.select", detail: self.volume?.name ?? uuid)
        }
    }

    func setProtect(_ on: Bool) {
        config.protect = on
        persist(); refresh()
        events.add(on ? .shield : .warn, on ? "ev.protect.on" : "ev.protect.off",
                   on ? "ev.protect.on.detail" : "ev.protect.off.detail")
        if !on { guard_.revokeAllowance() }
    }

    func setAutoMount(_ on: Bool) {
        config.autoMount = on; persist()
        events.add(.info, on ? "ev.autoMount.on" : "ev.autoMount.off")
        if on { reconcile(reason: "开启自动挂载", force: true) }
    }

    func setAutoRecover(_ on: Bool) {
        config.autoRecover = on; persist()
        events.add(.info, on ? "ev.autoRecover.on" : "ev.autoRecover.off")
    }

    func setHide(_ on: Bool) {
        config.hide = on; persist()
        lastHideAttempt = nil
        events.add(.info, on ? "ev.hide.on" : "ev.hide.off")
        applyFstabThenReconcile()
    }

    func setMountPoint(_ path: String) {
        guard !path.isEmpty, path != config.mountPoint else { return }
        config.mountPoint = path; persist()
        events.add(.info, "ev.mountPoint", detail: shortPath(path))
        applyFstabThenReconcile(force: true)
    }

    func setLoginItem(_ on: Bool) {
        if let err = Installer.setLoginItem(on) {
            banner = L.t("banner.loginFail", [err])
            events.add(.fail, "ev.login.fail", detail: err)
        } else {
            events.add(.info, on ? "ev.login.on" : "ev.login.off")
        }
        loginItem = Installer.loginItemEnabled
    }

    // MARK: - fstab

    private func applyFstabThenReconcile(force: Bool = false) {
        guard !previewMode, config.didSetup, !config.uuid.isEmpty, !restorePending else { return }
        guard helperReady else {
            if config.hide {
                banner = L.t("banner.hideNeedsHelper")
                events.add(.warn, "ev.hideNotEffective", "ev.hideNotEffective.detail")
            }
            reconcile(reason: "配置变更", force: force)
            return
        }
        working = true
        HelperClient.shared.applyFstab(uuid: config.uuid, mountPoint: config.mountPoint,
                                       hide: config.hide, enabled: true) { [weak self] r in
            guard let self else { return }
            self.working = false
            if (r["ok"] as? Bool) == true {
                self.events.add(.mount, "ev.fstab.ok", "ev.fstab.detail",
                                [shortPath(self.config.mountPoint), "\(self.config.hide)"])
                self.banner = nil
            } else {
                self.banner = (r["error"] as? String) ?? L.t("banner.fstabFail")
                self.events.add(.fail, "ev.fstab.fail", detail: self.banner ?? "")
            }
            self.reconcile(reason: "配置变更", force: true)
        }
    }

    // MARK: - the reconcile state machine

    func reconcile(reason: String, force: Bool = false) {
        guard !previewMode, !restorePending, config.didSetup, !config.uuid.isEmpty, !working else { refresh(); return }
        guard force || config.autoMount else { refresh(); return }
        guard !userRemoved else { refresh(); return }
        // During an explicit allowance window the user may be unplugging the drive;
        // auto-recovery must not fight them. Manual actions pass force.
        if guard_.allowWindowActive && !force { refresh(); return }
        probe { [weak self] in self?.reconcileNow(reason: reason) }
    }

    private func reconcileNow(reason: String) {
        // The probe is asynchronous: re-check everything that may have moved.
        guard !previewMode, !restorePending, config.didSetup, !config.uuid.isEmpty, !working else { return }
        refresh()
        guard let vol = volume else { return }

        let desired = config.mountPoint
        if let m = mount {
            if m.path == desired {
                if !config.hide || m.nobrowse { return }
                // Only a privileged remount can add nobrowse; retrying diskutil
                // here would churn the disk forever without changing anything.
                let key = "\(vol.uuid)|\(desired)"
                guard helperReady, lastHideAttempt != key else {
                    banner = helperReady ? nil : L.t("banner.hideNeedsGrant")
                    return
                }
                lastHideAttempt = key
                working = true
                events.add(.recover, "ev.hiding", detail: shortPath(desired))
                privilegedRemount(vol, to: desired)
                return
            }
            working = true
            events.add(.recover, "ev.tidy", "ev.tidy.detail", [shortPath(m.path), shortPath(desired)])
            unmountThenMount(vol, from: m.path, to: desired)
        } else {
            working = true
            mountVolume(vol, to: desired, announce: reason)
        }
    }

    private func unmountThenMount(_ vol: Volume, from: String, to: String) {
        guard_.beginSelfOperation()
        DispatchQueue.global().async {
            let (code, out) = shell("/usr/sbin/diskutil", ["unmount", from])
            DispatchQueue.main.async {
                self.guard_.endSelfOperation()
                if code != 0 {
                    self.working = false
                    self.events.add(.warn, "ev.tidy.fail", detail: out.trimmingCharacters(in: .whitespacesAndNewlines))
                    self.refresh()
                    return
                }
                self.mountVolume(vol, to: to, announce: "重新挂载")
            }
        }
    }

    private func mountVolume(_ vol: Volume, to: String, announce: String) {
        try? FileManager.default.createDirectory(atPath: to, withIntermediateDirectories: true)
        DispatchQueue.global().async {
            let (code, out) = shell("/usr/sbin/diskutil", ["mount", "-mountPoint", to, vol.deviceNode])
            DispatchQueue.main.async {
                self.refresh()
                let needHidden = self.config.hide
                if code != 0 {
                    self.events.add(.warn, "ev.autoMount.fail", detail: out.trimmingCharacters(in: .whitespacesAndNewlines))
                } else if let m = self.mount {
                    self.events.add(.mount, "ev.mounted",
                                    m.nobrowse ? "ev.mounted.detail" : "ev.mounted.detailPlain",
                                    [shortPath(to)])
                    if !needHidden || m.nobrowse {
                        self.working = false
                        self.banner = nil
                        return
                    }
                }
                if needHidden && self.helperReady {
                    let key = "\(vol.uuid)|\(to)"
                    if self.lastHideAttempt != key {
                        self.lastHideAttempt = key
                        self.privilegedRemount(vol, to: to)
                    } else {
                        self.working = false
                        self.banner = L.t("banner.hideNeedsGrant")
                    }
                } else {
                    self.working = false
                    if needHidden && self.mount != nil {
                        self.banner = L.t("banner.hideNeedsGrant")
                    }
                }
            }
        }
    }

    private func privilegedRemount(_ vol: Volume, to: String) {
        guard_.beginSelfOperation()
        HelperClient.shared.unmount(path: mount?.path ?? to) { [weak self] _ in
            guard let self else { return }
            HelperClient.shared.mount(device: vol.deviceNode, path: to, nobrowse: true) { r in
                self.guard_.endSelfOperation()
                self.working = false
                self.refresh()
                if (r["ok"] as? Bool) == true {
                    self.events.add(.mount, "ev.anchored", "ev.anchored.detail", [shortPath(to)])
                    self.banner = nil
                } else {
                    let err = (r["error"] as? String) ?? ""
                    self.events.add(.fail, "ev.hideMount.fail", detail: err)
                    self.banner = err.isEmpty ? nil : err
                }
            }
        }
    }

    // MARK: - user actions

    func enableAnchoring() {
        guard !config.uuid.isEmpty else { banner = L.t("banner.pickDisk"); return }
        restorePending = false
        config.didSetup = true
        persist()
        // A previous full uninstall stopped the session; without this the eject
        // veto would stay silently off after re-enabling in the same session.
        guard_.start()
        if !Installer.loginItemEnabled {
            if let err = Installer.setLoginItem(true) {
                banner = L.t("banner.loginFail", [err])
                events.add(.fail, "ev.login.fail", detail: err)
            }
        }
        loginItem = Installer.loginItemEnabled
        events.add(.shield, "ev.enabled", detail: volume?.name ?? "")
        applyFstabThenReconcile(force: true)
    }

    func allowEject() {
        guard_.allowEject(seconds: 120)
        allowanceRemaining = guard_.allowWindowRemaining
        events.add(.info, "ev.allowEject", "ev.allowEject.detail")
        allowanceTimer?.invalidate()
        allowanceTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            Task { @MainActor in
                guard let self else { t.invalidate(); return }
                self.allowanceRemaining = self.guard_.allowWindowRemaining
                if self.allowanceRemaining == 0 { t.invalidate() }
            }
        }
    }

    func revokeAllowance() {
        guard_.revokeAllowance()
        allowanceTimer?.invalidate()
        allowanceTimer = nil
        allowanceRemaining = 0
        events.add(.shield, "ev.revoke")
        refresh()
    }

    func safeRemove() {
        guard let vol = volume else { return }
        working = true
        userRemoved = true
        guard_.allowEject(seconds: 120)
        guard_.beginSelfOperation()
        let path = mount?.path ?? config.mountPoint
        let whole = vol.wholeDisks.last ?? vol.deviceNode.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
        DispatchQueue.global().async {
            let (c1, o1) = shell("/usr/sbin/diskutil", ["unmount", path])
            let (c2, o2) = shell("/usr/sbin/diskutil", ["eject", whole])
            DispatchQueue.main.async {
                self.guard_.endSelfOperation()
                self.working = false
                self.refresh()
                if c2 == 0 {
                    self.events.add(.unmount, "ev.safeRemoved", "ev.safeRemoved.detail")
                    self.banner = L.t("banner.safeRemoved")
                } else {
                    self.userRemoved = false
                    self.events.add(.fail, "ev.safeRemove.fail",
                                    detail: (c1 == 0 ? o2 : o1).trimmingCharacters(in: .whitespacesAndNewlines))
                    self.banner = L.t("banner.safeRemoveFail")
                }
            }
        }
    }

    func openInFinder() {
        let path = mount?.path ?? config.mountPoint
        if mount == nil {
            reconcile(reason: "打开数据盘", force: true)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func remountNow() {
        userRemoved = false
        lastHideAttempt = nil
        reconcile(reason: "手动挂载", force: true)
    }

    // MARK: - setup / teardown

    func warmRing() {
        ringWarm = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.ringWarm = true
        }
    }

    func installHelper(_ done: @escaping (Bool, String) -> Void) {
        working = true
        installingHelper = true
        installMessage = nil
        Installer.installHelper { [weak self] okFlag, msg in
            guard let self else { return }
            self.working = false
            self.installingHelper = false
            if !okFlag { self.installMessage = msg }
            self.events.add(okFlag ? .info : .fail, okFlag ? "ev.helper.ok" : "ev.helper.fail",
                            detail: okFlag ? "" : msg)
            self.refreshHelper()
            done(okFlag, msg)
        }
    }

    func uninstallEverything(_ done: @escaping (Bool, String) -> Void) {
        working = true
        restorePending = false
        let finish: (Bool, String) -> Void = { okFlag, msg in
            self.working = false
            done(okFlag, msg)
        }
        // A failed restore keeps uuid/mountPoint so 「重试还原」 can finish later.
        let failRestore: (String) -> Void = { detail in
            self.restorePending = true
            self.events.add(.warn, "ev.restore.fail", detail: detail)
            self.refresh()
            self.banner = self.restoreMessage
            finish(false, detail)
        }
        let cleanup: () -> Void = {
            self.guard_.stop()
            _ = Installer.setLoginItem(false)
            self.config = AnchorConfig()
            self.persist()
            self.restorePending = false
            self.banner = nil
            self.refresh()
            self.events.add(.info, "ev.uninstalled", "ev.uninstalled.detail")
            finish(true, L.t("ev.uninstalled"))
        }
        guard let vol = volume else {
            failRestore(L.t("restore.msg.unmounted"))
            return
        }
        let node = vol.deviceNode
        let target = "/Volumes/\(vol.name)"
        let from = mount?.path ?? ""
        let trim: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        // macOS remembers a volume's last mount point and its nobrowse flag, so going
        // back to the default location needs an explicit mount, not `diskutil mount`.
        let alreadyDefault = from == target && mount?.nobrowse == false
        let unmountLadder: (@escaping () -> Void) -> Void = { next in
            guard !from.isEmpty else { next(); return }
            self.guard_.beginSelfOperation()
            DispatchQueue.global().async {
                var trace: [String] = []
                let (c1, o1) = shell("/usr/sbin/diskutil", ["unmount", from])
                trace.append("diskutil unmount → \(c1) \(trim(o1))")
                var ok = c1 == 0
                if !ok {
                    let (c2, o2) = shell("/usr/sbin/diskutil", ["unmount", "force", from])
                    trace.append("diskutil unmount force → \(c2) \(trim(o2))")
                    ok = c2 == 0
                }
                DispatchQueue.main.async {
                    if ok {
                        self.guard_.endSelfOperation()
                        next()
                        return
                    }
                    guard self.helperReady else {
                        self.guard_.endSelfOperation()
                        failRestore(trace.joined(separator: "；"))
                        return
                    }
                    HelperClient.shared.unmount(path: from) { r in
                        self.guard_.endSelfOperation()
                        let ok3 = (r["ok"] as? Bool) == true
                        trace.append("helper umount -f → \(ok3 ? "0" : trim((r["error"] as? String) ?? ""))")
                        if ok3 { next() } else { failRestore(trace.joined(separator: "；")) }
                    }
                }
            }
        }
        let mountDefault: (@escaping () -> Void) -> Void = { next in
            let verified: () -> Bool = {
                self.mount?.path == target && self.mount?.nobrowse == false
            }
            if self.helperReady {
                HelperClient.shared.mount(device: node, path: target, nobrowse: false) { r in
                    self.refresh()
                    if (r["ok"] as? Bool) == true, verified() {
                        self.events.add(.mount, "ev.restored", detail: target)
                        next()
                    } else {
                        failRestore("helper mount_apfs -o rw → \(trim((r["error"] as? String) ?? "ok"))；"
                                    + L.t("restore.trace.current",
                                          [self.mount?.path ?? L.t("restore.trace.unmounted"),
                                           "\(self.mount?.nobrowse ?? false)"]))
                    }
                }
            } else {
                let script = """
                mkdir -p '\(target)'
                /usr/sbin/diskutil mount -mountPoint '\(target)' '\(node)'
                echo MOUNT_CODE=$?
                """
                Installer.runPrivileged(script) { okFlag, msg in
                    self.refresh()
                    if okFlag, msg.contains("MOUNT_CODE=0"), verified() {
                        self.events.add(.mount, "ev.restored", detail: target)
                        next()
                    } else {
                        failRestore("diskutil mount -mountPoint → \(trim(msg))；"
                                    + L.t("restore.trace.current",
                                          [self.mount?.path ?? L.t("restore.trace.unmounted"),
                                           "\(self.mount?.nobrowse ?? false)"]))
                    }
                }
            }
        }
        let dropFstab: (@escaping () -> Void) -> Void = { next in
            guard self.helperInstalled else { next(); return }
            HelperClient.shared.applyFstab(uuid: self.config.uuid, mountPoint: self.config.mountPoint,
                                           hide: false, enabled: false) { r in
                if (r["ok"] as? Bool) != true {
                    self.events.add(.warn, "ev.fstabDrop.fail", detail: (r["error"] as? String) ?? "")
                }
                next()
            }
        }
        let removeHelper: () -> Void = {
            Installer.uninstallHelper { okFlag, msg in
                guard okFlag else {
                    // Cancelled authorization: keep the config; reconcile and the fstab
                    // self-heal roll the volume back to its anchored state.
                    self.working = false
                    self.banner = L.t("banner.uninstallHelperFail", [msg])
                    self.events.add(.fail, "ev.uninstall.fail", detail: msg)
                    self.refreshHelper()
                    finish(false, msg)
                    return
                }
                self.helperInstalled = false
                self.helperFDA = false
                cleanup()
            }
        }
        let teardown: () -> Void = {
            dropFstab {
                if self.helperInstalled { removeHelper() } else { cleanup() }
            }
        }
        if alreadyDefault {
            teardown()
        } else {
            unmountLadder { mountDefault(teardown) }
        }
    }

    func retryRestore() {
        uninstallEverything { _, _ in }
    }

    var restoreMessage: String {
        guard let m = mount else { return L.t("restore.msg.unmounted") }
        return L.t("restore.msg.still", [shortPath(m.path)])
    }
}
// MARK: - offscreen preview support

extension AppState {
    /// Offscreen rendering must never touch the real disk or persisted config.
    func enterPreviewMode() {
        previewMode = true
        events.persistEnabled = false
        guard_.stop()
        watchdog?.invalidate()
        watchdog = nil
    }
    func previewConfigure(didSetup: Bool, hide: Bool, helperReady: Bool, forceNobrowse: Bool) {
        config.didSetup = didSetup
        config.hide = hide
        if let v = volume {
            let total = mount?.totalBytes ?? v.totalBytes
            let avail = mount?.availBytes ?? total
            mount = MountInfo(path: config.mountPoint, device: v.deviceNode,
                              nobrowse: forceNobrowse, readOnly: false,
                              totalBytes: total, availBytes: avail)
        }
        helperInstalled = helperReady
        helperFDA = helperReady
        loginItem = true
        banner = helperReady ? nil : L.t("banner.hideNeedsHelper")
        objectWillChange.send()
    }
}

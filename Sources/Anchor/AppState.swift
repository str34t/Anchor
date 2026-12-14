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
        case .unconfigured: return "待配置"
        case .offline: return "硬盘离线"
        case .anchored: return "已内置化"
        case .visible: return "仍在访达中可见"
        case .misplaced: return "挂载位置待整理"
        case .busy: return "正在处理"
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

    init() {
        if let d = UserDefaults.standard.data(forKey: defaultsKey),
           let c = try? JSONDecoder().decode(AnchorConfig.self, from: d) {
            config = c
        }
        guard_.onEvent = { [weak self] kind, title, detail in
            self?.events.add(kind, title, detail)
        }
        guard_.onChange = { [weak self] reason in
            Task { @MainActor in
                guard let self else { return }
                if reason == "设备出现" { self.userRemoved = false; self.lastHideAttempt = nil }
                if self.config.autoRecover { self.reconcile(reason: reason) }
                else { self.refresh() }
            }
        }
        guard_.start()
        // First probe off the main thread: a wedged device must not hang launch.
        let uuid = config.uuid
        DispatchQueue.global().async { [weak self] in
            let v = uuid.isEmpty ? nil : Volume.byUUID(uuid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.volume = v
                self.refresh(reprobe: false)
            }
        }
        refreshHelper()
        loginItem = Installer.loginItemEnabled

        watchdog = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.working, !self.userRemoved, !self.restorePending,
                      self.config.didSetup else { return }
                // getfsstat only: no disk I/O, no directory walking.
                self.reconcile(reason: "常驻巡检")
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.events.add(.info, "系统已唤醒", "检查挂载状态")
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

    // MARK: - refresh

    func refresh(reprobe: Bool = true) {
        if config.uuid.isEmpty { volume = nil }
        if reprobe, !previewMode, !config.uuid.isEmpty {
            volume = Volume.byUUID(config.uuid)
        }
        mount = volume.flatMap { mountFor(device: $0.deviceNode) }
        guard_.configure(uuid: config.uuid, node: volume?.deviceNode ?? "",
                         wholes: volume?.wholeDisks ?? [], protect: config.protect && config.didSetup)
        allowanceRemaining = guard_.allowWindowRemaining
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
        refresh()
        events.add(.info, "已选择目标硬盘", volume?.name ?? uuid)
    }

    func setProtect(_ on: Bool) {
        config.protect = on
        persist(); refresh()
        events.add(on ? .shield : .warn, on ? "已开启防误推出" : "已关闭防误推出",
                   on ? "访达与快捷键的弹出请求将被拦截" : "现在可以正常推出硬盘")
        if !on { guard_.revokeAllowance() }
    }

    func setAutoMount(_ on: Bool) {
        config.autoMount = on; persist()
        events.add(.info, on ? "已开启自动挂载" : "已关闭自动挂载")
        if on { reconcile(reason: "开启自动挂载", force: true) }
    }

    func setAutoRecover(_ on: Bool) {
        config.autoRecover = on; persist()
        events.add(.info, on ? "已开启异常自动恢复" : "已关闭异常自动恢复")
    }

    func setHide(_ on: Bool) {
        config.hide = on; persist()
        lastHideAttempt = nil
        events.add(.info, on ? "请求隐藏桌面与访达图标" : "恢复访达中可见")
        applyFstabThenReconcile()
    }

    func setMountPoint(_ path: String) {
        guard !path.isEmpty, path != config.mountPoint else { return }
        config.mountPoint = path; persist()
        events.add(.info, "挂载位置已更改", shortPath(path))
        applyFstabThenReconcile(force: true)
    }

    func setLoginItem(_ on: Bool) {
        if let err = Installer.setLoginItem(on) {
            banner = "开机启动设置失败：\(err)"
        }
        loginItem = Installer.loginItemEnabled
        events.add(.info, on ? "已加入登录启动" : "已取消登录启动")
    }

    // MARK: - fstab

    private func applyFstabThenReconcile(force: Bool = false) {
        guard config.didSetup, !config.uuid.isEmpty, !restorePending else { return }
        guard helperReady else {
            if config.hide {
                banner = "隐藏图标需要后台服务与完全磁盘访问权限"
                events.add(.warn, "隐藏未生效", "后台服务未安装或未获授权")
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
                self.events.add(.mount, "常驻挂载规则已写入", "\(shortPath(self.config.mountPoint)) · nobrowse=\(self.config.hide)")
                self.banner = nil
            } else {
                self.banner = (r["error"] as? String) ?? "写入挂载规则失败"
                self.events.add(.fail, "写入挂载规则失败", self.banner ?? "")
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
                    banner = helperReady ? nil : "已挂载，但隐藏图标需要授权后台服务"
                    return
                }
                lastHideAttempt = key
                working = true
                events.add(.recover, "正在隐藏桌面与访达图标", shortPath(desired))
                privilegedRemount(vol, to: desired)
                return
            }
            working = true
            events.add(.recover, "整理挂载状态", "\(shortPath(m.path)) → \(shortPath(desired))")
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
                    self.events.add(.warn, "暂时无法整理挂载", out.trimmingCharacters(in: .whitespacesAndNewlines))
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
                    self.events.add(.warn, "自动挂载未成功", out.trimmingCharacters(in: .whitespacesAndNewlines))
                } else if let m = self.mount {
                    self.events.add(.mount, "已挂载到常驻位置", "\(shortPath(to))\(m.nobrowse ? " · 已隐藏" : "")")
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
                        self.banner = "已挂载，但隐藏图标需要授权后台服务"
                    }
                } else {
                    self.working = false
                    if needHidden && self.mount != nil {
                        self.banner = "已挂载，但隐藏图标需要授权后台服务"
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
                    self.events.add(.mount, "已按内置盘方式挂载", "\(shortPath(to)) · 桌面与访达已隐藏")
                    self.banner = nil
                } else {
                    self.events.add(.fail, "隐藏挂载失败", (r["error"] as? String) ?? "")
                    self.banner = (r["error"] as? String)
                }
            }
        }
    }

    // MARK: - user actions

    func enableAnchoring() {
        guard !config.uuid.isEmpty else { banner = "请先选择一块硬盘"; return }
        restorePending = false
        config.didSetup = true
        persist()
        if Installer.loginItemEnabled == false { _ = Installer.setLoginItem(true) }
        loginItem = Installer.loginItemEnabled
        events.add(.shield, "内置化已启用", volume?.name ?? "")
        applyFstabThenReconcile(force: true)
    }

    func allowEject() {
        guard_.allowEject(seconds: 120)
        allowanceRemaining = guard_.allowWindowRemaining
        events.add(.info, "已临时放行弹出", "120 秒内可正常推出")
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
        events.add(.shield, "已恢复防误推出保护")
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
                    self.events.add(.unmount, "已安全移除", "重新连接后会自动恢复")
                    self.banner = "硬盘已安全移除，重新连接后自动恢复"
                } else {
                    self.userRemoved = false
                    self.events.add(.fail, "安全移除失败", (c1 == 0 ? o2 : o1).trimmingCharacters(in: .whitespacesAndNewlines))
                    self.banner = "移除失败，可能有程序正在使用该硬盘"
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
            self.events.add(okFlag ? .info : .fail, okFlag ? "后台服务已安装" : "后台服务安装失败", msg)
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
            self.events.add(.warn, "还原挂载未完成", detail)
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
            self.events.add(.info, "Anchor 已还原", "硬盘恢复系统默认挂载方式")
            finish(true, "已还原")
        }
        guard let vol = volume else {
            failRestore("硬盘离线：无法读取卷名与设备节点")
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
                        self.events.add(.mount, "已还原到系统默认位置", target)
                        next()
                    } else {
                        failRestore("helper mount_apfs -o rw → \(trim((r["error"] as? String) ?? "ok"))；当前 \(self.mount?.path ?? "未挂载") nobrowse=\(self.mount?.nobrowse ?? false)")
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
                        self.events.add(.mount, "已还原到系统默认位置", target)
                        next()
                    } else {
                        failRestore("diskutil mount -mountPoint → \(trim(msg))；当前 \(self.mount?.path ?? "未挂载") nobrowse=\(self.mount?.nobrowse ?? false)")
                    }
                }
            }
        }
        let dropFstab: (@escaping () -> Void) -> Void = { next in
            guard self.helperInstalled else { next(); return }
            HelperClient.shared.applyFstab(uuid: self.config.uuid, mountPoint: self.config.mountPoint,
                                           hide: false, enabled: false) { r in
                if (r["ok"] as? Bool) != true {
                    self.events.add(.warn, "清除开机挂载规则失败", (r["error"] as? String) ?? "")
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
                    self.banner = "卸载后台服务失败：\(msg)"
                    self.events.add(.fail, "卸载未完成", msg)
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
        guard let m = mount else { return "硬盘已卸载：重新连接或点此挂载" }
        return "还原未完成：硬盘仍在 \(shortPath(m.path))，点此重试"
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
        banner = helperReady ? nil : "隐藏图标需要后台服务与完全磁盘访问权限"
        objectWillChange.send()
    }
}

import Foundation

struct PanelSnapshot {
    var volumeName = ""
    var mediaName = ""
    var busProtocol = "—"
    var fileSystem = "APFS"
    var totalBytes: Int64 = 0
    var usedBytes: Int64 = 0
    var availBytes: Int64 = 0
    var hasMount = false
    var nobrowse = false
    var desiredPath = ""
    var health: AnchorHealth = .unconfigured
    var protect = true
    var hide = true
    var autoMount = true
    var autoRecover = true
    var helperReady = false
    var allowanceRemaining = 0
    var banner: String?
    var restorePending = false
    var restoreMessage = ""
    var events: [AnchorEvent] = []
    var ringFraction: Double = 0
    var live = false
}

struct PanelActions {
    var setProtect: (Bool) -> Void = { _ in }
    var setHide: (Bool) -> Void = { _ in }
    var setAutoMount: (Bool) -> Void = { _ in }
    var setAutoRecover: (Bool) -> Void = { _ in }
    var chooseMountPoint: () -> Void = {}
    var openDisk: () -> Void = {}
    var allowEject: () -> Void = {}
    var revokeAllowance: () -> Void = {}
    var remount: () -> Void = {}
    var safeRemove: () -> Void = {}
    var openSetup: () -> Void = {}
    var clearEvents: () -> Void = {}
    var dismissBanner: () -> Void = {}
    var retryRestore: () -> Void = {}
    var toggleLang: () -> Void = {}
    var quit: () -> Void = {}
}

struct SetupSnapshot {
    var candidates: [Volume] = []
    var selectedUUID = ""
    var mountPoint = ""
    var helperInstalled = false
    var helperFDA = false
    var loginItem = false
    var didSetup = false
    var working = false
    var installing = false
    var installMessage: String?
    var scanning = false
}

struct SetupActions {
    var select: (String) -> Void = { _ in }
    var rescan: () -> Void = {}
    var pickFolder: () -> Void = {}
    var preset: (String) -> Void = { _ in }
    var install: () -> Void = {}
    var openFDA: () -> Void = {}
    var revealHelper: () -> Void = {}
    var setLoginItem: (Bool) -> Void = { _ in }
    var toggleLang: () -> Void = {}
    var enable: () -> Void = {}
    var close: () -> Void = {}
    var uninstall: () -> Void = {}
}

extension AppState {
    var panelSnapshot: PanelSnapshot {
        var s = PanelSnapshot()
        if let v = volume {
            s.volumeName = v.name
            s.mediaName = v.mediaName
            s.busProtocol = v.busProtocol
            s.fileSystem = v.fileSystem
            s.totalBytes = v.totalBytes
        } else {
            s.volumeName = L.t("panel.volumeNone")
            s.mediaName = L.t("panel.mediaNone")
        }
        if let m = mount {
            s.hasMount = true
            s.nobrowse = m.nobrowse
            s.totalBytes = m.totalBytes
            s.usedBytes = m.usedBytes
            s.availBytes = m.availBytes
            s.ringFraction = ringWarm && m.totalBytes > 0 ? Double(m.availBytes) / Double(m.totalBytes) : 0
        }
        s.desiredPath = config.mountPoint
        s.health = health
        s.protect = config.protect
        s.hide = config.hide
        s.autoMount = config.autoMount
        s.autoRecover = config.autoRecover
        s.helperReady = helperReady
        s.allowanceRemaining = allowanceRemaining
        s.banner = banner
        s.restorePending = restorePending
        s.restoreMessage = restoreMessage
        s.events = Array(events.items.prefix(12))
        s.live = panelVisible
        return s
    }

    var setupSnapshot: SetupSnapshot {
        SetupSnapshot(candidates: candidates,
                      selectedUUID: config.uuid,
                      mountPoint: config.mountPoint,
                      helperInstalled: helperInstalled,
                      helperFDA: helperFDA,
                      loginItem: loginItem,
                      didSetup: config.didSetup,
                      working: working,
                      installing: installingHelper,
                      installMessage: installMessage,
                      scanning: scanning)
    }
}
import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var panelHost: NSHostingController<PanelView>!
    private var setupWindow: NSWindow?
    private var setupHost: NSHostingController<SetupView>?
    private var cancellables = Set<AnyCancellable>()
    private var iconCache: [String: NSImage] = [:]
    private var paintedKey = ""

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildStatusItem()
        buildPopover()

        state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshUI() }
            .store(in: &cancellables)
        state.events.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshUI() }
            .store(in: &cancellables)

        if !state.config.didSetup {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showSetup()
            }
        }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.ensureStatusItem()
                self?.paintStatusIcon()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showSetup() }
        return true
    }

    private func refreshUI() {
        panelHost?.rootView = PanelView(s: state.panelSnapshot, a: panelActions())
        setupHost?.rootView = SetupView(s: state.setupSnapshot, a: setupActions())
        paintStatusIcon()
    }

    // MARK: actions

    private func panelActions() -> PanelActions {
        var a = PanelActions()
        a.setProtect = { [weak self] in self?.state.setProtect($0) }
        a.setHide = { [weak self] in self?.state.setHide($0) }
        a.setAutoMount = { [weak self] in self?.state.setAutoMount($0) }
        a.setAutoRecover = { [weak self] in self?.state.setAutoRecover($0) }
        a.chooseMountPoint = { [weak self] in self?.chooseMountPoint() }
        a.openDisk = { [weak self] in self?.state.openInFinder() }
        a.allowEject = { [weak self] in self?.state.allowEject() }
        a.revokeAllowance = { [weak self] in self?.state.revokeAllowance() }
        a.remount = { [weak self] in self?.state.remountNow() }
        a.safeRemove = { [weak self] in self?.confirmSafeRemove() }
        a.openSetup = { [weak self] in
            self?.popover.performClose(nil)
            self?.showSetup()
        }
        a.clearEvents = { [weak self] in self?.state.events.clear() }
        a.dismissBanner = { [weak self] in self?.state.banner = nil }
        a.retryRestore = { [weak self] in self?.state.retryRestore() }
        a.toggleLang = { [weak self] in self?.toggleLang() }
        a.quit = { NSApp.terminate(nil) }
        return a
    }

    private func setupActions() -> SetupActions {
        var a = SetupActions()
        a.select = { [weak self] in self?.state.select(uuid: $0) }
        a.rescan = { [weak self] in self?.state.loadCandidates() }
        a.pickFolder = { [weak self] in self?.chooseMountPoint() }
        a.preset = { [weak self] p in
            self?.state.setMountPoint(NSHomeDirectory() + p.dropFirst(1))
        }
        a.install = { [weak self] in
            self?.state.installHelper { _, _ in }
        }
        a.openFDA = { Installer.openFullDiskAccessSettings() }
        a.revealHelper = { Installer.revealHelper() }
        a.setLoginItem = { [weak self] in self?.state.setLoginItem($0) }
        a.toggleLang = { [weak self] in self?.toggleLang() }
        a.enable = { [weak self] in
            self?.state.enableAnchoring()
            self?.setupWindow?.close()
        }
        a.close = { [weak self] in self?.setupWindow?.close() }
        a.uninstall = { [weak self] in self?.confirmUninstall() }
        return a
    }

    private func toggleLang() {
        state.setLang(L.lang == .zh ? .en : .zh)
    }

    private func chooseMountPoint() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = L.t("alert.pick.prompt")
        p.message = L.t("alert.pick.message")
        p.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        if p.runModal() == .OK, let u = p.url { state.setMountPoint(u.path) }
    }

    private func confirmSafeRemove() {
        let a = NSAlert()
        a.messageText = L.t("alert.safeRemove.title", [state.volume?.name ?? ""])
        a.informativeText = L.t("alert.safeRemove.info")
        a.addButton(withTitle: L.t("alert.safeRemove.ok"))
        a.addButton(withTitle: L.t("alert.cancel"))
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn { state.safeRemove() }
    }

    private func confirmUninstall() {
        let a = NSAlert()
        a.messageText = L.t("alert.uninstall.title")
        a.informativeText = L.t("alert.uninstall.info")
        a.addButton(withTitle: L.t("alert.uninstall.ok"))
        a.addButton(withTitle: L.t("alert.cancel"))
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn {
            state.uninstallEverything { [weak self] _, _ in self?.setupWindow?.close() }
        }
    }

    // MARK: status item

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        paintedKey = ""
        paintStatusIcon()
    }

    /// The system occasionally drops an item (login-item relaunch, menu bar
    /// reconfiguration). Recreate it rather than leaving the app unreachable.
    private func ensureStatusItem() {
        if statusItem == nil || statusItem.button == nil {
            buildStatusItem()
            state.events.add(.warn, "ev.statusIcon.rebuilt", "ev.statusIcon.rebuilt.detail")
            return
        }
        if !statusItem.isVisible {
            statusItem.isVisible = true
            state.events.add(.warn, "ev.statusIcon.rebuilt", "ev.statusIcon.rebuilt.detail")
        }
        if statusItem.button?.image == nil {
            paintedKey = ""
            paintStatusIcon()
        }
    }

    /// `contentTintColor` renders the symbol black on a dark menu bar, so the
    /// colour is baked into the bitmap instead of being applied at draw time.
    /// Only fixed palette colours are used: a baked appearance-dependent colour
    /// would go stale when the menu bar switches between light and dark.
    private func paintStatusIcon() {
        guard let button = statusItem?.button else { return }
        let (key, color): (String, NSColor) = {
            switch state.health {
            case .anchored: return ("anchored", NSColor(AnchorPalette.accent))
            case .visible, .misplaced: return ("warn", NSColor(AnchorPalette.warning))
            case .busy: return ("busy", NSColor(AnchorPalette.info))
            case .offline: return ("offline", NSColor(AnchorPalette.faint))
            case .unconfigured: return ("fresh", NSColor(AnchorPalette.accent2))
            }
        }()
        button.toolTip = L.t("status.tooltip", [state.health.label])
        if key == paintedKey, button.image != nil { return }
        let image = iconCache[key] ?? {
            guard let base = NSImage(systemSymbolName: "internaldrive",
                                     accessibilityDescription: "Anchor") else { return nil }
            let cfg = NSImage.SymbolConfiguration(paletteColors: [color])
            guard let tinted = base.withSymbolConfiguration(cfg) else { return nil }
            tinted.isTemplate = false
            iconCache[key] = tinted
            return tinted
        }()
        button.contentTintColor = nil
        button.image = image
        paintedKey = key
    }

    private func buildPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        panelHost = NSHostingController(rootView: PanelView(s: state.panelSnapshot, a: panelActions()))
        panelHost.sizingOptions = [.preferredContentSize]
        popover.contentViewController = panelHost
        popover.contentSize = NSSize(width: 380, height: 730)
        NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification,
                                               object: popover, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.state.panelVisible = false
                self?.refreshUI()
            }
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showMenu(sender)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            state.panelVisible = true
            state.refresh()
            state.refreshHelper()
            state.warmRing()
            refreshUI()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: L.t("menu.openDisk"), action: #selector(openDisk), keyEquivalent: "")
        menu.addItem(withTitle: L.t("menu.allowEject"), action: #selector(allowEject), keyEquivalent: "")
        menu.addItem(withTitle: L.t("menu.remount"), action: #selector(remount), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L.t("menu.setup"), action: #selector(openSetup), keyEquivalent: "")
        menu.addItem(withTitle: L.t("menu.lang"), action: #selector(switchLang), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L.t("menu.quit"), action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func openDisk() { state.openInFinder() }
    @objc private func allowEject() { state.allowEject() }
    @objc private func remount() { state.remountNow() }
    @objc private func openSetup() { showSetup() }
    @objc private func switchLang() { toggleLang() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: setup window

    func showSetup() {
        state.loadCandidates()
        state.refreshHelper()
        if let w = setupWindow {
            w.title = L.t("setup.windowTitle")
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let host = NSHostingController(rootView: SetupView(s: state.setupSnapshot, a: setupActions()))
        setupHost = host
        let w = NSWindow(contentViewController: host)
        w.title = L.t("setup.windowTitle")
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(AnchorPalette.bg)
        w.setContentSize(NSSize(width: 540, height: 800))
        w.center()
        w.isReleasedWhenClosed = false
        w.delegate = self
        setupWindow = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ note: Notification) {
        if let w = note.object as? NSWindow, w == setupWindow {
            setupWindow = nil
            setupHost = nil
        }
    }
}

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
            Task { @MainActor in self?.paintStatusIcon() }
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
        a.enable = { [weak self] in
            self?.state.enableAnchoring()
            self?.setupWindow?.close()
        }
        a.close = { [weak self] in self?.setupWindow?.close() }
        a.uninstall = { [weak self] in self?.confirmUninstall() }
        return a
    }

    private func chooseMountPoint() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = "选择"
        p.message = "选择常驻挂载位置（建议为空文件夹）"
        p.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        if p.runModal() == .OK, let u = p.url { state.setMountPoint(u.path) }
    }

    private func confirmSafeRemove() {
        let a = NSAlert()
        a.messageText = "安全移除 \(state.volume?.name ?? "硬盘")？"
        a.informativeText = "将解除保护并推出硬盘。重新连接后 Anchor 会自动恢复挂载。"
        a.addButton(withTitle: "安全移除")
        a.addButton(withTitle: "取消")
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn { state.safeRemove() }
    }

    private func confirmUninstall() {
        let a = NSAlert()
        a.messageText = "完全卸载 Anchor？"
        a.informativeText = "将移除常驻挂载规则、后台服务与登录启动，并把硬盘恢复为系统默认挂载方式。硬盘上的数据不会被删除。"
        a.addButton(withTitle: "卸载并还原")
        a.addButton(withTitle: "取消")
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn {
            state.uninstallEverything { [weak self] _, _ in self?.setupWindow?.close() }
        }
    }

    // MARK: status item

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: "Anchor")
        button.image?.isTemplate = true
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        paintStatusIcon()
    }

    private func paintStatusIcon() {
        guard let button = statusItem.button else { return }
        let color: NSColor
        switch state.health {
        case .anchored: color = NSColor(AnchorPalette.accent)
        case .visible, .misplaced: color = NSColor(AnchorPalette.warning)
        case .busy: color = NSColor(AnchorPalette.info)
        case .offline: color = NSColor.secondaryLabelColor
        case .unconfigured: color = NSColor(AnchorPalette.accent2)
        }
        button.contentTintColor = color
        button.toolTip = "Anchor · \(state.health.label)"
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
        menu.addItem(withTitle: "打开数据盘", action: #selector(openDisk), keyEquivalent: "")
        menu.addItem(withTitle: "允许本次弹出（120 秒）", action: #selector(allowEject), keyEquivalent: "")
        menu.addItem(withTitle: "立即重新挂载", action: #selector(remount), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "设置与安装…", action: #selector(openSetup), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Anchor", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func openDisk() { state.openInFinder() }
    @objc private func allowEject() { state.allowEject() }
    @objc private func remount() { state.remountNow() }
    @objc private func openSetup() { showSetup() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: setup window

    func showSetup() {
        state.loadCandidates()
        state.refreshHelper()
        if let w = setupWindow {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let host = NSHostingController(rootView: SetupView(s: state.setupSnapshot, a: setupActions()))
        setupHost = host
        let w = NSWindow(contentViewController: host)
        w.title = "Anchor · 设置与安装"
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
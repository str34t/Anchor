import AppKit
import SwiftUI

/// Offscreen renderer: inspects the real SwiftUI output without screen recording.
@MainActor
enum Preview {
    static func runIfRequested(_ delegate: AppDelegate) {
        guard let i = CommandLine.arguments.firstIndex(of: "--render-preview"),
              CommandLine.arguments.count > i + 1 else { return }
        let dir = CommandLine.arguments[i + 1]
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            let s = delegate.state
            s.enterPreviewMode()
            if s.config.uuid.isEmpty, let first = Volume.externalCandidates().first {
                s.select(uuid: first.uuid)
            }
            s.candidates = Volume.externalCandidates()
            s.refresh()
            s.events.previewSeed([
                AnchorEvent(kind: .mount, title: "已按内置盘方式挂载", detail: "~/Data · 桌面与访达已隐藏"),
                AnchorEvent(kind: .blocked, title: "拦截了一次推出请求", detail: "常驻保护生效中"),
                AnchorEvent(kind: .recover, title: "整理挂载状态", detail: "/Volumes/ExtSSD → ~/Data"),
                AnchorEvent(kind: .shield, title: "内置化已启用", detail: "ExtSSD"),
                AnchorEvent(kind: .info, title: "系统已唤醒", detail: "检查挂载状态")
            ])

            s.previewConfigure(didSetup: true, hide: true, helperReady: true, forceNobrowse: true)
            var snap = s.panelSnapshot
            snap.ringFraction = snap.hasMount && snap.totalBytes > 0
                ? Double(snap.availBytes) / Double(snap.totalBytes) : 0
            render(PanelView(s: snap, a: PanelActions()),
                   CGSize(width: 380, height: 730), dir + "/panel-anchored.png")
            render(SetupView(s: s.setupSnapshot, a: SetupActions()),
                   CGSize(width: 540, height: 800), dir + "/setup.png")

            s.previewConfigure(didSetup: true, hide: true, helperReady: false, forceNobrowse: false)
            var snap2 = s.panelSnapshot
            snap2.ringFraction = snap.ringFraction
            render(PanelView(s: snap2, a: PanelActions()),
                   CGSize(width: 380, height: 730), dir + "/panel-needs-auth.png")

            s.previewConfigure(didSetup: false, hide: true, helperReady: false, forceNobrowse: false)
            var snap3 = s.panelSnapshot
            snap3.ringFraction = snap.ringFraction
            render(PanelView(s: snap3, a: PanelActions()),
                   CGSize(width: 380, height: 730), dir + "/panel-fresh.png")
            exit(0)
        }
    }

    static func render<V: View>(_ view: V, _ size: CGSize, _ path: String) {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = NSRect(origin: .zero, size: size)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentView = host
        w.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
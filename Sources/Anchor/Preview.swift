import AppKit
import SwiftUI

/// Offscreen renderer: inspects the real SwiftUI output without screen recording.
@MainActor
enum Preview {
    /// Must be raised before `AppState` is constructed: until it is, the app
    /// registers Disk Arbitration vetoes and can reconcile the live mount.
    private(set) static var active = false

    static var isRequested: Bool {
        CommandLine.arguments.contains("--render-preview")
    }

    static func begin() { active = true }

    static func runIfRequested(_ delegate: AppDelegate) {
        guard let i = CommandLine.arguments.firstIndex(of: "--render-preview"),
              CommandLine.arguments.count > i + 1 else { return }
        let dir = CommandLine.arguments[i + 1]
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            let s = delegate.state
            let disks = Volume.externalCandidates()
            if s.config.uuid.isEmpty, let first = disks.first { s.select(uuid: first.uuid) }
            s.candidates = disks
            s.events.previewSeed([
                AnchorEvent(.mount, "ev.anchored", "ev.anchored.detail", ["~/Storage"]),
                AnchorEvent(.blocked, "ev.guard.blocked", "ev.guard.blocked.detail", ["verb.eject"]),
                AnchorEvent(.recover, "ev.tidy", "ev.tidy.detail", ["/Volumes/ExtSSD", "~/Storage"]),
                AnchorEvent(.shield, "ev.enabled", detail: "ExtSSD"),
                AnchorEvent(.info, "ev.wake", "ev.wake.detail")
            ])
            s.probe { renderAll(s, dir) }
        }
    }

    private static func renderAll(_ s: AppState, _ dir: String) {
        for lang in AnchorLang.allCases {
            L.preview(lang)
            s.previewConfigure(didSetup: true, hide: true, helperReady: true, forceNobrowse: true)
            var snap = s.panelSnapshot
            snap.ringFraction = snap.hasMount && snap.totalBytes > 0
                ? Double(snap.availBytes) / Double(snap.totalBytes) : 0
            render(PanelView(s: snap, a: PanelActions()),
                   CGSize(width: 380, height: 730), "\(dir)/panel-\(lang.rawValue).png")
            render(SetupView(s: s.setupSnapshot, a: SetupActions()),
                   CGSize(width: 540, height: 800), "\(dir)/setup-\(lang.rawValue).png")

            s.previewConfigure(didSetup: true, hide: true, helperReady: false, forceNobrowse: false)
            var snap2 = s.panelSnapshot
            snap2.ringFraction = snap.ringFraction
            render(PanelView(s: snap2, a: PanelActions()),
                   CGSize(width: 380, height: 730), "\(dir)/panel-needs-auth-\(lang.rawValue).png")
        }
        exit(0)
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

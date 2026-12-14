import AppKit

@main
struct AnchorEntry {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        Preview.runIfRequested(delegate)
        app.run()
    }
}

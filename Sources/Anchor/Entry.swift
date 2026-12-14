import AppKit

/// `NSApplication.delegate` is weak; without this the delegate dies before
/// `app.run()` installs it into the event loop.
private var retainedDelegate: AppDelegate?

@main
struct AnchorEntry {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        // Two instances would both veto ejects and both reconcile the mount.
        if !Preview.isRequested, let other = otherInstance() {
            other.activate(options: [])
            exit(0)
        }
        if Preview.isRequested { Preview.begin() }
        let delegate = AppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        Preview.runIfRequested(delegate)
        app.run()
    }

    private static func otherInstance() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let mine = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != mine && !$0.isTerminated }
    }
}

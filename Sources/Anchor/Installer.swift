import Foundation
import AppKit
import ServiceManagement

enum LoginItemState {
    case enabled, notRegistered, needsApproval, unknown

    var key: String {
        switch self {
        case .enabled: return "login.state.enabled"
        case .notRegistered: return "login.state.disabled"
        case .needsApproval: return "login.state.approval"
        case .unknown: return "login.state.unknown"
        }
    }
}

enum Installer {
    static let helperInstallPath = "/Library/PrivilegedHelperTools/anchord"
    static let plistPath = "/Library/LaunchDaemons/com.anchor.helper.plist"
    static let label = "com.anchor.helper"

    static var bundledHelperURL: URL? {
        Bundle.main.url(forAuxiliaryExecutable: "anchord")
    }

    private static func escapeAppleScript(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
         .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Runs a shell script as root through the native authorization dialog.
    /// Note: the elevated child is attributed to authtrampoline, so it can install
    /// files but cannot itself touch /etc/fstab — that is the helper's job.
    static func runPrivileged(_ script: String, done: @escaping (Bool, String) -> Void) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("anchor-\(UUID().uuidString).sh")
        do { try script.write(to: tmp, atomically: true, encoding: .utf8) } catch {
            done(false, error.localizedDescription); return
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmp.path)
        let cmd = escapeAppleScript("/bin/sh '\(tmp.path)'")
        let source = "do shell script \"\(cmd)\" with administrator privileges"
        DispatchQueue.global().async {
            var err: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
            try? FileManager.default.removeItem(at: tmp)
            DispatchQueue.main.async {
                if let err {
                    let msg = (err[NSAppleScript.errorMessage] as? String) ?? L.t("installer.authFailed")
                    let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
                    done(false, code == -128 ? L.t("installer.cancelled") : msg)
                } else {
                    done(true, result?.stringValue ?? "")
                }
            }
        }
    }

    static func installHelper(done: @escaping (Bool, String) -> Void) {
        guard let src = bundledHelperURL?.path else { done(false, L.t("installer.noHelper")); return }
        let script = """
        set -e
        mkdir -p /Library/PrivilegedHelperTools
        mkdir -p '/Library/Application Support/Anchor'
        cp '\(src)' '\(helperInstallPath)'
        chown root:wheel '\(helperInstallPath)'
        chmod 755 '\(helperInstallPath)'
        cat > '\(plistPath)' <<'PLIST'
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>Label</key><string>\(label)</string>
            <key>ProgramArguments</key><array><string>\(helperInstallPath)</string></array>
            <key>MachServices</key><dict><key>\(anchorHelperServiceName)</key><true/></dict>
            <key>RunAtLoad</key><false/>
            <key>ProcessType</key><string>Adaptive</string>
            <key>StandardOutPath</key><string>/Library/Application Support/Anchor/helper.out</string>
            <key>StandardErrorPath</key><string>/Library/Application Support/Anchor/helper.err</string>
        </dict></plist>
        PLIST
        chown root:wheel '\(plistPath)'
        chmod 644 '\(plistPath)'
        echo \(getuid()) > '/Library/Application Support/Anchor/owner.uid'
        launchctl bootout system/\(label) 2>/dev/null || true
        launchctl bootstrap system '\(plistPath)'
        launchctl enable system/\(label)
        echo INSTALL_OK
        """
        runPrivileged(script) { okFlag, msg in
            done(okFlag && msg.contains("INSTALL_OK"), okFlag ? L.t("installer.helperOk") : msg)
        }
    }

    static func uninstallHelper(done: @escaping (Bool, String) -> Void) {
        let script = """
        launchctl bootout system/\(label) 2>/dev/null || true
        rm -f '\(plistPath)'
        rm -f '\(helperInstallPath)'
        rm -f /etc/fstab.anchor.bak
        rm -rf '/Library/Application Support/Anchor'
        echo UNINSTALL_OK
        """
        runPrivileged(script) { okFlag, msg in
            done(okFlag && msg.contains("UNINSTALL_OK"), okFlag ? L.t("installer.helperRemoved") : msg)
        }
    }

    // MARK: - login item

    static var loginItemState: LoginItemState {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled: return .enabled
            case .requiresApproval: return .needsApproval
            case .notRegistered: return .notRegistered
            default: return .unknown
            }
        }
        return FileManager.default.fileExists(atPath: agentPlistPath) ? .enabled : .notRegistered
    }

    static var loginItemEnabled: Bool { loginItemState == .enabled }

    static var agentPlistPath: String {
        NSHomeDirectory() + "/Library/LaunchAgents/com.anchor.app.plist"
    }

    static func setLoginItem(_ on: Bool) -> String? {
        if #available(macOS 13.0, *) {
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                return on ? registerAgent() : unregisterAgent()
            }
            // Registration can succeed and still sit in "requires approval".
            if on, SMAppService.mainApp.status == .requiresApproval { return L.t("login.approvalNeeded") }
            return nil
        }
        return on ? registerAgent() : unregisterAgent()
    }

    private static func registerAgent() -> String? {
        let exe = Bundle.main.executablePath ?? ""
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>Label</key><string>com.anchor.app</string>
            <key>ProgramArguments</key><array><string>\(exe)</string></array>
            <key>RunAtLoad</key><true/>
            <key>ProcessType</key><string>Interactive</string>
        </dict></plist>
        """
        do {
            try FileManager.default.createDirectory(atPath: NSHomeDirectory() + "/Library/LaunchAgents",
                                                    withIntermediateDirectories: true)
            try plist.write(toFile: agentPlistPath, atomically: true, encoding: .utf8)
            shell("/bin/launchctl", ["bootstrap", "gui/\(getuid())", agentPlistPath])
            return nil
        } catch { return error.localizedDescription }
    }

    private static func unregisterAgent() -> String? {
        shell("/bin/launchctl", ["bootout", "gui/\(getuid())/com.anchor.app"])
        try? FileManager.default.removeItem(atPath: agentPlistPath)
        return nil
    }

    // MARK: - system settings helpers

    static func openFullDiskAccessSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(u)
        }
    }

    static func revealHelper() {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: helperInstallPath)])
    }
}
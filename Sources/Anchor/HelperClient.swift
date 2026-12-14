import Foundation

final class HelperClient {
    static let shared = HelperClient()

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.anchor.helper.plist")
    }

    func request(timeout: TimeInterval = 25,
                 _ body: @escaping (AnchorHelperProtocol, @escaping (String) -> Void) -> Void,
                 done: @escaping ([String: Any]) -> Void) {
        let conn = NSXPCConnection(machServiceName: anchorHelperServiceName, options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: AnchorHelperProtocol.self)
        let lock = NSLock()
        var finished = false
        func finish(_ r: [String: Any]) {
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            lock.unlock()
            conn.invalidationHandler = nil
            conn.interruptionHandler = nil
            conn.invalidate()
            DispatchQueue.main.async { done(r) }
        }
        conn.invalidationHandler = { finish(["ok": false, "error": L.t("helper.notRunning")]) }
        conn.interruptionHandler = { finish(["ok": false, "error": L.t("helper.interrupted")]) }
        conn.resume()
        let proxy = conn.remoteObjectProxyWithErrorHandler { err in
            finish(["ok": false, "error": err.localizedDescription])
        } as! AnchorHelperProtocol
        body(proxy) { finish(anchorParse($0)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            finish(["ok": false, "error": L.t("helper.timedOut")])
        }
    }

    func capabilities(_ done: @escaping ([String: Any]) -> Void) {
        request({ $0.capabilities($1) }, done: done)
    }

    func applyFstab(uuid: String, mountPoint: String, hide: Bool, enabled: Bool,
                    _ done: @escaping ([String: Any]) -> Void) {
        let req = anchorJSON(["uuid": uuid, "mountPoint": mountPoint, "hide": hide, "enabled": enabled])
        request({ $0.applyFstab(req, reply: $1) }, done: done)
    }

    func mount(device: String, path: String, nobrowse: Bool, _ done: @escaping ([String: Any]) -> Void) {
        let req = anchorJSON(["device": device, "path": path, "nobrowse": nobrowse])
        request(timeout: 40, { $0.privilegedMount(req, reply: $1) }, done: done)
    }

    func unmount(path: String, _ done: @escaping ([String: Any]) -> Void) {
        request({ $0.privilegedUnmount(path, reply: $1) }, done: done)
    }
}
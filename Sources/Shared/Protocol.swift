import Foundation

@objc public protocol AnchorHelperProtocol {
    func ping(_ reply: @escaping (String) -> Void)
    func capabilities(_ reply: @escaping (String) -> Void)
    func readFstab(_ reply: @escaping (String) -> Void)
    func applyFstab(_ request: String, reply: @escaping (String) -> Void)
    func privilegedMount(_ request: String, reply: @escaping (String) -> Void)
    func privilegedUnmount(_ path: String, reply: @escaping (String) -> Void)
}

public let anchorHelperServiceName = "com.anchor.helper"
public let anchorSupportDir = "/Library/Application Support/Anchor"
public let anchorFstabMarker = "# Anchor"

/// fstab is whitespace-delimited, so spaces and tabs in a mount point must be escaped.
public func anchorFstabRule(uuid: String, mountPoint: String, hide: Bool) -> String {
    let escaped = mountPoint.replacingOccurrences(of: " ", with: "\\040")
        .replacingOccurrences(of: "\t", with: "\\011")
    return "UUID=\(uuid) \(escaped) apfs \(hide ? "rw,nobrowse" : "rw")"
}

public func anchorJSON(_ obj: [String: Any]) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: obj),
          let s = String(data: d, encoding: .utf8) else { return "{\"ok\":false}" }
    return s
}

public func anchorParse(_ s: String) -> [String: Any] {
    guard let d = s.data(using: .utf8),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
    return o
}
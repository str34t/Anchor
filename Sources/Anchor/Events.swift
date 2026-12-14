import Foundation
import SwiftUI

enum EventKind: String, Codable {
    case mount, unmount, shield, recover, blocked, warn, fail, info

    var symbol: String {
        switch self {
        case .mount: return "arrow.down.circle.fill"
        case .unmount: return "arrow.up.circle.fill"
        case .shield: return "lock.shield.fill"
        case .recover: return "arrow.triangle.2.circlepath.circle.fill"
        case .blocked: return "hand.raised.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .fail: return "xmark.octagon.fill"
        case .info: return "sparkle"
        }
    }
    var tint: Color {
        switch self {
        case .mount, .recover: return AnchorPalette.success
        case .shield: return AnchorPalette.accent
        case .blocked: return AnchorPalette.warning
        case .warn: return AnchorPalette.warning
        case .fail: return AnchorPalette.danger
        case .unmount: return AnchorPalette.info
        case .info: return AnchorPalette.accent2
        }
    }
}

struct AnchorEvent: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var kind: EventKind
    var title: String
    var detail: String = ""
}

final class EventStore: ObservableObject {
    @Published private(set) var items: [AnchorEvent] = []
    var persistEnabled = true
    private let url: URL
    private let cap = 120

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Anchor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("events.json")
        if let d = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([AnchorEvent].self, from: d) {
            items = saved
        }
    }

    func add(_ kind: EventKind, _ title: String, _ detail: String = "") {
        let e = AnchorEvent(kind: kind, title: title, detail: detail)
        DispatchQueue.main.async {
            self.items.insert(e, at: 0)
            if self.items.count > self.cap { self.items.removeLast(self.items.count - self.cap) }
            guard self.persistEnabled else { return }
            if let d = try? JSONEncoder().encode(self.items) { try? d.write(to: self.url) }
        }
    }

    func clear() {
        items = []
        try? FileManager.default.removeItem(at: url)
    }

    func previewSeed(_ seeds: [AnchorEvent]) {
        var out: [AnchorEvent] = []
        for (i, item) in seeds.enumerated() {
            var e = item
            e.date = Date().addingTimeInterval(TimeInterval(-i * 137))
            out.append(e)
        }
        items = out
    }
}

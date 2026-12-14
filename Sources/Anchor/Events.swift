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

/// Events store localization keys, not sentences, so switching language also
/// re-renders history. `title`/`detail` keep raw text for command output and
/// for events written before keys existed.
struct AnchorEvent: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var kind: EventKind
    var titleKey: String?
    var detailKey: String?
    var args: [String]?
    var title: String = ""
    var detail: String = ""

    init(_ kind: EventKind, _ titleKey: String, _ detailKey: String? = nil,
         _ args: [String] = [], detail: String = "") {
        self.kind = kind
        self.titleKey = titleKey
        self.detailKey = detailKey
        self.args = args.isEmpty ? nil : args
        self.detail = detail
    }

    var displayTitle: String { titleKey.map { L.t($0, args ?? []) } ?? title }
    var displayDetail: String { detailKey.map { L.t($0, args ?? []) } ?? detail }

    enum CodingKeys: String, CodingKey {
        case id, date, kind, title, detail, titleKey, detailKey, args
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        date = (try? c.decode(Date.self, forKey: .date)) ?? Date()
        kind = (try? c.decode(EventKind.self, forKey: .kind)) ?? .info
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        detail = (try? c.decode(String.self, forKey: .detail)) ?? ""
        titleKey = try? c.decode(String.self, forKey: .titleKey)
        detailKey = try? c.decode(String.self, forKey: .detailKey)
        args = try? c.decode([String].self, forKey: .args)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(date, forKey: .date)
        try c.encode(kind, forKey: .kind)
        try c.encode(title, forKey: .title)
        try c.encode(detail, forKey: .detail)
        try c.encodeIfPresent(titleKey, forKey: .titleKey)
        try c.encodeIfPresent(detailKey, forKey: .detailKey)
        try c.encodeIfPresent(args, forKey: .args)
    }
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

    func add(_ kind: EventKind, _ titleKey: String, _ detailKey: String? = nil,
             _ args: [String] = [], detail: String = "") {
        let e = AnchorEvent(kind, titleKey, detailKey, args, detail: detail)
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

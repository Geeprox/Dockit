import Foundation

/// The per-page token changes when a document is replaced, even if its title,
/// window and tab number are unchanged. A 0.9 hand-picked tab has no token.
public struct Tab: Codable, Equatable {
    public let id: Int
    public let title: String
    public let active: Bool?
    public let token: UUID?

    public init(id: Int, title: String, active: Bool? = nil, token: UUID? = nil) {
        self.id = id
        self.title = String(title.unicodeScalars.prefix(100))
        self.active = active
        self.token = token
    }

    public func matches(_ other: Tab) -> Bool {
        id == other.id && title == other.title && token == other.token
    }
}

public struct BrowserUpdate: Codable {
    public let tabs: [Tab]
    public let automatic: Bool
    public let total: Int

    public var valid: Bool {
        tabs.count <= (automatic ? Snapshot.limit : 36) &&
        total >= tabs.count && total < 1_000_000 &&
        Set(tabs.map(\.id)).count == tabs.count &&
        tabs.allSatisfy { $0.id >= 0 && !$0.title.isEmpty && $0.title.unicodeScalars.count <= 100 && $0.token != nil }
    }
}

public struct Snapshot: Codable {
    public static let limit = 256
    public static let maxBytes = 384 * 1024
    public var tabs: [Tab]
    public var time: Date
    public var connection: UUID
    public var request: UUID?
    public var automatic: Bool?
    public var total: Int?

    public init(_ items: [Tab], time: Date = Date(), connection: UUID = UUID(), request: UUID? = nil,
                automatic: Bool? = nil, total: Int? = nil) {
        self.connection = connection
        self.request = request
        self.tabs = items.prefix(automatic == true ? Self.limit : 36).filter { $0.id >= 0 }.map {
            Tab(id: $0.id, title: $0.title, active: $0.active, token: $0.token)
        }
        self.time = time
        self.automatic = automatic
        self.total = total
    }

    public static func read() -> Snapshot? {
        guard let url = try? DockitPaths.folder("Browser").appendingPathComponent("state.json"),
              let meta = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]),
              meta.isRegularFile == true, meta.isSymbolicLink == false, (meta.fileSize ?? maxBytes) < maxBytes,
              let data = try? Data(contentsOf: url), data.count < maxBytes,
              let result = try? JSONDecoder().decode(Snapshot.self, from: data), result.request == nil,
              result.tabs.count <= (result.automatic == true ? limit : 36) else { return nil }
        // New hosts renew a lease using mtime, without rewriting private titles.
        if let mode = result.automatic {
            guard let total = result.total, let updated = meta.contentModificationDate,
                  abs(updated.timeIntervalSinceNow) < 12,
                  BrowserUpdate(tabs: result.tabs, automatic: mode, total: total).valid else { return nil }
        } else {
            guard abs(result.time.timeIntervalSinceNow) < 12, result.tabs.allSatisfy({ $0.token == nil }) else { return nil }
        }
        return result
    }
}

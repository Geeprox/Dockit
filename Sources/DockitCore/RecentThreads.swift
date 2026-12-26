import Foundation

/// An in-memory allowlist for local Codex links. A history row has no task state.
/// Names are transient response data and never enter this allowlist.
public struct RecentThreads: Sendable {
    public static let limit = 24
    static let lifetime: TimeInterval = 600
    private var listed = Set<String>()
    private var listedAt = Date.distantPast
    private var observed: [String: Date] = [:]
    private var pinned: String?

    public init() {}

    public struct Row: Equatable, Sendable {
        public let id: String
        public let time: Int
        public let title: String

        public var payload: [String: Any] { ["id": id, "time": time, "title": title] }
    }

    public mutating func observeList(_ rows: [Row], now: Date = Date()) {
        listed = Set(rows.prefix(Self.limit).map(\.id))
        listedAt = now
    }

    /// Only the native Activity sample may be passed in, never WebView data.
    public mutating func observeTasks(_ tasks: [[String: Any]], now: Date = Date()) {
        observed = observed.filter { Self.fresh($0.value, now: now) }
        for task in tasks.prefix(16) {
            guard let id = task["id"] as? String, Self.validID(id) else { continue }
            observed[id] = now
        }
        if observed.count > 64 {
            observed = Dictionary(uniqueKeysWithValues: observed.sorted { $0.value > $1.value }
                .prefix(64).map { ($0.key, $0.value) })
        }
    }

    public func allows(_ id: String, now: Date = Date()) -> Bool {
        guard Self.validID(id) else { return false }
        return id == pinned || (listed.contains(id) && Self.fresh(listedAt, now: now)) ||
            observed[id].map { Self.fresh($0, now: now) } == true
    }

    @discardableResult
    public mutating func pin(_ id: String?, now: Date = Date()) -> Bool {
        if let id, !allows(id, now: now) { return false }
        pinned = id
        return true
    }

    public mutating func revoke(_ id: String) {
        listed.remove(id)
        observed.removeValue(forKey: id)
        if pinned == id { pinned = nil }
    }

    private static func fresh(_ date: Date, now: Date) -> Bool {
        (0..<lifetime).contains(now.timeIntervalSince(date))
    }

    private static func validID(_ id: String) -> Bool {
        id.utf8.count == 36 && UUID(uuidString: id)?.uuidString.lowercased() == id &&
            id != "00000000-0000-0000-0000-000000000000"
    }

    // https://github.com/openai/codex/tree/main/codex-rs/app-server-protocol/schema/typescript/v2
    // thread/read also accepts archived IDs. Check the visible, non-archived index
    // separately before using thread/read to confirm the requested identity.
    public enum Query: Sendable {
        case list(showNames: Bool)
        case visible(String)
        case read(String)

        public func request(id: Int) -> [String: Any]? {
            guard id > 2 else { return nil } // 1 and 2 are reserved for initialize and quota.
            var params: [String: Any] = [
                "limit": RecentThreads.limit, "sortKey": "updated_at", "sortDirection": "desc",
                "currentAccountOnly": true, "archived": false, "useStateDbOnly": true,
                "sourceKinds": ["cli", "vscode", "appServer"]
            ]
            switch self {
            case .list: break
            case .visible(let target):
                guard RecentThreads.validID(target) else { return nil }
                // Older clients can ignore the ID filter. Match the actual reply ID too.
                params["includedThreadIds"] = [target]
            case .read(let target):
                guard RecentThreads.validID(target) else { return nil }
                return ["method": "thread/read", "id": id,
                        "params": ["threadId": target, "includeTurns": false] as [String: Any]]
            }
            return ["method": "thread/list", "id": id, "params": params]
        }

        public func reply(_ bytes: Data, id: Int, now: Date = Date()) -> Reply? {
            guard id > 2, bytes.count <= 2_000_000 else { return nil }
            let decoder = JSONDecoder()
            if case .list(let showNames) = self, showNames { decoder.userInfo[.showThreadNames] = true }
            guard let response = try? decoder.decode(Response.self, from: bytes),
                  response.id == id, !response.invalid else { return nil }
            switch self {
            case .list, .visible:
                guard let candidates = response.result.data, candidates.count <= RecentThreads.limit else { return nil }
                let names = Dictionary(grouping: candidates.compactMap(\.name), by: { $0 })
                var seen = Set<String>()
                let rows = candidates.compactMap { entry -> Row? in
                    guard let thread = entry.id, let time = entry.updatedAt,
                          time >= 1_577_836_800, Double(time) <= now.timeIntervalSince1970 + 5,
                          seen.insert(thread).inserted else { return nil }
                    let label = entry.name ?? "会话"
                    let ambiguous = entry.name == nil || (names[label]?.count ?? 0) > 1
                    return Row(id: thread, time: time, title: ambiguous ? label + " · " + thread.suffix(6) : label)
                }.sorted { $0.time == $1.time ? $0.id > $1.id : $0.time > $1.time }
                if case .visible(let target) = self { return .confirmed(rows.contains { $0.id == target }) }
                return .rows(rows)
            case .read(let target):
                guard let thread = response.result.thread else { return nil }
                return .confirmed(thread.id == target)
            }
        }
    }

    public enum Reply: Equatable, Sendable {
        case rows([Row])
        case confirmed(Bool)
    }

    private struct Response: Decodable {
        struct Result: Decodable {
            let data: [Metadata]?
            let thread: Metadata?
            enum CodingKeys: String, CodingKey { case data, thread }

            init(from decoder: Decoder) throws {
                let keys = try decoder.container(keyedBy: CodingKeys.self)
                if keys.contains(.data), !keys.contains(.thread) {
                    var array = try keys.nestedUnkeyedContainer(forKey: .data)
                    var rows: [Metadata] = []
                    while !array.isAtEnd {
                        guard rows.count < RecentThreads.limit else {
                            throw DecodingError.dataCorruptedError(in: array, debugDescription: "Oversized thread list")
                        }
                        rows.append(try array.decode(Metadata.self))
                    }
                    data = rows
                    thread = nil
                } else if keys.contains(.thread), !keys.contains(.data) {
                    data = nil
                    thread = try keys.decode(Metadata.self, forKey: .thread)
                } else {
                    throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid thread reply"))
                }
            }
        }
        let id: Int
        let invalid: Bool
        let result: Result
        enum CodingKeys: String, CodingKey { case id, error, method, result }

        init(from decoder: Decoder) throws {
            let keys = try decoder.container(keyedBy: CodingKeys.self)
            id = try keys.decode(Int.self, forKey: .id)
            invalid = keys.contains(.method) || keys.contains(.error)
            result = try keys.decode(Result.self, forKey: .result)
        }
    }

    // A thread can carry a preview, paths and other sensitive fields. Never decode
    // these, even when the user requests names. Reject nonempty history without
    // inspecting its items, and skip malformed rows independently.
    private struct Metadata: Decodable {
        var id: String?
        var updatedAt: Int?
        var name: String?
        enum CodingKeys: String, CodingKey {
            case id, updatedAt, name, ephemeral, archived, parentThreadId, source, turns
        }

        init(from decoder: Decoder) throws {
            guard let keys = try? decoder.container(keyedBy: CodingKeys.self),
                  let value = try? keys.decode(String.self, forKey: .id),
                  RecentThreads.validID(value) else { return }
            for key in [CodingKeys.ephemeral, .archived] where keys.contains(key) {
                guard (try? keys.decode(Bool.self, forKey: key)) == false else { return }
            }
            if keys.contains(.parentThreadId), (try? keys.decodeNil(forKey: .parentThreadId)) != true { return }
            if keys.contains(.source) {
                guard let source = try? keys.decode(String.self, forKey: .source),
                      ["cli", "vscode", "appServer"].contains(source) else { return }
            }
            if keys.contains(.turns), (try? keys.nestedUnkeyedContainer(forKey: .turns).isAtEnd) != true { return }
            id = value
            updatedAt = try? keys.decode(Int.self, forKey: .updatedAt)
            guard decoder.userInfo[.showThreadNames] as? Bool == true,
                  let raw = try? keys.decode(String.self, forKey: .name), raw.utf8.count <= 512,
                  raw.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
                  !raw.contains("/"), !raw.contains("\\") else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { name = String(trimmed.prefix(48)) }
        }
    }
}

private extension CodingUserInfoKey {
    static let showThreadNames = CodingUserInfoKey(rawValue: "dockit.showThreadNames")!
}

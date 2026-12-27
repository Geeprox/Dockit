import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public extension UsageSnapshot {
    /// Never mix add-on, review or individual model buckets into the account bar.
    func accountWindow(at now: Date = Date()) -> UsageWindow? {
        guard (-5...180).contains(now.timeIntervalSince(recordedAt)) else { return nil }
        let active = windows.filter { window in
            ["codex.primary", "codex.secondary"].contains(window.id) &&
            window.minutes > 0 && (window.resets ?? .distantFuture) > now
        }
        return active.first { $0.minutes == 300 } ?? active.min { $0.minutes < $1.minutes }
    }
}

public struct QoderTeam: Codable, Equatable {
    public let organization, member: String
    public init?(organization: String, member: String) {
        self.organization = organization
        self.member = member
        guard valid else { return nil }
    }
    private var valid: Bool {
        [organization, member].allSatisfy {
            (1...128).contains($0.utf8.count) && $0 != "." && $0 != ".." &&
            $0.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || [45,46,95].contains($0) }
        }
    }
    public func request(key: String) -> URLRequest? {
        guard valid, (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) }),
              let url = URL(string: "https://api.qoder.com/v1/organizations/\(organization)/members/\(member)/quota")
        else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    public func read(_ data: Data, now: Date = Date()) -> QoderBalance? {
        struct Summary: Decodable { let usedValue, limitValue: Double; let unit: String }
        struct Quota: Decodable { let quotaSummary: Summary }
        struct Result: Decodable {
            let userId, status: String
            let totalQuota: Quota
            let nextResetAt: String?
        }
        guard data.count < 131072, let response = try? JSONDecoder().decode(Result.self, from: data),
              response.userId == member, response.status == "active" else { return nil }
        let q = response.totalQuota.quotaSummary
        guard q.unit == "credits", q.limitValue > 0, q.usedValue >= 0 else { return nil }
        var reset: Date?
        if let timestamp = response.nextResetAt {
            let parser = ISO8601DateFormatter()
            reset = parser.date(from: timestamp)
            parser.formatOptions.insert(.withFractionalSeconds)
            if reset == nil { reset = parser.date(from: timestamp) }
            guard let reset, reset > now else { return nil }
        }
        return QoderBalance(percent: 100 * max(0, 1 - q.usedValue / q.limitValue),
                            expires: min(reset ?? .distantFuture, now.addingTimeInterval(180)))
    }
}

public struct QoderBalance: Equatable {
    public let percent: Double
    public let expires: Date

    /// Only a labelled plan reading is a quota. Never parse the editor's arbitrary percentages.
    public static func visible(_ text: String, now: Date = Date()) -> Self? {
        guard text.count <= 120 else { return nil }
        let number = #"(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?)"#
        let plan = #"(?:Plan Credits Used|Credits Used|套餐积分已使用|已使用套餐积分|已用积分|已使用积分)"#
        func values(_ pattern: String) -> [Double] {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = re.firstMatch(in: text, range: NSRange(text.startIndex..., in:text)) else { return [] }
            return (1..<match.numberOfRanges).compactMap {
                guard let r = Range(match.range(at: $0), in: text) else { return nil }
                return Double(text[r].replacingOccurrences(of: ",", with: ""))
            }
        }
        let pair = values(#"^\s*"# + plan + #"\s*[:：]?\s*"# + number + #"\s*/\s*"# + number + #"\s*(?:Credits|积分)?\s*$"#)
        let until = now.addingTimeInterval(180)
        if pair.count == 2, pair[1] > 0, pair[0] <= pair[1] {
            return Self(percent: 100 * (1 - pair[0] / pair[1]), expires: until)
        }
        let rest = values(#"^\s*(?:Plan Credits Remaining|Credits Remaining|剩余积分|套餐积分剩余)\s*[:：]?\s*"# + number + #"\s*%\s*$"#)
        if let p = rest.first, p <= 100 { return Self(percent: p, expires: until) }
        return nil
    }
}

/// A visible conversation is not a contact directory. Row titles and selection
/// history are scoped to the current process and never enter AI requests.
public struct VisibleChat: Equatable {
    public let name: String
    public let selected, mentioned, unread: Bool
    public init?(title: String, selected: Bool, mentioned: Bool, unread: Bool) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...52).contains(name.count), name.rangeOfCharacter(from: .controlCharacters) == nil,
              !["消息","通讯录","未读","工作台","日历","会议","搜索","群聊","新消息","文件","文档","待办","更多","Chats","Contacts"].contains(name),
              name.range(of: #"(^[\d:：+\s]+$|[：:]|https?://|@我|条未读)"#, options: .regularExpression) == nil else { return nil }
        self.name = name; self.selected = selected; self.mentioned = mentioned; self.unread = unread
    }
}

public struct ChatPreference {
    private var previous: String?
    private var scores = [String: (value: Double, at: Double)]()
    private var context: [String: String] = [:]
    public init() {}
    private func strength(_ name: String, at now: Double) -> Double {
        guard let score = scores[name] else { return 0 }
        return score.value * pow(0.5, max(0, now - score.at) / 21600)
    }
    public mutating func observe(_ rows: [VisibleChat], project: String?, foreground: Bool, now: Double) -> VisibleChat? {
        let counts = Dictionary(grouping: rows, by: \.name)
        let unique = rows.filter { counts[$0.name]?.count == 1 }
        if foreground, let current = unique.first(where: \.selected), previous != current.name {
            previous = current.name
            if scores.count >= 80 { scores = [:]; context = [:] }
            scores[current.name] = (min(6, 1 + strength(current.name, at: now)), now)
            if let project { context[current.name] = project }
        }
        var best: VisibleChat?, high = 0.85
        for row in unique where !row.selected || !foreground {
            var value = strength(row.name, at: now)
            if project != nil && context[row.name] == project { value += 2.5 }
            if row.mentioned { value += 12 }
            if row.unread { value += 0.55 }
            if value > high { high = value; best = row }
        }
        return best
    }
}

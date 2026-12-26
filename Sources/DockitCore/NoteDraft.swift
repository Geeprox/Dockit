import Foundation

/// Plain text only. Match the textarea's UTF-16 maxlength without trimming,
/// rewriting a user's code, interpreting markup, or silently truncating a note.
public struct NoteDraft: Equatable, Sendable {
    public static let limit = 4096
    public let text: String

    /// Only text from an explicit drop. URL-shaped objects are data, never
    /// navigation. A query can be significant, so show it for review as-is.
    public init?(dropped text: String, link: Bool) {
        guard text.utf16.prefix(Self.limit + 1).count <= Self.limit else { return nil }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if link {
            guard !normalized.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }),
                  let url = URLComponents(string: normalized),
                  let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        }
        self.init(normalized)
    }

    public init?(_ text: String) {
        guard text.utf16.count <= Self.limit else { return nil }
        var hasContent = false
        for scalar in text.unicodeScalars {
            if scalar.properties.generalCategory == .control {
                guard scalar == "\n" || scalar == "\r" || scalar == "\t" else { return nil }
            } else if !scalar.properties.isWhitespace && scalar.properties.generalCategory != .format {
                hasContent = true
            }
        }
        guard hasContent else { return nil }
        self.text = text
    }
}

/// A receipt identifies one click. The gate holds only identifiers and actions,
/// never the note body. A delayed reply cannot finish a later request.
public struct NoteRequestGate {
    public enum Action: String, Sendable {
        case save = "noteSave"
        case copy = "noteCopy"
        case open = "noteOpen"
    }

    public enum Status: String, Sendable {
        case pending, shared, copied, opened, unavailable, cancelled, invalid, failed, busy, unknown
    }

    public struct Request: Equatable, Sendable {
        public let action: Action
        public let nonce: String
        fileprivate let id: UUID

        public init?(_ action: Action, nonce: String) {
            guard let id = UUID(uuidString: nonce) else { return nil }
            self.action = action
            self.nonce = nonce
            self.id = id
        }
    }

    public enum Admission { case accepted, busy, duplicate }
    public private(set) var active: Request?
    private var recent: [UUID] = []

    public init() {}

    public mutating func begin(_ request: Request) -> Admission {
        guard request.id != active?.id, !recent.contains(request.id) else { return .duplicate }
        recent.append(request.id)
        if recent.count > 64 { recent.removeFirst() }
        guard active == nil else { return .busy }
        active = request
        return .accepted
    }

    public mutating func finish(_ request: Request, status: Status) -> Bool {
        guard active == request else { return false }
        switch status {
        case .shared: guard request.action == .save else { return false }
        case .copied: guard request.action == .copy else { return false }
        case .opened: guard request.action == .open else { return false }
        case .pending, .busy: return false
        case .cancelled, .invalid, .failed, .unavailable, .unknown: break
        }
        active = nil
        return true
    }
}

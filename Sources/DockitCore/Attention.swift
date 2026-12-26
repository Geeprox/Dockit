import Foundation

/// Coarse input state. Event contents, key codes, coordinates and raw intervals
/// never enter the candidate list. A pause re-routes a result without an API call.
public enum WorkMoment: String, CaseIterable {
    case switching, engaged, working, pause, transition, away

    public static func classify(sinceInput: TimeInterval, sinceMovement: TimeInterval,
                                sinceSwitch: TimeInterval, available: Bool) -> WorkMoment {
        guard available else { return .away }
        if min(sinceInput, sinceMovement) >= 90 { return .away }
        if sinceSwitch < 1.5 { return .switching }
        if sinceInput < 4 { return .engaged }
        if sinceSwitch < 10 { return .transition }
        if sinceInput >= 6 { return .pause }
        return .working
    }
}

public enum Delivery: String, CaseIterable {
    case immediate, pause, change, inbox
}

public struct WorkSignals: Equatable {
    public let page: String?
    public let building: Bool?
    public let running: Int?

    public init(page: String? = nil, building: Bool? = nil, running: Int? = nil) {
        self.page = page.map { String($0.unicodeScalars.prefix(100)) }
        self.building = building
        self.running = running.map { min(16, max(0, $0)) }
    }

    public var payload: [String: Any] {
        var value: [String: Any] = [:]
        if let page { value["activeTabTitle"] = page }
        if let building { value["building"] = building }
        if let running { value["codexRunning"] = running }
        return value
    }
}

/// Visiting an automatically discovered page clears the handoff for this
/// document only. New titles and navigations get new tokens from Chrome.
/// No URL history, tab numbers or task titles are persisted.
public struct BrowserVisits {
    private var connection: UUID?
    private var current: (token: UUID, since: TimeInterval)?
    public private(set) var seen: Set<UUID> = []
    public init() {}

    // A matching success receipt is stronger evidence than a short visit.
    public mutating func confirmed(token: UUID, connection: UUID) {
        guard self.connection == connection else { return }
        seen.insert(token)
    }

    @discardableResult
    public mutating func observe(_ snapshot: Snapshot?, chromeFront: Bool, now: TimeInterval) -> Bool {
        if snapshot?.connection != connection || snapshot?.automatic != true {
            connection = snapshot?.connection
            current = nil
            seen.removeAll()
        }
        guard let snapshot, snapshot.automatic == true else { return false }
        if !seen.isEmpty { seen.formIntersection(snapshot.tabs.compactMap(\.token)) }
        guard chromeFront, let active = snapshot.tabs.first(where: { $0.active == true })?.token else {
            current = nil
            return false
        }
        guard let started = current, started.token == active else {
            current = (active, now)
            return false
        }
        return now - started.since >= 2 && seen.insert(active).inserted
    }
}

/// Each source is independently opt-in. Existing 0.9 setups can only send the
/// titles of individually selected tabs until the new grant is made.
public struct SourcePolicy {
    public let titles: Bool?
    public let apps: Bool
    public let codex: Bool
    public init(titles: Bool?, apps: Bool, codex: Bool) {
        self.titles = titles
        self.apps = apps
        self.codex = codex
    }

    public func context(front: String, frontID: String, mode: String, browser: Snapshot?,
                        tasks: [[String: Any]], build: IDEBuild?, widgets: [Candidate], seen: Set<UUID> = []) -> Context {
        var items = widgets
        var active: String?
        if let browser, titles ?? (browser.automatic != true) {
            for page in browser.tabs {
                guard !page.title.isEmpty else { continue }
                if page.active == true && frontID == "chrome" {
                    active = page.title
                    continue
                }
                if browser.automatic == true, let token = page.token, seen.contains(token) { continue }
                // Bind the ID locally to this connection and this document.
                // A number reused in a different window or session is a new item.
                let id = "tab-\(page.id).\(browser.connection.uuidString).\(page.token?.uuidString ?? "picked")"
                items.append(Candidate(id, "tab", page.title, target: "chrome", tab: page))
            }
        }
        if apps, let build, build.phase == .failed {
            items.append(Candidate("local.idea." + build.id.uuidString, "app.failed", "IntelliJ IDEA", target: "idea"))
        }
        if apps && codex {
            for task in tasks.prefix(16) where task["waiting"] as? Bool == true {
                guard let id = task["id"] as? String, let uuid = UUID(uuidString: id),
                      uuid.uuidString.lowercased() == id else { continue }
                items.append(Candidate("local.codex." + id, "app.needsInput", "Codex", target: "codex"))
            }
        }
        let activity = WorkSignals(page: active, building: apps ? build.map { $0.phase == .running } : nil,
            running: apps && codex ? tasks.filter { $0["waiting"] as? Bool != true }.count : nil)
        return Context(front: front, mode: mode, candidates: items, work: activity)
    }
}

/// A batch shares evidence. New or changed items are evaluated first. A foreground
/// change calls for revisiting live requests, not re-uploading unrelated reading.
public struct DecisionBoard {
    private struct Record {
        let notice: Decision.Notice
        let front: String
        let mode: String
        let work: WorkSignals
        func matches(_ context: Context) -> Bool {
            front == context.front && mode == context.mode && work == context.work
        }
    }
    private var records = [String: Record]()
    private var lastModeInput: (front: String, mode: String)?
    public init() {}

    public var notices: [Decision.Notice] {
        records.values.map(\.notice).sorted { $0.item.id < $1.item.id }
    }

    public mutating func prune(_ live: Context) -> [String] {
        let current = Set(live.candidates.map(\.id))
        var lost = records.keys.filter { !current.contains($0) }
        for c in live.candidates {
            if let previous = records[c.id], previous.notice.item != c { lost.append(c.id) }
        }
        for id in lost { records.removeValue(forKey: id) }
        return lost
    }

    public func batch(_ live: Context, manual: Bool, allowEmpty: Bool = false) -> Context? {
        var fresh = [Candidate](), revisit = [Candidate](), others = [Candidate]()
        for c in live.candidates {
            if let record = records[c.id], record.notice.item == c {
                if record.notice.lane != "quiet" && !record.matches(live) { revisit.append(c) }
                else if manual { others.append(c) }
            } else {
                fresh.append(c)
            }
        }
        // A verified blocker or deadline must not sit behind eight batches
        // of reading material when Chrome restores an entire window.
        func rank(_ c: Candidate) -> Int {
            if c.kind == "app.needsInput" || c.kind == "app.failed" { return 0 }
            if c.deadlineUnix != nil { return 1 }
            return c.tab == nil ? 2 : 3
        }
        let items = (fresh + revisit).sorted { lhs, rhs in
            if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
            if let a = live.tabOrder[lhs.id], let b = live.tabOrder[rhs.id] { return a < b }
            return false
        } + others
        let needsMode = allowEmpty && (lastModeInput?.front != live.front || lastModeInput?.mode != live.mode)
        guard !items.isEmpty || needsMode || manual else { return nil }
        let limit = manual ? Intelligence.maxBatch : 32
        return Context(front: live.front, mode: live.mode, candidates: Array(items.prefix(limit)), work: live.work)
    }

    /// Keep a valid verdict if an unrelated background tab changed during the
    /// request. Never install a result against a new foreground or a new page.
    @discardableResult
    public mutating func accept(_ decision: Decision, from input: Context, live: Context) -> Bool {
        _ = prune(live)
        guard input.front == live.front, input.mode == live.mode, input.work == live.work else { return false }
        let current = Dictionary(uniqueKeysWithValues: live.candidates.map { ($0.id, $0) })
        var accepted = input.candidates.isEmpty
        for notice in decision.attention where current[notice.item.id] == notice.item {
            records[notice.item.id] = Record(notice: notice, front: input.front, mode: input.mode, work: input.work)
            accepted = true
        }
        if accepted { lastModeInput = (input.front, input.mode) }
        return accepted
    }

    public func countPending(_ live: Context) -> Int {
        live.candidates.filter { c in
            guard let r = records[c.id], r.notice.item == c else { return true }
            return r.notice.lane != "quiet" && !r.matches(live)
        }.count
    }
}

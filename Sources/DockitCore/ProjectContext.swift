import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The IDE writes a single rotating snapshot. Times on the wire are epoch milliseconds.
public struct IDEFrame: Decodable, Equatable {
    public struct View: Decodable, Equatable {
        public let root, file: String
        public let first, last, caret, lines, click: Int
        public let clickedAt: Double
        fileprivate func valid(at time: Double) -> Bool {
            let parts = file.split(separator: "/", omittingEmptySubsequences: false)
            return !file.isEmpty && file.utf8.count < 4096 && !file.contains("\0") &&
                !parts.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }) &&
                first > 0 && last >= first && lines >= last && lines <= 100_000_000 &&
                caret > 0 && caret <= lines && click >= 0 && click <= lines && clickedAt >= 0 && clickedAt <= time
        }
    }
    public let pid: Int
    public let at, activityAt: Double
    public let open: [String]
    public let view: View?

    public static func validRoot(_ s: String) -> Bool {
        s.hasPrefix("/") && s.count > 1 && s.utf8.count < 4096 &&
            s.rangeOfCharacter(from: .controlCharacters) == nil && (s as NSString).standardizingPath == s
    }

    public static func decode(_ data: Data, pid: Int, now: Double) -> IDEFrame? {
        guard data.count <= 262144, pid > 0, let f = try? JSONDecoder().decode(Self.self, from: data),
              f.pid == pid, (-0.25...6.5).contains(now - f.at / 1000),
              f.activityAt >= 0, f.activityAt <= f.at, f.open.count <= 96,
              f.open.allSatisfy(validRoot), Set(f.open).count == f.open.count else { return nil }
        if let v = f.view, !f.open.contains(v.root) || !v.valid(at: f.at) { return nil }
        return f
    }
}

public struct ProjectVisit: Equatable {
    public let view: IDEFrame.View
    public let fingerprint: String
    public let start: Double
    public var at: Double
    public let click: Int
    public var line: Int {
        if click > 0 { return click }
        if (view.first...view.last).contains(view.caret) { return view.caret }
        return (view.first + view.last) / 2
    }
    public var zone: Int { (line - 1) / 24 }
}

public struct ProjectMatch: Equatable {
    public let root: String
    public let strength: Double
    public let matches: Int
    public let switches: Double
}

/// Only roots and bounded, decaying counters are persisted. Callers supply a
/// one-way file fingerprint. The raw trail is never part of the Codable state.
public struct ProjectHistory: Codable {
    struct Count: Codable {
        var at: Double, value: Double
        func weight(_ now: Double) -> Double { value * pow(0.5, max(0, now - at) / 1_209_600) }
    }
    struct Edge: Codable {
        let from, to, fingerprint: String
        let zone: Int
        var count: Count
    }
    private var roots: [String: Count] = [:]
    private var edges: [Edge] = []
    public init() {}
    public var known: Set<String> { Set(roots.keys.filter(IDEFrame.validRoot)) }
    public func favorites(_ now: Double) -> [String] {
        known.sorted {
            let a = roots[$0]!, b = roots[$1]!
            return a.weight(now) == b.weight(now) ? $0 < $1 : a.weight(now) > b.weight(now)
        }
    }
    mutating func record(_ root: String, now: Double) {
        roots[root] = Count(at: now, value: min(100, 1 + (roots[root]?.weight(now) ?? 0)))
        if roots.count > 48, let old = favorites(now).last {
            roots.removeValue(forKey: old)
            edges.removeAll { $0.from == old || $0.to == old }
        }
    }
    mutating func link(_ source: ProjectVisit, to: String, now: Double) {
        let old = edges.firstIndex { $0.from == source.view.root && $0.to == to &&
                                     $0.fingerprint == source.fingerprint && $0.zone == source.zone }
        let last = old.map { edges.remove(at: $0).count.weight(now) } ?? 0
        edges.append(Edge(from: source.view.root, to: to, fingerprint: source.fingerprint, zone: source.zone,
                          count: Count(at: now, value: min(18, last + 1))))
        if edges.count > 240 { edges.removeFirst(edges.count - 240) }
    }

    public func rank(_ trail: [ProjectVisit], now: Double) -> [ProjectMatch] {
        guard let current = trail.last, (0...45).contains(now - current.at) else { return [] }
        let recent = trail.filter { $0.view.root == current.view.root && (0...180).contains(now - $0.at) }
        let grouped = Dictionary(grouping: edges.filter { $0.from == current.view.root }, by: \.to)
        let available = known
        let candidates: [ProjectMatch] = grouped.compactMap { root, links in
            guard available.contains(root), root != current.view.root else { return nil }
            let past = links.reduce(0.0) { $0 + $1.count.weight(now) }
            var best = 0.0, hits = 0
            for visit in recent.suffix(24) {
                for l in links where l.fingerprint == visit.fingerprint {
                    let here = l.zone == visit.zone
                    let visible = l.zone * 24 < visit.view.last && l.zone * 24 + 24 >= visit.view.first
                    guard here || visible else { continue }
                    let evidence = here ? (visit.click > 0 ? 3.8 : 2.45) : 0.55
                    let superseded = current.click > 0 && current.at > visit.at
                    let score = (evidence + min(1, (visit.at - visit.start) / 8)) *
                        pow(0.5, (now - visit.at) / 45) * (superseded ? 0.2 : 1)
                    best = max(best, score * min(1.2, l.count.weight(now)))
                    if here { hits += 1 }
                }
            }
            let score = best + min(2.9, past * 0.82)
            guard score >= 2.4 else { return nil }
            return ProjectMatch(root: root, strength: score, matches: hits, switches: past)
        }
        return Array(candidates.sorted {
            $0.strength == $1.strength ? $0.root < $1.root : $0.strength > $1.strength
        }.prefix(6))
    }
}

public struct ProjectTracker {
    public private(set) var history: ProjectHistory
    public private(set) var trail: [ProjectVisit] = []
    private var lastFrame: IDEFrame?
    public init(history: ProjectHistory = .init()) { self.history = history }
    public mutating func forgetSession() { lastFrame = nil; trail = [] }
    public mutating func prune(_ now: Double) { trail.removeAll { now - $0.at > 180 || $0.at > now + 1 } }

    /// Returns true only for a change worth persisting, never on an idle heartbeat.
    public mutating func observe(_ f: IDEFrame, now: Double, fingerprint: (String) -> String) -> Bool {
        prune(now)
        if f.pid != lastFrame?.pid { forgetSession() }
        guard f.at > (lastFrame?.at ?? 0) else { return false }
        let added = Set(f.open).subtracting(lastFrame?.open ?? [])
        for root in added { history.record(root, now: now) }
        lastFrame = f
        guard let v = f.view else { return !added.isEmpty }
        let time = f.at / 1000
        let hit = v.clickedAt > 0 && f.at - v.clickedAt <= 8_000 && v.click >= v.first && v.click <= v.last ? v.click : 0
        var switched = false
        if let previous = trail.last {
            if previous.view.root != v.root, time - previous.at <= 90,
               previous.click > 0 || previous.at - previous.start >= 1 {
                history.link(previous, to: v.root, now: now)
                if !added.contains(v.root) { history.record(v.root, now: now) }
                switched = true
            }
            if previous.view == v, previous.click == hit, time - previous.at < 5, time - previous.start < 180 {
                trail[trail.count - 1].at = time
                return !added.isEmpty
            }
        }
        trail.append(ProjectVisit(view: v, fingerprint: fingerprint(v.file), start: time, at: time, click: hit))
        if trail.count > 96 { trail.removeFirst(trail.count - 96) }
        return switched || !added.isEmpty
    }
}

public enum ProjectAdvice {
    public static func request(key: String, trail: [ProjectVisit], options: [ProjectMatch], now: Double) throws -> URLRequest {
        guard !options.isEmpty, options.count <= 6 else { throw IntelligenceError.invalid }
        var ids: [String: Int] = [:]
        let visits: [[String: Any]] = trail.filter { (0...180).contains(now - $0.at) }.suffix(14).map { v in
            if ids[v.fingerprint] == nil { ids[v.fingerprint] = ids.count }
            return ["file": ids[v.fingerprint]!, "first": v.view.first, "last": v.view.last,
                    "caret": v.view.caret, "click": v.click, "dwell": Int(v.at - v.start), "age": Int(now - v.at)]
        }
        let targets: [[String: Any]] = options.enumerated().map { i, v in
            ["id": "t\(i)", "strength": v.strength, "matchingViews": v.matches, "priorSwitches": v.switches]
        }
        let choices = [["value": "none", "description": "No clear destination"]] +
            options.indices.map { ["value": "t\($0)", "description": "Locally known project \($0)"] }
        let rule = "Predict a useful project switch after a pause. Ordered views include visible line ranges, caret, click (0 means none), dwell and age in seconds. Strength reflects local file-region overlap and decayed prior switches. Abstain on weak or ambiguous intent."
        let questions: [[String: Any]] = [
            ["type": "choice", "name": "next", "instructions": rule, "choices": choices],
            ["type": "predicate", "name": "show", "instructions": rule + " Is a shortcut useful right now?"]
        ]
        let part: [String: Any] = ["type":"input_json", "data":["trail":visits, "options":targets]]
        return try Intelligence.makeRequest(key: key, body: ["model": Intelligence.model, "questions": questions,
            "input": [["role":"user", "content":[part]]]])
    }
    public static func select(_ data: Data, from options: [ProjectMatch]) -> ProjectMatch? {
        struct Answer: Decodable {
            let name, type: String
            let choice: String?
            let probability, confidence: Double?
        }
        struct Envelope: Decodable { let answers: [Answer] }
        guard let a = try? JSONDecoder().decode(Envelope.self, from: data).answers, a.count == 2,
              let next = a.first(where: { $0.name == "next" && $0.type == "choice" }),
              let show = a.first(where: { $0.name == "show" && $0.type == "predicate" }),
              let score = next.confidence, (0.77...1).contains(score),
              let chance = show.probability, (0.8...1).contains(chance),
              let i = options.indices.first(where: { next.choice == "t\($0)" }) else { return nil }
        return options[i]
    }
}

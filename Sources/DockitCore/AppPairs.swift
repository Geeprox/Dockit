import Foundation

/// An opt-in, memory-only summary of application changes. The caller supplies
/// opaque app keys and elapsed seconds. Neither a timeline nor window data is kept.
public struct AppPairs {
    public struct Suggestion: Equatable {
        public let a, b: String
        public let count: Int
    }

    public struct Snapshot: Equatable {
        public let current, previous: String?
        public let suggestions: [Suggestion]
    }

    private struct Focus {
        let id: String
        let since: TimeInterval
    }

    private struct Pair: Hashable {
        let a, b: String

        init(_ from: String, _ to: String) {
            a = min(from, to)
            b = max(from, to)
        }

        func includes(_ id: String?) -> Bool { id == a || id == b }
    }

    private struct Switches {
        var forward = 0
        var backward = 0
        var last: TimeInterval
        var total: Int { forward + backward }
    }

    public private(set) var isEnabled = false
    private var foreground: Focus?
    private var settled: String?
    private var previous: String?
    private var counts: [Pair: Switches] = [:]
    private var lastUpdate: TimeInterval?

    public init() {}

    public mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled { clear() }
    }

    public mutating func clear() {
        let enabled = isEnabled
        self = AppPairs()
        isEnabled = enabled
    }

    public mutating func observe(_ id: String, at now: TimeInterval) {
        guard isEnabled, !id.isEmpty, now.isFinite else { return }
        advance(to: now)
        guard foreground?.id != id else { return }
        foreground = Focus(id: id, since: now)
    }

    public mutating func snapshot(running: Set<String>, at now: TimeInterval) -> Snapshot {
        guard isEnabled, now.isFinite else {
            return Snapshot(current: nil, previous: nil, suggestions: [])
        }
        advance(to: now)
        let current = foreground.flatMap { running.contains($0.id) ? $0.id : nil }
        // Make returning available as soon as the user switches. Count that
        // transition only if the destination stays in front long enough.
        let prior = current == settled ? previous : settled
        let back = current != nil && prior.map(running.contains) == true ? prior : nil
        let best = counts.filter { pair, switches in
            switches.total >= 3 && switches.forward > 0 && switches.backward > 0
                && running.contains(pair.a) && running.contains(pair.b)
        }.sorted { lhs, rhs in
            let left = lhs.key.includes(current), right = rhs.key.includes(current)
            if left != right { return left }
            if lhs.value.total != rhs.value.total { return lhs.value.total > rhs.value.total }
            return lhs.value.last > rhs.value.last
        }.prefix(3)
        let suggestions = best.map { pair, switches in
            Suggestion(a: pair.a, b: pair.b, count: switches.total)
        }
        return Snapshot(current: current, previous: back, suggestions: suggestions)
    }

    private mutating func advance(to now: TimeInterval) {
        if let lastUpdate, now < lastUpdate { clear() }
        lastUpdate = now
        counts = counts.filter { now - $0.value.last < 1800 }
        guard let foreground else { return }
        let age = now - foreground.since
        if age >= 300 {
            // Don't join work on opposite sides of a long pause.
            self.foreground = nil
            settled = nil
            previous = nil
            return
        }
        guard age >= 0.8, settled != foreground.id else { return }
        previous = settled
        settled = foreground.id
        guard let previous else { return }
        let pair = Pair(previous, foreground.id)
        var switches = counts[pair] ?? Switches(last: foreground.since)
        if previous == pair.a { switches.forward += 1 } else { switches.backward += 1 }
        switches.last = foreground.since
        counts[pair] = switches
        if counts.count > 64, let oldest = counts.min(by: { $0.value.last < $1.value.last }) {
            counts.removeValue(forKey: oldest.key)
        }
    }
}

// Adapted from Ripcu/OpenDock, copyright (c) 2026 Ripcu.
// MIT license reproduced in THIRD_PARTY_NOTICES.md.
import Foundation
import CoreFoundation

public struct UsageWindow: Codable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var minutes: Int
    public var used: Double
    public var resets: Date?
    public var expired: Bool { resets.map { $0 <= Date() } ?? false }
}

public struct UsageSnapshot: Codable, Equatable {
    public var windows: [UsageWindow]
    public var recordedAt: Date
    public var source: String
    public var observationID: String? = nil
    public var stale: Bool { Date().timeIntervalSince(recordedAt) > 180 }

    public static func codex(_ result: [String: Any], now: Date = Date()) -> UsageSnapshot? {
        let byID = result["rateLimitsByLimitId"] as? [String: [String: Any]]
        let buckets: [(String, [String: Any])]
        if let byID, !byID.isEmpty {
            var all = byID
            if all["codex"] == nil, let legacy = result["rateLimits"] as? [String:Any],
               legacy["limitId"] as? String == "codex" { all["codex"] = legacy }
            buckets = all.sorted { $0.key < $1.key }
        }
        else if let legacy = result["rateLimits"] as? [String: Any] { buckets = [(legacy["limitId"] as? String ?? "codex", legacy)] }
        else { return nil }
        var windows: [UsageWindow] = []
        for (id, bucket) in buckets {
            if let claimed = bucket["limitId"] as? String, claimed != id { continue }
            for name in ["primary", "secondary"] {
                guard let window = bucket[name] as? [String: Any],
                      let number = window["usedPercent"] as? NSNumber,
                      CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let used = window["usedPercent"] as? Double, used.isFinite, (0...100).contains(used),
                      let duration = window["windowDurationMins"] as? NSNumber,
                      CFGetTypeID(duration) != CFBooleanGetTypeID(), duration.doubleValue > 0, duration.doubleValue < 10_000_000,
                      duration.doubleValue.rounded() == duration.doubleValue else { continue }
                let minutes = duration.intValue
                let title = minutes == 10080 ? "7 d" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes) min"
                let prefix = buckets.count > 1 ? "\(bucket["limitName"] as? String ?? id) · " : ""
                let resets = (window["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
                windows.append(UsageWindow(id: id + "." + name, title: prefix + title, minutes: minutes, used: used, resets: resets))
            }
        }
        guard !windows.isEmpty else { return nil }
        return UsageSnapshot(windows: windows, recordedAt: now, source: "Codex")
    }
}

import Foundation

public struct Reading: Equatable {
    public let id: String
    public let name: String
    public var cpu, mem: Double
    public var payload: [String: Any] { ["id": id, "name": name, "cpu": cpu, "mem": mem] }
}
public struct Monitor {
    public init() {}
    private var streak: [String: Int] = [:]
    public private(set) var hot = [String]()
    public private(set) var top = [Reading]()
    public private(set) var cpu = 0.0

    /// Group child processes by the nearest registered application.
    /// macOS ps reports %CPU per core, resident size in KiB.
    public mutating func sample(_ output: String, apps: [Int: (String, String)], cores: Int) {
        var parents = [Int: Int]()
        var rows: [(Int, Double, Double, String)] = []
        for line in output.split(separator: "\n") {
            let a = line.split(maxSplits: 4, whereSeparator: \.isWhitespace)
            guard a.count == 5, let pid = Int(a[0]), let ppid = Int(a[1]),
                  let pct = Double(a[2]), pct >= 0, pct.isFinite, let kb = Double(a[3]), kb.isFinite else { continue }
            parents[pid] = ppid
            rows.append((pid, pct, kb / 1048576, (String(a[4]) as NSString).lastPathComponent))
        }
        var readings = [String: Reading]()
        for (pid, pct, gb, comm) in rows {
            var current = pid
            for _ in 0..<12 {
                if apps[current] != nil { break }
                guard let parent = parents[current], parent > 1 else { break }
                current = parent
            }
            let (id, name) = apps[current] ?? ("pid-\(pid)", comm)
            var row = readings[id] ?? Reading(id: id, name: name, cpu: 0, mem: 0)
            row.cpu += pct
            row.mem += gb
            readings[id] = row
        }
        cpu = min(100, readings.values.reduce(0.0) { $0 + $1.cpu } / Double(max(1, cores)))
        let above = readings.values.filter { $0.cpu >= 90 || $0.mem >= 4 }
        streak = Dictionary(uniqueKeysWithValues: above.map { ($0.id, min((streak[$0.id] ?? 0) + 1, 3)) })
        hot = streak.filter { $0.value >= 3 }.keys.sorted()
        top = Array(readings.values.sorted {
            let a = hot.contains($0.id), b = hot.contains($1.id)
            return a == b ? $0.cpu > $1.cpu : a
        }.prefix(7))
    }
}

public struct Widget: Codable {
    public let id, name, value: String
    public var detail: String?
    public var progress: Int?
    public var presentation: String?
    public var tone: String?
    public var samples: [Int]?
    public var bundleID: String?
    public var signal: String?
    public var notificationTitle: String?
    /// UTC epoch seconds for local reminder scheduling. Never inferred from the title.
    public var deadlineUnix: Int?
    public static func parse(_ data: Data) -> Widget? {
        guard data.count <= 16384, let item = try? JSONDecoder().decode(Widget.self, from: data),
              item.id.range(of: "^[a-z0-9-]{1,32}$", options: .regularExpression) != nil,
              (1...24).contains(item.name.count), item.value.count <= 36, (item.detail?.count ?? 0) <= 350,
              (0...100).contains(item.progress ?? 0) else { return nil }
        if let tone = item.tone, !["mint","ice","amber","iris"].contains(tone) { return nil }
        if let series = item.samples {
            guard (2...40).contains(series.count), series.allSatisfy({ (0...100).contains($0) }) else { return nil }
        }
        switch item.presentation ?? "bar" {
        case "bar": break
        case "overlay":
            guard item.progress != nil, item.bundleID != nil else { return nil }
        case "ring": if item.progress == nil { return nil }
        case "trend": if item.samples == nil { return nil }
        default: return nil
        }
        if let seconds = item.deadlineUnix {
            // Reject milliseconds and implausible calendar values.
            guard (1_577_836_800...4_102_444_800).contains(seconds),
                  item.signal != nil || item.notificationTitle != nil else { return nil }
        }
        if item.signal != nil || item.bundleID != nil || item.notificationTitle != nil {
            guard let bundle = item.bundleID, bundle.range(of: "^[a-zA-Z0-9.-]{3,128}$", options: .regularExpression) != nil,
                  item.presentation == "overlay" || item.signal != nil || item.notificationTitle != nil else { return nil }
            if let state = item.signal, !["needsInput","failed","completed"].contains(state) { return nil }
            if let title = item.notificationTitle,
               title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || title.count > 100 { return nil }
        }
        return item
    }
}

public enum Activity {
    /// Inspect only event markers. A missing start / end is unknown, never inferred from % usage.
    public static func running(tail: Data) -> Bool {
        for line in tail.split(separator: 10).reversed() {
            guard let row = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  row["type"] as? String == "event_msg", let payload = row["payload"] as? [String: Any] else { continue }
            switch payload["type"] as? String {
            case "task_complete", "turn_aborted", "task_cancelled": return false
            case "task_started": return true
            default: continue
            }
        }
        return false
    }
    public static func recent(in root: URL, now: Date = Date()) -> [[String: String]] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let files = [now, now.addingTimeInterval(-86400)].flatMap { date in
            (try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(formatter.string(from: date)),
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey])) ?? []
        }
        return files.filter { $0.pathExtension == "jsonl" }.compactMap { url -> [String: String]? in
            guard let meta = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]),
                  meta.isRegularFile == true, meta.isSymbolicLink != true,
                  let modified = meta.contentModificationDate, now.timeIntervalSince(modified) < 600,
                  let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            guard let size = try? file.seekToEnd() else { return nil }
            try? file.seek(toOffset: size > 262144 ? size - 262144 : 0)
            guard let data = try? file.read(upToCount: 262144), running(tail: data) else { return nil }
            return ["title": "本机任务 · " + url.deletingPathExtension().lastPathComponent.suffix(6)]
        }.sorted { $0["title"]! < $1["title"]! }
    }
}
public enum DockitPaths {
    public static var support: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Dockit", isDirectory: true)
    }
    public static func folder(_ name: String) throws -> URL {
        let url = support.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }
}

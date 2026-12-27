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
    public private(set) var residentByPID = [Int:Double]()
    public private(set) var appMemory = [String:Double]()

    /// Group child processes by the nearest registered application.
    /// macOS ps reports %CPU per core, resident size in KiB.
    public mutating func sample(_ output: String, apps: [Int: (String, String)], cores: Int) {
        residentByPID.removeAll(keepingCapacity: true)
        var parents = [Int: Int]()
        var rows: [(Int, Double, Double, String)] = []
        for line in output.split(separator: "\n") {
            let a = line.split(maxSplits: 4, whereSeparator: \.isWhitespace)
            guard a.count == 5, let pid = Int(a[0]), let ppid = Int(a[1]),
                  let pct = Double(a[2]), pct >= 0, pct.isFinite, let kb = Double(a[3]), kb.isFinite, kb >= 0 else { continue }
            parents[pid] = ppid
            if apps[pid] != nil { residentByPID[pid] = kb / 1048576 }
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
        appMemory = readings.filter { !$0.key.hasPrefix("pid-") }.mapValues(\.mem)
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

public enum DockitPaths {
    static func localPath(_ path: String) -> String {
        #if os(macOS)
        // Foundation often spells /private/var/folders as /var/folders. Do not resolve arbitrary
        // user symlinks (which may point at an automounted share) while canonicalizing these aliases.
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") || path.hasPrefix("/etc/") {
            return "/private" + path
        }
        #endif
        return path
    }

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

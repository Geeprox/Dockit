import Foundation

/// One document per IDE process, never per project. A reused PID cannot revive an old build.
public struct IDEBuild: Decodable {
    public enum Phase: String, Decodable { case running, failed, cancelled, succeeded }
    public let id: UUID
    public let phase: Phase
    public let count: Int
    public let started, updated: Int64

    public static func parse(_ data: Data, launch: Date, now: Date = Date()) -> IDEBuild? {
        guard data.count <= 4096, let build = try? JSONDecoder().decode(Self.self, from:data),
              build.started <= build.updated,
              Double(build.started) / 1000 >= launch.timeIntervalSince1970 - 1,
              (build.phase == .running ? 1...128 : 0...0).contains(build.count) else { return nil }
        let age = now.timeIntervalSince1970 - Double(build.updated) / 1000
        let lifetime: Double = build.phase == .running ? 14400 : build.phase == .failed ? 1800 : 15
        return age >= -5 && age < lifetime ? build : nil
    }
    public static func read(pid: Int32, launch: Date) -> IDEBuild? {
        let file = DockitPaths.support.appendingPathComponent("IntelliJ/\(pid).json")
        guard let value = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              value.isRegularFile == true, value.isSymbolicLink == false, (value.fileSize ?? 0) <= 4096,
              let data = try? Data(contentsOf:file) else { return nil }
        return parse(data, launch:launch)
    }
}

/// Read only whitelisted metadata. No messages, tool arguments, paths or command output are surfaced.
public struct Activity {
    // Retain only parsed state, never the session data. Unchanged files need no further reads.
    private var cache: [UUID:(modified:Date,tail:Tail)] = [:]
    public var tasks: [[String:Any]] = []
    public var quota: UsageSnapshot?
    public init() {}
    public struct Tail {
        public var active = false
        public var waiting = false
        public var quota: UsageSnapshot?
    }
    private struct Line: Decodable {
        var type: String, timestamp: String?
        var payload: Payload
        struct Payload: Decodable {
            var type: String, name: String?, call_id: String?
            var rate_limits: Limits?
        }
        struct Limits: Decodable {
            var limit_id: String?
            var primary, secondary: Window?
        }
        struct Window: Decodable {
            var used_percent: Double
            var resets_at: Double?
            var window_minutes: Int
            var fields: [String:Any] {
                var out: [String:Any] = ["usedPercent":used_percent,"windowDurationMins":window_minutes]
                out["resetsAt"] = resets_at
                return out
            }
        }
    }
    public static func running(tail: Data) -> Bool { inspect(tail).active }
    public static func inspect(_ data: Data, now: Date = Date()) -> Tail {
        let decoder = JSONDecoder()
        var state = Tail(), pending = Set<String>()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for line in data.split(separator:10) where line.count <= 131072 {
            guard let row = try? decoder.decode(Line.self,from:line) else { continue }
            let p = row.payload
            switch (row.type, p.type) {
            case ("event_msg","task_started"):
                pending.removeAll(); state.active = true
            case ("event_msg","task_complete"), ("event_msg","turn_aborted"), ("event_msg","task_cancelled"):
                pending.removeAll(); state.active = false
            case ("response_item","function_call"):
                if state.active, let name = p.name, ["request_user_input","request_permissions"].contains(name),
                   let call = p.call_id { pending.insert(call) }
            case ("response_item","function_call_output"):
                if let call = p.call_id { pending.remove(call) }
            case ("event_msg","token_count"):
                guard let limits = p.rate_limits, (limits.limit_id ?? "codex") == "codex",
                      let stamp = row.timestamp, let when = fractional.date(from:stamp) ?? ISO8601DateFormatter().date(from:stamp),
                      (-5...180).contains(now.timeIntervalSince(when)) else { continue }
                var fields = [String:Any]()
                fields["primary"] = limits.primary?.fields
                fields["secondary"] = limits.secondary?.fields
                if var usage = UsageSnapshot.codex(["rateLimits":fields],now:when) {
                    usage.source = "本机会话"
                    state.quota = usage
                }
            default: break
            }
        }
        state.waiting = state.active && !pending.isEmpty
        return state
    }
    public static func recent(in root: URL, now: Date = Date(), previous: Activity? = nil) -> Activity {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        var paths = Set<String>()
        for zone in [TimeZone.current, TimeZone(secondsFromGMT:0)!] {
            formatter.timeZone = zone
            for offset in [0.0, -86400.0] { paths.insert(formatter.string(from:now.addingTimeInterval(offset))) }
        }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]
        let files = paths.flatMap {
            (try? FileManager.default.contentsOfDirectory(at:root.appendingPathComponent($0),
                                                        includingPropertiesForKeys:Array(keys))) ?? []
        }.compactMap { url -> (URL,Date,UUID)? in
            guard url.pathExtension == "jsonl",
                  let id = UUID(uuidString:String(url.deletingPathExtension().lastPathComponent.suffix(36))),
                  let meta = try? url.resourceValues(forKeys:keys), meta.isRegularFile == true, meta.isSymbolicLink == false,
                  let date = meta.contentModificationDate, (-5...600).contains(now.timeIntervalSince(date)) else { return nil }
            return (url,date,id)
        }.sorted { $0.1 > $1.1 }
        var result = Activity()
        let limit: UInt64 = 1048576
        for (url,modified,id) in files.prefix(16) {
            let tail: Tail
            if let saved = previous?.cache[id], saved.modified == modified {
                tail = saved.tail
            } else {
                guard let file = try? FileHandle(forReadingFrom:url) else { continue }
                defer { try? file.close() }
                guard let size = try? file.seekToEnd() else { continue }
                do { try file.seek(toOffset:size > limit ? size - limit : 0) } catch { continue }
                guard let data = try? file.read(upToCount:Int(limit)) else { continue }
                tail = inspect(data,now:now)
            }
            result.cache[id] = (modified,tail)
            if let quota = tail.quota, (-5...180).contains(now.timeIntervalSince(quota.recordedAt)),
               quota.recordedAt > (result.quota?.recordedAt ?? .distantPast) {
                result.quota = quota
            }
            guard tail.active else { continue }
            let key = id.uuidString.lowercased()
            result.tasks.append(["title":"本机任务 · " + key.suffix(6),"id":key,"waiting":tail.waiting])
        }
        return result
    }
}

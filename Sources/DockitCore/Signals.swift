import Foundation
#if os(macOS)
import Darwin
#else
import Glibc
#endif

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
    private static let limit = 1 << 20
    private static let overlap = 256
    private var cache: [UUID: Cursor] = [:]
    // Per-sample I/O counter for the bounded-read regression checks.
    private(set) var bytesRead = 0
    public var tasks: [[String:Any]] = []
    public var completed: [[String:Any]] = []
    public var quota: UsageSnapshot?
    public init() {}
    public struct Tail {
        public var active = false
        public var waiting = false
        public var quota: UsageSnapshot?
    }

    private struct State {
        var active = false
        var pending = Set<Int>()
        var finished: Date?
        var turn = UUID()
        var quota: UsageSnapshot?

        var tail: Tail { Tail(active: active, waiting: active && !pending.isEmpty, quota: quota) }
    }

    private struct Version: Equatable {
        let device: dev_t, inode: ino_t
        let size: Int
        let modified: Date
        let changeSeconds, changeNanoseconds: Int

        init?(_ info: stat) {
            guard Int32(info.st_mode) & Int32(S_IFMT) == Int32(S_IFREG),
                  let size = Int(exactly: info.st_size), size > 0 else { return nil }
            self.size = size
            device = info.st_dev
            inode = info.st_ino
            #if os(macOS)
            let m = info.st_mtimespec, c = info.st_ctimespec
            #else
            let m = info.st_mtim, c = info.st_ctim
            #endif
            modified = Date(timeIntervalSince1970: Double(m.tv_sec) + Double(m.tv_nsec) / 1e9)
            changeSeconds = Int(c.tv_sec)
            changeNanoseconds = Int(c.tv_nsec)
        }

        static func at(_ url: URL) -> Version? {
            var info = stat()
            return lstat(url.path, &info) == 0 ? Version(info) : nil
        }

        func matches(_ fd: Int32) -> Bool {
            var info = stat()
            return fstat(fd, &info) == 0 && Version(info) == self
        }
    }

    private struct Cursor {
        let version: Version
        let checkFrom, fingerprint: Int
        // The end of the last complete JSON object. If the writer stopped in
        // the middle of a line, reread that line without caching its bytes.
        let resume: Int
        let needsNewline: Bool
        let state: State
    }

    // Process-local hashes are only used for continuity and call matching.
    // Combining all bytes explicitly avoids Data's sampled hash on large slices.
    private static func fingerprint(_ data: Data) -> Int {
        var hasher = Hasher()
        data.withUnsafeBytes { hasher.combine(bytes: $0) }
        return hasher.finalize()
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
        var state = State()
        consume(data, into: &state, now: now)
        return state.tail
    }

    @discardableResult
    private static func consume(_ data: Data, into state: inout State, now: Date) -> Bool {
        let decoder = JSONDecoder()
        lazy var fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()
        lazy var standard = ISO8601DateFormatter()
        var decoded = false
        var offset = data.startIndex
        while offset < data.endIndex {
            let end = data[offset...].firstIndex(of: 10) ?? data.endIndex
            let line = data[offset..<end]
            offset = end + 1
            guard !line.isEmpty, line.count <= limit else { continue }
            guard let row = try? decoder.decode(Line.self,from:line) else { continue }
            decoded = true
            let p = row.payload
            switch (row.type, p.type) {
            case ("event_msg","task_started"):
                state = State(active:true,quota:state.quota)
            case ("event_msg","task_complete"):
                // Only an explicit, dated completion qualifies. A quiet file can
                // also mean a long-running command or a disconnected session.
                state.pending.removeAll(); state.active = false
                state.finished = row.timestamp.flatMap { fractional.date(from:$0) ?? standard.date(from:$0) }
            case ("event_msg","turn_aborted"), ("event_msg","task_cancelled"):
                state = State(quota:state.quota)
            case ("response_item","function_call"):
                // Async questions return an immediate acknowledgement. Their
                // presence alone does not mean that work has stopped.
                if state.active, let name = p.name, ["request_user_input","request_permissions"].contains(name),
                   let call = p.call_id, (1...256).contains(call.utf8.count), state.pending.count < 64 {
                    state.pending.insert(call.hashValue)
                }
            case ("response_item","function_call_output"):
                if let call = p.call_id { state.pending.remove(call.hashValue) }
            case ("event_msg","token_count"):
                guard let limits = p.rate_limits, (limits.limit_id ?? "codex") == "codex",
                      let stamp = row.timestamp, let when = fractional.date(from:stamp) ?? standard.date(from:stamp),
                      (-5...180).contains(now.timeIntervalSince(when)) else { continue }
                var fields = [String:Any]()
                fields["primary"] = limits.primary?.fields
                fields["secondary"] = limits.secondary?.fields
                if var usage = UsageSnapshot.codex(["rateLimits":fields],now:when) {
                    usage.source = "本机会话"
                    if when >= (state.quota?.recordedAt ?? .distantPast) { state.quota = usage }
                }
            default: break
            }
        }
        return decoded
    }

    private static func read(_ url: URL, version: Version, now: Date, prior: Cursor?,
                             bytesRead: inout Int) -> Cursor? {
        if let prior, version == prior.version { return prior }
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard version.matches(fd) else { return nil }

        // Include the verification bytes and any incomplete line in the same
        // 1 MiB budget. Never carry state across an unobserved gap or rotation.
        let possible = prior.flatMap { old -> Cursor? in
            let file = old.version
            guard file.device == version.device, file.inode == version.inode,
                  file.modified <= version.modified, file.size < version.size,
                  version.size - old.checkFrom <= limit else { return nil }
            return old
        }
        let start = possible?.checkFrom ?? max(0, version.size - limit)
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data: Data
        do {
            try file.seek(toOffset: UInt64(start))
            let count = version.size - start
            guard let bytes = try file.read(upToCount: count), bytes.count == count else { return nil }
            bytesRead += bytes.count
            data = bytes
        } catch { return nil }
        guard version.matches(fd), Version.at(url) == version else { return nil }

        var state = State(), offset = 0, skip = start > 0
        if let old = possible, fingerprint(data.prefix(old.version.size - start)) == old.fingerprint {
            if (-5...600).contains(now.timeIntervalSince(old.version.modified)) {
                state = old.state
                offset = old.resume - start
                skip = old.needsNewline
            } else {
                offset = old.version.size - start
                skip = old.resume != old.version.size || old.needsNewline
            }
        }
        if skip {
            // An arbitrary tail may begin in the middle of a message. Never
            // interpret an apparent event until a line boundary is established.
            let newline = data[offset...].firstIndex(of: 10)
            let end = newline ?? data.endIndex
            // A previously complete object can be followed only by whitespace
            // until the delimiter arrives. Any other suffix breaks continuity.
            if !data[offset..<end].allSatisfy({ $0 == 0x20 || $0 == 9 || $0 == 13 }) { state = State() }
            offset = newline.map { $0 + 1 } ?? end
            skip = newline == nil
        }
        var end = data[offset...].lastIndex(of: 10).map { $0 + 1 } ?? offset
        consume(data[offset..<end], into: &state, now: now)
        // A valid EOF object may be large. Commit it once and require a
        // delimiter next time. Only an incomplete object needs to be reread.
        if end < data.endIndex, consume(data[end...], into: &state, now: now) {
            end = data.endIndex
            skip = true
        }
        let check = max(0, end - overlap)
        return Cursor(version: version, checkFrom: start + check, fingerprint: fingerprint(data[check...]),
                      resume: start + end, needsNewline: skip, state: state)
    }
    public func matches(id:String, kind:String, turn:String) -> Bool {
        let rows = kind == "completed" ? completed : tasks
        return rows.contains { job in
            guard job["id"] as? String == id, job["turn"] as? String == turn else { return false }
            return kind == "completed" || (kind == "waiting" && job["waiting"] as? Bool == true)
                || (kind == "running" && job["waiting"] as? Bool == false)
        }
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
        let files = paths.flatMap {
            (try? FileManager.default.contentsOfDirectory(at:root.appendingPathComponent($0),
                                                        includingPropertiesForKeys:[])) ?? []
        }.compactMap { url -> (URL,Version,UUID)? in
            guard url.pathExtension == "jsonl",
                  let id = UUID(uuidString:String(url.deletingPathExtension().lastPathComponent.suffix(36))),
                  let version = Version.at(url), (-5...600).contains(now.timeIntervalSince(version.modified)) else { return nil }
            return (url,version,id)
        }.sorted {
            if $0.1.modified != $1.1.modified { return $0.1.modified > $1.1.modified }
            return $0.0.lastPathComponent < $1.0.lastPathComponent
        }
        var result = Activity()
        for (url,version,id) in files.prefix(16) {
            guard result.cache[id] == nil else { continue }
            let prior = previous?.cache[id]
            guard let cursor = read(url, version: version, now: now, prior: prior, bytesRead: &result.bytesRead) else {
                // A write may have raced the read. Keep a checkpoint to verify
                // next time, but do not publish a task from an unstable sample.
                if let prior, (-5...600).contains(now.timeIntervalSince(prior.version.modified)) {
                    result.cache[id] = prior
                }
                continue
            }
            result.cache[id] = cursor
            let tail = cursor.state.tail
            if let quota = tail.quota, (-5...180).contains(now.timeIntervalSince(quota.recordedAt)),
               quota.recordedAt > (result.quota?.recordedAt ?? .distantPast) {
                result.quota = quota
            }
            let key = id.uuidString.lowercased()
            if tail.active {
                result.tasks.append(["title":"本机任务 · " + key.suffix(6),"id":key,"waiting":tail.waiting,
                                     "turn":cursor.state.turn.uuidString])
            } else if let date = cursor.state.finished, (-5...600).contains(now.timeIntervalSince(date)) {
                result.completed.append(["id":key,"turn":cursor.state.turn.uuidString,"finished":date.timeIntervalSince1970])
            }
        }
        return result
    }
}

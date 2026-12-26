import Foundation
#if os(macOS)
import CryptoKit
import Darwin
#else
import Glibc
#endif

/// A notification is evidence that a prompt appeared, not a pending approval.
/// The per-source file doubles as consent. Only explicit setup can create it.
public struct AgentEventStore: Sendable {
    public enum Source: String, CaseIterable, Sendable {
        case qoder, claude

        fileprivate var filename: String { rawValue + ".json" }

        /// The caller merges the fragment. No user or project settings are edited.
        public func configuration() throws -> String {
            let command = "\"$HOME/Library/Application Support/Dockit/Agents/DockitHook\" " + rawValue
            let handler: [String: Any] = ["type": "command", "command": command, "timeout": 2]
            let group: [String: Any] = ["hooks": [handler]]
            var hooks = ["Notification": [["matcher": "permission_prompt", "hooks": [handler]] as [String: Any]]]
            for event in ["UserPromptSubmit", "Stop", "SessionEnd"] { hooks[event] = [group] }
            let data = try JSONSerialization.data(withJSONObject: ["hooks": hooks],
                                                   options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            return String(decoding: data, as: UTF8.self)
        }
    }

    public struct Item: Equatable, Sendable {
        public let id: String
        public let source: Source
        public let time: Int
        fileprivate let round: String?
    }

    public struct Snapshot: Equatable, Sendable {
        public var items: [Item] = []
        public var enabled: [Source] = []
        public var unavailable: [Source] = []

        public init() {}

        public var payload: [String: Any] {
            ["enabled": enabled.map(\.rawValue),
             "unavailable": unavailable.map(\.rawValue),
             "items": items.map { ["id": $0.id, "source": $0.source.rawValue, "time": $0.time] as [String: Any] }]
        }
    }

    /// Decode a strict subset. In particular, never process tool arguments, messages,
    /// working directories, transcripts, or caller-provided timestamps.
    private struct Input: Decodable {
        let hook_event_name: String
        let session_id: String
        let notification_type: String?
        let request_set_id: String?
        let prompt_id: String?
    }

    private struct Record: Codable, Equatable {
        let id: String
        let round: String?
        let time: Int
        var dismissed = false
    }

    private struct State: Codable, Equatable {
        let salt: UUID
        var records: [Record] = []
    }

    public static let inputLimit = 128 * 1024
    static let capacity = 16
    static let lifetime = 600
    private static let fileLimit = 16 * 1024
    private let directory: URL

    public init(directory: URL = DockitPaths.support.appendingPathComponent("Agents", isDirectory: true)) {
        self.directory = directory
    }

    public func enable(_ source: Source, helper: URL) throws {
        try locked(create: true) { dir in
            let needsState = try read(source, dir, recoverMalformed: true) == nil
            let files = FileManager.default
            let values = try helper.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false,
                  files.isExecutableFile(atPath: helper.path) else { throw Failure.unsafe }
            let tmp = directory.appendingPathComponent(UUID().uuidString)
            try files.copyItem(at: helper, to: tmp)
            defer { try? files.removeItem(at: tmp) }
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tmp.path)
            guard renameat(dir, tmp.lastPathComponent, dir, "DockitHook") == 0 else { throw Failure.unavailable }
            if needsState { try write(State(salt: UUID()), source, dir) }
        }
    }

    public func disable(_ source: Source) throws {
        try locked { dir in
            // Leave the passive helper installed for stale entries in external settings.
            if unlinkat(dir, source.filename, 0) != 0 && errno != ENOENT { throw Failure.unavailable }
        }
    }

    public func receive(_ data: Data, from source: Source, now: Date = Date()) throws {
        guard !data.isEmpty, data.count <= Self.inputLimit,
              let event = try? JSONDecoder().decode(Input.self, from: data),
              Self.validToken(event.session_id) else { return }
        let kind = event.hook_event_name
        switch kind {
        case "Notification": guard event.notification_type == "permission_prompt" else { return }
        case "Stop", "SessionEnd", "UserPromptSubmit": break
        case "StopFailure", "Interrupt": guard source == .claude else { return }
        default: return
        }

        let roundID = source == .qoder ? event.request_set_id : event.prompt_id
        if let roundID, !Self.validToken(roundID) { return }
        try locked { dir in
            try update(source, dir, now) { state, seconds in
                let prefix = state.salt.uuidString + ":" + source.rawValue + ":"
                let id = try Self.digest(prefix + "session:" + event.session_id)
                let round = try roundID.map { try Self.digest(prefix + "round:" + $0) }
                let index = state.records.firstIndex { $0.id == id }
                if kind == "Notification" {
                    if let index {
                        // Retries don't move the deadline, even after dismissal.
                        guard let round, state.records[index].round != round else { return }
                        state.records.remove(at: index)
                    }
                    guard state.records.count < Self.capacity else { return }
                    state.records.append(Record(id: id, round: round, time: seconds))
                } else if let index {
                    let current = state.records[index].round
                    if kind == "UserPromptSubmit" {
                        // A delayed start for this same round must not erase its notification.
                        if let round, current == round { return }
                    } else if kind != "SessionEnd", let round, let current, round != current {
                        return // A late stop for an earlier turn.
                    }
                    state.records.remove(at: index)
                }
            }
        }
    }

    public func dismiss(_ item: Item, now: Date = Date()) throws {
        try locked { dir in
            try update(item.source, dir, now) { state, _ in
                // The original turn may already have been replaced since it was displayed.
                if let i = state.records.firstIndex(where: {
                    $0.id == item.id && $0.time == item.time && $0.round == item.round
                }) {
                    state.records[i].dismissed = true
                }
            }
        }
    }

    public func snapshot(now: Date = Date()) throws -> Snapshot {
        var result = Snapshot()
        try locked { dir in
            for source in Source.allCases {
                do {
                    try update(source, dir, now) { state, _ in
                        result.enabled.append(source)
                        result.items += state.records.filter { !$0.dismissed }.map {
                            Item(id: $0.id, source: source, time: $0.time, round: $0.round)
                        }
                    }
                } catch {
                    // One bad provider must not hide valid receipts from the other.
                    result.unavailable.append(source)
                }
            }
        }
        result.items.sort { $0.time == $1.time ? $0.id < $1.id : $0.time > $1.time }
        return result
    }

    private func update(_ source: Source, _ dir: Int32, _ now: Date,
                        _ change: (inout State, Int) throws -> Void) throws {
        guard let old = try read(source, dir) else { return }
        var state = old
        let seconds = Int(now.timeIntervalSince1970)
        state.records.removeAll { $0.time <= seconds - Self.lifetime || $0.time > seconds }
        try change(&state, seconds)
        if state != old { try write(state, source, dir) }
    }

    private static func validToken(_ value: String) -> Bool {
        (1...256).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    private static func isHash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func digest(_ value: String) throws -> String {
        let data = Data(value.utf8)
        #if os(macOS)
        let bytes = SHA256.hash(data: data)
        #else
        // The Linux Swift test toolchain has no CryptoKit. Use the system's OpenSSL.
        guard let library = dlopen("libcrypto.so.3", RTLD_NOW | RTLD_LOCAL) else { throw Failure.unavailable }
        defer { dlclose(library) }
        guard let symbol = dlsym(library, "SHA256") else { throw Failure.unavailable }
        typealias Hash = @convention(c) (UnsafeRawPointer?, Int, UnsafeMutablePointer<UInt8>) -> UnsafeMutablePointer<UInt8>?
        let hash = unsafeBitCast(symbol, to: Hash.self)
        var bytes = [UInt8](repeating: 0, count: 32)
        guard data.withUnsafeBytes({ hash($0.baseAddress, $0.count, &bytes) != nil }) else { throw Failure.unavailable }
        #endif
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private enum Failure: Error { case unsafe, unavailable }

    /// One lock protects the consent check and atomic replacement across hook processes.
    /// Never create anything on read, dismissal, disable, or hook delivery.
    private func locked(create: Bool = false, _ body: (Int32) throws -> Void) throws {
        guard directory.isFileURL else { throw Failure.unsafe }
        if create {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        #if os(macOS)
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY
        #else
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW
        #endif
        let dir = open(DockitPaths.localPath(directory.path), flags)
        if dir < 0 && errno == ENOENT && !create { return }
        guard dir >= 0 else { throw Failure.unavailable }
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw Failure.unsafe
        }
        let lock = openat(dir, ".lock", O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | (create ? O_CREAT : 0), 0o600)
        guard lock >= 0 else { throw Failure.unavailable }
        defer { close(lock) }
        _ = try privateFile(lock)
        let until = ProcessInfo.processInfo.systemUptime + 0.15
        while flock(lock, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, ProcessInfo.processInfo.systemUptime < until else { throw Failure.unavailable }
            usleep(2000)
        }
        try body(dir)
    }

    private func privateFile(_ fd: Int32) throws -> Int {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              Int32(info.st_mode) & Int32(S_IFMT) == Int32(S_IFREG), info.st_nlink == 1,
              info.st_size <= Self.fileLimit else { throw Failure.unsafe }
        return Int(info.st_size)
    }

    private func read(_ source: Source, _ dir: Int32, recoverMalformed: Bool = false) throws -> State? {
        let fd = openat(dir, source.filename, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw Failure.unavailable }
        defer { close(fd) }
        let size = try privateFile(fd)
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard size > 0, let data = try file.read(upToCount: size), data.count == size,
              let state = try? JSONDecoder().decode(State.self, from: data), state.records.count <= Self.capacity,
              Set(state.records.map(\.id)).count == state.records.count,
              state.records.allSatisfy({ Self.isHash($0.id) && ($0.round.map(Self.isHash) ?? true) }) else {
            // Explicit re-enabling can repair malformed JSON only after file safety checks.
            if recoverMalformed { return nil }
            throw Failure.unsafe
        }
        return state
    }

    private func write(_ state: State, _ source: Source, _ dir: Int32) throws {
        let bytes = try JSONEncoder().encode(state)
        let name = UUID().uuidString
        let fd = openat(dir, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw Failure.unavailable }
        defer { close(fd); unlinkat(dir, name, 0) }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: bytes)
        guard renameat(dir, name, dir, source.filename) == 0 else { throw Failure.unavailable }
    }
}

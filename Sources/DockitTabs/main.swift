import Foundation
import DockitCore
#if os(macOS)
import Darwin
#else
import Glibc
#endif

// Chrome's native messaging transport uses a little-endian 32-bit frame size.
private func take(_ size: Int) -> Data? {
    var data = Data()
    while data.count < size {
        let part = FileHandle.standardInput.readData(ofLength: size - data.count)
        if part.isEmpty { return nil }
        data.append(part)
    }
    return data
}

private struct Ack: Codable { let ticket: UUID; let ok: Bool }

/// One profile owns the private directory. Never interleave the state of two
/// Chrome profiles, and never direct a tab number to a different connection.
private final class BrowserHost {
    private let connection = UUID()
    private let request: URL
    private let state: URL
    private let receipt: URL
    private let root: URL
    private let serial = DispatchQueue(label: "app.dockit.browser")
    private var pending: UUID?
    private var latest: Snapshot?

    init(directory: URL) {
        root = directory
        request = directory.appendingPathComponent("focus.json")
        state = directory.appendingPathComponent("state.json")
        receipt = directory.appendingPathComponent("receipt.json")
    }
    func run() throws {
        let fd = open(root.appendingPathComponent("active.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return }
        defer {
            serial.sync {
                latest = nil
                for file in [state, request, receipt] { try? FileManager.default.removeItem(at: file) }
            }
        }
        #if os(macOS)
        // A click is pushed immediately. It does not wait for a tab change or
        // heartbeat. Only new (token-aware) extensions opt into unsolicited jobs.
        let directory = open(root.path, O_EVTONLY)
        guard directory >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: directory,
            eventMask: [.write, .rename], queue: serial)
        watch.setCancelHandler { close(directory) }
        watch.setEventHandler { [weak self] in
            guard let self, latest?.automatic != nil, let message = nextJob() else { return }
            try? send(message)
        }
        watch.resume()
        defer { watch.cancel() }
        #endif

        while let prefix = take(4) {
            let length = prefix.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
            guard length > 0, length < Snapshot.maxBytes, let data = take(length) else { break }
            let keep = try serial.sync { try receive(data) }
            if !keep { break }
        }
    }

    private func receive(_ data: Data) throws -> Bool {
        if let ack = try? JSONDecoder().decode(Ack.self, from: data) {
            if ack.ticket == pending {
                try JSONEncoder().encode(ack).write(to: receipt, options: .atomic)
                pending = nil
            }
            return true
        }
        let snapshot: Snapshot
        if let update = try? JSONDecoder().decode(BrowserUpdate.self, from: data), update.valid {
            snapshot = Snapshot(update.tabs, connection: connection, automatic: update.automatic, total: update.total)
        } else if let tabs = try? JSONDecoder().decode([Tab].self, from: data), tabs.allSatisfy({ $0.token == nil }) {
            snapshot = Snapshot(tabs, connection: connection)
        } else { return false }
        if let latest, snapshot.automatic != nil, snapshot.tabs == latest.tabs,
           snapshot.automatic == latest.automatic, snapshot.total == latest.total,
           FileManager.default.fileExists(atPath: state.path) {
            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: state.path)
        } else {
            try JSONEncoder().encode(snapshot).write(to: state, options: .atomic)
        }
        latest = snapshot
        try send(nextJob() ?? [:])
        return true
    }

    private func nextJob() -> [String: Any]? {
        guard let snapshot = latest, let content = try? Data(contentsOf: request),
              content.count < 8192, let job = try? JSONDecoder().decode(Snapshot.self, from: content),
              job.connection == connection else { return nil }
        try? FileManager.default.removeItem(at: request)
        guard let ticket = job.request, ticket != pending, abs(job.time.timeIntervalSinceNow) < 6,
              let first = job.tabs.first, snapshot.tabs.contains(where: { $0.matches(first) }) else { return nil }
        pending = ticket
        var response: [String: Any] = ["focus": first.id, "title": first.title, "ticket": ticket.uuidString]
        if let token = first.token { response["token"] = token.uuidString }
        return response
    }

    private func send(_ message: [String: Any]) throws {
        let payload = try JSONSerialization.data(withJSONObject: message)
        var n = UInt32(payload.count).littleEndian
        var packet = withUnsafeBytes(of: &n) { Data($0) }
        packet.append(payload)
        try FileHandle.standardOutput.write(contentsOf: packet)
    }
}

_ = umask(0o077)
try BrowserHost(directory: DockitPaths.folder("Browser")).run()

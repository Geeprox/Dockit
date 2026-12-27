// Adapted from Ripcu/OpenDock, copyright (c) 2026 Ripcu.
// MIT license reproduced in THIRD_PARTY_NOTICES.md.
import Foundation
#if os(macOS)
import AppKit
#endif
import DockitCore

@MainActor
final class CodexAccountUsage {
    var snapshot: UsageSnapshot?
    var status = "正在连接…"
    private var process: Process?
    private var input: Pipe?
    private var output: Pipe?
    private var pending = Data()
    private var initialized = false
    private var inFlight: Date?
    private var timer: Timer?
    private let executable: URL?
    private var generation = UUID()
    private var retryAt = Date.distantPast
    private var failures = 0
    private var threads = RecentThreads()
    private var listRevision = UUID()
    private var verificationRevision = UUID()
    private var nextRequestID = 3
    private struct PendingThreadRequest {
        let query: RecentThreads.Query
        let continuation: CheckedContinuation<RecentThreads.Reply?, Never>
        let timeout: Task<Void, Never>
    }
    private var requests: [Int: PendingThreadRequest] = [:]

    // A process-level check supplies its own fixture binary; it must never
    // fall through to an installed CLI or inspect the developer's account.
    init(executable: URL? = nil) { self.executable = executable }

    // Names and the list itself live only in the result returned to the requesting
    // panel. The account timer never asks for history or changes task counters.
    func recentThreads(showNames: Bool = false) async -> [String: Any] {
        func payload(_ items: [RecentThreads.Row] = [], error: String = "") -> [String: Any] {
            ["items": items.map(\.payload), "showNames": showNames, "error": error]
        }
        guard timer != nil else { return payload(error: "请先连接本机 Codex。") }
        let token = UUID()
        listRevision = token
        let reply = await request(.list(showNames: showNames))
        guard listRevision == token, timer != nil, !Task.isCancelled else {
            return payload(error: "会话请求已失效。")
        }
        guard case .rows(let rows) = reply else {
            return payload(error: "最近会话不可用，请检查本机 Codex CLI 版本和连接。")
        }
        threads.observeList(rows)
        return payload(rows)
    }

    func observeTasks(_ tasks: [[String: Any]]) {
        if timer != nil { threads.observeTasks(tasks) }
    }

    @discardableResult
    func pinThread(_ id: String?) -> Bool {
        guard timer != nil || id == nil else { return false }
        return threads.pin(id)
    }

    /// Never use this for a "still waiting" action: existence isn't evidence of
    /// an unfinished task. A WebView-supplied ID cannot authorize its own lookup.
    func verifyThread(_ id: String) async -> Bool {
        guard timer != nil, threads.allows(id) else { return false }
        let token = UUID()
        verificationRevision = token
        guard await request(.visible(id)) == .confirmed(true),
              verificationRevision == token, timer != nil, threads.allows(id),
              process?.isRunning == true, initialized, !Task.isCancelled else { return false }
        let connection = generation
        let reply = await request(.read(id))
        return reply == .confirmed(true) && verificationRevision == token &&
            generation == connection && timer != nil && threads.allows(id) && !Task.isCancelled
    }

    private func request(_ query: RecentThreads.Query) async -> RecentThreads.Reply? {
        guard timer != nil, !Task.isCancelled else { return nil }
        if process?.isRunning != true { refresh(manual: true) }
        guard process?.isRunning == true else { return nil }
        // A newer list replaces the previous list, and a newer click replaces
        // the previous verification. Neither operation consumes the quota slot.
        for (id, job) in requests {
            switch (job.query, query) {
            case (.list, .list): finish(id, nil)
            case (.list, _), (_, .list): continue
            default: finish(id, nil)
            }
        }
        let id = nextRequestID
        nextRequestID += 1
        let token = generation
        let reply = await withCheckedContinuation { continuation in
            let timeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
                self?.finish(id, nil)
            }
            requests[id] = PendingThreadRequest(query: query, continuation: continuation, timeout: timeout)
            if initialized { sendThreadRequest(id) }
        }
        return generation == token && !Task.isCancelled ? reply : nil
    }

    private func sendThreadRequest(_ id: Int) {
        guard let message = requests[id]?.query.request(id: id) else { finish(id, nil); return }
        send(message)
    }

    private func finish(_ id: Int, _ reply: RecentThreads.Reply?) {
        guard let job = requests.removeValue(forKey: id) else { return }
        job.timeout.cancel()
        job.continuation.resume(returning: reply)
    }

    private func forgetThreads() {
        threads = RecentThreads()
        listRevision = UUID()
        verificationRevision = UUID()
        for id in Array(requests.keys) { finish(id, nil) }
    }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        forgetThreads()
        disconnect()
        snapshot = nil
    }

    func refresh(manual: Bool = false) {
        if let inFlight {
            guard Date().timeIntervalSince(inFlight) > 20 else { return }
            disconnect()
            status = "等待响应超时"
        }
        guard manual || Date() >= retryAt else { return }
        if process?.isRunning != true { connect(); return }
        guard initialized else { return }
        inFlight = Date()
        send(["method": "account/rateLimits/read", "id": 2])
    }

    private func connect() {
        disconnect()
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var paths = [home.appendingPathComponent(".local/bin/codex").path,
                     "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
        #if os(macOS)
        for id in ["com.openai.codex", "com.openai.chat", "com.openai.chatgpt"] {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                paths += [app.appendingPathComponent("Contents/Resources/codex").path,
                          app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex").path]
            }
        }
        #endif
        if let executable { paths = [executable.path] }
        guard let path = paths.first(where: { !$0.isEmpty && fm.isExecutableFile(atPath: ($0 as NSString).expandingTildeInPath) }) else {
            status = "未找到本机 Codex CLI"
            return
        }
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        process.arguments = ["app-server"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // GUI launches often omit Homebrew from PATH.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (environment["PATH"] ?? "")
        process.environment = environment
        let token = generation
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                if data.isEmpty { self.status = "Codex 已断开"; self.disconnect(); return }
                self.receive(data)
            }
        }
        do {
            try process.run()
            self.process = process; self.input = input; self.output = output
            inFlight = Date()
            status = "正在读取额度…"
            send(["method": "initialize", "id": 1, "params": ["clientInfo": ["name": "dockit_dock", "version": "0.12.0"]]])
        } catch { status = "无法启动 Codex CLI"; disconnect(); backoff() }
    }

    private func send(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        do { try input?.fileHandleForWriting.write(contentsOf: data) }
        catch { status = "Codex 已断开"; disconnect(); backoff() }
    }

    /// Route by header before decoding a result. Only quota responses are
    /// materialized as generic dictionaries. An expired history reply is ignored.
    private struct Header: Decodable {
        struct Params: Decodable { let threadId: String?; let reason: String? }
        let id: Int?
        let method: String?
        let params: Params?
        let succeeded: Bool
        enum CodingKeys: String, CodingKey { case id, method, params, error, result }

        init(from decoder: Decoder) throws {
            let keys = try decoder.container(keyedBy: CodingKeys.self)
            id = try keys.decodeIfPresent(Int.self, forKey: .id)
            method = try keys.decodeIfPresent(String.self, forKey: .method)
            succeeded = keys.contains(.result) && !keys.contains(.error)
            switch method {
            case "thread/archived", "thread/deleted", "account/updated":
                params = try? keys.decode(Params.self, forKey: .params)
            default: params = nil
            }
        }
    }

    private func receive(_ data: Data) {
        pending.append(data)
        guard pending.count <= 2_000_000 else { disconnect(); status = "响应无效"; return }
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[..<newline]
            pending.removeSubrange(...newline)
            guard let header = try? JSONDecoder().decode(Header.self, from: line) else { continue }
            if let method = header.method {
                guard header.id == nil else { continue }
                switch method {
                case "thread/archived", "thread/deleted":
                    if let id = header.params?.threadId { threads.revoke(id) }
                case "account/updated":
                    if header.params?.reason != "workspaceRoutingReady" { forgetThreads(); snapshot = nil }
                case "account/rateLimits/updated":
                    if let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                       let params = message["params"] as? [String: Any], let snapshot = UsageSnapshot.codex(params) {
                        self.snapshot = snapshot
                    }
                default: break
                }
                continue
            }
            guard let id = header.id else { continue }
            if id == 1, !initialized {
                guard header.succeeded else {
                    status = "CLI 版本不兼容"; disconnect(); backoff(); return
                }
                initialized = true; inFlight = nil
                send(["method": "initialized", "params": [:]])
                guard initialized else { return }
                refresh()
                for requestID in Array(requests.keys) { sendThreadRequest(requestID) }
            } else if id == 2, initialized {
                inFlight = nil
                if header.succeeded, let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                   let result = message["result"] as? [String: Any], let snapshot = UsageSnapshot.codex(result) {
                    self.snapshot = snapshot; status = "额度已更新"; failures = 0; retryAt = .distantPast
                } else { snapshot = nil; status = "额度不可用，请确认本机 Codex 已登录"; backoff() }
            } else if initialized, let job = requests[id] {
                finish(id, job.query.reply(line, id: id))
            }
        }
    }

    private func backoff() {
        failures = min(4, failures + 1)
        retryAt = Date().addingTimeInterval(min(900, 60 * pow(2, Double(failures))))
    }

    private func disconnect() {
        snapshot = nil
        generation = UUID()
        for id in Array(requests.keys) { finish(id, nil) }
        output?.fileHandleForReading.readabilityHandler = nil
        try? input?.fileHandleForWriting.close()
        if process?.isRunning == true { process?.terminate() }
        process = nil; input = nil; output = nil; pending.removeAll(); initialized = false; inFlight = nil
    }
}

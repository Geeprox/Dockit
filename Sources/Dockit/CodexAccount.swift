// Adapted from Ripcu/OpenDock, copyright (c) 2026 Ripcu.
// MIT license reproduced in THIRD_PARTY_NOTICES.md.
import AppKit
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
    private var executable = ""
    private var generation = UUID()
    private var retryAt = Date.distantPast
    private var failures = 0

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
        var paths = [executable, home.appendingPathComponent(".local/bin/codex").path,
                     "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
        for id in ["com.openai.codex", "com.openai.chat", "com.openai.chatgpt"] {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                paths += [app.appendingPathComponent("Contents/Resources/codex").path,
                          app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex").path]
            }
        }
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
            send(["method": "initialize", "id": 1, "params": ["clientInfo": ["name": "dockit_dock", "version": "0.8.0"]]])
        } catch { status = "无法启动 Codex CLI"; disconnect(); backoff() }
    }

    private func send(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        do { try input?.fileHandleForWriting.write(contentsOf: data) }
        catch { status = "Codex 已断开"; disconnect(); backoff() }
    }

    private func receive(_ data: Data) {
        pending.append(data)
        guard pending.count <= 2_000_000 else { disconnect(); status = "响应无效"; return }
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[..<newline]
            pending.removeSubrange(...newline)
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if message["id"] as? Int == 1 {
                guard message["error"] == nil else { status = "CLI 版本不兼容"; disconnect(); backoff(); return }
                initialized = true; inFlight = nil
                send(["method": "initialized", "params": [:]])
                refresh()
            } else if message["id"] as? Int == 2 {
                inFlight = nil
                if let result = message["result"] as? [String: Any], let snapshot = UsageSnapshot.codex(result) {
                    self.snapshot = snapshot; status = "额度已更新"; failures = 0; retryAt = .distantPast
                } else { status = "额度不可用，请确认本机 Codex 已登录"; backoff() }
            } else if message["method"] as? String == "account/rateLimits/updated",
                      let params = message["params"] as? [String: Any], let snapshot = UsageSnapshot.codex(params) {
                self.snapshot = snapshot
            }
        }
    }

    private func backoff() {
        failures = min(4, failures + 1)
        retryAt = Date().addingTimeInterval(min(900, 60 * pow(2, Double(failures))))
    }

    private func disconnect() {
        generation = UUID()
        output?.fileHandleForReading.readabilityHandler = nil
        try? input?.fileHandleForWriting.close()
        if process?.isRunning == true { process?.terminate() }
        process = nil; input = nil; output = nil; pending.removeAll(); initialized = false; inFlight = nil
    }
}

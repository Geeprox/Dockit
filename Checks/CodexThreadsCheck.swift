// Build after swift test, with BIN="$(swift build --show-bin-path)".
// swiftc -parse-as-library -I "$BIN/Modules" Sources/Dockit/CodexAccount.swift Checks/CodexThreadsCheck.swift "$BIN"/DockitCore.build/*.swift.o -o /tmp/dockit-threads
import Foundation
import DockitCore

/// This executable is both the client test and its own synthetic app-server.
/// It never invokes an installed Codex CLI or reads a user's session files.
@main
struct CodexThreadsCheck {
    private static let first = "019aaef2-c9d4-7c08-9991-11b9f1cb1234"
    private static let second = "019aaef2-c9d4-7c08-9991-11b9f1cb5678"
    private static let removed = "019aaef2-c9d4-7c08-9991-11b9f1cb9876"

    private static func serve() throws {
        var quota = 0, page = 0, pending = 0
        func send(_ value: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: value)
            data.append(10)
            try FileHandle.standardOutput.write(contentsOf: data)
        }
        func limits(_ n: Int) -> [String: Any] {
            ["rateLimits": ["primary": ["windowDurationMins": 300, "usedPercent": n]]]
        }
        func thread(_ id: String) -> [String: Any] {
            ["id": id, "updatedAt": Int(Date().timeIntervalSince1970) - 86_400,
             "name": "窗口恢复", "preview": "PRIVATE", "cwd": "/PRIVATE", "path": "/PRIVATE/file",
             "ephemeral": false, "source": "appServer", "turns": []]
        }
        while let line = readLine() {
            let message = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
            let method = message["method"] as! String
            if method == "initialized" { continue }
            let id = message["id"] as! Int
            let params = message["params"] as? [String: Any] ?? [:]
            switch method {
            case "initialize":
                try send(["id": id, "result": ["userAgent": "fixture"]])
            case "account/rateLimits/read":
                quota += 1
                try send(["id": id, "result": limits(quota)])
            case "thread/list":
                precondition(quota >= 2 && params["archived"] as? Bool == false)
                precondition(params["currentAccountOnly"] as? Bool == true && params["useStateDbOnly"] as? Bool == true)
                if let filter = params["includedThreadIds"] as? [String] {
                    precondition(filter.count == 1 && [first, second, removed].contains(filter[0]))
                    let rows = filter[0] == removed ? [] : [thread(filter[0])]
                    try send(["id": id, "result": ["data": rows]])
                } else {
                    page += 1
                    switch page {
                    case 1, 2:
                        try send(["id": id, "result": ["data": [thread(first)]]])
                    case 3: // Hold the named response until anonymous mode is requested.
                        pending = id
                        try send(["method": "account/rateLimits/updated", "params": limits(7)])
                    case 4:
                        try send(["id": id, "result": ["data": [thread(second)]]])
                        try send(["id": pending, "result": ["data": [thread(first)]]])
                    case 5:
                        try send(["method": "thread/archived", "params": ["threadId": first]])
                        try send(["id": id, "error": ["code": -32602, "message": "PRIVATE"]])
                    case 6:
                        try send(["method": "account/rateLimits/updated", "params": limits(8)])
                    default: preconditionFailure("Unexpected history request")
                    }
                }
            case "thread/read":
                precondition(params["includeTurns"] as? Bool == false && params["threadId"] as? String != removed)
                // A request for the second ID deliberately receives the wrong identity.
                try send(["id": id, "result": ["thread": thread(first)]])
            default: preconditionFailure("Unexpected app-server method")
            }
        }
    }

    @MainActor static func main() async throws {
        if CommandLine.arguments.dropFirst().first == "app-server" { try serve(); return }
        let account = CodexAccountUsage(executable: URL(fileURLWithPath: CommandLine.arguments[0]))
        func waitForQuota(_ value: Double) async throws {
            let deadline = ProcessInfo.processInfo.systemUptime + 4
            while account.snapshot?.windows.first?.used != value {
                precondition(ProcessInfo.processInfo.systemUptime < deadline, "Missing quota callback")
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }
        func items(_ payload: [String: Any]) -> [[String: Any]] {
            precondition(!String(describing: payload).contains("PRIVATE"))
            return payload["items"] as! [[String: Any]]
        }
        account.start()
        defer { account.stop() }
        try await waitForQuota(1)
        account.refresh(manual: true)
        try await waitForQuota(2)
        let anonymous = await account.recentThreads()
        precondition(items(anonymous).first?["title"] as? String == "会话 · cb1234")
        let named = await account.recentThreads(showNames: true)
        precondition(items(named).first?["title"] as? String == "窗口恢复")
        precondition(account.pinThread(first))
        let valid = await account.verifyThread(first)
        let unknown = await account.verifyThread(UUID().uuidString.lowercased())
        precondition(valid && !unknown)
        account.observeTasks([["id": second], ["id": removed]])
        let mismatch = await account.verifyThread(second)
        let archived = await account.verifyThread(removed)
        precondition(!mismatch && !archived)

        let old = Task { @MainActor in items(await account.recentThreads(showNames: true)).isEmpty }
        try await waitForQuota(7)
        let latest = await account.recentThreads(showNames: false)
        let discarded = await old.value
        precondition(discarded && items(latest).first?["title"] as? String == "会话 · cb5678")
        let failed = await account.recentThreads()
        precondition(items(failed).isEmpty && !account.pinThread(first))
        let blocked = Task { @MainActor in items(await account.recentThreads()).isEmpty }
        try await waitForQuota(8)
        account.stop()
        let cancelled = await blocked.value
        precondition(cancelled && !account.pinThread(second) && account.snapshot == nil)
        print("PASS Codex metadata, consent, quota multiplexing, pinning, stale replies and revocation")
    }
}

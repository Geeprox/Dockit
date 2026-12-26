import AppKit
import DockitCore

/// A native CI smoke test. Use an isolated defaults suite and a new repository, never the checkout.
@main
struct RepositoryMacCheck {
    @MainActor static func main() async throws {
        precondition(RepositoryMonitor.editorID(for: "com.qoder.app") == "qoder")
        precondition(RepositoryMonitor.editorID(for: "com.jetbrains.intellij.ce") == "idea")
        precondition(RepositoryMonitor.editorID(for: "com.apple.finder") == nil)
        let files = FileManager.default
        let suite = "app.dockit.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let directory = base.appendingPathComponent("Dockit 项目", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: base) }

        func git(_ args: String...) throws {
            let child = Process()
            child.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            child.currentDirectoryURL = directory
            child.arguments = ["-c", "user.name=Fixture", "-c", "user.email=ci@example.invalid",
                               "-c", "core.hooksPath=/dev/null"] + args
            child.environment = ["PATH": "/usr/bin:/bin", "HOME": "/dev/null", "GIT_CONFIG_GLOBAL": "/dev/null",
                                 "GIT_CONFIG_NOSYSTEM": "1", "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0"]
            child.standardInput = FileHandle.nullDevice
            try child.run()
            child.waitUntilExit()
            precondition(child.terminationStatus == 0, "Fixture setup failed")
        }

        let tracked = directory.appendingPathComponent("private.txt")
        try git("init", "-qb", "main")
        try Data("one".utf8).write(to: tracked)
        try git("add", "private.txt")
        try git("commit", "-qm", "base")
        try git("update-ref", "refs/remotes/origin/main", "HEAD")
        try git("config", "branch.main.remote", "origin")
        try git("config", "branch.main.merge", "refs/heads/main")
        try git("config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try Data("two".utf8).write(to: tracked)
        try git("add", "private.txt")
        try Data("three".utf8).write(to: tracked)
        try Data("*.txt filter=fixture\n".utf8).write(to: directory.appendingPathComponent(".gitattributes"))
        try git("config", "filter.fixture.clean", "touch ran")
        try git("config", "filter.fixture.required", "true")
        let index = directory.appendingPathComponent(".git/index")
        let original = try Data(contentsOf: index)

        let root = try RepositoryRoot(selecting: directory)
        let key = "localRepositoryRoots.v1"
        defaults.set(try JSONEncoder().encode([root]), forKey: key)
        let monitor = RepositoryMonitor(defaults: defaults)
        defer { monitor.stop() }
        var rows = [[String: Any]]()
        monitor.publish = { event in rows = event["items"] as! [[String: Any]] }
        monitor.refresh(manual: true)
        let end = ProcessInfo.processInfo.systemUptime + 8
        while rows.first?["state"] as? String == "loading", ProcessInfo.processInfo.systemUptime < end {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard rows.count == 1, let row = rows.first, row["state"] as? String == "ready" else {
            fatalError("Native Git scan failed with state \(rows.first?["state"] ?? "missing")")
        }
        precondition(row["canOpen"] as? Bool == true)
        precondition(row["name"] as? String == directory.lastPathComponent && row["branch"] as? String == "main")
        precondition(row["changed"] as? Int == 1 && row["staged"] as? Int == 1 && row["untracked"] as? Int == 1)
        precondition(row["ahead"] as? Int == 0 && row["behind"] as? Int == 0)
        let after = try Data(contentsOf: index)
        precondition(after == original && !files.fileExists(atPath: directory.appendingPathComponent("ran").path))
        let json = String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self)
        precondition(!json.contains(base.lastPathComponent) && !json.contains("private.txt"))

        monitor.remove(id: directory.path)
        precondition(rows.count == 1, "A raw path must never be accepted as an ID")
        monitor.remove(id: root.id.uuidString)
        precondition(rows.isEmpty && defaults.data(forKey: key) == nil)

        // Revoke a second grant while the worker is starting. No delayed row should reappear.
        defaults.set(try JSONEncoder().encode([root]), forKey: key)
        let pending = RepositoryMonitor(defaults: defaults)
        pending.publish = { event in rows = event["items"] as! [[String: Any]] }
        pending.refresh(manual: true)
        pending.remove(id: root.id.uuidString)
        try await Task.sleep(nanoseconds: 200_000_000)
        precondition(rows.isEmpty && defaults.data(forKey: key) == nil)
        // Validated local grants remain useful if Git cannot report a status.
        try git("config", "core.sparsecheckout", "true")
        defaults.set(try JSONEncoder().encode([root]), forKey: key)
        let sparse = RepositoryMonitor(defaults: defaults)
        defer { sparse.stop() }
        sparse.publish = { event in rows = event["items"] as! [[String: Any]] }
        sparse.refresh(manual: true)
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while rows.first?["state"] as? String == "loading", ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(rows.first?["state"] as? String == "unsupported" && rows.first?["canOpen"] as? Bool == true)
        var received: URL?
        sparse.withDirectory(id: root.id.uuidString) { received = $0 }
        let openDeadline = ProcessInfo.processInfo.systemUptime + 5
        while received == nil, ProcessInfo.processInfo.systemUptime < openDeadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let expected = try root.validatedDirectory()
        precondition(received == expected, "A verified grant should outlive a failed Git scan")
        try files.moveItem(at: directory, to: base.appendingPathComponent("Moved"))
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        let denied = RepositoryMonitor(defaults: defaults)
        defer { denied.stop() }
        denied.publish = { event in rows = event["items"] as! [[String: Any]] }
        denied.refresh(manual: true)
        let invalidDeadline = ProcessInfo.processInfo.systemUptime + 5
        while rows.first?["state"] as? String == "loading", ProcessInfo.processInfo.systemUptime < invalidDeadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(rows.first?["state"] as? String == "unavailable" && rows.first?["canOpen"] as? Bool == false)
        print("Native repository scan, filter isolation, removal and independent directory checks passed.")
    }
}

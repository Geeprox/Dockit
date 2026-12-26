import AppKit
import DockitCore

/// No account, pasteboard access, permission dialogs, app launches or sharing.
@main
struct DailyMacCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        // Verify our built-in application identifiers using Launch Services.
        // Report availability only, without launching an application or reading its data.
        for id in ["com.apple.finder", "com.apple.Notes", "com.apple.reminders"] {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let matches = url.flatMap { Bundle(url: $0)?.bundleIdentifier } == id
            let available = matches && url?.resolvingSymlinksInPath().path.hasPrefix("/System/") == true
            print("System app lookup", id, available)
        }
        let notes = NotesBridge()
        var receipts = [[String: Any]]()
        notes.publish = { receipts.append($0) }
        let nonce = UUID().uuidString
        for _ in 0..<2 { notes.handle("noteSave", ["nonce": nonce, "text": " "]) }
        precondition(receipts.count == 1 && receipts.first?["status"] as? String == "invalid")
        let service = NSSharingService(named: .init(rawValue: "com.apple.Notes.SharingExtension"))
        let offered = service?.canPerform(withItems: ["Dockit" as NSString]) == true
        print("Notes plain text sharing available on this runner:", offered)

        // This command-line check has a separate defaults domain.
        precondition(!UserDefaults.standard.bool(forKey: "localRemindersEnabled.v1"))
        let reminders = RemindersBridge()
        var summary = [String: Any]()
        reminders.publish = { summary = $0 }
        reminders.ready()
        reminders.tick()
        reminders.handle("reminderRefresh", [:])
        precondition(summary["state"] as? String == "off" && summary["enabled"] as? Bool == false)
        precondition((summary["items"] as? [[String: Any]])?.isEmpty == true)
        reminders.stop()

        let suite = "app.dockit.check." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard let target = WarpLocation(selecting: dir) else { fatalError("Temporary folder rejected") }
        let key = "localWarpLocation.v1"
        defaults.set(try JSONEncoder().encode(target), forKey: key)
        let warp = WarpBridge(defaults: defaults)
        var position = [String: Any]()
        warp.publish = { position = $0["position"] as? [String: Any] ?? [:] }
        warp.ready()
        let deadline = ProcessInfo.processInfo.systemUptime + 4
        while position.isEmpty, ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        precondition(position["available"] as? Bool == true && position["id"] as? String == target.id.uuidString)
        precondition(position["name"] as? String == dir.lastPathComponent && position["path"] == nil)
        warp.handle("warpForget", ["id": dir.path])
        precondition(defaults.data(forKey: key) != nil)
        warp.handle("warpForget", ["id": target.id.uuidString])
        precondition(defaults.data(forKey: key) == nil && position.isEmpty)
        print("AppKit note admission, disconnected reminders and Warp grant checks passed.")
    }
}

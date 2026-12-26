import Foundation
import XCTest
@testable import DockitCore

final class AgentEventsTests: XCTestCase {
    private typealias Source = AgentEventStore.Source
    private let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var dir: URL { root.appendingPathComponent("Agents", isDirectory: true) }
    private var helper: URL { root.appendingPathComponent("SyntheticHelper") }
    private var store: AgentEventStore { AgentEventStore(directory: dir) }
    private var qoder: URL { dir.appendingPathComponent("qoder.json") }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("mock".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func event(_ kind: String = "Notification", session: String = "session-private",
                       round: String? = nil, type: String = "permission_prompt") -> Data {
        var fields: [String: Any] = [
            "session_id": session, "hook_event_name": kind, "notification_type": type,
            "message": "private message", "title": "private title", "cwd": "/private/path",
            "tool_input": ["command": "private arguments"], "prompt": "private prompt",
            "transcript_path": "/private/session.log", "last_assistant_message": "private response",
            "extra": ["email": "private@example.invalid", "full_diff_text": "private diff"]
        ]
        if let round { fields["request_set_id"] = round; fields["prompt_id"] = round }
        return try! JSONSerialization.data(withJSONObject: fields)
    }

    #if os(macOS)
    func testDarwinAliasesAreNormalizedWithoutFollowingUserLinks() {
        XCTAssertEqual(DockitPaths.localPath("/var/folders/test"), "/private/var/folders/test")
        XCTAssertEqual(DockitPaths.localPath("/tmp/test"), "/private/tmp/test")
        XCTAssertEqual(DockitPaths.localPath("/Users/demo/Library"), "/Users/demo/Library")
        XCTAssertEqual(DockitPaths.localPath("/various/dir"), "/various/dir")
    }
    #endif

    func testNoConsentCreatesNothingAndDisableStopsFutureWrites() throws {
        try store.receive(event(), from: .qoder, now: now)
        try store.disable(.qoder)
        XCTAssertEqual(try store.snapshot(), .init())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        try store.enable(.qoder, helper: helper)
        try store.receive(event(), from: .qoder, now: now)
        try store.disable(.qoder)
        try store.receive(event(), from: .qoder, now: now)
        XCTAssertFalse(FileManager.default.fileExists(atPath: qoder.path))
        XCTAssertEqual(try store.snapshot(now: now), .init())
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)), [".lock", "DockitHook"])
    }

    func testConfigIsPassiveAndScopedToOneSource() throws {
        for source in Source.allCases {
            let fragment = try source.configuration()
            let config = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fragment.utf8)) as? [String: Any])
            let hooks = try XCTUnwrap(config["hooks"] as? [String: [[String: Any]]])
            XCTAssertEqual(Set(hooks.keys), ["Notification", "UserPromptSubmit", "Stop", "SessionEnd"])
            XCTAssertEqual(hooks["Notification"]?.first?["matcher"] as? String, "permission_prompt")
            for groups in hooks.values {
                let commands = try XCTUnwrap(groups.first?["hooks"] as? [[String: Any]])
                XCTAssertEqual(commands.count, 1)
                XCTAssertEqual(commands[0]["type"] as? String, "command")
                XCTAssertEqual(commands[0]["timeout"] as? Int, 2)
                XCTAssertEqual(commands[0]["command"] as? String,
                               "\"$HOME/Library/Application Support/Dockit/Agents/DockitHook\" " + source.rawValue)
            }
            XCTAssertFalse(fragment.contains("PermissionRequest"))
            XCTAssertFalse(fragment.contains("decision"))
        }
    }

    func testOnlySaltedMetadataReachesDiskAndWebView() throws {
        try store.enable(.qoder, helper: helper)
        try store.receive(event(round: "private-round"), from: .qoder, now: now)
        let snapshot = try store.snapshot(now: now)
        let row = try XCTUnwrap(snapshot.items.first)
        XCTAssertEqual(row.id.count, 64)
        XCTAssertEqual(row.source, .qoder)
        XCTAssertEqual(row.time, Int(now.timeIntervalSince1970))
        let web = try JSONSerialization.data(withJSONObject: snapshot.payload)
        for data in [try Data(contentsOf: qoder), web] {
            let text = String(decoding: data, as: UTF8.self)
            for field in ["private", "title", "tool_input", "prompt_id", "message", "request_set_id", "cwd"] {
                XCTAssertFalse(text.contains(field))
            }
        }
        let rows = try XCTUnwrap(snapshot.payload["items"] as? [[String: Any]])
        XCTAssertEqual(Set(rows[0].keys), ["id", "time", "source"])
        XCTAssertEqual(snapshot.payload["enabled"] as? [String], ["qoder"])
        let files = FileManager.default
        for (file, mode) in [(qoder, 0o600), (dir, 0o700), (dir.appendingPathComponent("DockitHook"), 0o700)] {
            let attr = try files.attributesOfItem(atPath: file.path)
            XCTAssertEqual((attr[.posixPermissions] as? NSNumber)?.intValue, mode)
        }
        try store.disable(.qoder)
        try store.enable(.qoder, helper: helper)
        try store.receive(event(round: "private-round"), from: .qoder, now: now)
        XCTAssertNotEqual(try store.snapshot(now: now).items.first?.id, row.id)
    }

    func testNoisyMissingMalformedAndOversizeEventsAreIgnored() throws {
        try store.enable(.qoder, helper: helper)
        let old = try Data(contentsOf: qoder)
        for data in [event(type: "idle_prompt"), event(type: "agent_needs_input"), event("PermissionRequest"),
                     event("PostToolUse"), event("SubagentStop"), event(session: ""), event(session: "a\nb"),
                     event(session: String(repeating: "x", count: 257)), Data("{}".utf8), Data([0xff]),
                     event() + Data(repeating: 32, count: AgentEventStore.inputLimit)] {
            try store.receive(data, from: .qoder, now: now)
        }
        XCTAssertEqual(try Data(contentsOf: qoder), old)
        XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
    }

    func testRetryDismissalAndExpiryAreScopedAndDoNotExtendTTL() throws {
        for source in Source.allCases {
            try store.enable(source, helper: helper)
            try store.receive(event(round: "A"), from: source, now: now)
            try store.receive(event(round: "A"), from: source, now: now.addingTimeInterval(120))
        }
        let snapshot = try store.snapshot(now: now.addingTimeInterval(121))
        XCTAssertEqual(snapshot.items.count, 2)
        XCTAssertEqual(Set(snapshot.items.map(\.id)).count, 2)
        let row = try XCTUnwrap(snapshot.items.first { $0.source == .qoder })
        try store.dismiss(row, now: now.addingTimeInterval(180))
        try store.receive(event(round: "A"), from: .qoder, now: now.addingTimeInterval(200))
        XCTAssertEqual(try store.snapshot(now: now.addingTimeInterval(599)).items.map(\.source), [.claude])
        XCTAssertTrue(try store.snapshot(now: now.addingTimeInterval(600)).items.isEmpty)
        XCTAssertFalse(String(decoding: try Data(contentsOf: qoder), as: UTF8.self).contains(row.id))
    }

    func testIndependentTurnsAndReliableCleanup() throws {
        for source in Source.allCases {
            try store.enable(source, helper: helper)
            try store.receive(event(round: "A"), from: source, now: now)
            try store.receive(event("UserPromptSubmit", round: "B"), from: source, now: now)
            XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
            try store.receive(event(round: "B"), from: source, now: now)
            for input in [event("Stop", round: "A"), event("UserPromptSubmit", round: "B"),
                          event("PostToolUse", round: "B"), event("SubagentStop"), event("Stop", session: "other")] {
                try store.receive(input, from: source, now: now)
            }
            XCTAssertEqual(try store.snapshot(now: now).items.count, 1)
            try store.receive(event("Stop", round: "B"), from: source, now: now)
            XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
            try store.receive(event(), from: source, now: now)
            try store.receive(event("SessionEnd"), from: source, now: now)
            XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
        }
        for kind in ["Interrupt", "StopFailure"] {
            try store.receive(event(), from: .claude, now: now)
            try store.receive(event(kind), from: .claude, now: now)
            XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
        }
    }

    func testOverloadAndClockRollback() throws {
        try store.enable(.claude, helper: helper)
        for n in 0..<(AgentEventStore.capacity + 3) {
            try store.receive(event(session: "item-\(n)"), from: .claude, now: now)
        }
        XCTAssertEqual(try store.snapshot(now: now).items.count, AgentEventStore.capacity)
        XCTAssertTrue(try store.snapshot(now: now.addingTimeInterval(-1)).items.isEmpty)
    }

    func testConcurrentHelpersKeepBothSourcesIsolated() throws {
        for source in Source.allCases { try store.enable(source, helper: helper) }
        let messages = (0..<8).map { event(session: "concurrent-\($0)") }
        let target = store
        let time = now
        DispatchQueue.concurrentPerform(iterations: messages.count) { i in
            do { try target.receive(messages[i], from: i.isMultiple(of: 2) ? .qoder : .claude, now: time) }
            catch { XCTFail("Concurrent receipt failed: \(error)") }
        }
        XCTAssertEqual(try store.snapshot(now: now).items.count, 8)
        try store.disable(.claude)
        let snapshot = try store.snapshot(now: now)
        XCTAssertEqual(snapshot.items.count, 4)
        XCTAssertEqual(snapshot.enabled, [.qoder])
    }

    func testSymlinkedTargetsAndUnsafePermissionsFailClosed() throws {
        let files = FileManager.default
        try store.enable(.qoder, helper: helper)
        let original = root.appendingPathComponent("existing")
        try files.moveItem(at: qoder, to: original)
        try files.createSymbolicLink(at: qoder, withDestinationURL: original)
        let before = try Data(contentsOf: original)
        XCTAssertThrowsError(try store.receive(event(), from: .qoder, now: now))
        try store.disable(.qoder)
        XCTAssertEqual(try Data(contentsOf: original), before)
        try files.moveItem(at: original, to: qoder)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: qoder.path)
        XCTAssertThrowsError(try store.receive(event(), from: .qoder, now: now))
        XCTAssertEqual(try Data(contentsOf: qoder), before)
    }

    func testOneDamagedSourceDoesNotBlockAnotherOrRestoreConsent() throws {
        for source in Source.allCases {
            try store.enable(source, helper: helper)
            try store.receive(event(), from: source, now: now)
        }
        let bytes = Data("invalid".utf8)
        try bytes.write(to: qoder)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: qoder.path)
        XCTAssertThrowsError(try store.receive(event(), from: .qoder, now: now))
        let snapshot = try store.snapshot(now: now)
        XCTAssertEqual(snapshot.enabled, [.claude])
        XCTAssertEqual(snapshot.unavailable, [.qoder])
        XCTAssertEqual(snapshot.payload["unavailable"] as? [String], ["qoder"])
        let other = try XCTUnwrap(snapshot.items.first)
        try store.dismiss(other, now: now)
        XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
        XCTAssertEqual(try Data(contentsOf: qoder), bytes)
        try store.enable(.qoder, helper: helper)
        XCTAssertEqual(try store.snapshot(now: now).enabled, Source.allCases)
        XCTAssertTrue(try store.snapshot(now: now).items.isEmpty)
    }

    func testStaleDismissalDoesNotMuteANewerRound() throws {
        try store.enable(.qoder, helper: helper)
        try store.receive(event(round: "A"), from: .qoder, now: now)
        let first = try XCTUnwrap(store.snapshot(now: now).items.first)
        let next = now.addingTimeInterval(0.1) // Two notifications can share a displayed second.
        try store.receive(event(round: "B"), from: .qoder, now: next)
        try store.dismiss(first, now: next)
        let rows = try store.snapshot(now: next).items
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.time, Int(next.timeIntervalSince1970))
    }
}

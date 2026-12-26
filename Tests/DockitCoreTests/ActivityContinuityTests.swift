import Foundation
import XCTest
@testable import DockitCore

final class ActivityContinuityTests: XCTestCase {
    private let fm = FileManager.default
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let limit = 1 << 20
    private var root: URL!
    private var file: URL!

    private let start = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
    private let stop = #"{"type":"event_msg","payload":{"type":"task_complete"}}"#
    private let quota = #"{"type":"event_msg","timestamp":"2027-01-15T08:00:00Z","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":21,"window_minutes":300}}}}"#
    private func call(_ id: String, name: String = "request_user_input") -> String {
        #"{"type":"response_item","payload":{"type":"function_call","name":"\#(name)","call_id":"\#(id)","arguments":"私密内容"}}"#
    }
    private func reply(_ id: String, size: Int = 0) -> String {
        #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"\#(id)","output":"\#(String(repeating: "x", count: size))"}}"#
    }

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("2027/01/15")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("rollout-\(UUID().uuidString).jsonl")
        try Data().write(to: file)
    }
    override func tearDownWithError() throws { try fm.removeItem(at: root) }

    private func append(_ bytes: Data, seconds: TimeInterval = 0) throws {
        let writer = try FileHandle(forWritingTo: file)
        defer { try? writer.close() }
        try writer.seekToEnd()
        try writer.write(contentsOf: bytes)
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(seconds)], ofItemAtPath: file.path)
    }
    private func append(_ row: String, seconds: TimeInterval = 0) throws {
        try append(Data((row + "\n").utf8), seconds: seconds)
    }
    private func sample(_ prior: Activity? = nil, seconds: TimeInterval = 0) -> Activity {
        Activity.recent(in: root, now: now.addingTimeInterval(seconds), previous: prior)
    }

    func testCrossesMegabyteWithoutRereadingHistoryOrRetainingText() throws {
        try append(start)
        try append(call("secret-identifier"))
        try append(call("other", name: "request_permissions"))
        try append(quota)
        var activity = sample()
        XCTAssertEqual(activity.quota?.windows.first?.used, 21)
        let bulk = reply("unrelated", size: 610_000)
        for _ in 0..<3 {
            try append(bulk)
            activity = sample(activity)
            XCTAssertEqual(activity.tasks.first?["waiting"] as? Bool, true)
            XCTAssertLessThanOrEqual(activity.bytesRead, bulk.utf8.count + 1 + 256)
            XCTAssertEqual(activity.quota?.windows.first?.used, 21)
        }
        XCTAssertTrue(sample().tasks.isEmpty, "A cold sample cannot infer a missing start")
        let unchanged = sample(activity)
        XCTAssertEqual(unchanged.bytesRead, 0)
        XCTAssertEqual(unchanged.tasks.count, 1)
        for secret in ["secret-identifier", "私密内容", "xxxxxxxx", file.path] {
            XCTAssertFalse(String(reflecting: activity).contains(secret))
        }
        try append(reply("other"))
        activity = sample(activity)
        XCTAssertEqual(activity.tasks.first?["waiting"] as? Bool, true)
        try append(reply("secret-identifier", size: 240_000))
        activity = sample(activity)
        XCTAssertEqual(activity.tasks.first?["waiting"] as? Bool, false)
        XCTAssertNil(sample(activity, seconds: 181).quota)
        try append(stop)
        XCTAssertTrue(sample(activity).tasks.isEmpty)
    }

    func testHalfWrittenRowsAreReassembledWithoutSavingAnyRawBytes() throws {
        let request = Data(call("split").utf8)
        let split = try XCTUnwrap(request.firstIndex(of: 0xe7)) + 1
        try append(start)
        try append(request.prefix(split))
        let partial = sample()
        XCTAssertEqual(partial.tasks.first?["waiting"] as? Bool, false)
        try append(request.suffix(from: split))
        let complete = sample(partial)
        XCTAssertEqual(complete.tasks.first?["waiting"] as? Bool, true)
        let output = Data(("\n" + reply("split")).utf8)
        try append(output.dropLast())
        let incomplete = sample(complete)
        XCTAssertEqual(incomplete.tasks.first?["waiting"] as? Bool, true)
        try append(output.suffix(1))
        let answered = sample(incomplete)
        XCTAssertEqual(answered.tasks.first?["waiting"] as? Bool, false)
        try append(Data(("\n" + stop).utf8))
        XCTAssertTrue(sample(answered).tasks.isEmpty)
    }

    func testDelayedLineBreakDoesNotSpendTheNextReadBudgetTwice() throws {
        try append(start)
        try append(Data(call("one").utf8))
        var activity = sample()
        let large = Data(("\r\n" + reply("unrelated", size: 630_000)).utf8)
        for _ in 0..<3 {
            try append(large)
            activity = sample(activity)
            XCTAssertEqual(activity.tasks.first?["waiting"] as? Bool, true)
            XCTAssertLessThanOrEqual(activity.bytesRead, large.count + 256)
        }
        try append(Data(("\n" + reply("one")).utf8))
        activity = sample(activity)
        XCTAssertEqual(activity.tasks.first?["waiting"] as? Bool, false)
        XCTAssertLessThan(activity.bytesRead, 512)
        try append("invalid suffix")
        XCTAssertTrue(sample(activity).tasks.isEmpty)
    }

    func testFileReplacementAndTruncationCannotInheritAnActiveTask() throws {
        try append(start)
        try append(call("old"))
        let active = sample()
        let size = try Data(contentsOf: file).count
        try Data(repeating: 0x20, count: size).write(to: file, options: .atomic)
        try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        let replaced = sample(active)
        XCTAssertTrue(replaced.tasks.isEmpty)
        XCTAssertEqual(replaced.bytesRead, size)
        try append("\n" + start)
        let restarted = sample(replaced)
        XCTAssertEqual(restarted.tasks.count, 1)
        try Data("short\n".utf8).write(to: file)
        try fm.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        XCTAssertTrue(sample(restarted).tasks.isEmpty)
    }

    func testInPlaceRegrowthRequiresAMatchingBoundaryAndDropsOldQuota() throws {
        try append(start)
        try append(quota)
        try append(call("old"))
        try append(reply("other", size: 1024))
        let old = sample()
        XCTAssertEqual(old.tasks.count, 1)
        let writer = try FileHandle(forWritingTo: file)
        try writer.truncate(atOffset: 0)
        try writer.write(contentsOf: Data(repeating: 0x20, count: 2048))
        try writer.close()
        try append(call("new"))
        let rewritten = sample(old)
        XCTAssertTrue(rewritten.tasks.isEmpty)
        XCTAssertNil(rewritten.quota)
    }

    func testGapDropsOldStateAndIgnoresEventShapedFragmentAtCutoff() throws {
        try append(start)
        try append(quota)
        try append(call("old"))
        let active = sample()
        let fake = start + "\n" + call("unconfirmed") + "\n"
        let tail = fake + String(repeating: "x", count: limit - fake.utf8.count)
        try append(Data(("unobserved partial line" + tail).utf8))
        let gap = sample(active)
        XCTAssertEqual(gap.bytesRead, limit)
        XCTAssertTrue(gap.tasks.isEmpty)
        XCTAssertNil(gap.quota)
        try append("\n" + start)
        let recovered = sample(gap)
        XCTAssertEqual(recovered.tasks.first?["waiting"] as? Bool, false)
        try append(call("again"))
        let waiting = sample(recovered)
        XCTAssertEqual(waiting.tasks.first?["waiting"] as? Bool, true)
        try append(stop.replacingOccurrences(of: "task_complete", with: "turn_aborted"))
        XCTAssertTrue(sample(waiting).tasks.isEmpty)
    }

    func testExpiredStateDoesNotBridgeATenMinutePause() throws {
        try append(start)
        try append(call("old"))
        let active = sample()
        XCTAssertTrue(sample(active, seconds: 601).tasks.isEmpty)
        try append(reply("other"), seconds: 602)
        XCTAssertTrue(sample(active, seconds: 602).tasks.isEmpty)
    }

    func testOnlyTheSixteenMostRecentRegularFilesAreRead() throws {
        let dir = file.deletingLastPathComponent()
        let bytes = Data((start + "\n").utf8)
        var ids: [String] = []
        for i in 0..<19 {
            let id = UUID().uuidString.lowercased()
            ids.append(id)
            let url = dir.appendingPathComponent("rollout-\(id).jsonl")
            try bytes.write(to: url)
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-Double(i))], ofItemAtPath: url.path)
        }
        let link = dir.appendingPathComponent("rollout-\(UUID().uuidString).jsonl")
        try fm.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("rollout-\(ids[0]).jsonl"))
        let result = sample()
        XCTAssertEqual(result.tasks.compactMap { $0["id"] as? String }, Array(ids.prefix(16)))
        XCTAssertEqual(result.bytesRead, 16 * bytes.count)
    }

    func testNonBlockingQuestionsAndEmptyCallIDsNeverShowAWait() {
        let text = [start, call("async", name: "request_user_input_async"), call("")].joined(separator: "\n")
        let result = Activity.inspect(Data(text.utf8), now: now)
        XCTAssertTrue(result.active)
        XCTAssertFalse(result.waiting)
    }
}

import Foundation
import XCTest
@testable import DockitCore

final class SignalTests: XCTestCase {
    private let start = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
    private let wait = #"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input","call_id":"c","arguments":"private text"}}"#
    private let done = #"{"type":"event_msg","payload":{"type":"task_complete"}}"#
    private let now = Date(timeIntervalSince1970:1_800_000_000)

    func testOutstandingRequestsRequireAMatchingOutput() {
        func inspect(_ rows: String...) -> Activity.Tail {
            Activity.inspect(Data(rows.joined(separator:"\n").utf8))
        }
        let output = #"{"type":"response_item","payload":{"type":"function_call_output","call_id":"c"}}"#
        XCTAssertFalse(inspect(wait).waiting)
        XCTAssertTrue(inspect(start,wait).waiting)
        XCTAssertTrue(inspect(start,wait,output.replacingOccurrences(of:"\"c\"",with:"\"d\"")).waiting)
        XCTAssertFalse(inspect(start,wait,output).waiting)
        XCTAssertTrue(inspect(start,wait,output).active)
        XCTAssertFalse(inspect(start,wait,done).active)
        XCTAssertFalse(inspect(start,wait,done,start).waiting)
    }
    func testEventQuotaIsBoundedByTimestampAndBucket() {
        let stamp = ISO8601DateFormatter().string(from:now)
        let row = """
        {"type":"event_msg","timestamp":"\(stamp)","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":23.5,"window_minutes":300,"resets_at":1800003000},"secondary":{"used_percent":7,"window_minutes":10080}}}}
        """
        let sample = Activity.inspect(Data(row.utf8),now:now).quota
        XCTAssertEqual(sample?.windows.map(\.used),[23.5,7])
        XCTAssertEqual(sample?.windows.first?.resets?.timeIntervalSince1970,1_800_003_000)
        XCTAssertNil(Activity.inspect(Data(row.utf8),now:now.addingTimeInterval(181)).quota)
        XCTAssertNil(Activity.inspect(Data(row.replacingOccurrences(of:"codex",with:"other").utf8),now:now).quota)
    }
    func testRolloutsContainNoArgumentsAndExpire() throws {
        let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        let dir = folder.appendingPathComponent(formatter.string(from:Date()))
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:folder) }
        let file = dir.appendingPathComponent("rollout-\(UUID().uuidString).jsonl")
        try Data((start+"\n"+wait).utf8).write(to:file)
        let activity = Activity.recent(in:folder)
        let tasks = Activity.recent(in:folder, previous:activity).tasks
        XCTAssertEqual(tasks.count,1)
        XCTAssertEqual(tasks[0]["waiting"] as? Bool,true)
        XCTAssertFalse(String(describing:tasks).contains("private text"))
        XCTAssertTrue(Activity.recent(in:folder,now:Date().addingTimeInterval(602),previous:activity).tasks.isEmpty)
    }
    func testBuildBatchCannotCrossRelaunchOrPersistForever() {
        func parse(_ phase:String, _ count:Int, offset:Double=0, since:Double = -5) -> IDEBuild? {
            let record = """
            {"id":"\(UUID().uuidString)","phase":"\(phase)","count":\(count),"started":1799999999000,"updated":1800000000000}
            """
            return IDEBuild.parse(Data(record.utf8),launch:now.addingTimeInterval(since),now:now.addingTimeInterval(offset))
        }
        XCTAssertEqual(parse("running",2)?.count,2)
        XCTAssertNil(parse("running",0))
        XCTAssertNil(parse("running",1,since:3))
        XCTAssertNil(parse("failed",1))
        XCTAssertEqual(parse("failed",0,offset:200)?.phase,.failed)
        XCTAssertNil(parse("failed",0,offset:1801))
        XCTAssertNil(parse("cancelled",0,offset:16))
        XCTAssertNil(parse("succeeded",0,offset:16))
        XCTAssertNil(parse("running",1,offset:14400))
    }
}

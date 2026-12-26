import XCTest
@testable import DockitCore

final class DecisionTests: XCTestCase {
    private let input = Context(front:"Xcode",mode:"dev",candidates:[
        .init("tab-68","tab","Docs"), .init("tab-21","tab","Review by 3"),
        .init("local-app-id","app.failed","Xcode",target:"run.local-secret")
    ])
    private var fixture: [[String:Any]] { [
        ["type":"predicate", "name":"urgent_1", "probability":0.96],
        ["type":"predicate", "name":"action_0", "probability":0.25],
        ["type":"predicate", "name":"urgent_0", "probability":0.10],
        ["type":"choice","name":"mode","choice":"focus","confidence":0.6],
        ["type":"predicate", "name":"action_1", "probability":0.94],
        ["type":"predicate", "name":"action_2", "probability":0.05],
        ["type":"predicate", "name":"urgent_2", "probability":0.02],
        ["type":"score","name":"priority_0","score":1.9],
        ["type":"score","name":"priority_2","score":0.02],
        ["type":"score","name":"priority_1","score":2.77],
        ["type":"choice","name":"when_0","choice":"inbox","confidence":0.95],
        ["type":"choice","name":"when_1","choice":"immediate","confidence":0.95],
        ["type":"choice","name":"when_2","choice":"pause","confidence":0.95]
    ] }
    private func parse(_ answers: [[String:Any]]) throws -> Decision {
        try Intelligence.parse(JSONSerialization.data(withJSONObject:["answers":answers]),context:input)
    }
    func testWidgetDeadlineIsLocal() throws {
        let raw = #"{"id":"ship","name":"Review","value":"Waiting","bundleID":"com.example.chat","signal":"needsInput","deadlineUnix":1999977621}"#
        let item = try XCTUnwrap(Widget.parse(Data(raw.utf8)))
        XCTAssertEqual(item.deadlineUnix, 1999977621)
        XCTAssertNil(Widget.parse(Data(raw.replacingOccurrences(of:"1999977621",with:"1999977621000").utf8)))
        XCTAssertNil(Widget.parse(Data(#"{"id":"x","name":"X","value":"1","deadlineUnix":1999977621}"#.utf8)))
        let input = Context(front:"Mail",mode:"all",candidates:[
            .init("widget-ship","app.needsInput","Review",target:item.bundleID,deadlineUnix:item.deadlineUnix)
        ])
        let request = try Intelligence.request(key:"fixture",context:input)
        let body = String(decoding:try XCTUnwrap(request.httpBody),as:UTF8.self)
        XCTAssertFalse(body.contains("1999977621"))
        XCTAssertFalse(body.contains("deadlineUnix"))
    }
    func testDecisionsRequest() throws {
        let req = try Intelligence.request(key:"fixture-secret",context:input)
        XCTAssertEqual(req.url?.absoluteString,"https://api.openai.com/v1/decisions")
        XCTAssertEqual(req.httpMethod,"POST")
        let data = try XCTUnwrap(req.httpBody)
        let raw = String(decoding:data,as:UTF8.self)
        for tag in ["fixture-secret","local-app-id","run.local-secret","tab-21"] {
            XCTAssertFalse(raw.contains(tag))
        }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual(body["model"] as? String,"gpt-6-luna")
        XCTAssertTrue(raw.contains("input_json"))
        let names = try XCTUnwrap(body["questions"] as? [[String:Any]]).compactMap { $0["name"] as? String }
        XCTAssertEqual(Set(names).count,13)
        XCTAssertTrue(names.contains("action_1"))
    }
    func testRouteAndLocalIdentity() throws {
        let d = try parse(fixture)
        XCTAssertEqual(d.mode,"dev")
        XCTAssertEqual(d.attention.map(\.lane),["later","now","quiet"])
        XCTAssertEqual(d.attention[1].item.id,"tab-21")
        XCTAssertEqual(d.attention[0].item.target,"run.local-secret")
    }
    func testUrgencyAloneNeverInterrupts() throws {
        var rows = fixture
        rows[4]["probability"] = 0.1
        rows[3]["confidence"] = 0.9
        let d = try parse(rows)
        XCTAssertEqual(d.mode,"focus")
        XCTAssertEqual(d.attention[1].lane,"later")
        rows[4] = ["type":"refusal","name":"action_1"]
        XCTAssertEqual(try parse(rows).attention[1].lane,"later")
    }
    func testImpactIsNeitherUrgencyNorConfidence() throws {
        var rows = fixture
        rows[8]["score"] = 3
        let d = try parse(rows)
        XCTAssertEqual(d.attention[2].priority, 3)
        XCTAssertEqual(d.attention[2].lane, "quiet")
        XCTAssertTrue(d.attention[1].actionable)
        rows[9] = ["type":"refusal","name":"priority_1"]
        let refused = try parse(rows).attention[1]
        XCTAssertFalse(refused.actionable)
        XCTAssertEqual(refused.lane, "later")
        rows[9] = ["type":"score","name":"priority_1","score":3.1]
        XCTAssertThrowsError(try parse(rows))
    }
    func testNoInterruptForCompletionsOrCurrentTab() throws {
        let data = try JSONSerialization.data(withJSONObject:["answers":fixture])
        for kind in ["app.completed","tab.active"] {
            let context = Context(front:"Browser",mode:"dev",candidates:[
              .init("0","tab","ref"), .init("1",kind,"Test"), .init("2","tab","ref")])
            let n = try Intelligence.parse(data,context:context).attention[1]
            XCTAssertFalse(n.actionable)
            XCTAssertEqual(n.lane,"quiet")
        }
    }
    func testOverlayRequiresAppAndProgress() {
        let item = #"{"id":"build","name":"IDEA","value":"Build","presentation":"overlay","bundleID":"com.jetbrains.intellij","progress":63}"#
        XCTAssertNotNil(Widget.parse(Data(item.utf8)))
        for field in ["bundleID","progress"] {
            XCTAssertNil(Widget.parse(Data(item.replacingOccurrences(of:field,with:"missing").utf8)))
        }
    }
    func testBadOutput() {
        var rows = fixture
        rows[4]["name"] = "action_9"
        XCTAssertThrowsError(try parse(rows))
        rows[4] = rows[2]
        XCTAssertThrowsError(try parse(rows))
        rows = fixture
        rows[2]["probability"] = 1.01
        XCTAssertThrowsError(try parse(rows))
        XCTAssertThrowsError(try parse([]))
    }
    func testTriggerBudget() {
        var gate = DecisionGate()
        let now = Date()
        let updated = Context(front:"Chrome",mode:"dev",candidates:input.candidates.reversed())
        XCTAssertTrue(gate.start(input,now:now))
        XCTAssertFalse(gate.start(updated,now:now.addingTimeInterval(1)))
        XCTAssertFalse(gate.start(input,now:now.addingTimeInterval(10)))
        XCTAssertTrue(gate.start(updated,now:now.addingTimeInterval(11)))
        gate.retry(now:now.addingTimeInterval(12))
        XCTAssertFalse(gate.start(input,now:now.addingTimeInterval(16)))
        XCTAssertTrue(gate.start(updated,now:now.addingTimeInterval(16),manual:true))
    }
    func testNotificationRequiresSourceAndLength() {
        let raw = #"{"id":"chat","name":"Chat","value":"1","bundleID":"com.example.chat","notificationTitle":"Please review"}"#
        XCTAssertNotNil(Widget.parse(Data(raw.utf8)))
        XCTAssertNil(Widget.parse(Data(raw.replacingOccurrences(of:"Please review",with:String(repeating:"a",count:101)).utf8)))
        XCTAssertNil(Widget.parse(Data(raw.replacingOccurrences(of:"bundleID",with:"missing").utf8)))
    }
}

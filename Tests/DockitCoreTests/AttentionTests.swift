import XCTest
@testable import DockitCore

final class AttentionTests: XCTestCase {
    private let page = Tab(id: 15, title: "Approve deploy", active: false, token: UUID())
    private let reference = Tab(id: 44, title: "Grid layout", active: true, token: UUID())
    private let task = UUID().uuidString.lowercased()
    private let failed = IDEBuild(id: UUID(), phase: .failed, count: 1, started: 0, updated: 12)

    private func input(_ titles: Bool? = true, _ apps: Bool = true, codex: Bool = true,
                       automatic: Bool? = true, front: String = "chrome") -> Context {
        let browser = Snapshot([page, reference], automatic: automatic, total: 2)
        let policy = SourcePolicy(titles: titles, apps: apps, codex: codex)
        return policy.context(front: "Browser", frontID: front, mode: "dev", browser: browser, tasks: [
            ["waiting":true, "id":task, "title":"Secret name", "command":"Private command"],
            ["waiting":true, "id":"not-an-id"],
            ["waiting":false, "id":UUID().uuidString]
        ], build: failed, widgets: [])
    }
    private func result(_ c: Context, quiet: Bool = false) -> Decision {
        let notices = c.candidates.map { item in
            Decision.Notice(item:item, lane:quiet ? "quiet" : "now", reason:"", priority:2, actionable:!quiet, delivery:.pause)
        }
        return Decision(mode:c.mode,attention:notices)
    }
    private func response(_ timing: String?, confidence: Double = 1, urgent: Double = 1,
                          action: Double = 1, priority: Double = 2) throws -> Decision.Notice {
        let question: [String:Any]
        if let timing {
            question = ["type":"choice","name":"when_0","choice":timing,"confidence":confidence]
        } else {
            question = ["type":"refusal","name":"when_0"]
        }
        let answers: [[String:Any]] = [
            question,
            ["type":"choice","name":"mode","choice":"dev","confidence":1],
            ["type":"predicate","name":"urgent_0","probability":urgent],
            ["type":"predicate","name":"action_0","probability":action],
            ["type":"score","name":"priority_0","score":priority]
        ]
        let body = try JSONSerialization.data(withJSONObject:["answers":answers])
        return try Intelligence.parse(body, context:input(true,false)).attention[0]
    }

    func testObservationIsIndependentOfCloudConsent() {
        XCTAssertEqual(input(nil,false,automatic:nil).candidates.count,1)
        XCTAssertEqual(input(nil,false,automatic:false).candidates.count,1)
        for flag in [nil,false] as [Bool?] {
            let c = input(flag,false)
            XCTAssertEqual(c.candidates.count,0)
            XCTAssertTrue(c.work.payload.isEmpty)
        }
        XCTAssertTrue(input(false,false,automatic:false).candidates.isEmpty)
        XCTAssertEqual(input(false,true).candidates.map(\.kind),["app.needsInput","app.failed"])
        XCTAssertEqual(input(false,true,codex:false).candidates.map(\.kind),["app.failed"])
        XCTAssertNil(input(false,true,codex:false).work.running)
        XCTAssertEqual(input(true,false,front:"idea").candidates.count,2)
    }

    func testNoIdentifiersOrTaskTextInDecisionsBody() throws {
        let c = input()
        XCTAssertEqual(c.work.page,reference.title)
        XCTAssertEqual(c.work.running,1)
        XCTAssertEqual(c.candidates.count,3)
        let request = try Intelligence.request(key:"test-key",context:c,moment:.engaged)
        let data = try XCTUnwrap(request.httpBody)
        let raw = String(decoding:data,as:UTF8.self)
        for hidden in [task, failed.id.uuidString, "Secret name", "Private command", "test-key", page.token!.uuidString, "local.idea.", "tab-", "not-an-id"] {
            XCTAssertFalse(raw.contains(hidden),hidden)
        }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let questions = try XCTUnwrap(body["questions"] as? [[String:Any]])
        XCTAssertEqual(questions.count,13)
        let choice = try XCTUnwrap(questions.first { $0["name"] as? String == "when_0" })
        XCTAssertEqual((choice["choices"] as? [[String:String]])?.compactMap { $0["value"] }, Delivery.allCases.map(\.rawValue))
        let messages = try XCTUnwrap(body["input"] as? [[String:Any]])
        let content = try XCTUnwrap(messages.first?["content"] as? [[String:Any]])
        let payload = try XCTUnwrap(content.first?["data"] as? [String:Any])
        XCTAssertEqual(payload["moment"] as? String,"engaged")
        XCTAssertEqual((payload["events"] as? [[String:Any]])?.compactMap { $0["title"] as? String },["Codex","IntelliJ IDEA",page.title])
        XCTAssertEqual((payload["work"] as? [String:Any])?["activeTabTitle"] as? String,reference.title)
    }

    func testDeliveryRefusalsAndConfidence() throws {
        for t in [nil, "inbox"] as [String?] {
            XCTAssertFalse(try response(t).actionable)
            XCTAssertEqual(try response(t).lane,"later")
        }
        XCTAssertEqual(try response("immediate",confidence:0.69).delivery,.inbox)
        XCTAssertEqual(try response("immediate",urgent:0.79).lane,"later")
        XCTAssertEqual(try response("pause",urgent:0.64).lane,"now")
        XCTAssertEqual(try response("pause",urgent:0.64,priority:1.49).lane,"later")
        XCTAssertEqual(try response("change",urgent:0.21,priority:1.5).lane,"now")
        XCTAssertEqual(try response("change",urgent:0.1).delivery,.change)
        XCTAssertEqual(try response("pause",action:0.84).lane,"later")
        XCTAssertThrowsError(try response("later"))
        XCTAssertThrowsError(try response("pause",confidence:1.01))
    }

    func testWorkMomentsAndTimeBoundaries() {
        func beat(_ key: Double, _ change: Double = 30, pointer: Double = 40, available: Bool = true) -> WorkMoment {
            WorkMoment.classify(sinceInput:key,sinceMovement:pointer,sinceSwitch:change,available:available)
        }
        XCTAssertEqual(beat(0,0,available:false),.away)
        XCTAssertEqual(beat(90,0,pointer:90),.away)
        XCTAssertEqual(beat(30,1.49),.switching)
        XCTAssertEqual(beat(3.99,2),.engaged)
        XCTAssertEqual(beat(4,2),.transition)
        XCTAssertEqual(beat(5,10),.working)
        XCTAssertEqual(beat(6),.pause)
        XCTAssertEqual(beat(91,pointer:15),.pause)
    }

    func testAVisitExpiresWithTheDocumentOrConnection() {
        var visits = BrowserVisits()
        let s = Snapshot([reference], automatic:true)
        XCTAssertFalse(visits.observe(s,chromeFront:true,now:0))
        XCTAssertFalse(visits.observe(s,chromeFront:false,now:2))
        XCTAssertFalse(visits.observe(s,chromeFront:true,now:3))
        XCTAssertTrue(visits.observe(s,chromeFront:true,now:5))
        XCTAssertFalse(visits.observe(s,chromeFront:true,now:6))
        let policy = SourcePolicy(titles:true,apps:false,codex:false)
        func make(_ snapshot: Snapshot) -> Context {
            policy.context(front:"IDE",frontID:"idea",mode:"dev",browser:snapshot,tasks:[],build:nil,widgets:[],seen:visits.seen)
        }
        XCTAssertTrue(make(s).candidates.isEmpty)
        let next = Tab(id:reference.id,title:reference.title,active:false,token:UUID())
        XCTAssertFalse(next.matches(reference))
        XCTAssertEqual(make(Snapshot([next],connection:s.connection,automatic:true)).candidates.count,1)
        visits.observe(nil,chromeFront:false,now:8)
        XCTAssertTrue(visits.seen.isEmpty)
        XCTAssertEqual(make(s).candidates.count,1)
    }

    func testBatchesCoverAllTabsOnceThenOnlyNewEvidence() throws {
        let tabs = (1...256).map { Candidate("tab-\($0)","tab","Reference \($0)") }
        let urgent = Candidate("z","app.failed","IDE")
        let c = Context(front:"Test",mode:"dev",candidates:tabs+[urgent,urgent])
        var b = DecisionBoard()
        var sent = Set<String>(), batches = 0
        while let batch = b.batch(c,manual:false) {
            if batches == 0 { XCTAssertTrue(batch.candidates.contains(urgent)) }
            batches += 1
            XCTAssertLessThanOrEqual(batch.candidates.count,32)
            XCTAssertTrue(sent.isDisjoint(with:batch.candidates.map(\.id)))
            sent.formUnion(batch.candidates.map(\.id))
            XCTAssertTrue(b.accept(result(batch,quiet:true),from:batch,live:c))
            if batches > 9 { XCTFail();break }
        }
        XCTAssertEqual(batches,9)
        XCTAssertEqual(sent.count,257)
        XCTAssertEqual(b.countPending(c),0)
        XCTAssertNil(b.batch(c,manual:false,allowEmpty:true))
        let manual = try XCTUnwrap(b.batch(c,manual:true))
        XCTAssertEqual(manual.candidates.count,96)
        let data = try XCTUnwrap(Intelligence.request(key:"x",context:manual).httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertEqual((body["questions"] as? [Any])?.count,385)
        XCTAssertThrowsError(try Intelligence.request(key:"x",context:c))
        let next = Context(front:"Other",mode:c.mode,candidates:tabs+[Candidate("new","tab","Question")])
        XCTAssertEqual(b.prune(next),[urgent.id])
        XCTAssertEqual(b.batch(next,manual:false)?.candidates.map(\.id),["new"])
    }

    func testNoResultAfterRevocationOrWorkChange() {
        let c = input(), same = c.candidates[0]
        let elsewhere = Context(front:"Finder",mode:"dev",candidates:c.candidates,work:c.work)
        var b = DecisionBoard()
        XCTAssertFalse(b.accept(result(c),from:c,live:elsewhere))
        XCTAssertTrue(b.notices.isEmpty)
        let partial = Context(front:c.front,mode:c.mode,candidates:[same],work:c.work)
        XCTAssertTrue(b.accept(result(c),from:c,live:partial))
        XCTAssertEqual(b.notices.map(\.item),[same])
        XCTAssertEqual(b.countPending(elsewhere),3)
        let empty = Context(front:c.front,mode:c.mode,candidates:[],work:c.work)
        XCTAssertEqual(b.prune(empty),[same.id])
        XCTAssertFalse(b.accept(result(c),from:c,live:empty))
        XCTAssertTrue(b.notices.isEmpty)
    }

    func testRecentPagesAndConfirmedBlockersGoFirst() throws {
        let policy = SourcePolicy(titles:true,apps:true,codex:false)
        let tabs = (1...100).reversed().map { Tab(id:$0, title:"Page \($0)", token:UUID()) }
        let snapshot = Snapshot(tabs, automatic:true)
        let full = policy.context(front:"IDE",frontID:"idea",mode:"dev",browser:snapshot,tasks:[],build:failed,widgets:[])
        let first = Context(front:"Original",mode:"dev",candidates:full.candidates.filter { $0.kind == "app.failed" })
        var board = DecisionBoard()
        XCTAssertTrue(board.accept(result(first),from:first,live:first))
        let batch = try XCTUnwrap(board.batch(full,manual:false))
        XCTAssertEqual(batch.candidates.count,32)
        XCTAssertTrue(batch.candidates.contains(first.candidates[0]))
        XCTAssertEqual(batch.candidates.compactMap(\.tab?.id).sorted(), Array(70...100))
        let json = try XCTUnwrap(Intelligence.request(key:"test",context:batch).httpBody)
        XCTAssertFalse(String(decoding:json,as:UTF8.self).contains("tabOrder"))
    }

    func testSuccessReceiptIsBoundToTheBrowserSession() {
        var visits = BrowserVisits()
        let s = Snapshot([page],automatic:true)
        visits.observe(s,chromeFront:false,now:0)
        visits.confirmed(token:page.token!,connection:UUID())
        XCTAssertTrue(visits.seen.isEmpty)
        visits.confirmed(token:page.token!,connection:s.connection)
        XCTAssertTrue(visits.seen.contains(page.token!))
        visits.observe(Snapshot([page],automatic:true),chromeFront:true,now:1)
        XCTAssertTrue(visits.seen.isEmpty)
    }

    func testBudgetSurvivesDiscardAndRefills() {
        var gate = DecisionGate()
        let base = Date(), c = input()
        for i in 0..<24 {
            XCTAssertTrue(gate.start(c,now:base.addingTimeInterval(Double(5*i))))
            gate.discard()
            XCTAssertFalse(gate.start(c,now:base.addingTimeInterval(Double(5*i)+4.99)))
        }
        XCTAssertTrue(gate.limited(at:base.addingTimeInterval(599)))
        XCTAssertFalse(gate.start(c,now:base.addingTimeInterval(140)))
        XCTAssertTrue(gate.start(c,now:base.addingTimeInterval(141),manual:true))
        gate.discard()
        XCTAssertTrue(gate.start(c,now:base.addingTimeInterval(600)))
    }
}

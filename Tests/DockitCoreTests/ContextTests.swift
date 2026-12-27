import XCTest
@testable import DockitCore

final class ContextTests: XCTestCase {
    let now = 1_810_000_000.0
    let shop = "/Users/test/work/Shop", pay = "/Users/test/private/Payment"
    func frame(_ root: String, _ time: Double, _ line: Int, file: String = "src/Checkout.kt") -> IDEFrame {
        let v = IDEFrame.View(root: root, file: file, first:line-5, last:line+8, caret:line,
                              lines:400, click:line, clickedAt:time*1000)
        return IDEFrame(pid:91, at:time*1000, activityAt:time*1000, open:[root], view:v)
    }
    func session() -> ProjectTracker {
        var t = ProjectTracker()
        for (root, time, line) in [(shop,now-56,143),(pay,now-45,110),(shop,now-1,143)] {
            _ = t.observe(frame(root,time,line), now:time, fingerprint:{ _ in "localPrint" })
        }
        return t
    }

    func testFrameRequiresLiveProcessFreshnessAndBoundedFile() throws {
        func decode(_ file: String = "dir/main.swift", pid: Int = 91, time: Double = 0) -> IDEFrame? {
            let raw = #"{"pid":91,"at":1810000000000,"activityAt":0,"open":["/Users/a"],"view":{"root":"/Users/a","file":"\#(file)","lines":9,"first":1,"last":8,"caret":2,"click":0,"clickedAt":0}}"#
            return IDEFrame.decode(Data(raw.utf8),pid:pid,now:now+time)
        }
        XCTAssertNotNil(decode())
        XCTAssertNil(decode(pid:90))
        XCTAssertNil(decode(time:7))
        XCTAssertNil(decode(time:-1))
        XCTAssertNil(decode("../../private"))
        XCTAssertNil(decode("/etc/hosts"))
        XCTAssertFalse(IDEFrame.validRoot("/a/../../tmp"))
    }

    func testPreferenceAndRegionLearningWithoutPlaintextTrail() throws {
        var t = session()
        XCTAssertEqual(t.history.favorites(now), [shop,pay])
        XCTAssertEqual(t.history.rank(t.trail,now:now).first?.root,pay)
        XCTAssertEqual(t.trail.last?.line,143)
        let data = try JSONEncoder().encode(t.history)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("Checkout.kt"))
        XCTAssertEqual(try JSONDecoder().decode(ProjectHistory.self,from:data).favorites(now),[shop,pay])
        XCTAssertFalse(t.observe(frame(shop,now-1,143),now:now,fingerprint:{_ in "localPrint"}))
        _ = t.observe(frame(shop,now,204),now:now,fingerprint:{_ in "localPrint"})
        XCTAssertTrue(t.history.rank(t.trail,now:now).isEmpty)
        t.prune(now + 181)
        XCTAssertTrue(t.trail.isEmpty)
        XCTAssertFalse(t.history.known.isEmpty)
    }
    func testScopedDecisionAndRefusal() throws {
        let t = session(), matches = t.history.rank(t.trail,now:now)
        let req = try ProjectAdvice.request(key:"fixture-only", trail:t.trail, options:matches, now:now)
        XCTAssertEqual(req.url?.absoluteString,"https://api.openai.com/v1/decisions")
        let text = String(decoding: try XCTUnwrap(req.httpBody), as: UTF8.self)
        for forbidden in ["Users","Shop","Payment","Checkout.kt","localPrint","fixture-only"] {
            XCTAssertFalse(text.contains(forbidden))
        }
        XCTAssertTrue(text.contains("143"))
        func choose(_ id: String, _ c: Double = 0.93, _ p: Double = 0.91) -> ProjectMatch? {
            let json = #"{"answers":[{"name":"show","type":"predicate","probability":\#(p)},{"name":"next","type":"choice","choice":"\#(id)","confidence":\#(c)}]}"#
            return ProjectAdvice.select(Data(json.utf8),from:matches)
        }
        XCTAssertEqual(choose("t0")?.root,pay)
        XCTAssertNil(choose("t1"))
        XCTAssertNil(choose("none"))
        XCTAssertNil(choose("t0",0.5))
        XCTAssertNil(choose("t0",0.95,0.4))
        XCTAssertNil(choose("t0",1.1))
        XCTAssertNil(ProjectAdvice.select(Data("{}".utf8),from:matches))
    }

    func testCodexWindowPrecedenceAndExpiry() throws {
        let date = Date(timeIntervalSince1970:now)
        let value = try XCTUnwrap(UsageSnapshot.codex(["rateLimitsByLimitId":[
            "codex":["primary":["usedPercent":78.0,"windowDurationMins":10080],
                     "secondary":["usedPercent":33.0,"windowDurationMins":300,"resetsAt":now+1]],
            "spark":["primary":["usedPercent":10.0,"windowDurationMins":60]]]],now:date))
        XCTAssertEqual(value.accountWindow(at:date)?.used,33)
        XCTAssertEqual(value.accountWindow(at:date.addingTimeInterval(2))?.used,78)
        XCTAssertNil(value.accountWindow(at:date.addingTimeInterval(181)))
        XCTAssertNil(UsageSnapshot.codex(["rateLimits":["limitId":"other",
            "primary":["usedPercent":10.0,"windowDurationMins":300]]],now:date)?.accountWindow(at:date))
    }

    func testMixedLimitBucketsAndMalformedFields() throws {
        let raw = #"{"rateLimitsByLimitId":{"model":{"primary":{"usedPercent":2,"windowDurationMins":300}}},"rateLimits":{"limitId":"codex","primary":{"usedPercent":52,"windowDurationMins":300}}}"#
        let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String:Any])
        XCTAssertEqual(UsageSnapshot.codex(parsed)?.accountWindow()?.used,52)
        let malformed = ["rateLimits":["primary":["usedPercent":true,"windowDurationMins":300]]] as [String:Any]
        XCTAssertNil(UsageSnapshot.codex(malformed))
    }
    func testQoderOnlyAcceptsMemberScopedActiveQuota() throws {
        let team = try XCTUnwrap(QoderTeam(organization:"org_a",member:"member_b"))
        XCTAssertNil(QoderTeam(organization:"../x",member:"b"))
        let request = try XCTUnwrap(team.request(key:"test"))
        XCTAssertEqual(request.url?.absoluteString,"https://api.qoder.com/v1/organizations/org_a/members/member_b/quota")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Bearer test")
        XCTAssertNil(team.request(key:"test\ninjected"))
        let source = #"{"userId":"member_b","status":"active","totalQuota":{"quotaSummary":{"unit":"credits","usedValue":300,"limitValue":1200}},"nextResetAt":"2099-05-01T00:00:00.000Z"}"#
        XCTAssertEqual(team.read(Data(source.utf8))?.percent,75)
        for (find,replacement) in [("member_b","other"),("active","restricted"),("1200","-1"),("1200","0"),
                                    ("credits","tokens"),("2099","2000"),("300","-200")] {
            XCTAssertNil(team.read(Data(source.replacingOccurrences(of:find,with:replacement).utf8)))
        }
    }
    func testQoderAccessibleReadingRequiresAnExplicitLabel() {
        XCTAssertEqual(QoderBalance.visible("Plan Credits Used: 250 / 1,000")?.percent,75)
        XCTAssertEqual(QoderBalance.visible("已使用积分 830/830")?.percent,0)
        XCTAssertEqual(QoderBalance.visible("剩余积分：25%")?.percent,25)
        for v in ["84%", "10/40", "Add-on Credits Used 10/40", "已用积分 5/0", "Plan Credits Used -1/99", "Credits Remaining 101%"] {
            XCTAssertNil(QoderBalance.visible(v))
        }
    }
    func testVisibleChatNeverResolvesDuplicateOrPreview() throws {
        var tracker = ChatPreference()
        let mentioned = try XCTUnwrap(VisibleChat(title:"支付联调",selected:false,mentioned:true,unread:false))
        let seen = try XCTUnwrap(VisibleChat(title:"风控项目",selected:true,mentioned:false,unread:false))
        XCTAssertNil(VisibleChat(title:"小王：消息正文",selected:false,mentioned:false,unread:true))
        XCTAssertNil(tracker.observe([mentioned,mentioned],project:shop,foreground:false,now:now))
        XCTAssertNil(tracker.observe([seen],project:shop,foreground:true,now:now))
        XCTAssertEqual(tracker.observe([seen],project:shop,foreground:false,now:now+5),seen)
        XCTAssertEqual(tracker.observe([seen,mentioned],project:shop,foreground:false,now:now+6),mentioned)
        XCTAssertNil(tracker.observe([],project:shop,foreground:false,now:now+8))
    }
    func testMainProcessAndFamilyMemoryAreDifferent() {
        var meter = Monitor()
        meter.sample("42 1 1.0 1048576 IDE\n61 42 0.1 1048576 child",apps:[42:("idea","IDE")],cores:4)
        XCTAssertEqual(meter.residentByPID[42],1)
        XCTAssertEqual(meter.appMemory["idea"],2)
        meter.sample("",apps:[:],cores:4)
        XCTAssertNil(meter.residentByPID[42])
    }
}

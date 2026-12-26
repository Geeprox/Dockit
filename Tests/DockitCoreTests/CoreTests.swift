import XCTest
@testable import DockitCore

final class CoreTests: XCTestCase {
    func testLoadDebounceAndProcessFamily() {
        let ps = " 100 1 50.0 1048576 /Apps/Chrome\n 44 100 56.8 262144 /Browser Helper\n 401 1 20 50 Other"
        var meter = Monitor()
        for n in 1...3 {
            meter.sample(ps, apps:[100:("chrome","Chrome")],cores:4)
            XCTAssertEqual(meter.hot,n == 3 ? ["chrome"] : [])
        }
        XCTAssertEqual(meter.cpu,31.7,accuracy:0.01)
        XCTAssertEqual(meter.top.first?.mem,1.25)
        XCTAssertEqual(meter.top.first?.name,"Chrome")
        meter.sample("100 1 1.0 14 Chrome",apps:[100:("chrome","Chrome")],cores:4)
        XCTAssertTrue(meter.hot.isEmpty)
    }
    func testMemorySpikeWithoutCPU() {
        var meter = Monitor()
        for _ in 1...3 { meter.sample("10 1 0.1 4200000 Fire",apps:[:],cores:2) }
        XCTAssertEqual(meter.hot,["pid-10"])
    }
    func testQuotaWindows() {
        let raw:[String:Any] = ["rateLimits":["primary":["usedPercent":32.0,"windowDurationMins":300,"resetsAt":1.0],
                                             "secondary":["usedPercent":105.0,"windowDurationMins":10080]]]
        let result = UsageSnapshot.codex(raw)
        XCTAssertEqual(result?.windows.count,1)
        XCTAssertEqual(result?.windows.first?.used,32)
        XCTAssertEqual(result?.windows.first?.expired,true)
        XCTAssertNil(UsageSnapshot.codex([:]))
        XCTAssertNil(UsageSnapshot.codex(["rateLimits":["primary":["usedPercent":-1.0]]]))
    }
    func testTaskMarker() {
        let a = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
        let b = #"{"type":"event_msg","payload":{"type":"turn_aborted"}}"#
        XCTAssertTrue(Activity.running(tail:Data(("cut\n"+a+"\nunfinished").utf8)))
        XCTAssertFalse(Activity.running(tail:Data((a+"\n"+b).utf8)))
        XCTAssertFalse(Activity.running(tail:Data("task_started".utf8)))
    }
    func testWidgetValidation() {
        XCTAssertNotNil(Widget.parse(Data(#"{"id":"sync","name":"Sync","value":"OK","progress":0}"#.utf8)))
        XCTAssertNil(Widget.parse(Data(#"{"id":"../path","name":"x","value":"X"}"#.utf8)))
        XCTAssertNil(Widget.parse(Data(#"{"id":"x","name":"x","value":"X","progress":189}"#.utf8)))
    }
    func testWidgetPresentations() {
        func accepts(_ fields:String) -> Bool {
            let text = #"{"id":"x","name":"X","value":"12","# + fields + "}"
            return Widget.parse(Data(text.utf8)) != nil
        }
        XCTAssertTrue(accepts(#""presentation":"ring","tone":"amber","progress":0"#))
        XCTAssertTrue(accepts(#""presentation":"trend","samples":[15,20,50,100]"#))
        XCTAssertFalse(accepts(#""presentation":"ring""#))
        XCTAssertFalse(accepts(#""presentation":"trend""#))
        XCTAssertFalse(accepts(#""samples":[0,101]"#))
        XCTAssertFalse(accepts(#""samples":[5]"#))
        XCTAssertFalse(accepts(#""samples":["# + Array(repeating:"1",count:41).joined(separator:",") + "]"))
        XCTAssertFalse(accepts(#""tone":"red;background:url(other)""#))
        XCTAssertFalse(accepts(#""presentation":"iframe""#))
    }
    func testOnlyFixedPluginStates() {
        for signal in ["needsInput","failed","completed","runCommand"] {
            let raw = Data("{\"id\":\"build\",\"name\":\"Test\",\"value\":\"x\",\"bundleID\":\"com.apple.Safari\",\"signal\":\"\(signal)\"}".utf8)
            XCTAssertEqual(Widget.parse(raw) != nil, signal != "runCommand")
        }
    }
    func testTabDataMinimization() {
        let tabs = Snapshot([Tab(id:-1,title:"X"),Tab(id:1,title:String(repeating:"a",count:300))])
        XCTAssertEqual(tabs.tabs.count,1)
        XCTAssertEqual(tabs.tabs[0].title.count,100)
    }
}

import XCTest
@testable import DockitCore

final class LiveStatusTests:XCTestCase {
    func testGrowthNeedsSustainedEvidenceAcrossLowWaterMarks() throws {
        func trace(_ series:[Double]) -> [Growth] {
            var recorder = MemoryTrail(), flags = [Growth]()
            for (minute,gb) in series.enumerated() {
                for offset in [0, 20, 40] {
                    flags = recorder.sample(["app":gb+(offset == 20 ? 3 : 0)],instances:["app":"A"],at:Double(60*minute+offset),ram:16)
                }
            }
            return flags
        }
        let rising = (0...12).map { 1+Double($0)*0.12 }
        XCTAssertTrue(trace(Array(rising.dropLast())).isEmpty)
        let cue = try XCTUnwrap(trace(rising).first)
        XCTAssertEqual(cue.delta,1.2,accuracy:0.01)
        XCTAssertEqual(cue.series.count,11)
        XCTAssertFalse(cue.urgent)
        // The Option reading is the most recent sample, not a one-minute minimum.
        var trail = MemoryTrail()
        for (i,value) in rising.enumerated() {
            _ = trail.sample(["A":value],instances:["A":"pid"],at:Double(i)*60,ram:32)
        }
        let next = try XCTUnwrap(trail.sample(["A":3.2],instances:["A":"pid"],at:742,ram:32).first)
        XCTAssertEqual(next.payload["current"] as? Double,3.2)
        XCTAssertEqual(next.delta,1.2,accuracy:0.01)
        XCTAssertTrue(trace(rising+[1]).isEmpty)
        XCTAssertTrue(trace(rising+[2.44,2.44]).isEmpty)
        XCTAssertTrue(trace(Array(repeating:6.5,count:16)).isEmpty)
        XCTAssertTrue(trace(rising.map { $0 > 1.5 ? $0+5 : $0 }).isEmpty)
        XCTAssertTrue(trace((0...12).map { 3+Double($0)*0.24 }).first?.urgent == true)
    }
    func testRelaunchAndMissingSamplesEndTheSeries() {
        for gap in [0,1,2] {
            var recorder = MemoryTrail()
            for i in 0...15 {
                let id = gap == 0 && i>=8 ? "relaunched":"app"
                let values:[String:Double] = gap == 1 && i == 8 ? [:] : ["X":1+0.2*Double(i)]
                let t = 60*i + (gap == 2 && i >= 8 ? 400 : 0)
                XCTAssertTrue(recorder.sample(values,instances:["X":id],at:Double(t),ram:32).isEmpty)
            }
        }
    }
    func testTrackingIncludesQuietAppOutsideCPULeaderboard() {
        var monitor = Monitor()
        let list = (5...16).map { "\($0) 1 32 1600 ps" }
        monitor.sample((list+["20 1 0 1048576 X","21 20 0 524288 helper"]).joined(separator:"\n"),
                       apps:[20:("app","App")],cores:8)
        XCTAssertFalse(monitor.top.contains { $0.id == "app" })
        XCTAssertEqual(monitor.appMemory,["app":1.5])
    }
    func testSameChargeDifferentRuntimeNoACOrMissingHardwareAlert() {
        var model = EnergyMonitor()
        func tick(_ t:Double, _ minutes:Int?) -> EnergyLevel? {
            model.sample(.init(percent:18,plugged:false,systemMinutes:minutes),at:t)?.level
        }
        XCTAssertNil(model.sample(nil,at:0))
        XCTAssertEqual(tick(1,96),.quiet)
        XCTAssertEqual(tick(5,24),.quiet)
        XCTAssertEqual(tick(17,24),.reserve)
        XCTAssertEqual(tick(18,8),.critical)
        XCTAssertEqual(tick(22,50),.critical)
        XCTAssertEqual(tick(53,50),.quiet)
        XCTAssertEqual(tick(60,8),.critical)
        XCTAssertNil(model.sample(.init(percent:18,plugged:true,systemMinutes:8),at:62))
        XCTAssertEqual(tick(65,nil),.quiet)
        XCTAssertEqual(tick(77,nil),.reserve)
        XCTAssertEqual(model.sample(.init(percent:4,plugged:false),at:78)?.level,.critical)
    }
    func testWattageMustBeSustainedAndPlausible() {
        var model = EnergyMonitor()
        let build = BatterySample(percent:25,plugged:false,watts:40,energyWh:12)
        XCTAssertNil(model.sample(build,at:0)?.minutes)
        XCTAssertEqual(model.sample(build,at:60)?.minutes,18)
        XCTAssertEqual(model.sample(build,at:72)?.level,.reserve)
        XCTAssertNil(model.sample(build,at:320)?.minutes)
        let broken = BatterySample(percent:16,plugged:false,systemMinutes:-1,watts:.infinity,energyWh:0)
        XCTAssertNil(broken?.watts); XCTAssertNil(broken?.systemMinutes)
        XCTAssertNil(BatterySample(percent:170,plugged:false))
    }
    func testEnergyGuardrailsAndStaleVerdicts() {
        var plan = EnergyReview(), model = EnergyMonitor()
        func sample(_ time:Int) -> EnergyStatus {
            model.sample(.init(percent:26,plugged:false,systemMinutes:time),at:Double(100-time))!
        }
        let first = sample(43)
        XCTAssertTrue(plan.due(first,now:0))
        let token = plan.begin(first,now:0)
        plan.accept(.critical,token:token)
        XCTAssertEqual(plan.display(first,now:3).level,.reserve)
        XCTAssertFalse(plan.due(sample(18),now:100))
        XCTAssertTrue(plan.due(sample(18),now:130))
        plan.discard()
        plan.accept(.critical,token:token)
        XCTAssertEqual(plan.display(first,now:140).level,.quiet)
        XCTAssertEqual(sample(7).withSuggestion(.quiet).level,.critical)
        XCTAssertEqual(sample(12).withSuggestion(.critical).level,.critical)
    }
    func testPowerDecisionSchemaPrivacyAndSharedBudget() throws {
        var m = EnergyMonitor(), gate = DecisionGate()
        let sample = m.sample(.init(percent:24,plugged:false,systemMinutes:31,watts:24),at:0)!
        let r = try EnergyReview.request(sample,key:"secret",moment:.engaged,mode:"dev")
        XCTAssertEqual(r.url?.path,"/v1/decisions")
        let text = String(decoding:r.httpBody!,as:UTF8.self)
        for name in ["batteryPercent","dischargeWatts","minutesRemaining","engaged"] { XCTAssertTrue(text.contains(name)) }
        for name in ["secret","front","activeTabTitle","events"] { XCTAssertFalse(text.contains(name)) }
        for (confidence,expected) in [(0.9,EnergyLevel.reserve),(0.74,nil),(1.1,nil)] {
            let json = "{\"answers\":[{\"name\":\"energy\",\"type\":\"choice\",\"choice\":\"reserve\",\"confidence\":\(confidence)}]}"
            XCTAssertEqual(EnergyReview.parse(Data(json.utf8)),expected)
        }
        XCTAssertNil(EnergyReview.parse(Data("{\"answers\":[]}".utf8)))
        let now = Date()
        XCTAssertTrue(gate.reserveEnergy(now:now))
        XCTAssertFalse(gate.start(.init(front:"App",mode:"dev",candidates:[]),now:now))
        for i in 1..<24 { XCTAssertTrue(gate.reserveEnergy(now:now.addingTimeInterval(Double(i)*6))) }
        XCTAssertTrue(gate.limited(at:now.addingTimeInterval(165)))
    }
    func testCompletedRequiresExplicitEventAndDoesNotSurviveNewTurn() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let now = Date(), formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"; formatter.timeZone = TimeZone(secondsFromGMT:0)
        let dir = root.appendingPathComponent(formatter.string(from:now))
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let id = UUID().uuidString.lowercased(), file = dir.appendingPathComponent("rollout-\(id).jsonl")
        var activity = Activity()
        func event(_ name:String) throws {
            let stamp = ISO8601DateFormatter().string(from:now)
            let line = "{\"timestamp\":\"\(stamp)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(name)\",\"text\":\"not forwarded\"}}\n"
            var bytes = (try? Data(contentsOf:file)) ?? Data()
            bytes.append(contentsOf:line.utf8);try bytes.write(to:file)
            activity = Activity.recent(in:root,now:now,previous:activity)
        }
        try event("task_started")
        let turn = try XCTUnwrap(activity.tasks.first?["turn"] as? String)
        XCTAssertTrue(activity.matches(id:id,kind:"running",turn:turn))
        try event("turn_aborted")
        XCTAssertTrue(activity.tasks.isEmpty && activity.completed.isEmpty)
        try event("task_started"); try event("task_complete")
        let done = try XCTUnwrap(activity.completed.first?["turn"] as? String)
        XCTAssertTrue(activity.matches(id:id,kind:"completed",turn:done))
        XCTAssertFalse(String(describing:activity.completed).contains("not forwarded"))
        try event("task_started")
        XCTAssertFalse(activity.matches(id:id,kind:"completed",turn:done))
        XCTAssertFalse(activity.matches(id:id,kind:"running",turn:turn))
        XCTAssertTrue(Activity.recent(in:root,now:now.addingTimeInterval(610),previous:activity).tasks.isEmpty)
    }
}

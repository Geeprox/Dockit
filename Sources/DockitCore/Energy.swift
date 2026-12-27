import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Discharge watts are at the battery, not CPU package power. No serial numbers,
/// machine names, application names or document text are needed for this choice.
public struct BatterySample {
    public let percent: Int, plugged: Bool
    public let systemMinutes: Int?, watts: Double?, energyWh: Double?
    public init?(percent:Int, plugged:Bool, systemMinutes:Int? = nil, watts:Double? = nil, energyWh:Double? = nil) {
        guard (0...100).contains(percent) else { return nil }
        self.percent = percent; self.plugged = plugged
        self.systemMinutes = systemMinutes.flatMap { (1...2880).contains($0) ? $0 : nil }
        self.watts = watts.flatMap { (0.5...180).contains($0) ? $0 : nil }
        self.energyWh = energyWh.flatMap { (0.01...125).contains($0) ? $0 : nil }
    }
}

public enum EnergyLevel: String { case quiet, reserve, critical }

public struct EnergyStatus {
    public let percent: Int, minutes: Int?, watts: Int?, level: EnergyLevel
    public let suggested: Bool
    public var payload: [String:Any] {
        var result: [String:Any] = ["percent":percent,"level":level.rawValue,"suggested":suggested]
        result["minutes"] = minutes; result["watts"] = watts
        return result
    }
    public var canReview: Bool {
        level != .critical && (percent <= 35 || (minutes ?? Int.max) <= 50)
    }
    public func withSuggestion(_ vote:EnergyLevel?) -> EnergyStatus {
        // Local safety takes precedence. The model can bring forward a warning
        // within a bounded window, never suppress a hard floor.
        guard canReview, let vote, vote != .quiet else { return self }
        let imminent = percent <= 10 || (minutes ?? Int.max) <= 16
        let next:EnergyLevel = vote == .critical && imminent ? .critical : .reserve
        guard next != level else { return self }
        return EnergyStatus(percent:percent,minutes:minutes,watts:watts,level:next,suggested:true)
    }
}

public struct EnergyMonitor {
    private var average:Double?
    private var last:TimeInterval?, firstReading:TimeInterval?, lowSince:TimeInterval?, goodSince:TimeInterval?
    private var level = EnergyLevel.quiet
    public init() {}

    public mutating func sample(_ reading:BatterySample?, at now:TimeInterval) -> EnergyStatus? {
        guard let reading, !reading.plugged else { self = Self(); return nil }
        if let last, now-last > 75 || now < last { self = Self() }
        if let watts = reading.watts {
            let weight = 1 - exp(-max(0,now-(last ?? now))/45)
            if let old = average { average = old + (watts-old)*weight } else { average = watts; firstReading = now }
        } else { average = nil; firstReading = nil }
        last = now
        var minutes = reading.systemMinutes
        if let energy = reading.energyWh, let average, let firstReading, now-firstReading >= 60 {
            let forecast = max(1,Int((energy/average*60).rounded()))
            if forecast <= 2880 { minutes = min(minutes ?? forecast,forecast) }
        }
        let left = minutes ?? Int.max, percent = reading.percent
        // The OS can estimate hours of light work even at 19%. Prefer time
        // when it is available. Unknown runtime gets a percentage fallback.
        let short = left <= 30 || percent <= 12 || (minutes == nil && percent <= 20)
        let critical = left <= 10 || percent <= 5
        if short { lowSince = lowSince ?? now } else { lowSince = nil }
        let improving = level == .critical ? (left > 14 && percent > 7) :
            (left > 38 && percent > (minutes == nil ? 23 : 14))
        if improving { goodSince = goodSince ?? now } else { goodSince = nil }
        if critical {
            level = .critical
        } else if level != .quiet && now-(goodSince ?? now) >= 30 {
            level = short ? .reserve : .quiet
            goodSince = nil
        } else if level == .quiet && (percent <= 12 || now-(lowSince ?? now) >= 12) {
            level = .reserve
        }
        return EnergyStatus(percent:percent,minutes:minutes,watts:average.map {Int($0.rounded())},
                            level:level,suggested:false)
    }
}

public struct EnergyReview {
    private var last = -Double.infinity
    private var previous:EnergyStatus?
    private var suggestion:EnergyLevel?
    private var generation = 0
    public init() {}
    public mutating func discard() {
        previous = nil; generation &+= 1; suggestion = nil
    }
    private func changed(_ state:EnergyStatus) -> Bool {
        guard let prior = previous else { return true }
        return abs(prior.percent-state.percent) >= 4 || abs((prior.minutes ?? 120)-(state.minutes ?? 120)) >= 8 ||
            abs((prior.watts ?? 0)-(state.watts ?? 0)) >= 8 || prior.level != state.level
    }
    public func due(_ state:EnergyStatus, now:TimeInterval) -> Bool {
        state.canReview && now-last >= 120 && (changed(state) || now-last >= 600)
    }
    public mutating func begin(_ state:EnergyStatus, now:TimeInterval) -> Int {
        last = now; previous = state; generation &+= 1; suggestion = nil
        return generation
    }
    public mutating func accept(_ vote:EnergyLevel?, token:Int) {
        if generation == token { suggestion = vote }
    }
    public func display(_ state:EnergyStatus, now:TimeInterval) -> EnergyStatus {
        state.withSuggestion(changed(state) || now-last >= 600 ? nil : suggestion)
    }
    public static func request(_ status:EnergyStatus, key:String, moment:WorkMoment, mode:String) throws -> URLRequest {
        var fields:[String:Any] = ["batteryPercent":status.percent, "moment":moment.rawValue,
            "mode":Intelligence.modes.contains(mode) ? mode : "all"]
        fields["minutesRemaining"] = status.minutes
        fields["dischargeWatts"] = status.watts
        let choices = [
            ["value":"quiet","description":"预计续航充足或数据不足，不占用 Dock 空间。"],
            ["value":"reserve","description":"预计半小时左右需接电，或持续高功耗将使工作中断。提前提示找电源。"],
            ["value":"critical","description":"近期可能断电，优先提示接电和保存工作。"]
        ]
        let question:[String:Any] = ["name":"energy","type":"choice","choices":choices,
            "instructions":"Mac 正用电池。结合预计剩余分钟、放电瓦数、剩余百分比和工作状态，选择是否需要显示电量。优先时间，勿将一次大功率读数或单独的低百分比视为紧急。专注或连续输入时仅在有明显风险时打扰。"]
        let part:[String:Any] = ["type":"input_json","data":fields]
        let body:[String:Any] = ["input":[["role":"user","content":[part]]],"model":Intelligence.model,"questions":[question]]
        return try Intelligence.makeRequest(key:key,body:body)
    }
    public static func parse(_ data:Data) -> EnergyLevel? {
        struct Response:Decodable {
            struct Answer:Decodable { let name,type,choice:String; let confidence:Double }
            let answers:[Answer]
        }
        guard let reply = try? JSONDecoder().decode(Response.self,from:data), reply.answers.count == 1,
              let first = reply.answers.first, first.name == "energy", first.type == "choice",
              (0.8...1).contains(first.confidence) else { return nil }
        return EnergyLevel(rawValue:first.choice)
    }
}

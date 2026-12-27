import Foundation

/// Resident memory of the process family. RSS includes shared pages and is not
/// the process's private footprint. Report evidence of growth, never a diagnosis.
public struct Growth {
    public let id: String
    public let series: [Double]
    public let current: Double
    public let urgent: Bool
    public var delta: Double { series.last! - series.first! }
    public var payload: [String: Any] {
        ["id":id, "series":series, "current":current, "delta":delta, "minutes":series.count - 1, "urgent":urgent]
    }
}

public struct MemoryTrail {
    private struct Track {
        let instance: String
        var start, last: TimeInterval
        var lows = [Double]()
        var visible = false

        mutating func observe(_ value: Double, time: TimeInterval, ram: Double) -> [Double]? {
            defer { last = time }
            // Ignore initial process hydration. Use the low water mark per
            // minute, so a spike which is released cannot become a trend.
            let phase = time - start - 120
            guard phase >= 0 else { return nil }
            if lows.isEmpty || Int(phase/60) > Int(max(0,last-start-120)/60) {
                lows.append(value)
                if lows.count > 11 { lows.removeFirst() }
            } else { lows[lows.count-1] = min(value,lows.last!) }
            guard lows.count == 11 else { return nil }
            let delta = lows.last! - lows[0]
            let diffs = zip(lows.dropFirst(), lows).map { $0 - $1 }
            let threshold = max(0.5, min(1.5,ram * 0.02), 0.20*lows[0])
            let growing = diffs.filter { $0 >= 8/1024.0 }.count
            let release = value < lows.max()! - max(0.12,delta*0.22)
            let stalling = diffs.suffix(2).allSatisfy { $0 < 8/1024.0 }
            visible = !release && !stalling && delta >= threshold*(visible ? 0.7 : 1)
                && growing >= (visible ? 7 : 8) && (diffs.max() ?? 0) <= delta*0.45
            return visible ? lows : nil
        }
    }

    private var tracks = [String:Track]()
    public init() {}

    /// A relaunch, ownership change, missing sample or sleep gap ends the series.
    public mutating func sample(_ readings: [String:Double], instances: [String:String],
                                at time: TimeInterval, ram: Double) -> [Growth] {
        var flags = [Growth]()
        tracks = tracks.filter { instances[$0.key] != nil && readings[$0.key] != nil }
        for (id,instance) in instances {
            guard let value = readings[id], value.isFinite, value > 0 else { tracks[id] = nil; continue }
            var track = tracks[id] ?? Track(instance:instance, start:time, last:time)
            if track.instance != instance || time < track.last || time-track.last > 75 {
                track = Track(instance:instance, start:time, last:time)
            }
            if let series = track.observe(value,time:time,ram:ram) {
                let urgent = value > ram*0.33 && value-series[0] > ram*0.08
                flags.append(Growth(id:id,series:series,current:value,urgent:urgent))
            }
            tracks[id] = track
        }
        return flags.sorted {
            if $0.urgent != $1.urgent { return $0.urgent }
            return $0.delta == $1.delta ? $0.id < $1.id : $0.delta > $1.delta
        }
    }
}

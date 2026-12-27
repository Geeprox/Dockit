import Foundation
import IOKit
import IOKit.ps
import DockitCore

enum BatteryReader {
    static func read() -> BatterySample? {
        guard let state = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(state)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let row = IOPSGetPowerSourceDescription(state,source)?.takeUnretainedValue() as? [String:Any],
                  row["Type"] as? String == "InternalBattery", row["Is Present"] as? Bool != false,
                  let kind = row["Power Source State"] as? String, ["AC Power","Battery Power"].contains(kind),
                  let left = row["Current Capacity"] as? NSNumber,
                  let max = row["Max Capacity"] as? NSNumber, max.doubleValue > 0, left.doubleValue >= 0,
                  left.doubleValue <= max.doubleValue else { continue }
            let percent = Int((100*left.doubleValue/max.doubleValue).rounded())
            if kind == "AC Power" { return BatterySample(percent:percent,plugged:true) }
            let minutes = (row["Time to Empty"] as? NSNumber)?.intValue
            let (watts,energy) = discharge()
            return BatterySample(percent:percent,plugged:false,systemMinutes:minutes,watts:watts,energyWh:energy)
        }
        return nil
    }

    // Optional hardware data. A missing or implausible measurement leaves the
    // corresponding estimate unknown. Do not request the full registry tree.
    private static func discharge() -> (Double?,Double?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return (nil,nil) }
        defer { IOObjectRelease(service) }
        func field(_ key:String) -> NSNumber? {
            IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber
        }
        guard let voltage = field("Voltage")?.doubleValue, (5000...25000).contains(voltage),
              let current = (field("InstantAmperage") ?? field("Amperage"))?.int32Value,
              current < 0 else { return (nil,nil) }
        let watts = -Double(current)*voltage/1_000_000
        let energy = field("AppleRawCurrentCapacity").flatMap { value -> Double? in
            guard let max = field("AppleRawMaxCapacity")?.doubleValue, (800...20000).contains(max),
                  value.doubleValue <= max else { return nil }
            return value.doubleValue*voltage/1_000_000
        }
        return (watts,energy)
    }
}

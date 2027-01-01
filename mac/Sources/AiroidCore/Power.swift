import Foundation
import IOKit.ps

/// This Mac's battery, as the message the phone reads. Nil on a Mac without one.
public func macPower() -> [String: String]? {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
    for source in sources {
        guard let values = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let now = values[kIOPSCurrentCapacityKey] as? Int,
              let full = values[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
        let plugged = values[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        return ["type": "mac", "battery": String(now * 100 / full), "charging": plugged ? "1" : "0"]
    }
    return nil
}

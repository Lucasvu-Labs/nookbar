import Foundation
import IOKit.ps
import NookBarCore

/// The internal battery and the power adapter (RULE-03, D6 of slice 9): macOS's power source notification on the main
/// run loop, registered only between `start` and `stop`, never a poll.
@MainActor
public final class PowerSources: PowerSourceWatching {
    private var source: CFRunLoopSource?
    private var handler: (@MainActor (PowerReading) -> Void)?

    public init() {}

    public func start(_ handler: @escaping @MainActor (PowerReading) -> Void) -> PowerReading {
        self.handler = handler
        if source == nil {
            let context = Unmanaged.passUnretained(self).toOpaque()
            source = IOPSNotificationCreateRunLoopSource(
                { context in
                    guard let context else { return }
                    let sources = Unmanaged<PowerSources>.fromOpaque(context).takeUnretainedValue()
                    // The source is on the main run loop.
                    MainActor.assumeIsolated { sources.changed() }
                }, context)?.takeRetainedValue()
            if let source {
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            }
        }
        return Self.current()
    }

    public func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        source = nil
        handler = nil
    }

    private func changed() {
        handler?(Self.current())
    }

    /// What macOS reports now.
    private static func current() -> PowerReading {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return PowerReading(batteryPercent: nil, onAdapter: false)
        }
        let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        let descriptions = list.compactMap {
            IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        }
        let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        return reading(from: descriptions, providing: providing)
    }

    /// The internal battery's charge in percent, nil without one, and whether the adapter powers the Mac.
    nonisolated public static func reading(from descriptions: [[String: Any]], providing: String?) -> PowerReading {
        let battery = descriptions.first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
        let percent = battery.flatMap { battery -> Int? in
            guard let current = battery[kIOPSCurrentCapacityKey] as? Int,
                let maximum = battery[kIOPSMaxCapacityKey] as? Int,
                maximum > 0
            else { return nil }
            return Int((Double(current) * 100 / Double(maximum)).rounded())
        }
        return PowerReading(batteryPercent: percent, onAdapter: providing == kIOPMACPowerKey)
    }
}

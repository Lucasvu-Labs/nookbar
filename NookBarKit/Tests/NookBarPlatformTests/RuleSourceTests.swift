import Foundation
import NookBarCore
import NookBarPlatform
import Testing

/// What the rules' sources make of what macOS reports (R2, R3 of slice 9). The adapters themselves register with
/// macOS only between `start` and `stop`, which no test calls.
@Suite("Rule sources")
struct RuleSourceTests {
    @Test("the internal battery's charge in percent, and whether the adapter powers the Mac (R2.c, R2.e)")
    func power() {
        let battery: [String: Any] = ["Type": "InternalBattery", "Current Capacity": 1234, "Max Capacity": 5000]
        #expect(
            PowerSources.reading(from: [battery], providing: "AC Power")
                == PowerReading(batteryPercent: 25, onAdapter: true))
        #expect(
            PowerSources.reading(
                from: [["Type": "InternalBattery", "Current Capacity": 19, "Max Capacity": 100]],
                providing: "Battery Power") == PowerReading(batteryPercent: 19, onAdapter: false))
    }

    @Test("a Mac whose only source is a UPS or none has no battery (R2.f)", .tags(.negative))
    func noBattery() {
        let ups: [String: Any] = ["Type": "UPS", "Current Capacity": 80, "Max Capacity": 100]
        #expect(
            PowerSources.reading(from: [ups], providing: "AC Power")
                == PowerReading(batteryPercent: nil, onAdapter: true))
        #expect(PowerSources.reading(from: [], providing: nil) == PowerReading(batteryPercent: nil, onAdapter: false))
        let broken: [String: Any] = ["Type": "InternalBattery", "Current Capacity": 10, "Max Capacity": 0]
        #expect(PowerSources.reading(from: [broken], providing: nil).batteryPercent == nil)
    }

    @Test("apps that appear and go are launches and quits by bundle, in process order (R2.a, R2.b)")
    func appEvents() {
        let before: [Int32: String] = [10: "com.apple.finder", 20: "com.apple.Safari"]
        let after: [Int32: String] = [10: "com.apple.finder", 30: "com.apple.mail", 40: "com.apple.Notes"]
        #expect(
            RunningApps.appEvents(before: before, after: after) == [
                .quit("com.apple.Safari"), .launched("com.apple.mail"), .launched("com.apple.Notes"),
            ])
    }

    @Test("a second copy of an app that already runs launches again; nothing changes, nothing fires", .tags(.negative))
    func appEventsNoChange() {
        let apps: [Int32: String] = [10: "com.apple.finder"]
        #expect(RunningApps.appEvents(before: apps, after: apps).isEmpty)
        #expect(
            RunningApps.appEvents(before: apps, after: [10: "com.apple.finder", 11: "com.apple.finder"])
                == [.launched("com.apple.finder")])
    }
}

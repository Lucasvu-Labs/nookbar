import Foundation
import NookBarCore
import Synchronization

@testable import NookBarUI

/// `rules.json` in memory.
final class FakeRulesStore: RulesStoring {
    var rules: RuleSet
    var setAsideName: String?
    var saves = 0

    init(_ rules: [Rule] = [], keptAsWritten: [JSONValue] = [], setAsideName: String? = nil) {
        self.rules = RuleSet(rules: rules, keptAsWritten: keptAsWritten)
        self.setAsideName = setAsideName
    }

    func save(_ rules: RuleSet) {
        saves += 1
        self.rules = rules
    }
}

/// `rule-log.json` in memory.
final class FakeRuleLogStore: RuleLogStoring {
    var log = RuleLog()
    var flushes = 0

    func update(_ log: RuleLog) {
        self.log = log
    }

    func flush() {
        flushes += 1
    }
}

/// A source the test drives: it remembers whether it runs and hands the test's events to the controller.
final class FakeAppEvents: AppEventsWatching {
    var frontmost: String?
    var handler: (@MainActor (AppEvent) -> Void)?
    var starts = 0

    func startAppEvents(_ handler: @escaping @MainActor (AppEvent) -> Void) -> String? {
        starts += 1
        self.handler = handler
        return frontmost
    }

    func stopAppEvents() {
        handler = nil
    }

    var isRunning: Bool { handler != nil }
}

final class FakePowerSource: PowerSourceWatching {
    var reading = PowerReading(batteryPercent: 80, onAdapter: true)
    var handler: (@MainActor (PowerReading) -> Void)?

    func start(_ handler: @escaping @MainActor (PowerReading) -> Void) -> PowerReading {
        self.handler = handler
        return reading
    }

    func stop() {
        handler = nil
    }

    func report(_ reading: PowerReading) {
        self.reading = reading
        handler?(reading)
    }

    var isRunning: Bool { handler != nil }
}

final class FakeWiFi: WiFiWatching {
    var name: String?
    var handler: (@MainActor (String?) -> Void)?

    func start(_ handler: @escaping @MainActor (String?) -> Void) -> String? {
        self.handler = handler
        return name
    }

    func stop() {
        handler = nil
    }

    func join(_ name: String?) {
        self.name = name
        handler?(name)
    }

    var isRunning: Bool { handler != nil }
}

final class FakeBluetooth: BluetoothWatching {
    var connected: Set<String> = []
    var handler: (@MainActor (BluetoothEvent) -> Void)?

    func start(_ handler: @escaping @MainActor (BluetoothEvent) -> Void) -> Set<String> {
        self.handler = handler
        return connected
    }

    func stop() {
        handler = nil
    }

    var isRunning: Bool { handler != nil }
}

final class FakeClockChanges: ClockChangeWatching {
    var handler: (@MainActor () -> Void)?

    func start(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    func stop() {
        handler = nil
    }

    var isRunning: Bool { handler != nil }
}

/// A clock the test moves by hand: a sleep waits until `advance` reaches its time.
final class ManualClock: RuleClock {
    private struct State {
        var now: Date
        var sleepers: [UUID: (until: Date, continuation: CheckedContinuation<Void, any Error>)] = [:]
    }

    private let state: Mutex<State>

    init(_ now: Date) {
        state = Mutex(State(now: now))
    }

    func now() -> Date {
        state.withLock(\.now)
    }

    func sleep(until date: Date) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let due = state.withLock { state -> Bool in
                    if date <= state.now {
                        return true
                    }
                    state.sleepers[id] = (date, continuation)
                    return false
                }
                if due {
                    continuation.resume()
                }
            }
        } onCancel: {
            let cancelled = state.withLock { $0.sleepers.removeValue(forKey: id) }
            cancelled?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock to `date` and wakes every sleep due by then.
    func advance(to date: Date) {
        let due = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            state.now = date
            let ready = state.sleepers.filter { $0.value.until <= date }
            for id in ready.keys {
                state.sleepers[id] = nil
            }
            return ready.values.map(\.continuation)
        }
        for continuation in due {
            continuation.resume()
        }
    }

    func advance(by seconds: TimeInterval) {
        advance(to: now().addingTimeInterval(seconds))
    }

    /// The times the sleeps wait for, earliest first.
    var sleepingUntil: [Date] {
        state.withLock { $0.sleepers.values.map(\.until).sorted() }
    }
}

/// A runner that starts nothing: each check returns the next scripted outcome (Q14 of slice 9).
final class FakeShellRunner: ShellCommandRunning {
    private let state = Mutex<(outcomes: [ShellOutcome], commands: [String], stops: Int)>(([], [], 0))

    func script(_ outcomes: ShellOutcome...) {
        state.withLock { $0.outcomes += outcomes }
    }

    func run(_ command: String) async -> ShellOutcome {
        state.withLock { state in
            state.commands.append(command)
            return state.outcomes.isEmpty ? .failed(1) : state.outcomes.removeFirst()
        }
    }

    func stopAll() {
        state.withLock { $0.stops += 1 }
    }

    var commands: [String] { state.withLock(\.commands) }
    var stops: Int { state.withLock(\.stops) }
}

/// Approvals without a keychain: an approval is the command's bytes reversed, and the test counts the calls.
final class FakeApprovals: CommandApproving {
    private let state = Mutex<(approves: Int, verifies: Int, failure: Int32?)>((0, 0, nil))

    static func approval(of command: String) -> Data {
        Data(command.utf8.reversed())
    }

    func fail(with status: Int32?) {
        state.withLock { $0.failure = status }
    }

    func approve(_ command: String) async throws -> Data {
        let failure = state.withLock { state -> Int32? in
            state.approves += 1
            return state.failure
        }
        if let failure {
            throw ApprovalError.keychain(failure)
        }
        return Self.approval(of: command)
    }

    func verify(_ command: String, approval: Data?) async -> Bool {
        state.withLock { $0.verifies += 1 }
        return approval == Self.approval(of: command)
    }

    var approves: Int { state.withLock(\.approves) }
}

/// Holds as `ZonesController` keeps them; `collapseByUser` ends them all, as the user's collapse does.
final class FakeRuleHolder: RuleLeaseHolding {
    var holds: [UUID: Zone] = [:]
    var begun: [Zone] = []

    func beginRuleLease(_ zone: Zone) -> UUID {
        let id = UUID()
        holds[id] = zone
        begun.append(zone)
        return id
    }

    func endLease(_ id: UUID) {
        holds[id] = nil
    }

    func holdsLease(_ id: UUID) -> Bool {
        holds[id] != nil
    }

    func collapseByUser() {
        holds.removeAll()
    }

    var shown: Set<Zone> { Set(holds.values) }
}

final class FakeRuleProfiles: RuleProfileSwitching {
    var ruleProfiles: [(id: UUID, name: String)] = []
    var result: ProfileRequestResult = .accepted
    var requests: [UUID] = []

    func requestForRule(_ id: UUID) -> ProfileRequestResult {
        requests.append(id)
        return result
    }
}

/// A rules controller over fakes, at 09:00 on Monday 2026-11-09 in Hanoi.
@MainActor
struct RulesRig {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        guard let hanoi = TimeZone(identifier: "Asia/Ho_Chi_Minh") else { preconditionFailure("no Asia/Ho_Chi_Minh") }
        calendar.timeZone = hanoi
        return calendar
    }()
    static let monday9: Date = {
        guard let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 9)) else {
            preconditionFailure("no date")
        }
        return date
    }()

    static func id(_ number: Int) -> UUID {
        guard let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number)) else {
            preconditionFailure("no UUID for \(number)")
        }
        return id
    }

    let store: FakeRulesStore
    let logStore = FakeRuleLogStore()
    let apps = FakeAppEvents()
    let power = FakePowerSource()
    let wifi = FakeWiFi()
    let bluetooth = FakeBluetooth()
    let clockChanges = FakeClockChanges()
    let runner = FakeShellRunner()
    let approvals = FakeApprovals()
    let holder = FakeRuleHolder()
    let profiles = FakeRuleProfiles()
    let clock: ManualClock
    let copier = FakeCopier()
    let systemSettings = FakeSystemSettings()
    let controller: RulesController

    init(_ rules: [Rule] = [], at now: Date = RulesRig.monday9, keptAsWritten: [JSONValue] = []) {
        store = FakeRulesStore(rules, keptAsWritten: keptAsWritten)
        clock = ManualClock(now)
        controller = RulesController(
            store: store, logStore: logStore,
            sources: RuleSourceSet(apps: apps, power: power, wifi: wifi, bluetooth: bluetooth, clock: clockChanges),
            runner: runner, approvals: approvals, holder: holder, profiles: profiles, clock: clock,
            calendar: { RulesRig.calendar }, copier: copier, systemSettings: systemSettings)
    }

    static func rule(
        _ id: Int, _ trigger: RuleTrigger, _ action: RuleAction = .showZone(.hidden, seconds: 10), enabled: Bool = true
    ) -> Rule {
        Rule(id: Self.id(id), name: "Rule \(id)", isEnabled: enabled, trigger: trigger, action: action)
    }

    /// The outcomes in the log, oldest first.
    var outcomes: [RuleOutcome] {
        controller.log.entries.reversed().map(\.outcome)
    }

    /// Lets the tasks the controller started run, until `condition` holds or a bound passes.
    func settle(until condition: () -> Bool = { false }) async {
        for _ in 0..<200 {
            if condition() {
                return
            }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
}

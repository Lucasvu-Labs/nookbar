import AppKit
import CoreGraphics
import Foundation
import NookBarCore
import os

@testable import NookBarUI

/// Every port FurlUI uses, faked. Tests reach into the ones they care about.
@MainActor
struct Fixture {
    let store = MemoryStore()
    let ruleEvents = FakeRuleEvents()
    let scripts = FakeScripts()
    let approvals = FakeApprovals()
    let bar: SimulatedMenuBar
    let clicker = FakeClicker()
    let permissions = FakePermissions()
    let spacing = FakeSpacing()
    let language = FakeLanguageStore()
    let relauncher = FakeRelauncher()
    let services: FurlServices

    init(rules: [Rule] = [], bar: SimulatedMenuBar = SimulatedMenuBar(slots: [])) {
        self.bar = bar
        try? store.saveRules(rules)
        services = FurlServices(
            reader: FakeReader(bar: bar), mover: FakeMover(bar: bar), clicker: clicker, icons: FakeIcons(),
            surroundings: FakeSurroundings(), pointer: FakePointer(), hotKeys: FakeHotKeys(), ruleEvents: ruleEvents,
            scripts: scripts, approvals: approvals, spacing: spacing, permissions: permissions,
            loginItem: FakeLoginItem(), language: language, relauncher: relauncher, scanner: FakeScanner(),
            store: store, session: FakeSession(), version: "0.1.0 (1)")
    }
}

/// A menu bar laid out from the right edge like the real one, where a ⌘-drag lifts an item and drops it in front
/// of the first slot whose middle is right of the drop point.
final class SimulatedMenuBar: Sendable {
    private let state: OSAllocatedUnfairLock<(slots: [ArrangementSlot], drags: Int, failDrags: Bool)>
    private let gate = OSAllocatedUnfairLock<(armed: Bool, held: CheckedContinuation<Void, Never>?)>(
        initialState: (false, nil))
    static let rightEdge: CGFloat = 1_500

    init(slots: [ArrangementSlot]) {
        state = OSAllocatedUnfairLock(initialState: (slots, 0, false))
    }

    var slots: [ArrangementSlot] { state.withLock { $0.slots } }
    var drags: Int { state.withLock { $0.drags } }

    func failDrags() { state.withLock { $0.failDrags = true } }

    /// The next reading takes the bar as it is at once but answers only after `releaseScan()`, like a slow
    /// Accessibility read that a move overtakes.
    func holdNextScan() { gate.withLock { $0.armed = true } }

    var scanIsHeld: Bool { gate.withLock { $0.held != nil } }

    func releaseScan() {
        let held = gate.withLock { gate -> CheckedContinuation<Void, Never>? in
            defer { gate.held = nil }
            return gate.held
        }
        held?.resume()
    }

    /// What `FakeReader` answers.
    func read() async -> MenuBarScan {
        let reading = scan()
        let holds = gate.withLock { gate -> Bool in
            defer { gate.armed = false }
            return gate.armed
        }
        if holds {
            await withCheckedContinuation { continuation in gate.withLock { $0.held = continuation } }
        }
        return reading
    }

    /// The user ⌘-drags an item themselves.
    func place(_ id: String, at index: Int) {
        state.withLock { state in
            state.slots.removeAll { $0 == .item(id) }
            state.slots.insert(.item(id), at: min(index, state.slots.count))
        }
    }

    func scan() -> MenuBarScan {
        let frames = Self.frames(of: slots)
        var scan = MenuBarScan()
        for (slot, frame) in zip(slots, frames) {
            switch slot {
            case .item(let id):
                scan.items.append(
                    MenuBarItem(
                        id: id, bundleIdentifier: String(id.split(separator: "/").first ?? ""),
                        title: String(id.split(separator: "/").last ?? ""), windowID: 0, ownerPID: 1, frame: frame))
            case .control(let role):
                scan.controls[role] = frame
            }
        }
        return scan
    }

    func drag(_ id: String, to point: CGPoint) throws {
        try state.withLock { state in
            state.drags += 1
            if state.failDrags { throw MoveError.blocked("test") }
            state.slots.removeAll { $0 == .item(id) }
            let frames = Self.frames(of: state.slots)
            let index = frames.firstIndex { $0.midX > point.x } ?? state.slots.count
            state.slots.insert(.item(id), at: index)
        }
    }

    static func width(of slot: ArrangementSlot) -> CGFloat {
        switch slot {
        case .item: 30
        case .control(.master): 26
        case .control: 10
        }
    }

    static func frames(of slots: [ArrangementSlot]) -> [CGRect] {
        var right = rightEdge
        return slots.reversed().map { slot -> CGRect in
            let width = width(of: slot)
            right -= width
            return CGRect(x: right, y: 0, width: width, height: 24)
        }.reversed()
    }
}

struct FakeReader: MenuBarReading {
    let bar: SimulatedMenuBar

    func scan(appKitControls: [ControlItem: CGRect]) async -> MenuBarScan { await bar.read() }
    func frame(ofWindow windowID: UInt32) -> CGRect? { nil }
}

struct FakeMover: ItemMoving {
    let bar: SimulatedMenuBar

    func drag(_ item: MenuBarItem, to point: CGPoint) async throws { try bar.drag(item.id, to: point) }
    func releaseDrag() {}
}

/// Stands in for the status items: zone state without any NSStatusItem.
@MainActor
final class FakeMenuBar: MenuBarControlling {
    weak var model: FurlModel?
    private(set) var state = ZoneState.collapsed
    var pinned: Set<MenuBarZone> = []
    var scannedControls: [ControlItem: CGRect] = [:]
    var screen: NSScreen? { NSScreen.screens.first }

    func toggle(_ zone: MenuBarZone) { state.toggle(zone) }
    func show(_ zone: MenuBarZone, animated: Bool) { state.show(zone) }
    func hide(_ zone: MenuBarZone, animated: Bool) { state.hide(zone) }

    func revealInstantly(_ zone: MenuBarZone) -> ZoneState {
        let previous = state
        state.show(zone)
        return previous
    }

    func restore(_ previous: ZoneState) { state = previous }
    func applyState(animated: Bool) {}
    func scheduleAutoCollapse() {}
    func controlFrames() -> [ControlItem: CGRect] { scannedControls }
    func appKitControlFrames() -> [ControlItem: CGRect] { [:] }
    func space(appMenuRightEdge: CGFloat?) -> MenuBarSpace? { nil }
    func sync(layout: BarLayout, presentItems: Set<String>) {}
    func setFurlIconHidden(_ hidden: Bool) {}
    func handlePointer(_ event: PointerEvent) {}
    func removeAll() {}
}

final class FakeClicker: ItemClicking, @unchecked Sendable {
    private let points = OSAllocatedUnfairLock<[CGPoint]>(initialState: [])

    var clickedPoints: [CGPoint] { points.withLock { $0 } }

    func click(at point: CGPoint, rightButton: Bool) async throws {
        points.withLock { $0.append(point) }
    }
    func waitForMenuToClose(ownerPID: Int32, timeout: Duration) async {}
}

struct FakeIcons: IconCapturing {
    func images(of items: [MenuBarItem]) async -> [String: Data] { [:] }
    func luminance(of item: MenuBarItem) async -> [UInt8]? { nil }
}

struct FakeSurroundings: MenuBarSurroundings {
    func appMenuRightEdge() async -> CGFloat? { nil }
    func isMenuOpen() -> Bool { false }
}

@MainActor
final class FakePointer: PointerMonitoring {
    func start(_ handler: @escaping @MainActor (PointerEvent) -> Void) {}
    func stop() {}
}

@MainActor
final class FakeHotKeys: HotKeyRegistering {
    func register(_ hotKey: HotKey, id: UInt32, action: @escaping @MainActor () -> Void) -> Bool { true }
    func unregisterAll() {}
}

/// Records how it was started and lets a test send events.
@MainActor
final class FakeRuleEvents: RuleEventSource {
    private(set) var starts: [Bool] = []
    private(set) var stops = 0
    private var handler: (@MainActor (RuleEvent) -> Void)?

    func start(watchingBluetooth: Bool, _ handler: @escaping @MainActor (RuleEvent) -> Void) {
        starts.append(watchingBluetooth)
        self.handler = handler
    }

    func stop() {
        stops += 1
        handler = nil
    }

    func send(_ event: RuleEvent) {
        handler?(event)
    }
}

final class FakeScripts: ScriptRunning {
    private let state = OSAllocatedUnfairLock(initialState: (succeeds: true, runs: [String]()))

    var runs: [String] { state.withLock { $0.runs } }

    func run(_ command: String, timeout: Duration) async -> Bool {
        state.withLock { state in
            state.runs.append(command)
            return state.succeeds
        }
    }
}

/// Signs a command by naming it. It can be made to fail like a keychain that will not give up the key, or to wait
/// like a keychain prompt the user has not answered yet.
final class FakeApprovals: CommandApproving {
    private let state = OSAllocatedUnfairLock(
        initialState: (fails: false, approved: [String](), holds: false, held: CheckedContinuation<Void, Never>?.none))

    var approved: [String] { state.withLock { $0.approved } }
    var isHeld: Bool { state.withLock { $0.held != nil } }
    func failApprovals() { state.withLock { $0.fails = true } }
    func holdNextApproval() { state.withLock { $0.holds = true } }

    func releaseApproval() {
        let held = state.withLock { state -> CheckedContinuation<Void, Never>? in
            defer { state.held = nil }
            return state.held
        }
        held?.resume()
    }

    static func signature(of command: String) -> String { "signed:" + command }

    func approve(_ command: String) async -> String? {
        let holds = state.withLock { state -> Bool in
            defer { state.holds = false }
            return state.holds
        }
        if holds {
            await withCheckedContinuation { continuation in state.withLock { $0.held = continuation } }
        }
        return state.withLock { state in
            guard !state.fails else { return nil }
            state.approved.append(command)
            return Self.signature(of: command)
        }
    }

    func isApproved(_ command: String, approval: String?) async -> Bool {
        approval == Self.signature(of: command)
    }
}

final class FakeSpacing: SpacingPreferences, @unchecked Sendable {
    private let state = OSAllocatedUnfairLock<(spacing: Int?, padding: Int?)>(initialState: (nil, nil))

    func current() -> (spacing: Int?, padding: Int?) { state.withLock { $0 } }
    func apply(spacing: Int?, padding: Int?) throws {
        state.withLock { $0 = (spacing, padding) }
    }
}

final class FakePermissions: PermissionChecking {
    private let granted = OSAllocatedUnfairLock(initialState: Set<Permission>())

    func grant(_ permission: Permission) { granted.withLock { _ = $0.insert(permission) } }

    func state(of permission: Permission) -> PermissionState {
        granted.withLock { $0.contains(permission) } ? .granted : .denied
    }

    func request(_ permission: Permission) {}
    func openSettings(for permission: Permission) {}
}

struct FakeLoginItem: LoginItemManaging {
    func isEnabled() -> Bool { false }
    func setEnabled(_ enabled: Bool) throws {}
}

/// Keeps the language choice in memory, like the app's preferences.
final class FakeLanguageStore: InterfaceLanguageStoring {
    private let choice: OSAllocatedUnfairLock<String?>
    let available = ["en", "vi"]
    let systemLanguage: String?

    init(chosen: String? = nil, systemLanguage: String? = nil) {
        choice = OSAllocatedUnfairLock(initialState: chosen)
        self.systemLanguage = systemLanguage
    }

    func chosen() -> String? { choice.withLock { $0 } }
    func choose(_ language: String?) { choice.withLock { $0 = language } }
}

/// Counts relaunches instead of quitting, and can fail like a shell that does not start.
final class FakeRelauncher: AppRelaunching {
    struct Refused: Error {}
    private let state = OSAllocatedUnfairLock(initialState: (fails: false, relaunches: 0))

    var relaunches: Int { state.withLock { $0.relaunches } }
    func fail() { state.withLock { $0.fails = true } }

    func relaunch() throws {
        try state.withLock { state in
            if state.fails { throw Refused() }
            state.relaunches += 1
        }
    }
}

struct FakeScanner: ScannerHealthChecking {
    func health() async -> ScannerHealth { .running(version: "test") }
}

struct FakeSession: SessionRecording {
    func begin() -> Bool { false }
    func end() {}
}

final class MemoryStore: FurlStoring {
    private let state = OSAllocatedUnfairLock(
        initialState: (
            settings: FurlSettings(), profiles: [Profile](), rules: [Rule](), layout: BarLayout(),
            log: [RuleLogEntry](),
            profileSaves: [[Profile]]()
        ))

    /// Every list of profiles saved, oldest first.
    var profileSaves: [[Profile]] { state.withLock { $0.profileSaves } }

    func loadSettings() -> FurlSettings { state.withLock { $0.settings } }
    func saveSettings(_ settings: FurlSettings) throws { state.withLock { $0.settings = settings } }
    func loadProfiles() -> [Profile] { state.withLock { $0.profiles } }
    func saveProfiles(_ profiles: [Profile]) throws {
        state.withLock { state in
            state.profiles = profiles
            state.profileSaves.append(profiles)
        }
    }
    func loadRules() -> [Rule] { state.withLock { $0.rules } }
    func saveRules(_ rules: [Rule]) throws { state.withLock { $0.rules = rules } }
    func loadLayout() -> BarLayout { state.withLock { $0.layout } }
    func saveLayout(_ layout: BarLayout) throws { state.withLock { $0.layout = layout } }
    func ruleLog() -> [RuleLogEntry] { state.withLock { $0.log } }
    func appendRuleLog(_ entry: RuleLogEntry) throws { state.withLock { $0.log.insert(entry, at: 0) } }
    func clearRuleLog() throws { state.withLock { $0.log = [] } }
}

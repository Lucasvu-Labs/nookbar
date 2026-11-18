import Foundation
import NookBarCore
import Observation

/// The clock the rules wait on (R6, R9 of slice 9): the time now, and a sleep until a time. Tests give one they move by
/// hand.
public protocol RuleClock: Sendable {
    func now() -> Date
    func sleep(until date: Date) async throws
}

/// The system's clock: a sleep counts time the Mac spends asleep, and the rules read their windows again on wake.
public struct SystemRuleClock: RuleClock {
    public init() {}

    public func now() -> Date {
        Date()
    }

    public func sleep(until date: Date) async throws {
        let interval = date.timeIntervalSinceNow
        if interval > 0 {
            try await Task.sleep(for: .seconds(interval))
        }
    }
}

/// What shows zones for the rules (D3 of slice 9): `ZonesController`, whose holds for rules do not count as a delegated
/// click's lease, and which ends every hold when the user collapses the zones.
@MainActor
public protocol RuleLeaseHolding: AnyObject {
    func beginRuleLease(_ zone: Zone) -> UUID
    func endLease(_ id: UUID)
    func holdsLease(_ id: UUID) -> Bool
}

/// The profiles a rule can switch to (R6 of slice 9, SPEC-FURL-2026-11-18-003 R2).
@MainActor
public protocol RuleProfileSwitching: AnyObject {
    /// The profiles in their order, with their names, for the editor and the rows.
    var ruleProfiles: [(id: UUID, name: String)] { get }
    /// Currently active profile ID, used to store return target for `revertsWhenEnded` (`SPEC-003` R2).
    var activeRuleProfileID: UUID? { get }
    /// Requests the profile as Settings does, from the source `rule`: a refusal opens no window.
    func requestForRule(_ id: UUID) -> ProfileRequestResult
}

extension RuleProfileSwitching {
    public var activeRuleProfileID: UUID? { nil }
}

private final class InertDisplaySource: DisplayWatching {
    func start(_ handler: @escaping @MainActor (Set<DisplayKey>) -> Void) -> Set<DisplayKey> { [] }
    func stop() {}
}

private final class InertAppearanceSource: AppearanceWatching {
    func start(_ handler: @escaping @MainActor (Bool) -> Void) -> Bool { false }
    func stop() {}
}

/// The sources that feed the rules (D6 of slice 9, SPEC-FURL-2026-11-18-003 R1).
public struct RuleSourceSet {
    public var apps: any AppEventsWatching
    public var power: any PowerSourceWatching
    public var wifi: any WiFiWatching
    public var bluetooth: any BluetoothWatching
    public var clock: any ClockChangeWatching
    public var displays: any DisplayWatching
    public var appearance: any AppearanceWatching

    @MainActor
    public init(
        apps: any AppEventsWatching, power: any PowerSourceWatching, wifi: any WiFiWatching,
        bluetooth: any BluetoothWatching, clock: any ClockChangeWatching,
        displays: (any DisplayWatching)? = nil, appearance: (any AppearanceWatching)? = nil
    ) {
        self.apps = apps
        self.power = power
        self.wifi = wifi
        self.bluetooth = bluetooth
        self.clock = clock
        self.displays = displays ?? InertDisplaySource()
        self.appearance = appearance ?? InertAppearanceSource()
    }
}

/// What the rules tell the log (R8 of slice 9, DIAG-03): case names and counts, never a rule's name, an item, a network,
/// a device, a bundle or a command.
public enum RulesEvent: Equatable, Sendable {
    case loaded(rules: Int, notLoaded: Int, setAside: Bool)
    case outcome(trigger: String, RuleOutcome)
    case sources([RuleSource])
    case leaseEnded(Zone, reason: String)
    case checked(ShellOutcome)
    /// An icon rule's check (RULE-08, slice 14), by its outcome only.
    case iconChecked(IconCheckOutcome)
    case approved
    case approvalFailed(Int32)
    /// An AppleScript rule's check (RULE-14), by its outcome only: never the script, the target or a result.
    case appleScriptChecked(AppleScriptOutcome)
    case approvedScript
    case scriptApprovalFailed(Int32)

    public var logLine: String {
        switch self {
        case .loaded(let rules, let notLoaded, let setAside):
            "Rules loaded: \(rules), not loaded \(notLoaded)\(setAside ? ", rules.json set aside" : "")"
        case .outcome(let trigger, let outcome):
            switch outcome {
            case .skipped(let skip): "Rule skipped (\(trigger)): \(skip.rawValue)"
            case .failed(let failure): "Rule failed (\(trigger)): \(failure.rawValue)"
            default: "Rule fired (\(trigger)): \(outcome.logName)"
            }
        case .sources(let sources):
            "Rule sources: \(sources.isEmpty ? "none" : sources.map(\.rawValue).joined(separator: ", "))"
        case .leaseEnded(let zone, let reason): "Rule lease ended (\(zone.rawValue)): \(reason)"
        case .checked(let outcome): "Rule check: \(outcome.logName)"
        case .iconChecked(let outcome): "Icon check: \(outcome.logName)"
        case .approved: "Approved a command"
        case .approvalFailed(let code): "Could not approve a command: keychain \(code)"
        case .appleScriptChecked(let outcome): "AppleScript check: \(outcome.logName)"
        case .approvedScript: "Approved an AppleScript"
        case .scriptApprovalFailed(let code): "Could not approve an AppleScript: keychain \(code)"
        }
    }
}

/// What Settings › Rules says about the last thing the user did there.
public enum RulesMessage: Equatable, Sendable {
    case refused(RuleEditError)
    case approvalFailed(Int32)
    /// The rule's command changed while Approve… showed it, so nothing was approved.
    case commandChanged
    case focusSettingsDidNotOpen
    /// Allow… on an AppleScript rule whose target app is not running: macOS answers only for a running app (RULE-14).
    case openAppFirst(String)
    /// macOS answered Automation with another status than allowed, denied or not asked.
    case automationUnavailable(Int32)
}

/// The rules (slice 9, SPEC-FURL-2026-11-18-003): the user's rules from `rules.json`, the sources they need, the
/// stateful engine (`step`), per-rule holds & profile revert, overflow routing to Secondary Bar, approvals, and log.
@Observable
public final class RulesController {
    public private(set) var rules: [Rule]
    /// The rules of `rules.json` this build could not load, kept as written (R1.f).
    public private(set) var notLoaded: Int
    /// The name of the copy an unreadable `rules.json` was set aside as at launch (R1.b).
    public let setAsideName: String?
    /// Whether each shell rule's approval verified (R4).
    public private(set) var approved: [UUID: Bool] = [:]
    public private(set) var log: RuleLog
    public private(set) var message: RulesMessage?
    /// The link Copy put on the pasteboard in the last 2 s (R10.b).
    public private(set) var copiedLink: String?
    /// The permissions macOS grants now, as the rules care for them: Location, Bluetooth and Accessibility.
    public private(set) var granted: Set<Permission> = []
    /// Whether the Mac has an internal battery, once the power source has said; nil before.
    public private(set) var hasBattery: Bool?
    /// The last reading that places every zone (R7).
    public private(set) var lastFullReading: MenuBarReading?
    /// The permission the rule open in the editor needs, which `neededPermissions` adds (PERM-05).
    public private(set) var editorNeeds: Permission?
    /// The rule open in the editor, which Settings › Rules shows as a sheet.
    public var editor: RuleEditor?
    /// The rule whose command Approve… shows.
    public var approving: Rule?
    /// What macOS last answered for each AppleScript rule's target app while NookBar runs.
    public private(set) var automationStates: [String: AutomationState] = [:]

    /// The permissions the rules need, rules being edited included (PERM-05), whenever they change.
    @ObservationIgnored public var onNeedsChange: ((Set<Permission>) -> Void)?
    @ObservationIgnored public var onEvent: ((RulesEvent) -> Void)?
    /// Runs a link's command (R10, Q8 of slice 9).
    @ObservationIgnored public var onRunCommand: ((Command) -> Void)?
    /// Opens Settings at Permissions, the rule's link (SETT-02).
    @ObservationIgnored public var onOpenPermissions: (() -> Void)?
    /// The running apps the editor offers for an app rule, by name and bundle identifier.
    @ObservationIgnored public var appChoices: () -> [(name: String, bundle: String)] = { [] }
    /// Current Wi-Fi SSID reader; consulted only when Location is granted (`SPEC-003` R3).
    @ObservationIgnored public var currentWiFi: () -> String? = { nil }
    /// Connected displays for the editor's Display picker (`SPEC-003` R3).
    @ObservationIgnored public var displayChoices: () -> [(key: DisplayKey, name: String)] = { [] }
    /// Opens an application picker and returns `(name, bundle)` without system calls inside `NookBarUI` (`SPEC-003` R3).
    @ObservationIgnored public var chooseApp: (@MainActor () -> (name: String, bundle: String)?)?
    /// Resolves a bundle identifier's localized app name when installed (`SPEC-003` R3).
    @ObservationIgnored public var appName: (String) -> String? = { _ in nil }
    /// Overflow hook to `SecondaryBarController.openForRuleOverflow` (`SPEC-003` R2, `HIDE-06`).
    @ObservationIgnored public var revealOverflow: ((Zone) async -> Bool)?
    /// Overflow close hook to `SecondaryBarController.closeRuleOverflow` (`SPEC-003` R2).
    @ObservationIgnored public var endOverflow: ((Zone) -> Void)?

    @ObservationIgnored private let store: any RulesStoring
    @ObservationIgnored private let logStore: any RuleLogStoring
    @ObservationIgnored private let sources: RuleSourceSet
    @ObservationIgnored private let runner: any ShellCommandRunning
    @ObservationIgnored private let approvals: any CommandApproving
    @ObservationIgnored private let automation: any AutomationPermitting
    @ObservationIgnored private let holder: any RuleLeaseHolding
    @ObservationIgnored private weak var profiles: (any RuleProfileSwitching)?
    @ObservationIgnored private let clock: any RuleClock
    @ObservationIgnored private let calendar: () -> Calendar
    @ObservationIgnored private let copier: any TextCopying
    @ObservationIgnored private let systemSettings: any SystemSettingsOpening

    @ObservationIgnored private var engine: RuleEngine
    @ObservationIgnored private var leases = RevealLeases()
    @ObservationIgnored private var holds: [RevealLeases.Target: UUID] = [:]
    @ObservationIgnored private var overflowLeases = RevealLeases()
    private struct PendingReveal {
        var rule: UUID?
        var zone: Zone
        var task: Task<Void, Never>
    }

    @ObservationIgnored private var activeRevealRules: Set<UUID> = []
    @ObservationIgnored private var pendingReveals: [UUID: PendingReveal] = [:]
    @ObservationIgnored private var revealGeneration: UInt64 = 0
    @ObservationIgnored private var profileHoldStack: [(ruleID: UUID, profileID: UUID)] = []
    @ObservationIgnored private var returnProfileID: UUID?
    @ObservationIgnored private var running: Set<RuleSource> = []
    @ObservationIgnored private var shellChecks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var checking: [UUID: ShellCheck] = [:]
    @ObservationIgnored private var scriptChecks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var scriptWatching: [UUID: AppleScriptCheck] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    @ObservationIgnored public var iconSource: IconCheckSource?
    public var checkIconChanges = false {
        didSet {
            guard checkIconChanges != oldValue else { return }
            onCheckIconChanges?(checkIconChanges)
            iconOptionsChanged()
        }
    }
    @ObservationIgnored public var onCheckIconChanges: ((Bool) -> Void)?
    @ObservationIgnored private var iconChecks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var iconWatching: [UUID: IconWatch] = [:]
    @ObservationIgnored private var iconHashes: [UUID: IconHash] = [:]
    @ObservationIgnored private var windowTimer: Task<Void, Never>?
    @ObservationIgnored private var wifiTimer: Task<Void, Never>?
    @ObservationIgnored private var leaseTimer: Task<Void, Never>?
    @ObservationIgnored private var copyTimer: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var loggedOnce: Set<String> = []
    @ObservationIgnored private var lastNeeds: Set<Permission>?

    public init(
        store: any RulesStoring, logStore: any RuleLogStoring, sources: RuleSourceSet, runner: any ShellCommandRunning,
        approvals: any CommandApproving, automation: any AutomationPermitting, holder: any RuleLeaseHolding,
        profiles: (any RuleProfileSwitching)?,
        clock: any RuleClock = SystemRuleClock(), calendar: @escaping () -> Calendar = { Calendar.current },
        copier: any TextCopying, systemSettings: any SystemSettingsOpening
    ) {
        self.store = store
        self.logStore = logStore
        self.sources = sources
        self.runner = runner
        self.approvals = approvals
        self.automation = automation
        self.holder = holder
        self.profiles = profiles
        self.clock = clock
        self.calendar = calendar
        self.copier = copier
        self.systemSettings = systemSettings
        rules = store.rules.rules
        notLoaded = store.rules.notLoaded
        setAsideName = store.setAsideName
        log = logStore.log
        engine = RuleEngine(rules: store.rules.rules)
    }

    /// Current Wi-Fi SSID when Location is granted; nil otherwise (`SPEC-003` R3, `ADR-FURL-2026-11-16-001`).
    public var currentWiFiName: String? {
        guard granted.contains(.location) else { return nil }
        return currentWiFi()
    }

    // MARK: - Lifecycle

    public func start(granted: Set<Permission>) async {
        guard !started else { return }
        started = true
        self.granted = granted
        onEvent?(.loaded(rules: rules.count, notLoaded: notLoaded, setAside: setAsideName != nil))
        reportNeeds()
        for rule in rules {
            guard let text = rule.trigger.approvedText else { continue }
            approved[rule.id] = await verifyApproval(approvals, text, rule.trigger.approval)
        }
        guard !stopped else { return }
        ready = true
        refresh()
    }

    public func stop() {
        stopped = true
        for source in running {
            stopSource(source)
        }
        running = []
        for task in shellChecks.values {
            task.cancel()
        }
        shellChecks = [:]
        for task in scriptChecks.values {
            task.cancel()
        }
        scriptChecks = [:]
        for task in iconChecks.values {
            task.cancel()
        }
        iconChecks = [:]
        windowTimer?.cancel()
        wifiTimer?.cancel()
        leaseTimer?.cancel()
        copyTimer?.cancel()
        revealGeneration &+= 1
        for pending in pendingReveals.values {
            pending.task.cancel()
        }
        pendingReveals = [:]
        activeRevealRules = []
        runner.stopAll()
        for target in leases.leases.keys {
            endHold(target, reason: "quit")
        }
        _ = leases.removeAll()
        let overflowZones = Set(overflowLeases.leases.values.map(\.zone))
        _ = overflowLeases.removeAll()
        for zone in overflowZones {
            endOverflow?(zone)
        }
        profileHoldStack = []
        returnProfileID = nil
        logStore.flush()
    }

    public func permissionsChanged(granted: Set<Permission>) {
        guard granted != self.granted else { return }
        self.granted = granted
        if ready, !stopped {
            refresh()
        }
    }

    public func noteReading(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool) {
        guard reading.placesEveryZone(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        let gone = leases.leases.keys.filter { target in
            guard case .item(let key) = target else { return false }
            return ItemPlacement.of(key, in: reading) == .missing
        }
        for target in gone {
            endHold(target, reason: "item gone")
            leases.remove(target)
        }
        let goneOverflow = overflowLeases.leases.keys.filter { target in
            guard case .item(let key) = target else { return false }
            return ItemPlacement.of(key, in: reading) == .missing
        }
        for target in goneOverflow {
            let zone = overflowLeases.leases[target]?.zone
            overflowLeases.remove(target)
            if let zone, !overflowLeases.leases.values.contains(where: { $0.zone == zone }) {
                endOverflow?(zone)
            }
        }
        if !gone.isEmpty || !goneOverflow.isEmpty {
            armLeaseTimer()
        }
    }

    // MARK: - Rows

    public func status(of rule: Rule) -> RuleStatus {
        RuleStatus.of(
            rule, approved: approved[rule.id] ?? false, granted: granted, hasBattery: hasBattery,
            placement: { [lastFullReading] key in ItemPlacement.of(key, in: lastFullReading) },
            profiles: Set((profiles?.ruleProfiles ?? []).map(\.id)),
            automation: { [automationStates] target in automationStates[target] })
    }

    public var neededPermissions: Set<Permission> {
        var needs = RuleSet(rules: rules).neededPermissions
        if let editorNeeds {
            needs.insert(editorNeeds)
        }
        return needs
    }

    public var profileChoices: [(id: UUID, name: String)] {
        profiles?.ruleProfiles ?? []
    }

    public var itemChoices: [BarMember] {
        guard let lastFullReading else { return [] }
        let bundles = Set(lastFullReading.items.compactMap(\.reading.bundleIdentifier))
        return BarMembers.members(in: Set(Zone.allCases), reading: lastFullReading, running: bundles)
    }

    public var canAdd: Bool {
        rules.count < RuleLimits.rules
    }

    public var diagnostics: RuleDiagnostics {
        let enabled = rules.filter(\.isEnabled)
        let notApproved = rules.filter { rule in rule.trigger.needsApproval && approved[rule.id] != true }
        pruneCollapsedHolds()
        return RuleDiagnostics(
            rules: rules.count, enabled: enabled.count, notApproved: notApproved.count,
            waiting: enabled.filter { status(of: $0).isWaiting }.count,
            leases: holds.values.filter { holder.holdsLease($0) }.count + overflowLeases.count)
    }

    /// Clears stale zone holds after the user manually collapses zones (`F2`/`A2`).
    public func noteUserCollapsedZones() {
        pruneCollapsedHolds()
        armLeaseTimer()
    }

    /// Clears stale overflow holds after the user dismisses an overflow Secondary Bar (`F2`/`A2`).
    public func noteOverflowDismissed() {
        _ = overflowLeases.removeAll()
        armLeaseTimer()
    }

    private func pruneCollapsedHolds() {
        for (target, id) in holds where !holder.holdsLease(id) {
            holds[target] = nil
            leases.remove(target)
        }
    }

    // MARK: - Editing (R1, R3, R4)

    public func openEditor(_ rule: Rule?) {
        let opened = RuleEditor(rule: rule)
        message = nil
        editing(opened.trigger)
        editor = opened
    }

    public func closeEditor() {
        editor = nil
        editing(nil)
    }

    public func editing(_ trigger: RuleTrigger?) {
        editorNeeds = trigger?.neededPermission
        reportNeeds()
    }

    @discardableResult
    public func save(_ edited: Rule, typedCommand: Bool) async -> RuleEditError? {
        let isNew = !rules.contains { $0.id == edited.id }
        if isNew, !canAdd {
            return refuse(.limitReached)
        }
        var rule: Rule
        switch RuleEditCheck.checked(edited, profiles: Set(profileChoices.map(\.id))) {
        case .failure(let error): return refuse(error)
        case .success(let checked): rule = checked
        }
        var verified: Bool?
        var approvalFailed = false
        if let text = rule.trigger.approvedText {
            let before = rules.first { $0.id == rule.id }
            let unchanged = before?.trigger.approvedText == text
            if unchanged, approved[rule.id] == true {
                rule.trigger = rule.trigger.holding(before?.trigger.approval)
                verified = true
            } else if typedCommand {
                do {
                    rule.trigger = rule.trigger.holding(try await approveCommand(approvals, text))
                    verified = true
                    onEvent?(text.isScript ? .approvedScript : .approved)
                } catch {
                    let code: Int32 = if case .keychain(let status) = error as? ApprovalError { status } else { 0 }
                    rule.trigger = rule.trigger.holding(nil)
                    verified = false
                    approvalFailed = true
                    message = .approvalFailed(code)
                    onEvent?(text.isScript ? .scriptApprovalFailed(code) : .approvalFailed(code))
                }
            } else {
                rule.trigger = rule.trigger.holding(unchanged ? before?.trigger.approval : nil)
                verified = false
            }
            if !isNew, !rules.contains(where: { $0.id == rule.id }) {
                return nil
            }
        }
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            let old = rules[index]
            if !rule.isEnabled || !rule.revertsWhenEnded || rule.trigger != old.trigger || rule.action != old.action {
                releaseRuleHold(rule.id, at: clock.now(), reason: "rule-changed", allowProfileRevert: false)
            }
            rules[index] = rule
        } else {
            rules.append(rule)
        }
        if let verified {
            approved[rule.id] = verified
        }
        if !approvalFailed {
            message = nil
        }
        commit()
        return nil
    }

    public func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = rules.firstIndex(where: { $0.id == id }), rules[index].isEnabled != enabled else { return }
        if !enabled {
            releaseRuleHold(id, at: clock.now(), reason: "rule-disabled", allowProfileRevert: true)
        }
        rules[index].isEnabled = enabled
        commit()
    }

    public func delete(_ id: UUID) {
        guard rules.contains(where: { $0.id == id }) else { return }
        if let existing = rules.first(where: { $0.id == id }), existing.revertsWhenEnded {
            releaseRuleHold(id, at: clock.now(), reason: "rule-deleted", allowProfileRevert: true)
        }
        rules.removeAll { $0.id == id }
        approved[id] = nil
        commit()
    }

    /// Runs `rule.action` immediately with a finite duration (`seconds ?? 10 s`), never executing any shell or
    /// AppleScript trigger check and never holding `.distantFuture` (`SPEC-003` R3).
    public func testRule(_ id: UUID) {
        guard !stopped, let rule = rules.first(where: { $0.id == id }) else { return }
        perform(rule, at: clock.now(), fromTest: true)
    }

    /// Clears all entries in `rule-log.json` (`SPEC-003` R3.b).
    public func clearLog() {
        log = RuleLog()
        logStore.update(log)
    }

    /// Replaces the entire `RuleSet` atomically, as on backup import (`SPEC-003` R5).
    public func replaceRuleSet(_ next: RuleSet) async {
        // The approvals are verified first: each check awaits off the main actor, and no event may meet a set that is
        // half replaced meanwhile (SPEC-FURL-2026-11-18-008 R2).
        var verified: [UUID: Bool] = [:]
        for rule in next.rules {
            guard let text = rule.trigger.approvedText else { continue }
            verified[rule.id] = await verifyApproval(approvals, text, rule.trigger.approval)
        }
        revealGeneration &+= 1
        for pending in pendingReveals.values {
            pending.task.cancel()
        }
        pendingReveals = [:]
        activeRevealRules = []
        let now = clock.now()
        // As in commit(): the engine says which active rules the new set ends. A rule the set keeps unchanged keeps
        // its hold, and a rule it ends or drops loses it, without a profile revert (R2).
        let ended = Set(engine.replaceRules(next.rules).map(\.id))
        let kept = Set(next.rules.map(\.id))
        for existing in rules where ended.contains(existing.id) || !kept.contains(existing.id) {
            releaseRuleHold(existing.id, at: now, reason: "backup-import", allowProfileRevert: false)
        }
        approved = verified
        rules = next.rules
        notLoaded = next.notLoaded
        store.save(next)
        reportNeeds()
        if ready, !stopped {
            refresh()
        }
    }

    @discardableResult
    public func approve(_ id: UUID, shown: ApprovedText) async -> Bool {
        guard let rule = rules.first(where: { $0.id == id }), let text = rule.trigger.approvedText else { return false }
        guard text == shown else {
            message = .commandChanged
            return false
        }
        if let problem = CommandText.problem(in: shown.text) {
            refuse(shown.isScript ? .script(problem) : .command(problem))
            return false
        }
        if case .appleScript(_, let target) = shown, !RuleEditCheck.isBundleIdentifier(target) {
            refuse(.missingApp)
            return false
        }
        let approval: Data
        do {
            approval = try await approveCommand(approvals, shown)
        } catch {
            let code: Int32 = if case .keychain(let status) = error as? ApprovalError { status } else { 0 }
            message = .approvalFailed(code)
            onEvent?(shown.isScript ? .scriptApprovalFailed(code) : .approvalFailed(code))
            return false
        }
        guard let index = rules.firstIndex(where: { $0.id == id }), rules[index].trigger.approvedText == shown else {
            return false
        }
        rules[index].trigger = rules[index].trigger.holding(approval)
        approved[id] = true
        message = nil
        onEvent?(shown.isScript ? .approvedScript : .approved)
        commit()
        return true
    }

    @discardableResult
    public func approve(_ id: UUID, command shown: String) async -> Bool {
        await approve(id, shown: .shell(shown))
    }

    /// Allow… on an approved AppleScript rule that needs Automation (R4 of SPEC-FURL-2026-11-10-006,
    /// ADR-FURL-2026-11-16-001): it reads macOS's answer without a prompt, then asks macOS once when it has not asked
    /// yet, opens System Settings at Automation when it answered denied, or says to open the app first when it is not
    /// running. While one request for that app waits, another press does nothing; a request that macOS answers with
    /// neither allowed nor denied says so (review F1).
    public func allowAutomation(_ id: UUID) async {
        guard let rule = rules.first(where: { $0.id == id }), approved[id] == true,
            case .appleScript(let check) = rule.trigger, !asking.contains(check.target)
        else { return }
        let target = check.target
        asking.insert(target)
        defer { asking.remove(target) }
        switch await readAutomation(automation, target) {
        case .notAsked:
            let answer = await askAutomation(automation, target)
            note(answer, for: target, checkNow: true)
            switch answer {
            case .notRunning: message = .openAppFirst(target)
            case .notAsked: message = .automationUnavailable(AutomationState.notAskedStatus)
            case .unknown(let status): message = .automationUnavailable(status)
            case .granted, .denied: break
            }
        case .denied:
            note(.denied, for: target, checkNow: false)
            systemSettings.openAutomationPane()
        case .granted:
            note(.granted, for: target, checkNow: true)
        case .notRunning:
            if automationStates[target] == .denied {
                systemSettings.openAutomationPane()
            } else {
                message = .openAppFirst(target)
            }
        case .unknown(let status):
            message = .automationUnavailable(status)
        }
    }

    public func refreshAutomation() async {
        guard ready, !stopped else { return }
        let targets = Set(
            rules.compactMap { rule -> String? in
                guard rule.isEnabled, approved[rule.id] == true, case .appleScript(let check) = rule.trigger else {
                    return nil
                }
                return check.target
            })
        for target in targets.sorted() {
            let answer = await readAutomation(automation, target)
            note(answer, for: target, checkNow: automationStates[target] != .granted)
        }
    }

    private func note(_ answer: AutomationState, for target: String, checkNow: Bool) {
        switch answer {
        case .granted, .denied, .notAsked:
            automationStates[target] = answer
        case .notRunning, .unknown:
            return
        }
        guard checkNow, answer == .granted, ready, !stopped else { return }
        for (id, check) in scriptWatching where check.target == target {
            scriptChecks[id]?.cancel()
            scriptChecks[id] = nil
            scriptWatching[id] = nil
        }
        updateScriptChecks()
    }

    public func clearMessage() {
        message = nil
    }

    private func commit() {
        store.save(RuleSet(rules: rules, keptAsWritten: store.rules.keptAsWritten))
        let ended = engine.replaceRules(rules)
        let now = clock.now()
        for rule in ended {
            releaseRuleHold(rule.id, at: now, reason: "rule-changed", allowProfileRevert: true)
        }
        reportNeeds()
        if ready, !stopped {
            refresh()
        }
    }

    @discardableResult
    private func refuse(_ error: RuleEditError) -> RuleEditError {
        message = .refused(error)
        return error
    }

    // MARK: - Links (R10)

    public func links() -> [Command] {
        Command.listed(profiles: profileChoices.map(\.id))
    }

    public func copy(_ command: Command) {
        guard let link = command.link else { return }
        copier.copy(link)
        copiedLink = link
        copyTimer?.cancel()
        let until = clock.now().addingTimeInterval(2)
        copyTimer = Task { [weak self, clock] in
            try? await ruleSleep(clock, until: until)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.copiedLink == link {
                    self?.copiedLink = nil
                }
            }
        }
    }

    public func run(_ command: Command) {
        onRunCommand?(command)
    }

    public func show(_ zone: Zone, seconds: Int) {
        guard !stopped else { return }
        requestReveal(.zone(zone), zone: zone, until: clock.now().addingTimeInterval(TimeInterval(seconds)), rule: nil)
    }

    public func openFocusSettings() {
        if !systemSettings.openFocus() {
            message = .focusSettingsDidNotOpen
        }
    }

    public func openPermissions() {
        onOpenPermissions?()
    }

    // MARK: - Sources (R9)

    private func refresh() {
        let needed = RuleSet(rules: rules).neededSources
        var wanted = needed
        if !granted.contains(.location) {
            wanted.remove(.wifi)
        }
        if !granted.contains(.bluetooth) {
            wanted.remove(.bluetooth)
        }
        if !(iconSource?.isOn() ?? false) || !(iconSource?.granted() ?? false) {
            wanted.remove(.icon)
        }
        for source in running.subtracting(wanted) {
            stopSource(source)
            running.remove(source)
            let stoppedTransition = engine.step(.stopped(source), at: clock.now(), calendar: calendar())
            for endedRule in stoppedTransition.ended {
                releaseRuleHold(
                    endedRule.id, at: clock.now(), reason: "disabled", allowProfileRevert: true, endedRule: endedRule)
            }
        }
        for source in wanted.subtracting(running).sorted(by: { $0.rawValue < $1.rawValue }) {
            running.insert(source)
            startSource(source)
        }
        updateShellChecks()
        updateScriptChecks()
        updateIconChecks()
        if running.contains(.clock) {
            receive(.clock)
            armWindowTimer()
        } else {
            windowTimer?.cancel()
            windowTimer = nil
        }
        armWifiTimer()
        logWaiting()
        onEvent?(.sources(running.sorted { $0.rawValue < $1.rawValue }))
    }

    private func startSource(_ source: RuleSource) {
        switch source {
        case .apps:
            let front = sources.apps.startAppEvents { [weak self] event in self?.receive(.app(event)) }
            receive(.appsBaseline(frontmost: front))
        case .power:
            let reading = sources.power.start { [weak self] reading in
                self?.hasBattery = reading.batteryPercent != nil
                self?.receive(.power(reading))
            }
            hasBattery = reading.batteryPercent != nil
            receive(.power(reading))
        case .wifi:
            let name = sources.wifi.start { [weak self] name in self?.receive(.wifi(name)) }
            receive(.wifi(name))
        case .bluetooth:
            let connected = sources.bluetooth.start { [weak self] event in self?.receive(.bluetooth(event)) }
            receive(.bluetooth(.baseline(connected)))
        case .displays:
            let initial = sources.displays.start { [weak self] current in self?.receive(.displays(current)) }
            receive(.displays(initial))
        case .appearance:
            let dark = sources.appearance.start { [weak self] dark in self?.receive(.appearance(dark: dark)) }
            receive(.appearance(dark: dark))
        case .clock:
            sources.clock.start { [weak self] in
                self?.receive(.clock)
                self?.armWindowTimer()
                self?.armLeaseTimer()
            }
        case .shell, .icon, .appleScript:
            break
        }
    }

    private func stopSource(_ source: RuleSource) {
        switch source {
        case .apps: sources.apps.stopAppEvents()
        case .power: sources.power.stop()
        case .wifi:
            sources.wifi.stop()
            wifiTimer?.cancel()
            wifiTimer = nil
        case .bluetooth: sources.bluetooth.stop()
        case .displays: sources.displays.stop()
        case .appearance: sources.appearance.stop()
        case .clock: sources.clock.stop()
        case .shell:
            for task in shellChecks.values {
                task.cancel()
            }
            shellChecks = [:]
            checking = [:]
        case .icon:
            for task in iconChecks.values {
                task.cancel()
            }
            iconChecks = [:]
            iconWatching = [:]
            iconHashes = [:]
        case .appleScript:
            for task in scriptChecks.values {
                task.cancel()
            }
            scriptChecks = [:]
            scriptWatching = [:]
        }
    }

    public func reloadSettings() {
        checkIconChanges = iconSource?.isOn() ?? false
        iconOptionsChanged()
    }

    public func iconOptionsChanged() {
        guard ready, !stopped else { return }
        refresh()
    }

    private struct IconWatch: Equatable {
        let key: ItemKey
        let interval: Int
    }

    private func updateIconChecks() {
        var wanted: [UUID: IconWatch] = [:]
        if running.contains(.icon) {
            for rule in rules where rule.isEnabled {
                if case .iconChanged(let key, let interval) = rule.trigger {
                    wanted[rule.id] = IconWatch(key: key, interval: interval)
                }
            }
        }
        for (id, task) in iconChecks where wanted[id] == nil || wanted[id] != iconWatching[id] {
            task.cancel()
            iconChecks[id] = nil
            iconWatching[id] = nil
            iconHashes[id] = nil
        }
        for (id, watch) in wanted where iconChecks[id] == nil {
            iconWatching[id] = watch
            iconChecks[id] = Task { [weak self, clock] in
                while !Task.isCancelled {
                    guard let self, let source = self.iconSource else { return }
                    let (outcome, hash) = await source.check(watch.key, previous: self.iconHashes[id])
                    guard !Task.isCancelled, self.iconWatching[id] == watch else { return }
                    self.iconHashes[id] = hash
                    self.onEvent?(.iconChecked(outcome))
                    if outcome == .changed {
                        self.receive(.iconChanged(rule: id))
                    }
                    let next = clock.now().addingTimeInterval(TimeInterval(watch.interval))
                    do {
                        try await ruleSleep(clock, until: next)
                    } catch {
                        return
                    }
                }
            }
        }
    }

    private func updateShellChecks() {
        var wanted: [UUID: ShellCheck] = [:]
        if running.contains(.shell) {
            for rule in rules where rule.isEnabled && approved[rule.id] == true {
                if case .shellCommand(let check) = rule.trigger {
                    wanted[rule.id] = check
                }
            }
        }
        for (id, task) in shellChecks where wanted[id] == nil || wanted[id] != checking[id] {
            task.cancel()
            shellChecks[id] = nil
            checking[id] = nil
        }
        for (id, check) in wanted where shellChecks[id] == nil {
            checking[id] = check
            shellChecks[id] = Task { [weak self, runner, clock] in
                while !Task.isCancelled {
                    let outcome = await runCommand(runner, check.command)
                    guard !Task.isCancelled else { return }
                    let next = await MainActor.run { () -> Date? in
                        guard let self, !Task.isCancelled, self.checking[id] == check else { return nil }
                        self.onEvent?(.checked(outcome))
                        self.receive(.shellChecked(rule: id, succeeded: outcome.isTrue))
                        return self.clock.now().addingTimeInterval(TimeInterval(check.intervalSeconds))
                    }
                    guard let next else { return }
                    do {
                        try await ruleSleep(clock, until: next)
                    } catch {
                        return
                    }
                }
            }
        }
    }

    private func updateScriptChecks() {
        var wanted: [UUID: AppleScriptCheck] = [:]
        if running.contains(.appleScript) {
            for rule in rules where rule.isEnabled && approved[rule.id] == true {
                if case .appleScript(let check) = rule.trigger {
                    wanted[rule.id] = check
                }
            }
        }
        for (id, task) in scriptChecks where wanted[id] == nil || wanted[id] != scriptWatching[id] {
            task.cancel()
            scriptChecks[id] = nil
            scriptWatching[id] = nil
        }
        for (id, check) in wanted where scriptChecks[id] == nil {
            scriptWatching[id] = check
            scriptChecks[id] = Task { [weak self, runner, automation, clock] in
                while !Task.isCancelled {
                    let answer = await readAutomation(automation, check.target)
                    let current = await MainActor.run { () -> Bool in
                        guard let self, !Task.isCancelled, self.scriptWatching[id] == check else { return false }
                        self.note(answer, for: check.target, checkNow: false)
                        return true
                    }
                    guard current else { return }
                    let outcome: AppleScriptOutcome =
                        answer == .granted
                        ? .ran(await runAppleScript(runner, check.script, target: check.target)) : .skipped(answer)
                    guard !Task.isCancelled else { return }
                    let next = await MainActor.run { () -> Date? in
                        guard let self, !Task.isCancelled, self.scriptWatching[id] == check else { return nil }
                        self.onEvent?(.appleScriptChecked(outcome))
                        if answer == .denied || answer == .notAsked, let rule = self.rules.first(where: { $0.id == id })
                        {
                            self.skipOnce(rule, .needsAutomation)
                        }
                        self.receive(.appleScriptChecked(rule: id, succeeded: outcome.isTrue))
                        return self.clock.now().addingTimeInterval(TimeInterval(check.intervalSeconds))
                    }
                    guard let next else { return }
                    do {
                        try await ruleSleep(clock, until: next)
                    } catch {
                        return
                    }
                }
            }
        }
    }

    private func logWaiting() {
        for rule in rules where rule.isEnabled {
            let skip: RuleSkip? =
                switch status(of: rule) {
                case .notApproved: .notApproved
                case .needs(.location): .needsLocation
                case .needs(.bluetooth): .needsBluetooth
                case .needsAutomation: .needsAutomation
                default: nil
                }
            if let skip {
                skipOnce(rule, skip)
            }
        }
    }

    private func skipOnce(_ rule: Rule, _ skip: RuleSkip) {
        guard loggedOnce.insert("\(rule.id.uuidString) \(skip.rawValue)").inserted else { return }
        record(rule, .skipped(skip))
    }

    private func reportNeeds() {
        let needs = neededPermissions
        guard needs != lastNeeds else { return }
        lastNeeds = needs
        onNeedsChange?(needs)
    }

    // MARK: - Events, holds and actions (R2, R3)

    private func receive(_ event: RuleEvent) {
        guard !stopped else { return }
        let now = clock.now()
        let transition = engine.step(event, at: now, calendar: calendar())
        for rule in transition.ended {
            releaseRuleHold(rule.id, at: now, reason: "condition-ended", allowProfileRevert: true, endedRule: rule)
        }
        for rule in transition.fired {
            perform(rule, at: now, fromTest: false)
        }
        armWifiTimer()
    }

    private func perform(_ rule: Rule, at now: Date, fromTest: Bool) {
        let reverts = !fromTest && rule.revertsWhenEnded && rule.trigger.supportsRevert
        switch rule.action {
        case .showZone(let zone, let seconds):
            let effectiveSeconds = fromTest ? (seconds ?? RuleLimits.defaultShowSeconds) : seconds
            let until = reverts ? .distantFuture : end(of: rule, seconds: effectiveSeconds, at: now)
            requestReveal(.zone(zone), zone: zone, until: until, rule: reverts ? rule.id : nil)
            record(rule, reverts ? .heldZone(zone) : .showedZone(zone, seconds: effectiveSeconds))
        case .showItem(let key, let seconds):
            switch ItemPlacement.of(key, in: lastFullReading) {
            case .unstable:
                record(rule, .skipped(.identityUnstable))
            case .missing:
                record(rule, .failed(.itemNotFound))
            case .placed(.visible):
                let effectiveSeconds = fromTest ? (seconds ?? RuleLimits.defaultShowSeconds) : seconds
                record(rule, reverts ? .heldItem : .showedItem(seconds: effectiveSeconds))
            case .placed(let zone):
                let effectiveSeconds = fromTest ? (seconds ?? RuleLimits.defaultShowSeconds) : seconds
                let until = reverts ? .distantFuture : end(of: rule, seconds: effectiveSeconds, at: now)
                requestReveal(.item(key), zone: zone, until: until, rule: reverts ? rule.id : nil)
                record(rule, reverts ? .heldItem : .showedItem(seconds: effectiveSeconds))
            }
        case .switchProfile(let id):
            // If a previous revert rule was overridden manually by the user, drop stale stack entries first.
            if let top = profileHoldStack.last, profiles?.activeRuleProfileID != top.profileID {
                profileHoldStack.removeAll()
                returnProfileID = nil
            }
            let previousActive = profiles?.activeRuleProfileID
            let outcome = Self.profileOutcome(
                profiles?.requestForRule(id) ?? .unknownProfile, accepted: .switchedProfile)
            if reverts, outcome == .switchedProfile {
                if profileHoldStack.isEmpty {
                    returnProfileID = previousActive
                }
                profileHoldStack.removeAll { $0.ruleID == rule.id }
                profileHoldStack.append((ruleID: rule.id, profileID: id))
            }
            record(rule, outcome)
        }
    }

    private func releaseRuleHold(
        _ ruleID: UUID, at now: Date, reason: String, allowProfileRevert: Bool, endedRule: Rule? = nil
    ) {
        activeRevealRules.remove(ruleID)
        for (token, pending) in pendingReveals where pending.rule == ruleID {
            pending.task.cancel()
            pendingReveals[token] = nil
        }
        pruneCollapsedHolds()
        let previousZones = leases.leases.mapValues(\.zone)
        let endedTargets = leases.removeRule(ruleID, at: now)
        for target in endedTargets {
            if let holdID = holds.removeValue(forKey: target) {
                holder.endLease(holdID)
                let fallbackZone: Zone =
                    switch target {
                    case .zone(let z): z
                    case .item: .hidden
                    }
                let zone = previousZones[target] ?? fallbackZone
                onEvent?(.leaseEnded(zone, reason: reason))
            }
        }
        let endedOverflow = overflowLeases.removeRule(ruleID, at: now)
        if !endedOverflow.isEmpty {
            for zone in Zone.allCases where !overflowLeases.leases.values.contains(where: { $0.zone == zone }) {
                endOverflow?(zone)
            }
        }
        armLeaseTimer()

        guard let stackIndex = profileHoldStack.firstIndex(where: { $0.ruleID == ruleID }) else { return }
        let wasTop = stackIndex == profileHoldStack.count - 1
        let heldProfile = profileHoldStack[stackIndex].profileID
        // If user manually switched away from the top rule's profile while it was held, respect manual choice!
        let topProfileBeforeRemoval = profileHoldStack.last?.profileID
        if let topProfileBeforeRemoval, profiles?.activeRuleProfileID != topProfileBeforeRemoval {
            profileHoldStack.removeAll()
            returnProfileID = nil
            return
        }
        profileHoldStack.remove(at: stackIndex)
        guard wasTop else { return }
        let targetReturn: UUID?
        if let nextTop = profileHoldStack.last {
            targetReturn = nextTop.profileID
        } else {
            targetReturn = returnProfileID
            returnProfileID = nil
        }
        guard allowProfileRevert, let targetReturn, targetReturn != heldProfile, let profiles else { return }
        let result = profiles.requestForRule(targetReturn)
        // A refused revert is logged with its reason, as a refused switch is (SPEC-FURL-2026-11-18-008 R1).
        if let rule = endedRule ?? rules.first(where: { $0.id == ruleID }) {
            record(rule, Self.profileOutcome(result, accepted: .revertedProfile))
        }
    }

    /// What a rule's profile request came to, for its log: the switch and its revert read the answer alike.
    private static func profileOutcome(_ result: ProfileRequestResult, accepted: RuleOutcome) -> RuleOutcome {
        switch result {
        case .accepted: accepted
        case .unknownProfile: .failed(.profileNotFound)
        case .refused(.noAccessibility): .skipped(.needsAccessibility)
        case .refused(.temporaryItems): .skipped(.identityUnstable)
        case .refused: .failed(.profileRefused)
        }
    }

    private func end(of rule: Rule, seconds: Int?, at now: Date) -> Date {
        if let seconds {
            return now.addingTimeInterval(TimeInterval(seconds))
        }
        if case .timeWindow(let window) = rule.trigger,
            let occurrence = window.occurrence(holding: now, calendar: calendar())
        {
            return occurrence.end
        }
        return now.addingTimeInterval(TimeInterval(RuleLimits.defaultShowSeconds))
    }

    private func record(_ rule: Rule, _ outcome: RuleOutcome) {
        var log = self.log
        log.add(RuleLogEntry(date: clock.now(), rule: rule.id, outcome: outcome), now: clock.now())
        self.log = log
        logStore.update(log)
        onEvent?(.outcome(trigger: rule.trigger.logName, outcome))
    }

    // MARK: - Leases & Overflow (R2, R6)

    private func requestReveal(_ target: RevealLeases.Target, zone: Zone, until end: Date, rule: UUID?) {
        if let rule {
            activeRevealRules.insert(rule)
            for (token, pending) in pendingReveals where pending.rule == rule {
                pending.task.cancel()
                pendingReveals[token] = nil
            }
        }
        guard let revealOverflow else {
            hold(target, zone: zone, until: end, rule: rule)
            return
        }
        let generation = revealGeneration
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self, !self.stopped, self.revealGeneration == generation else { return }
            let openedOverflow = await revealOverflow(zone)
            self.pendingReveals[token] = nil
            let stillValid: Bool = {
                guard !self.stopped, self.revealGeneration == generation, !Task.isCancelled else { return false }
                if let rule {
                    return self.activeRevealRules.contains(rule)
                }
                return end > self.clock.now()
            }()
            guard stillValid else {
                if openedOverflow,
                    !self.overflowLeases.leases.values.contains(where: { $0.zone == zone }),
                    !self.pendingReveals.values.contains(where: { $0.zone == zone })
                {
                    self.endOverflow?(zone)
                }
                return
            }
            if openedOverflow {
                _ = self.overflowLeases.add(target, zone: zone, until: end, rule: rule)
                self.armLeaseTimer()
            } else {
                self.hold(target, zone: zone, until: end, rule: rule)
            }
        }
        pendingReveals[token] = PendingReveal(rule: rule, zone: zone, task: task)
    }

    private func hold(_ target: RevealLeases.Target, zone: Zone, until end: Date, rule: UUID?) {
        pruneCollapsedHolds()
        switch leases.add(target, zone: zone, until: end, rule: rule) {
        case .began:
            holds[target] = holder.beginRuleLease(zone)
        case .extended:
            if let id = holds[target], holder.holdsLease(id) {
                break
            }
            holds[target] = holder.beginRuleLease(zone)
        case .moved:
            if let id = holds[target] {
                holder.endLease(id)
            }
            holds[target] = holder.beginRuleLease(zone)
        }
        armLeaseTimer()
    }

    private func endHold(_ target: RevealLeases.Target, reason: String) {
        guard let id = holds.removeValue(forKey: target) else { return }
        let zone = leases.leases[target]?.zone
        holder.endLease(id)
        if let zone {
            onEvent?(.leaseEnded(zone, reason: reason))
        }
    }

    private var earliestLeaseEnd: Date? {
        [leases.nextEnd, overflowLeases.nextEnd].compactMap { $0 }.min()
    }

    private func armLeaseTimer() {
        leaseTimer?.cancel()
        leaseTimer = nil
        guard let next = earliestLeaseEnd, !stopped else { return }
        leaseTimer = Task { [weak self, clock] in
            do {
                try await ruleSleep(clock, until: next)
            } catch {
                return
            }
            await MainActor.run { self?.expireLeases() }
        }
    }

    private func expireLeases() {
        let now = clock.now()
        let ended = leases.leases.filter { $0.value.end <= now }
        for (target, lease) in ended {
            if let id = holds.removeValue(forKey: target) {
                holder.endLease(id)
                onEvent?(.leaseEnded(lease.zone, reason: "time"))
            }
        }
        _ = leases.expire(at: now)

        let overflowBefore = Set(overflowLeases.leases.values.map(\.zone))
        _ = overflowLeases.expire(at: now)
        let overflowAfter = Set(overflowLeases.leases.values.map(\.zone))
        for zone in overflowBefore.subtracting(overflowAfter) {
            endOverflow?(zone)
        }
        armLeaseTimer()
    }

    // MARK: - Window & Wi-Fi timers (R1, R9)

    private func armWindowTimer() {
        windowTimer?.cancel()
        windowTimer = nil
        guard running.contains(.clock), !stopped,
            let next = engine.nextWindowBoundary(after: clock.now(), calendar: calendar())
        else { return }
        windowTimer = Task { [weak self, clock] in
            do {
                try await ruleSleep(clock, until: next)
            } catch {
                return
            }
            await MainActor.run {
                self?.windowTimer = nil
                self?.receive(.clock)
                self?.armWindowTimer()
            }
        }
    }

    private func armWifiTimer() {
        wifiTimer?.cancel()
        wifiTimer = nil
        guard running.contains(.wifi), !stopped, let deadline = engine.nextWifiDeadline else { return }
        wifiTimer = Task { [weak self, clock] in
            do {
                try await ruleSleep(clock, until: deadline)
            } catch {
                return
            }
            await MainActor.run {
                self?.wifiTimer = nil
                self?.receive(.wifiGraceElapsed)
            }
        }
    }
}

/// Waits on the rules' clock from the global executor, so the main-actor code after it resumes on the main actor.
@concurrent
nonisolated func ruleSleep(_ clock: any RuleClock, until date: Date) async throws {
    try await clock.sleep(until: date)
}

/// Runs a check away from the main actor.
@concurrent
nonisolated private func runCommand(_ runner: any ShellCommandRunning, _ command: String) async -> ShellOutcome {
    await runner.run(command)
}

/// Runs an AppleScript rule's check away from the main actor.
@concurrent
nonisolated private func runAppleScript(
    _ runner: any ShellCommandRunning, _ script: String, target: String
) async -> ShellOutcome {
    await runner.runAppleScript(script, target: target)
}

@concurrent
nonisolated private func readAutomation(_ automation: any AutomationPermitting, _ target: String) async
    -> AutomationState
{
    automation.automation(of: target)
}

private func askAutomation(_ automation: any AutomationPermitting, _ target: String) async -> AutomationState {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: automation.requestAutomation(of: target))
        }
    }
}

@concurrent
nonisolated private func approveCommand(_ approvals: any CommandApproving, _ text: ApprovedText) async throws -> Data {
    try await approvals.approve(text)
}

@concurrent
nonisolated private func verifyApproval(
    _ approvals: any CommandApproving, _ text: ApprovedText, _ approval: Data?
) async -> Bool {
    await approvals.verify(text, approval: approval)
}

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

/// The profiles a rule can switch to (R6 of slice 9).
@MainActor
public protocol RuleProfileSwitching: AnyObject {
    /// The profiles in their order, with their names, for the editor and the rows.
    var ruleProfiles: [(id: UUID, name: String)] { get }
    /// Requests the profile as Settings does, from the source `rule`: a refusal opens no window.
    func requestForRule(_ id: UUID) -> ProfileRequestResult
}

/// The sources that feed the rules (D6 of slice 9).
public struct RuleSourceSet {
    public var apps: any AppEventsWatching
    public var power: any PowerSourceWatching
    public var wifi: any WiFiWatching
    public var bluetooth: any BluetoothWatching
    public var clock: any ClockChangeWatching

    public init(
        apps: any AppEventsWatching, power: any PowerSourceWatching, wifi: any WiFiWatching,
        bluetooth: any BluetoothWatching, clock: any ClockChangeWatching
    ) {
        self.apps = apps
        self.power = power
        self.wifi = wifi
        self.bluetooth = bluetooth
        self.clock = clock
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

/// The rules (slice 9): the user's rules from `rules.json`, the sources they need, the engine that decides what fires,
/// the actions, the leases that show zones for them, the approvals of shell commands and AppleScripts, and the rule log.
/// It runs a source only while an enabled rule needs it and its permission holds (R9), a shell check only for an
/// approved enabled rule (R4), an AppleScript only for an approved enabled rule whose app allows Automation (RULE-14,
/// ADR-FURL-2026-11-10-004), and ends every hold, check and source when NookBar quits (R5.e, R6.e).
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
    /// What macOS last answered for each AppleScript rule's target app while NookBar runs: allowed, not asked or
    /// denied; an app that is not running, or another answer, leaves it as it was (R3 of SPEC-FURL-2026-11-10-006).
    public private(set) var automationStates: [String: AutomationState] = [:]

    /// The permissions the rules need, rules being edited included (PERM-05), whenever they change.
    @ObservationIgnored public var onNeedsChange: ((Set<Permission>) -> Void)?
    @ObservationIgnored public var onEvent: ((RulesEvent) -> Void)?
    /// Runs a link's command (R10, Q8 of slice 9).
    @ObservationIgnored public var onRunCommand: ((Command) -> Void)?
    /// Opens Settings at Permissions, the rule's link (SETT-02).
    @ObservationIgnored public var onOpenPermissions: (() -> Void)?
    /// The running apps the editor offers for an app rule, by name and bundle identifier; the composition root lists
    /// them.
    @ObservationIgnored public var appChoices: () -> [(name: String, bundle: String)] = { [] }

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
    @ObservationIgnored private var running: Set<RuleSource> = []
    @ObservationIgnored private var shellChecks: [UUID: Task<Void, Never>] = [:]
    /// The check each loop runs, so that a changed command or interval restarts its loop.
    @ObservationIgnored private var checking: [UUID: ShellCheck] = [:]
    /// One loop per approved enabled AppleScript rule, and the check it runs (RULE-14).
    @ObservationIgnored private var scriptChecks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var scriptWatching: [UUID: AppleScriptCheck] = [:]
    /// The target apps whose Automation request waits for the user's answer.
    @ObservationIgnored private var asking: Set<String> = []
    /// What the icon rules need (RULE-08, slice 14); none until the composition root gives it.
    @ObservationIgnored public var iconSource: IconCheckSource?
    /// Settings › Rules' Check Icon Changes, kept in `settings.json` through `onCheckIconChanges`.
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
    @ObservationIgnored private var leaseTimer: Task<Void, Never>?
    @ObservationIgnored private var copyTimer: Task<Void, Never>?
    @ObservationIgnored private var started = false
    /// Set once the approvals are checked: until then no source starts and nothing is logged as not approved.
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var stopped = false
    /// The skips logged once per launch for each rule (R4, R8).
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

    // MARK: - Lifecycle

    /// Starts the rules once NookBar has launched: checks every shell rule's approval, then starts the sources the
    /// enabled rules need with the permissions `granted` holds.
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

    /// Ends everything as NookBar quits: no source, timer or check is left, every hold ends, and the log is written.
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
        windowTimer?.cancel()
        leaseTimer?.cancel()
        copyTimer?.cancel()
        runner.stopAll()
        for target in leases.leases.keys {
            endHold(target, reason: "quit")
        }
        _ = leases.removeAll()
        logStore.flush()
    }

    /// Takes the permissions macOS grants now: a source whose permission turned granted starts (R7.b), one whose
    /// permission went stops.
    public func permissionsChanged(granted: Set<Permission>) {
        guard granted != self.granted else { return }
        self.granted = granted
        if ready, !stopped {
            refresh()
        }
    }

    /// Takes a reading of the menu bar: the last one that places every zone names the items Show item rules show
    /// (R7), and a hold whose item that reading does not find ends (R6.d).
    public func noteReading(_ reading: MenuBarReading, mainMenuBarOnScreen: Bool) {
        guard reading.placesEveryZone(mainMenuBarOnScreen: mainMenuBarOnScreen) else { return }
        lastFullReading = reading
        // Only an item the reading does not find ends its hold; one that may be known only by position keeps it.
        let gone = leases.leases.keys.filter { target in
            guard case .item(let key) = target else { return false }
            return ItemPlacement.of(key, in: reading) == .missing
        }
        for target in gone {
            endHold(target, reason: "item gone")
            leases.remove(target)
        }
        if !gone.isEmpty {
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

    /// The permissions the rules need: a Wi-Fi or Bluetooth rule that exists, enabled or not, or the one in the editor
    /// (PERM-05).
    public var neededPermissions: Set<Permission> {
        var needs = RuleSet(rules: rules).neededPermissions
        if let editorNeeds {
            needs.insert(editorNeeds)
        }
        return needs
    }

    /// The profiles a Switch profile rule may name, for the editor and the rows.
    public var profileChoices: [(id: UUID, name: String)] {
        profiles?.ruleProfiles ?? []
    }

    /// The items a Show item rule may name: those with a stable key in the last reading that places every zone.
    public var itemChoices: [BarMember] {
        guard let lastFullReading else { return [] }
        let bundles = Set(lastFullReading.items.compactMap(\.reading.bundleIdentifier))
        return BarMembers.members(in: Set(Zone.allCases), reading: lastFullReading, running: bundles)
    }

    public var canAdd: Bool {
        rules.count < RuleLimits.rules
    }

    /// Copy Diagnostics' line (R8.f).
    public var diagnostics: RuleDiagnostics {
        let enabled = rules.filter(\.isEnabled)
        let notApproved = rules.filter { rule in rule.trigger.needsApproval && approved[rule.id] != true }
        return RuleDiagnostics(
            rules: rules.count, enabled: enabled.count, notApproved: notApproved.count,
            waiting: enabled.filter { status(of: $0).isWaiting }.count,
            leases: holds.values.filter { holder.holdsLease($0) }.count)
    }

    // MARK: - Editing (R1, R4)

    /// Add Rule… or Edit…: the editor opens on `rule`, or on a new rule.
    public func openEditor(_ rule: Rule?) {
        let opened = RuleEditor(rule: rule)
        message = nil
        editing(opened.trigger)
        editor = opened
    }

    /// The editor closed, saved or not.
    public func closeEditor() {
        editor = nil
        editing(nil)
    }

    /// The editor opened or changed its trigger: a Wi-Fi rule needs Location and a Bluetooth one Bluetooth while it is
    /// edited (PERM-05); nil when the editor closes.
    public func editing(_ trigger: RuleTrigger?) {
        editorNeeds = trigger?.neededPermission
        reportNeeds()
    }

    /// Save of the editor: checks the rule, approves a shell command or an AppleScript only when the user typed it there,
    /// or keeps the valid approval the rule had for that same text (ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-10-004),
    /// and saves. An AppleScript whose target alone changed stays not approved until Approve… shows it (R1.e of
    /// SPEC-FURL-2026-11-10-006). A rule deleted while the keychain is asked is not saved back.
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
                // Text another program wrote, or an AppleScript with a new target, stays as it was, not approved,
                // until Approve… shows it (R4.d of slice 9).
                rule.trigger = rule.trigger.holding(unchanged ? before?.trigger.approval : nil)
                verified = false
            }
            if !isNew, !rules.contains(where: { $0.id == rule.id }) {
                return nil
            }
        }
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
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

    /// The on and off switch: it never approves anything (R4.d).
    public func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = rules.firstIndex(where: { $0.id == id }), rules[index].isEnabled != enabled else { return }
        rules[index].isEnabled = enabled
        commit()
    }

    /// Delete…, once the user confirmed. Leases it asked for run to their end (Q15).
    public func delete(_ id: UUID) {
        guard rules.contains(where: { $0.id == id }) else { return }
        rules.removeAll { $0.id == id }
        approved[id] = nil
        commit()
    }

    /// Approve… of a rule whose command or script another program wrote, or whose AppleScript target changed, once the
    /// user has read `shown` whole (R4.c of slice 9, R1.e of SPEC-FURL-2026-11-10-006): refused when the rule no longer
    /// holds that text, as when it changed while the sheet showed it (review F1), and for an AppleScript target that is
    /// not a bundle identifier.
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
        // The rule may have changed or gone while the keychain was asked.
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

    /// Approve… of a shell rule's command, as `approve(_:shown:)` does.
    @discardableResult
    public func approve(_ id: UUID, command shown: String) async -> Bool {
        await approve(id, shown: .shell(shown))
    }

    /// Allow… on an approved AppleScript rule that needs Automation (R4 of SPEC-FURL-2026-11-10-006,
    /// ADR-FURL-2026-11-07-001): it reads macOS's answer without a prompt, then asks macOS once when it has not asked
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

    /// Reads Automation again for the target of every approved enabled AppleScript rule, as when NookBar comes forward
    /// after System Settings, and checks at once each rule whose target is allowed now and was not (R4, Q8 of
    /// SPEC-FURL-2026-11-10-006).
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

    /// Remembers macOS's answer for `target` while NookBar runs; an app that is not running, or another answer, leaves
    /// the last one (R3 of SPEC-FURL-2026-11-10-006). With `checkNow`, an allowed target's rules check at once.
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
        engine.replaceRules(rules)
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

    /// Shows `zone` for `seconds` through the rules' leases, as `nookbar://show` does (AUTO-04, R10): it merges with the
    /// rules' holds of the same zone and logs nothing in the rule log, since no rule asked.
    public func show(_ zone: Zone, seconds: Int) {
        guard !stopped else { return }
        hold(.zone(zone), zone: zone, until: clock.now().addingTimeInterval(TimeInterval(seconds)))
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

    /// Starts the sources the enabled rules need and their permissions allow, stops the others, keeps a shell check for
    /// each approved enabled rule, logs once what keeps a rule waiting, and reads the windows.
    private func refresh() {
        let needed = RuleSet(rules: rules).neededSources
        var wanted = needed
        if !granted.contains(.location) {
            wanted.remove(.wifi)
        }
        if !granted.contains(.bluetooth) {
            wanted.remove(.bluetooth)
        }
        // RULE-08: icon checks run only while Check Icon Changes is on and Screen Recording is granted.
        if !(iconSource?.isOn() ?? false) || !(iconSource?.granted() ?? false) {
            wanted.remove(.icon)
        }
        for source in running.subtracting(wanted) {
            stopSource(source)
            running.remove(source)
            _ = engine.receive(.stopped(source), at: clock.now(), calendar: calendar())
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
        case .wifi: sources.wifi.stop()
        case .bluetooth: sources.bluetooth.stop()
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

    /// After Reset All Settings: the switch as settings.json now has it, which stops or starts the icon checks.
    public func reloadSettings() {
        checkIconChanges = iconSource?.isOn() ?? false
    }

    /// Check Icon Changes or Screen Recording changed: the icon checks start or stop (R2 of slice 14).
    public func iconOptionsChanged() {
        guard ready, !stopped else { return }
        refresh()
    }

    /// What an icon rule's loop watches, so that a changed item or interval restarts it.
    private struct IconWatch: Equatable {
        let key: ItemKey
        let interval: Int
    }

    /// One check loop per enabled icon rule: a check at once, then one each interval after the last ended (R2).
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

    /// One check loop per approved enabled shell rule: a check at once, then one each interval after the last ended.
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
                        // A loop cancelled while its check ran, as when the rule's command changed, reports nothing
                        // (review F5).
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

    /// One check loop per approved enabled AppleScript rule (R2, R3 of SPEC-FURL-2026-11-10-006): at once, then each
    /// interval after the last ended. Each check first reads Automation for the target without a prompt; only an allowed
    /// target runs the script, and any other answer counts as false and runs nothing.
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
                    // Remembered before the script runs, so that NookBar coming forward meanwhile restarts no check and
                    // the script runs once per interval (review F2).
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
                        // A loop cancelled while its check ran, as when the rule changed, reports nothing.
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

    /// Logs once per launch what keeps an enabled rule from acting: no approval, or a permission (R4, R8).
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

    /// Logs `skip` for `rule` once per launch (R4, R8 of slice 9; R3 of SPEC-FURL-2026-11-10-006).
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

    // MARK: - Events and actions (R2 to R7)

    private func receive(_ event: RuleEvent) {
        guard !stopped else { return }
        let now = clock.now()
        for rule in engine.receive(event, at: now, calendar: calendar()) {
            perform(rule, at: now)
        }
    }

    private func perform(_ rule: Rule, at now: Date) {
        switch rule.action {
        case .showZone(let zone, let seconds):
            hold(.zone(zone), zone: zone, until: end(of: rule, seconds: seconds, at: now))
            record(rule, .showedZone(zone, seconds: seconds))
        case .showItem(let key, let seconds):
            switch ItemPlacement.of(key, in: lastFullReading) {
            case .unstable:
                record(rule, .skipped(.identityUnstable))
            case .missing:
                record(rule, .failed(.itemNotFound))
            case .placed(.visible):
                record(rule, .showedItem(seconds: seconds))
            case .placed(let zone):
                hold(.item(key), zone: zone, until: end(of: rule, seconds: seconds, at: now))
                record(rule, .showedItem(seconds: seconds))
            }
        case .switchProfile(let id):
            let outcome: RuleOutcome =
                switch profiles?.requestForRule(id) ?? .unknownProfile {
                case .accepted: .switchedProfile
                case .unknownProfile: .failed(.profileNotFound)
                case .refused(.noAccessibility): .skipped(.needsAccessibility)
                case .refused(.temporaryItems): .skipped(.identityUnstable)
                case .refused: .failed(.profileRefused)
                }
            record(rule, outcome)
        }
    }

    /// When a show ends: after its seconds, or at the end of the time window that fired it (R6.b), or after 10 s.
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

    // MARK: - Leases (R6)

    private func hold(_ target: RevealLeases.Target, zone: Zone, until end: Date) {
        switch leases.add(target, zone: zone, until: end) {
        case .began:
            holds[target] = holder.beginRuleLease(zone)
        case .extended:
            // A collapse the user asked for ended the hold meanwhile: hold the zone again.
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

    private func armLeaseTimer() {
        leaseTimer?.cancel()
        leaseTimer = nil
        guard let next = leases.nextEnd, !stopped else { return }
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
        armLeaseTimer()
    }

    // MARK: - Windows (R9)

    private func armWindowTimer() {
        windowTimer?.cancel()
        windowTimer = nil
        guard running.contains(.clock), !stopped,
            let next = engine.nextWindowStart(after: clock.now(), calendar: calendar())
        else { return }
        windowTimer = Task { [weak self, clock] in
            do {
                try await ruleSleep(clock, until: next)
            } catch {
                return
            }
            await MainActor.run {
                self?.receive(.clock)
                self?.armWindowTimer()
            }
        }
    }
}

/// Waits on the rules' clock from the global executor, so the main-actor code after it resumes on the main actor
/// (`pause`, finding 21).
@concurrent
nonisolated func ruleSleep(_ clock: any RuleClock, until date: Date) async throws {
    try await clock.sleep(until: date)
}

/// Runs a check away from the main actor.
@concurrent
nonisolated func runCommand(_ runner: any ShellCommandRunning, _ command: String) async -> ShellOutcome {
    await runner.run(command)
}

/// Runs an AppleScript rule's check away from the main actor.
@concurrent
nonisolated func runAppleScript(_ runner: any ShellCommandRunning, _ script: String, target: String) async
    -> ShellOutcome
{
    await runner.runAppleScript(script, target: target)
}

/// Reads Automation for `target` away from the main actor, without a prompt.
@concurrent
nonisolated func readAutomation(_ automation: any AutomationPermitting, _ target: String) async -> AutomationState {
    automation.automation(of: target)
}

/// Asks macOS for Automation of `target` on a Dispatch thread: the request blocks until the user answers macOS's prompt,
/// which may take minutes, so it holds no thread of the concurrency pool meanwhile.
nonisolated func askAutomation(_ automation: any AutomationPermitting, _ target: String) async -> AutomationState {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: automation.requestAutomation(of: target))
        }
    }
}

/// Asks the keychain away from the main actor, which it may block while macOS asks the user.
@concurrent
nonisolated func approveCommand(_ approvals: any CommandApproving, _ text: ApprovedText) async throws -> Data {
    try await approvals.approve(text)
}

@concurrent
nonisolated func verifyApproval(_ approvals: any CommandApproving, _ text: ApprovedText, _ approval: Data?) async
    -> Bool
{
    await approvals.verify(text, approval: approval)
}

import Foundation
import NookBarCore
import Observation

/// Runs the user's rules. Events come from the system's notifications; only time windows, shell checks and icon
/// comparisons wake Furl on a timer, and only while a rule needs them (RULE-01). Requests to show items or zones
/// are leases that merge, so a zone closes only when its last lease ends (RULE-09).
@MainActor
@Observable
public final class RulesController {
    public private(set) var rules: [Rule]
    public private(set) var log: [RuleLogEntry]
    /// Shell-command rules whose command Furl has not approved. They do not run until the user approves the command
    /// in Settings (ADR-FURL-2026-10-22-005).
    public private(set) var unapproved: Set<UUID> = []

    @ObservationIgnored weak var model: FurlModel?
    @ObservationIgnored private let services: FurlServices
    @ObservationIgnored private var evaluator: RuleEvaluator
    @ObservationIgnored private var leases = RevealLeases()
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var leaseTask: Task<Void, Never>?
    @ObservationIgnored private var scriptTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var iconTask: Task<Void, Never>?
    @ObservationIgnored private var hashes: [String: VisualHash] = [:]
    @ObservationIgnored private var running = false
    /// Enabled rules already logged as not approved, so the log says it once.
    @ObservationIgnored private var reportedUnapproved: Set<UUID> = []

    init(services: FurlServices) {
        self.services = services
        let rules = services.store.loadRules()
        self.rules = rules
        log = services.store.ruleLog()
        evaluator = RuleEvaluator(rules: rules)
    }

    func start() {
        running = true
        restartSources()
    }

    func stop() {
        running = false
        services.ruleEvents.stop()
        clockTask?.cancel()
        leaseTask?.cancel()
        iconTask?.cancel()
        scriptTasks.values.forEach { $0.cancel() }
        scriptTasks = [:]
    }

    // MARK: Editing

    public func save(_ rule: Rule) {
        if let index = rules.firstIndex(where: { $0.id == rule.id }) { rules[index] = rule } else { rules.append(rule) }
        changed()
    }

    /// Saves a rule from the editor. Its shell command is approved only when the user typed it there or it was
    /// approved already, so renaming a rule another program wrote approves nothing; that takes the Approve sheet.
    /// Toggling a rule goes through `save` and approves nothing either (ADR-FURL-2026-10-22-006).
    public func saveEdited(_ rule: Rule) async {
        let existed = rules.contains { $0.id == rule.id }
        var approving = true
        // The editor trims what it saves, so spaces or a newline around a stored command do not make it new.
        func plain(_ command: String) -> String { command.trimmingCharacters(in: .whitespacesAndNewlines) }
        if case .script(let check) = rule.condition,
            case .script(let before)? = rules.first(where: { $0.id == rule.id })?.condition,
            plain(before.command) == plain(check.command)
        {
            approving = await services.approvals.isApproved(before.command, approval: before.approval)
        }
        await store(rule, approvingCommand: approving, existed: existed)
    }

    /// Approves a rule's command after the user read all of it in the Approve sheet.
    public func approve(_ rule: Rule) async {
        await store(rule, approvingCommand: true, existed: rules.contains { $0.id == rule.id })
    }

    private func store(_ rule: Rule, approvingCommand: Bool, existed: Bool) async {
        var rule = rule
        if case .script(var check) = rule.condition {
            check.approval = nil
            if approvingCommand, !ScriptCheck.canApprove(check.command) {
                model?.notice = Texts.commandCannotBeApproved
            } else if approvingCommand {
                check.approval = await services.approvals.approve(check.command)
                if check.approval == nil { model?.notice = Texts.cannotApproveCommand }
            }
            rule.condition = .script(check)
        }
        // A rule deleted while the keychain was asked does not come back.
        guard !existed || rules.contains(where: { $0.id == rule.id }) else { return }
        save(rule)
    }

    public func delete(id: UUID) {
        rules.removeAll { $0.id == id }
        changed()
    }

    public func clearLog() {
        log = []
        try? services.store.clearRuleLog()
    }

    private func changed() {
        do {
            try services.store.saveRules(rules)
        } catch {
            model?.notice = error.localizedDescription
        }
        evaluator.replaceRules(rules)
        if running { restartSources() }
    }

    // MARK: Events

    private func restartSources() {
        let enabled = rules.filter(\.isEnabled)
        let needsBluetooth = enabled.contains {
            if case .bluetoothConnected = $0.condition { return true }
            return false
        }
        services.ruleEvents.start(watchingBluetooth: needsBluetooth) { [weak self] event in self?.receive(event) }
        scheduleClock()
        restartScripts()
        restartIconChecks()
    }

    func receive(_ event: RuleEvent) {
        for rule in evaluator.receive(event) { perform(rule) }
    }

    private func perform(_ rule: Rule) {
        let detail: String
        switch rule.action {
        case .revealItem(let id, let seconds):
            let duration = duration(for: rule, requested: seconds)
            leaseItem(id, seconds: duration)
            detail = String(
                localized: "Showed \(itemName(id)) for \(Int(duration)) s", bundle: .module)
        case .showZone(let zone, let seconds):
            let duration = duration(for: rule, requested: seconds)
            leaseZone(zone, seconds: duration)
            detail = String(localized: "Opened \(Texts.name(of: zone)) for \(Int(duration)) s", bundle: .module)
        case .switchProfile(let id):
            Task { await model?.switchProfile(id: id) }
            let name = model?.profiles.first { $0.id == id }?.name ?? "?"
            detail = String(localized: "Switched to the profile \(name)", bundle: .module)
        }
        addLog(ruleName: rule.name, detail: detail)
    }

    private func addLog(ruleName: String, detail: String) {
        let entry = RuleLogEntry(date: Date(), ruleName: ruleName, detail: detail)
        log.insert(entry, at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
        try? services.store.appendRuleLog(entry)
    }

    /// A time-window rule with no length of its own lasts until its window ends.
    private func duration(for rule: Rule, requested: TimeInterval) -> TimeInterval {
        if requested <= 0, let left = evaluator.secondsLeft(in: rule, at: Date()) { return max(1, left) }
        return max(1, requested)
    }

    private func itemName(_ id: String) -> String {
        model?.items.first { $0.id == id }?.title ?? id
    }

    // MARK: Leases

    func leaseZone(_ zone: MenuBarZone, seconds: TimeInterval) {
        leases.show(zone: zone, until: Date().addingTimeInterval(seconds))
        model?.menuBar.pinned = Set(leases.zones.keys)
        model?.menuBar.show(zone)
        scheduleLeaseExpiry()
    }

    func leaseItem(_ id: String, seconds: TimeInterval) {
        if leases.reveal(itemID: id, until: Date().addingTimeInterval(seconds)) {
            Task { await model?.promote(id) }
        }
        scheduleLeaseExpiry()
    }

    /// One timer for the next lease to end (spec section 4.6).
    private func scheduleLeaseExpiry() {
        leaseTask?.cancel()
        guard let next = leases.nextExpiry else { return }
        leaseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.expireLeases()
        }
    }

    private func expireLeases() {
        let ended = leases.expire(at: Date())
        for id in ended.items { Task { await model?.demote(id) } }
        model?.menuBar.pinned = Set(leases.zones.keys)
        if !ended.zones.isEmpty { model?.menuBar.scheduleAutoCollapse() }
        scheduleLeaseExpiry()
    }

    // MARK: Timers

    private func scheduleClock() {
        clockTask?.cancel()
        receive(.clock(Date()))
        guard let next = evaluator.nextClockEvent(after: Date()) else { return }
        clockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            self?.scheduleClock()
        }
    }

    private func restartScripts() {
        scriptTasks.values.forEach { $0.cancel() }
        scriptTasks = [:]
        let present = Set(rules.map(\.id))
        unapproved = unapproved.filter(present.contains)
        reportedUnapproved = reportedUnapproved.filter(present.contains)
        for rule in rules {
            guard case .script(let check) = rule.condition else { continue }
            let id = rule.id
            let scripts = services.scripts
            let approvals = services.approvals
            scriptTasks[id] = Task { [weak self] in
                // A command that was not approved in Settings never runs (ADR-FURL-2026-10-22-005).
                let approved = await approvals.isApproved(check.command, approval: check.approval)
                guard !Task.isCancelled else { return }
                self?.note(rule, approved: approved)
                guard approved, rule.isEnabled else { return }
                while !Task.isCancelled {
                    let succeeded = await scripts.run(check.command, timeout: .seconds(10))
                    guard !Task.isCancelled else { return }
                    self?.receive(.scriptFinished(ruleID: id, succeeded: succeeded))
                    try? await Task.sleep(for: .seconds(check.interval))
                }
            }
        }
    }

    /// Keeps `unapproved` current, and says once in the log that an enabled rule's command did not run.
    private func note(_ rule: Rule, approved: Bool) {
        if approved {
            unapproved.remove(rule.id)
            reportedUnapproved.remove(rule.id)
        } else {
            unapproved.insert(rule.id)
            if rule.isEnabled, reportedUnapproved.insert(rule.id).inserted {
                addLog(ruleName: rule.name, detail: Texts.commandNotApproved)
            }
        }
    }

    /// Compares watched items' pictures every so often and reports a real change (RULE-08).
    func restartIconChecks() {
        iconTask?.cancel()
        hashes = [:]
        guard let model, model.settings.checksIconChanges else { return }
        let watched = Set(
            rules.filter(\.isEnabled).compactMap { rule -> String? in
                if case .iconChanged(let id) = rule.condition { return id }
                return nil
            })
        guard !watched.isEmpty else { return }
        let interval = model.settings.iconCheckInterval
        iconTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkIcons(watched)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func checkIcons(_ watched: Set<String>) async {
        guard let model else { return }
        for item in model.items where watched.contains(item.id) {
            guard let pixels = await services.icons.luminance(of: item), let hash = VisualHash(luminance: pixels)
            else { continue }
            if let previous = hashes[item.id], hash.hasChanged(from: previous) {
                receive(.iconChanged(itemID: item.id))
            }
            hashes[item.id] = hash
        }
    }

    /// New scan results: drop leases for items that are gone.
    func itemsChanged() {
        guard let model else { return }
        let present = Set(model.items.map(\.id))
        for id in leases.items.keys where !present.contains(id) { leases.cancel(itemID: id) }
    }
}

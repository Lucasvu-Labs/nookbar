import Foundation
import NookBarCore
import Observation

/// The rule editor's fields (R1 of slice 9): one rule's name, its event and its action, as the sheet shows them, built
/// into a `Rule` on Save. It remembers whether the user typed the command, since only a typed command is approved on
/// Save (ADR-FURL-2026-10-22-006).
@Observable
public final class RuleEditor {
    public enum TriggerKind: String, CaseIterable, Sendable {
        case appLaunched, appQuit, appActivated, battery, adapter, wifi, bluetooth, timeWindow, shell, icon, appleScript
    }

    public enum ActionKind: String, CaseIterable, Sendable {
        case showHidden, showAlwaysHidden, showItem, switchProfile
    }

    public let id: UUID
    public let isNew: Bool
    public let isEnabled: Bool
    public var name: String
    public var triggerKind: TriggerKind
    public var bundleIdentifier: String
    public var batteryPercent: Int
    public var adapterConnected: Bool
    public var networkName: String
    public var anyDevice: Bool
    public var deviceText: String
    public var startMinute: Int
    public var endMinute: Int
    /// Calendar weekdays, 1 (Sunday) to 7; empty is every day.
    public var weekdays: Set<Int>
    public var command: String
    /// An AppleScript rule's one line, and the bundle identifier of the app it talks to (RULE-14).
    public var script = ""
    public var scriptTarget = ""
    public var intervalMinutes: Int
    public var actionKind: ActionKind
    public var seconds: Int
    /// A time window's show lasts until the window ends (R6.b).
    public var untilWindowEnds: Bool
    public var item: ItemKey?
    public var profile: UUID?
    /// The item an icon-changed rule watches, and how often it is checked (RULE-08, R2 of slice 14).
    public var iconItem: ItemKey?
    public var iconIntervalSeconds: Int = 60
    /// Whether the command, or an AppleScript rule's script, differs from the one the rule had, so the user typed it:
    /// Save approves only such text. Text changed and changed back is the rule's again, which only Approve… approves
    /// (review F2), and a new target alone types nothing (R1.e of SPEC-FURL-2026-11-10-006).
    public var commandTyped: Bool {
        switch triggerKind {
        case .appleScript: script != originalScript
        default: command != originalCommand
        }
    }

    @ObservationIgnored private let originalCommand: String
    @ObservationIgnored private let originalApproval: Data?
    @ObservationIgnored private let originalScript: String
    @ObservationIgnored private let originalTarget: String

    /// The editor for `rule`, or for a new rule.
    public init(rule: Rule? = nil, newID: UUID = UUID()) {
        id = rule?.id ?? newID
        isNew = rule == nil
        isEnabled = rule?.isEnabled ?? true
        name = rule?.name ?? ""
        triggerKind = .appActivated
        bundleIdentifier = ""
        batteryPercent = 20
        adapterConnected = true
        networkName = ""
        anyDevice = false
        deviceText = ""
        startMinute = 9 * 60
        endMinute = 17 * 60
        weekdays = []
        intervalMinutes = 5
        actionKind = .showHidden
        seconds = RuleLimits.defaultShowSeconds
        untilWindowEnds = false
        var command = ""
        var approval: Data?
        var script = ""
        var target = ""
        switch rule?.trigger {
        case .appLaunched(let bundle):
            triggerKind = .appLaunched
            bundleIdentifier = bundle
        case .appQuit(let bundle):
            triggerKind = .appQuit
            bundleIdentifier = bundle
        case .appActivated(let bundle):
            triggerKind = .appActivated
            bundleIdentifier = bundle
        case .batteryBelow(let percent):
            triggerKind = .battery
            batteryPercent = percent
        case .powerAdapter(let connected):
            triggerKind = .adapter
            adapterConnected = connected
        case .wifiJoined(let network):
            triggerKind = .wifi
            networkName = network
        case .bluetoothConnected(let part):
            triggerKind = .bluetooth
            anyDevice = part == nil
            deviceText = part ?? ""
        case .timeWindow(let window):
            triggerKind = .timeWindow
            startMinute = window.startMinute
            endMinute = window.endMinute
            weekdays = window.weekdays
        case .shellCommand(let check):
            triggerKind = .shell
            command = check.command
            approval = check.approval
            intervalMinutes = max(1, check.intervalSeconds / 60)
        case .iconChanged(let watched, let interval):
            triggerKind = .icon
            iconItem = watched
            iconIntervalSeconds = interval
        case .appleScript(let check):
            triggerKind = .appleScript
            script = check.script
            target = check.target
            approval = check.approval
            intervalMinutes = max(1, check.intervalSeconds / 60)
        case nil:
            break
        }
        self.command = command
        originalCommand = command
        originalApproval = approval
        self.script = script
        scriptTarget = target
        originalScript = script
        originalTarget = target
        switch rule?.action {
        case .showZone(let zone, let seconds):
            actionKind = zone == .alwaysHidden ? .showAlwaysHidden : .showHidden
            self.seconds = seconds ?? RuleLimits.defaultShowSeconds
            untilWindowEnds = seconds == nil
        case .showItem(let key, let seconds):
            actionKind = .showItem
            item = key
            self.seconds = seconds ?? RuleLimits.defaultShowSeconds
            untilWindowEnds = seconds == nil
        case .switchProfile(let id):
            actionKind = .switchProfile
            profile = id
        case nil:
            break
        }
    }

    /// The event as the fields give it now, for the permission it needs while it is edited (PERM-05).
    public var trigger: RuleTrigger {
        switch triggerKind {
        case .appLaunched: .appLaunched(bundleIdentifier: bundleIdentifier)
        case .appQuit: .appQuit(bundleIdentifier: bundleIdentifier)
        case .appActivated: .appActivated(bundleIdentifier: bundleIdentifier)
        case .battery: .batteryBelow(percent: batteryPercent)
        case .adapter: .powerAdapter(connected: adapterConnected)
        case .wifi: .wifiJoined(networkName: networkName)
        case .bluetooth: .bluetoothConnected(nameContains: anyDevice ? nil : deviceText)
        case .timeWindow: .timeWindow(TimeWindow(startMinute: startMinute, endMinute: endMinute, weekdays: weekdays))
        case .icon:
            // A rule without its item yet is still an icon rule while it is edited; `build()` refuses it.
            .iconChanged(item: iconItem ?? Self.noItem, intervalSeconds: iconIntervalSeconds)
        case .appleScript:
            // The approval covers the script with its target: a change of either drops it (R1.e).
            .appleScript(
                AppleScriptCheck(
                    target: scriptTarget, script: script, intervalSeconds: intervalMinutes * 60,
                    approval: script == originalScript && scriptTarget == originalTarget ? originalApproval : nil))
        case .shell:
            // The approval is the controller's to keep or make; a command left as it was keeps the one it had.
            .shellCommand(
                ShellCheck(
                    command: command, intervalSeconds: intervalMinutes * 60,
                    approval: command == originalCommand ? originalApproval : nil))
        }
    }

    /// The item an icon rule shows while none is chosen; `build()` never saves it.
    static let noItem: ItemKey = {
        guard let key = ItemKey(text: "com.lucasvu-labs.nookbar/no item") else {
            preconditionFailure("not an item key")
        }
        return key
    }()

    /// The rule the fields describe, or what is missing that the controller's checks cannot see.
    public func build() -> Result<Rule, RuleEditError> {
        if triggerKind == .icon, iconItem == nil {
            return .failure(.missingItem)
        }
        let length: Int? = triggerKind == .timeWindow && untilWindowEnds ? nil : seconds
        let action: RuleAction
        switch actionKind {
        case .showHidden: action = .showZone(.hidden, seconds: length)
        case .showAlwaysHidden: action = .showZone(.alwaysHidden, seconds: length)
        case .showItem:
            guard let item else { return .failure(.missingItem) }
            action = .showItem(item, seconds: length)
        case .switchProfile:
            guard let profile else { return .failure(.missingProfile) }
            action = .switchProfile(profile)
        }
        return .success(Rule(id: id, name: name, isEnabled: isEnabled, trigger: trigger, action: action))
    }
}
